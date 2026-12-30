--- tests/unit/updater/engine/install/test_restarter_rollback.lua

--- ==============================================================================
--- MODULE: Refused Restarts And Failed Rollbacks (Linux)
--- DESCRIPTION:
--- A restart or a watcher that cannot be armed leaves nothing behind and says
--- so, a Quit stops the watcher first, and a rollback that cannot finish names
--- where both installations are.
--- ==============================================================================

local helpers = require("tests.helpers")
local Watch = require("tests.support.updater.watch_scenario")
local COMMAND = require("updater.engine.public_names").COMMAND

local quote, read, write = Watch.quote, Watch.read, Watch.write
local scenario, launcher, watch, cleanup = Watch.scenario, Watch.launcher, Watch.watch, Watch.cleanup

local UNIT_CGROUP = "0::/user.slice/user-1000.slice/user@1000.service/app.slice/" .. COMMAND .. ".service\n"

--- A restarter of its own with a recording logger.
local function restarter()
	local lines = {}
	local logger = {}
	for _, level in ipairs({ "trace", "debug", "info", "start", "success", "done", "warn", "error" }) do
		logger[level] = function(_, message, ...) lines[#lines + 1] = level .. " " .. string.format(message, ...) end
	end
	local held, previous = package.loaded["core.logger.engine.shim"], package.loaded["updater.engine.restarter"]
	package.loaded["core.logger.engine.shim"], package.loaded["updater.engine.restarter"] = logger, nil
	local module = require("updater.engine.restarter")
	package.loaded["core.logger.engine.shim"], package.loaded["updater.engine.restarter"] = held, previous
	local function said(text) return table.concat(lines, "\n"):find(text, 1, true) ~= nil end
	return module, said
end

local function exists(path)
	local ok = os.execute("test -e " .. quote(path))
	return ok == true or ok == 0
end

--- A token folder the test can look for afterwards.
local function folder()
	local dir = os.tmpname()
	os.remove(dir)
	dir = dir .. ".ergopti-boot-ready.abc"
	assert(os.execute("mkdir -p " .. quote(dir)))
	return dir
end

--- Restarts under the unit with a watched successor; refused names the
--- commands the service manager turns down, written puts a report in the token.
local function watched(refused, written)
	local Restarter, said = restarter()
	local ran, dir = {}, folder()
	if written then assert(io.open(dir .. "/ready", "wb")):close() end
	local how = Restarter.restart({ wrapper = "/opt/bin/app", args = {}, cgroup = UNIT_CGROUP,
		successor = { root = "/opt/lib", log = "/tmp/watch.log" }, mkdtemp = function() return dir end,
		run = function(cmd)
			ran[#ran + 1] = cmd
			return not (refused and cmd:find(refused, 1, true))
		end })
	return Restarter, { how = how, ran = ran, dir = dir, said = said }
end

local function forget(Restarter) Restarter.cancel("systemd", { run = function() return true end }) end

helpers.describe("update watcher under systemd", function()
	helpers.it("(watch-refused) starts unwatched and keeps no token the manager or the watcher refused", function()
		for _, case in ipairs({
			{ "set-environment", "systemd refused the boot-ready token", 2 },
			{ "systemd-run", "The update watcher unit could not start", 4 },
		}) do
			local Restarter, world = watched(case[1])
			helpers.assert_eq({ world.how, #world.ran, exists(world.dir) }, { "systemd", case[3], false }, case[1])
			helpers.assert_true(world.said("warn " .. case[2]), case[1])
			local cancelled = {}
			Restarter.cancel("systemd", { run = function(cmd) cancelled[#cancelled + 1] = cmd; return true end })
			helpers.assert_eq(#cancelled, 1, "there is no watcher to stop")
		end
		local _, reported = watched("systemd-run", true)
		helpers.assert_eq(exists(reported.dir), false, "a token already written goes too")
		local _, refused = watched("systemd-run")
		helpers.assert_contains(refused.ran[3], "--user unset-environment ERGOPTI_UPDATER_BOOT_READY")
	end)

	helpers.it("(watch-refused) removes the token of a restart systemd refused", function()
		local Restarter, world = watched("--no-block restart")
		helpers.assert_eq({ world.how, exists(world.dir) }, { nil, false })
		helpers.assert_true(world.said("error systemctl refused the restart"))
		helpers.assert_eq(Restarter.own_stop_requested(), false)
	end)

	helpers.it("(watch-quit) keeps the restart when the watcher cannot be stopped", function()
		local Restarter, world = watched()
		local ran = {}
		local ok, why = Restarter.cancel("systemd", { run = function(cmd) ran[#ran + 1] = cmd; return false end })
		helpers.assert_eq({ ok, why, #ran }, { false, "systemctl refused to stop the update watcher", 1 })
		helpers.assert_eq(exists(world.dir), true)
		forget(Restarter)
	end)

	helpers.it("(watch-quit) stops the watcher, clears its token and then stops the unit, once", function()
		local Restarter, world = watched()
		local ran = {}
		local function run(cmd) ran[#ran + 1] = cmd; return true end
		helpers.assert_eq(Restarter.cancel("systemd", { run = run, cgroup = UNIT_CGROUP }), true)
		helpers.assert_contains(ran[2], "--user unset-environment ERGOPTI_UPDATER_BOOT_READY")
		helpers.assert_eq({ #ran, exists(world.dir) }, { 3, false })
		helpers.assert_true(world.said("info The pending restart was replaced by a stop."))
		helpers.assert_eq(Restarter.cancel("systemd", { run = run, cgroup = UNIT_CGROUP }), true)
		helpers.assert_eq(#ran, 4, "the watcher is forgotten once stopped")
		local ok, why = Restarter.cancel("systemd", { run = function() return false end })
		helpers.assert_eq({ ok, why }, { false, "systemctl refused the stop" })
	end)
end)

helpers.describe("restart relay refusals", function()
	local function options(change)
		local made = { wrapper = "/opt/bin/app", args = {}, cgroup = "0::/user.slice/session.scope\n", pid = 4242,
			start_tick = "7", boot_id = "01234567-89ab-cdef-0123-456789abcdef", run = function() return true end }
		for key, value in pairs(change or {}) do made[key] = value end
		return made
	end

	helpers.it("(relay-refused) raises for a restart without a launcher", function()
		local Restarter = restarter()
		for _, opts in ipairs({ false, {}, { wrapper = "" }, { wrapper = 7 } }) do
			local ok, why = pcall(Restarter.restart, opts or nil)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(why, "restart requires the installed launcher")
		end
	end)

	helpers.it("(relay-refused) says which identity it could not read, and arms nothing", function()
		for _, case in ipairs({
			{ { start_tick = "x" }, "Own process identity unreadable" },
			{ { boot_id = "x" }, "Own boot identity unreadable" },
			{ { run = function() return false end }, "The restart relay could not be started" },
			{ { run = function() error("no shell") end }, "Restart dispatch failed: " },
		}) do
			local Restarter, said = restarter()
			helpers.assert_nil(Restarter.restart(options(case[1])))
			helpers.assert_true(said("error " .. case[2]), case[2])
			helpers.assert_eq(Restarter.own_stop_requested(), false)
		end
		local Restarter, said = restarter()
		Restarter.own_pid = function() return nil end
		local opts = options()
		opts.pid = nil
		helpers.assert_nil(Restarter.restart(opts))
		helpers.assert_true(said("error Own process id unreadable"))
	end)

	helpers.it("(relay-flatpak) keeps the daemon when the gate or the portal refuses", function()
		for _, case in ipairs({
			{ { hold_gate = function() return false, "busy" end }, "The Flatpak restart gate could not be held (busy)" },
			{ { hold_gate = function() return true end, run = function() return false end },
				"The Flatpak portal did not start the new instance" },
		}) do
			local Restarter, said = restarter()
			case[1].sandbox = "flatpak"
			helpers.assert_nil(Restarter.restart(options(case[1])))
			helpers.assert_true(said("error " .. case[2]), case[2])
		end
	end)

	helpers.it("(relay-flatpak) arms a new instance and can tell it not to start", function()
		local Restarter, said = restarter()
		local gate, ran = nil, {}
		local function run(cmd) ran[#ran + 1] = cmd; return true end
		helpers.assert_eq(Restarter.restart(options({ sandbox = "flatpak", run = run,
			hold_gate = function(path) gate = path; return true end })), "relay")
		helpers.assert_eq(gate:sub(-#".restart-gate"), ".restart-gate")
		helpers.assert_eq(Restarter.own_stop_requested(), true)
		helpers.assert_true(said("info Flatpak restart armed: a new instance starts /opt/bin/app once process 4242 exits."))
		helpers.assert_eq(Restarter.cancel("relay", { run = run }), true)
		helpers.assert_contains(ran[2], helpers.program("touch"))
		helpers.assert_true(said("info The restart relay was told not to start the launcher."))
	end)

	helpers.it("(relay-cancel) says why a restart could not be canceled", function()
		local Restarter = restarter()
		helpers.assert_eq({ Restarter.cancel("other") }, { false, "no restart is pending" })
		helpers.assert_eq({ Restarter.cancel("relay", { pid = 4242 }) },
			{ false, "the relay process identity is unreadable" })
		helpers.assert_eq({ Restarter.cancel("relay", { pid = 4242, start_tick = "7",
			boot_id = "01234567-89ab-cdef-0123-456789abcdef", run = function() return false end }) },
			{ false, "the relay cancellation marker could not be written" })
		Restarter.own_pid = function() return nil end
		helpers.assert_eq({ Restarter.cancel("relay") }, { false, "own process id unreadable" })
	end)
end)

helpers.describe("rollback that cannot finish", function()
	--- Runs the watcher with a program that fails when its arguments hold marker.
	local function failing(program, marker, mode, s, tail)
		local real = require("core.process.engine.system_commands").path(program)
		local stand_in = s.dir .. "/" .. program
		write(stand_in, '#!/bin/sh\ncase "$*" in ' .. marker .. ") exit 1 ;; esac\nexec " .. quote(real) .. ' "$@"\n')
		assert(os.execute("chmod +x " .. quote(stand_in)))
		local exited
		Watch.with_program(program, stand_in, function() exited = watch(mode, s, tail) end)
		return exited
	end

	helpers.it("(rollback-stuck) names both installations when the previous one cannot come back", function()
		local s = scenario({})
		local exited = failing("mv", '*".old "*', "relay", s, { launcher(s, nil) })
		local log = read(s.log) or ""
		helpers.assert_eq({ exited, read(s.root .. ".old/marker"), Watch.runs(s) }, { false, "old", 1 }, log)
		helpers.assert_contains(log, "The previous installation could not be restored: it stays at " .. s.root
			.. ".old, the new one at " .. s.root .. ".failed-")
		cleanup(s)
	end)

	helpers.it("(rollback-leftover) says which earlier failed build it could not remove", function()
		local s = scenario({})
		local older = s.root .. ".failed-12345"
		assert(os.execute("mkdir -p " .. quote(older)))
		failing("rm", '*"failed-12345"*', "relay", s, { launcher(s, nil) })
		helpers.assert_eq(read(s.root .. "/marker"), "old")
		helpers.assert_contains(read(s.log) or "", "The earlier failed build " .. older .. " could not be removed.")
		helpers.assert_eq(Watch.runs(s), 2)
		cleanup(s)
	end)

	helpers.it("(rollback-stuck) under systemd fails without starting the new build again", function()
		local s = scenario({})
		assert(os.execute("rm -rf " .. quote(s.root .. ".old")))
		local calls = s.dir .. "/calls"
		write(s.dir .. "/systemctl", "#!/bin/sh\necho \"$*\" >> " .. quote(calls) .. "\n")
		assert(os.execute("chmod +x " .. quote(s.dir .. "/systemctl")))
		local exited
		Watch.with_program("systemctl", s.dir .. "/systemctl", function()
			exited = watch("systemd", s, { "app.service" })
		end)
		helpers.assert_eq(exited, false)
		helpers.assert_eq(read(s.root .. "/marker"), "new")
		helpers.assert_true(not (read(calls) or ""):find("--user start", 1, true))
		helpers.assert_nil(read(s.token))
		cleanup(s)
	end)
end)
