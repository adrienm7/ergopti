--- tests/unit/updater/engine/install/test_restarter_dispatch.lua

--- ==============================================================================
--- MODULE: Restart Dispatch And Cancellation (Linux)
--- DESCRIPTION:
--- Every branch of restart() and cancel(): what runs, what is logged and under
--- which tag, what is left on disk, and that a refusal leaves no watcher, no
--- token and no pause handoff behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.restarter_world")

local PAUSE = "core.lifecycle.engine.reload.restart_pause"
local LOCK = "core.lifecycle.engine.shutdown.session_lock"

local function systemctl(tail) return helpers.program("systemctl") .. " " .. tail end

local function storage() return require("core.fs.adapters.storage").path() end

--- A watched restart under the unit whose commands containing refused fail.
local function watched(refused)
	local Restarter, lines = World.load()
	local ran, dir = {}, World.token_folder()
	local how = Restarter.restart({ wrapper = "/opt/bin/app", args = {}, cgroup = World.UNIT_CGROUP,
		successor = { root = "/opt/lib", log = "/tmp/watch.log" }, mkdtemp = function() return dir end,
		run = function(command)
			ran[#ran + 1] = command
			return not (refused and command:find(refused, 1, true))
		end })
	return Restarter, { how = how, ran = ran, dir = dir, lines = lines }
end

--- Cancels and returns the answer with the commands it ran.
local function cancel(Restarter, how, opts, refused)
	local ran = {}
	opts = opts or {}
	opts.run = function(command)
		ran[#ran + 1] = command
		return not (refused and command:find(refused, 1, true))
	end
	local ok, why = Restarter.cancel(how, opts)
	return { ok, why }, ran
end

helpers.describe("restart under the unit: watcher and refusals", function()
	helpers.it("(dispatch-armed) names the watcher after its token folder and logs each step", function()
		local Restarter, world = watched()
		helpers.assert_eq(world.how, "systemd")
		helpers.assert_contains(world.ran[2], "--unit='ergopti-update-watch-abc.service'")
		helpers.assert_eq(world.lines, {
			World.line("info", "Update watcher armed: the previous installation returns unless the new daemon reports ready."),
			World.line("info", "Restart on the update requested from systemd."),
		})
		cancel(Restarter, "systemd")
		os.execute("rm -rf '" .. world.dir .. "'")
	end)

	helpers.it("(dispatch-refused-token) clears what a refused token or watcher left, and says so", function()
		local Restarter, world = watched("set-environment")
		helpers.assert_eq({ #world.ran, World.exists(world.dir) }, { 2, false })
		helpers.assert_eq(world.lines[1], World.line("warn",
			"systemd refused the boot-ready token; the updated daemon starts unwatched."))
		helpers.assert_eq({ (cancel(Restarter, "systemd")) }, { { true } })
		Restarter, world = watched("systemd-run")
		helpers.assert_eq({ #world.ran, World.exists(world.dir) }, { 4, false })
		helpers.assert_eq(world.ran[3], systemctl("--user unset-environment ERGOPTI_UPDATER_BOOT_READY"))
		helpers.assert_eq(world.lines[1], World.line("warn",
			"The update watcher unit could not start; the updated daemon starts unwatched."))
	end)

	helpers.it("(dispatch-refused-restart) disarms the watcher once and forgets it", function()
		local Restarter, world = watched("--no-block restart")
		helpers.assert_eq({ world.how, World.exists(world.dir) }, { nil, false })
		helpers.assert_eq(world.lines[#world.lines],
			World.line("error", "systemctl refused the restart — the update applies at the next login."))
		helpers.assert_eq(select(2, cancel(Restarter, "systemd")), {
			Restarter.OWN_UNIT_JOB_PREFIX .. systemctl("--user --no-block stop " .. Restarter.UNIT) })
	end)

	helpers.it("(dispatch-unwatched-refused) a refused restart without a watcher stops nothing", function()
		local Restarter, lines = World.load()
		local ran = {}
		helpers.assert_nil(Restarter.restart(World.options({ cgroup = World.UNIT_CGROUP,
			run = function(command) ran[#ran + 1] = command; return false end })))
		helpers.assert_eq(#ran, 1, table.concat(ran, "\n"))
		helpers.assert_eq(lines, { World.line("error",
			"systemctl refused the restart — the update applies at the next login.") })
	end)

	helpers.it("(dispatch-former-unit) restarts and watches the unit the daemon runs in", function()
		local Restarter = World.load()
		local successor = { root = "/opt/lib", token = "/t/ready", log = "/t/log" }
		local handed = Restarter.systemd_watch_command(successor, Restarter.FORMER_UNIT)
		helpers.assert_contains(handed, "'" .. Restarter.FORMER_UNIT .. "'")
		helpers.assert_true(not handed:find("'" .. Restarter.UNIT .. "'", 1, true))
		helpers.assert_contains(Restarter.systemd_watch_command(successor), "'" .. Restarter.UNIT .. "'")
	end)
end)

helpers.describe("canceling a restart under the unit", function()
	helpers.it("(cancel-watched) removes the token and its folder and clears the manager", function()
		local Restarter, world = watched()
		local token = world.dir .. "/ready"
		assert(io.open(token, "w")):close()
		local answer, ran = cancel(Restarter, "systemd", { cgroup = World.UNIT_CGROUP })
		helpers.assert_eq(answer, { true })
		helpers.assert_eq(ran, {
			systemctl("--user stop 'ergopti-update-watch-abc.service'"),
			systemctl("--user unset-environment ERGOPTI_UPDATER_BOOT_READY"),
			Restarter.OWN_UNIT_JOB_PREFIX .. systemctl("--user --no-block stop " .. Restarter.UNIT),
		})
		helpers.assert_eq({ World.exists(token), World.exists(world.dir) }, { false, false })
		helpers.assert_eq(world.lines[#world.lines],
			World.line("info", "The pending restart was replaced by a stop."))
		helpers.assert_eq(#select(2, cancel(Restarter, "systemd")), 1, "the watcher is forgotten")
	end)

	helpers.it("(cancel-watched-refused) keeps the watcher it could not stop", function()
		local Restarter, world = watched()
		local answer, ran = cancel(Restarter, "systemd", {}, "stop 'ergopti-update-watch-")
		helpers.assert_eq(answer, { false, "systemctl refused to stop the update watcher" })
		helpers.assert_eq({ #ran, World.exists(world.dir) }, { 1, true })
		helpers.assert_eq(#select(2, cancel(Restarter, "systemd")), 3, "a retry stops it")
	end)

	helpers.it("(cancel-options) needs no options and refuses an unknown route", function()
		local Restarter = World.load()
		helpers.assert_eq({ Restarter.cancel("other") }, { false, "no restart is pending" })
	end)
end)

helpers.describe("canceling a relay", function()
	helpers.it("(cancel-relay) logs the marker it wrote for the dispatched process", function()
		local Restarter, lines = World.load()
		helpers.assert_eq(Restarter.restart(World.options()), "relay")
		helpers.assert_eq(lines, { World.line("info", "Restart relay armed: /opt/bin/app starts once process 4242 exits.") })
		local answer, ran = cancel(Restarter, "relay")
		helpers.assert_eq(answer, { true })
		helpers.assert_eq(ran, { helpers.program("touch") .. " '" .. Restarter.cancel_path(4242, "7", World.BOOT_ID) .. "'" })
		helpers.assert_eq(lines[2], World.line("info", "The restart relay was told not to start the launcher."))
	end)

	helpers.it("(cancel-relay-other) never reuses the marker of another process", function()
		local Restarter = World.load()
		helpers.assert_eq(Restarter.restart(World.options()), "relay")
		local answer, ran = cancel(Restarter, "relay", { pid = 4243 })
		helpers.assert_eq({ answer, #ran }, { { false, "the relay process identity is unreadable" }, 0 })
		answer, ran = cancel(Restarter, "relay", { boot_id = World.BOOT_ID, start_tick = "9" })
		helpers.assert_eq(answer, { true })
		helpers.assert_contains(ran[1], "-9-" .. World.BOOT_ID)
	end)

	helpers.it("(cancel-relay-partial) either identity part given replaces the remembered marker", function()
		local Restarter = World.load()
		helpers.assert_eq(Restarter.restart(World.options()), "relay")
		-- Process 4242 has no start time to read, or another one: never 7's marker.
		Restarter.process_start_time = function() return nil end
		local answer, ran = cancel(Restarter, "relay", { boot_id = World.BOOT_ID })
		helpers.assert_eq({ answer, #ran }, { { false, "the relay process identity is unreadable" }, 0 })
		Restarter.boot_id = function(text) return text or ("f" .. World.BOOT_ID:sub(2)) end
		answer, ran = cancel(Restarter, "relay", { start_tick = "9" })
		helpers.assert_eq(answer, { true })
		helpers.assert_contains(ran[1], "-4242-9-f")
	end)

	helpers.it("(cancel-relay-unreadable) says which part it could not read", function()
		local Restarter = World.load()
		helpers.assert_eq({ (cancel(Restarter, "relay", { pid = 4242, boot_id = "x", start_tick = "7" })) },
			{ { false, "the relay process identity is unreadable" } })
		Restarter.own_pid = function() return nil end
		local answer, ran = cancel(Restarter, "relay")
		helpers.assert_eq({ answer, #ran }, { { false, "own process id unreadable" }, 0 })
	end)

	helpers.it("(cancel-path) qualifies only a whole positive process, reading its start itself", function()
		local Restarter = World.load()
		for _, pid in ipairs({ 0, -1, 1.5, "7", false }) do
			helpers.assert_nil(Restarter.cancel_path(pid or nil, "7", World.BOOT_ID), tostring(pid))
		end
		helpers.assert_eq(Restarter.cancel_path(1, "7", World.BOOT_ID), storage() .. ".relay-cancel-1-7-" .. World.BOOT_ID)
		local pid = Restarter.own_pid()
		local tick = Restarter.process_start_time(pid)
		helpers.assert_eq(Restarter.cancel_path(pid, nil, World.BOOT_ID),
			storage() .. ".relay-cancel-" .. pid .. "-" .. tick .. "-" .. World.BOOT_ID)
	end)
end)

helpers.describe("restart arguments and refusals", function()
	helpers.it("(restart-arguments) blames its caller for a missing launcher", function()
		local Restarter = World.load()
		for _, opts in ipairs({ false, "x", {}, { wrapper = "" }, { wrapper = 7 } }) do
			local line
			local ok, why = pcall(function()
				line = debug.getinfo(1, "l").currentline; Restarter.restart(opts or nil)
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(why, "test_restarter_dispatch.lua:" .. line .. ": restart requires the installed launcher")
		end
	end)

	helpers.it("(restart-refusals) logs each identity it could not read, and runs nothing", function()
		for _, case in ipairs({
			{ { cgroup = "junk" }, "Own cgroup unavailable or invalid — restart route cannot be determined." },
			{ { start_tick = "x" }, "Own process identity unreadable — the update applies at the next start." },
			{ { start_tick = 7 }, "Own process identity unreadable — the update applies at the next start." },
			{ { boot_id = "x" }, "Own boot identity unreadable — the update applies at the next start." },
			{ { pid = false }, "Own process id unreadable — the update applies at the next start." },
		}) do
			local Restarter, lines = World.load()
			Restarter.own_pid = function() return nil end
			local ran = {}
			helpers.assert_nil(Restarter.restart(World.options(case[1], ran)), case[2])
			helpers.assert_eq({ lines, ran }, { { World.line("error", case[2]) }, {} })
		end
	end)

	helpers.it("(restart-refused-run) logs a relay that cannot start and a dispatch that raises", function()
		local Restarter, lines = World.load()
		helpers.assert_nil(Restarter.restart(World.options({ run = function() return false end })))
		helpers.assert_eq(lines, { World.line("error",
			"The restart relay could not be started — the update applies at the next start.") })
		Restarter, lines = World.load()
		helpers.assert_nil(Restarter.restart(World.options({ run = function() error("no shell", 0) end })))
		helpers.assert_eq(lines, { World.line("error", "Restart dispatch failed: no shell.") })
		helpers.assert_eq(Restarter.own_stop_requested(), false)
	end)
end)

helpers.describe("restart pause handoff", function()
	--- Restarts while paused against a stand-in handoff that records rollbacks.
	local function paused(pause, change)
		local Restarter, lines = World.load()
		local rolled, how = {}, nil
		World.with_modules({ [PAUSE] = {
			prepare = function(value) return pause.lease and { value = value }, pause.detail end,
			rollback = function(lease) rolled[#rolled + 1] = lease.value; return pause.retired end,
		} }, function()
			local options = World.options(change)
			options.paused = true
			how = Restarter.restart(options)
		end)
		return how, rolled, lines
	end

	helpers.it("(pause-refused) does not restart over a handoff it cannot publish", function()
		local how, rolled, lines = paused({ lease = false, detail = "pending" })
		helpers.assert_eq({ how, rolled, lines }, { nil, {}, { World.line("error", "Restart refused: pending.") } })
	end)

	helpers.it("(pause-rollback) retires the handoff only of a restart that did not happen", function()
		local how, rolled = paused({ lease = true, retired = true })
		helpers.assert_eq({ how, rolled }, { "relay", {} })
		for _, change in ipairs({ { run = function() return false end },
			{ run = function() error("no shell", 0) end } }) do
			local refused, retired, lines = paused({ lease = true, retired = true }, change)
			helpers.assert_eq({ refused, retired }, { nil, { true } })
			helpers.assert_true(not table.concat(lines, "\n"):find("could not retire", 1, true))
		end
		local _, _, lines = paused({ lease = true, retired = false }, { run = function() return false end })
		helpers.assert_eq(lines[#lines],
			World.line("error", "The refused restart could not retire its pause handoff."))
	end)
end)

helpers.describe("relay successor token", function()
	helpers.it("(successor-token) watches with the default log beside the settings store", function()
		local Restarter = World.load()
		local ran, dir = {}, World.token_folder()
		helpers.assert_eq(Restarter.restart(World.options({ successor = { root = "/opt/lib" },
			mkdtemp = function() return dir end }, ran)), "relay")
		helpers.assert_contains(ran[1], "update-watch")
		helpers.assert_contains(ran[1], storage() .. ".update-watch.log")
		os.execute("rm -rf '" .. dir .. "'")
	end)

	helpers.it("(successor-no-token) restarts unwatched and says so when none can be allocated", function()
		local Restarter, lines = World.load()
		local ran = {}
		helpers.assert_eq(Restarter.restart(World.options({ successor = { root = "/opt/lib" },
			mkdtemp = function() return nil end }, ran)), "relay")
		helpers.assert_true(not ran[1]:find("update-watch", 1, true))
		helpers.assert_eq(lines[1], World.line("warn",
			"No boot-ready token could be allocated; the updated daemon starts unwatched."))
	end)

	helpers.it("(successor-root) asks for no token without an installation to watch", function()
		for _, successor in ipairs({ "x", {}, { root = 7 } }) do
			local Restarter = World.load()
			local asked = false
			helpers.assert_eq(Restarter.restart(World.options({ successor = successor,
				mkdtemp = function() asked = true end })), "relay")
			helpers.assert_eq(asked, false)
		end
	end)
end)

helpers.describe("Flatpak restart", function()
	helpers.it("(flatpak-armed) holds the gate beside the settings store and remembers the relay", function()
		local Restarter, lines = World.load()
		local gate, dir = nil, World.token_folder()
		World.with_modules({ [LOCK] = { hold_restart_gate = function(path) gate = path; return true end } }, function()
			helpers.assert_eq(Restarter.restart(World.options({ sandbox = "flatpak",
				successor = { root = "/opt/lib" }, mkdtemp = function() return dir end })), "relay")
		end)
		helpers.assert_eq(gate, storage() .. ".restart-gate")
		helpers.assert_eq(World.exists(dir), false, "a Flatpak has no watcher")
		helpers.assert_eq(lines, { World.line("info",
			"Flatpak restart armed: a new instance starts /opt/bin/app once process 4242 exits.") })
		local answer, ran = cancel(Restarter, "relay")
		helpers.assert_eq(answer, { true })
		helpers.assert_contains(ran[1], "-4242-7-" .. World.BOOT_ID)
	end)

	helpers.it("(flatpak-refused) logs the gate or the portal that refused", function()
		for _, case in ipairs({
			{ { hold_gate = function() return false, "busy" end },
				"The Flatpak restart gate could not be held (busy) — the daemon keeps running." },
			{ { hold_gate = function() return true end, run = function() return false end },
				"The Flatpak portal did not start the new instance — the daemon keeps running." },
		}) do
			local Restarter, lines = World.load()
			case[1].sandbox = "flatpak"
			helpers.assert_nil(Restarter.restart(World.options(case[1])))
			helpers.assert_eq(lines, { World.line("error", case[2]) })
		end
	end)
end)
