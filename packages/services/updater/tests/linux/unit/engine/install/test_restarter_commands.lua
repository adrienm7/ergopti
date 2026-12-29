--- tests/unit/updater/engine/install/test_restarter_commands.lua

--- ==============================================================================
--- MODULE: Relay Commands (Linux)
--- DESCRIPTION:
--- The relay command lines: their arguments, the programs they name, their
--- silence towards the daemon that dispatches them, and a watcher that never
--- signals a process named only by the environment it inherited.
--- ==============================================================================

local helpers = require("tests.helpers")
local Restarter = require("updater.engine.restarter")
local Await = require("tests.support.core.await")
local Watch = require("tests.support.updater.watch_scenario")

local quote, read, write = Watch.quote, Watch.read, Watch.write

--- What a command prints to its caller, setsid replaced by a noisy stand-in.
local function heard(build)
	local dir = os.tmpname()
	os.remove(dir)
	assert(os.execute("mkdir -p " .. quote(dir)))
	write(dir .. "/setsid", "#!/bin/sh\necho out\necho err >&2\n")
	assert(os.execute("chmod +x " .. quote(dir .. "/setsid")))
	local command
	Watch.with_program("setsid", dir .. "/setsid", function() command = build() end)
	local pipe = assert(io.popen("{ " .. command .. "; } 2>&1"))
	local text = pipe:read("*a")
	pipe:close()
	os.execute("rm -rf " .. quote(dir))
	return text
end

helpers.describe("relay command lines", function()
	helpers.it("(command-silent) neither relay writes into the daemon's own output", function()
		helpers.assert_eq(heard(function() return Restarter.relay_command(4242, "/x", {}, nil, "7") end), "")
		helpers.assert_eq(heard(function() return Restarter.flatpak_relay_command("/g", "/x", {}, "/m") end), "")
	end)

	helpers.it("(command-flatpak-gate) refuses a gate that is not an absolute path", function()
		for _, gate in ipairs({ "relative/gate", "", 7, false }) do
			local ok, why = pcall(Restarter.flatpak_relay_command, gate or nil, "/x", {}, "/m")
			helpers.assert_eq(ok, false, tostring(gate))
			helpers.assert_contains(why, "a Flatpak relay needs an absolute gate")
		end
	end)

	helpers.it("(command-flatpak-programs) names its programs and keeps each argument apart", function()
		local command = Restarter.flatpak_relay_command("/g", "/opt/app", { "--tray", "two words" }, "/m")
		local plain = command:gsub("'\\''", "'"):gsub("'\\''", "'")
		for _, program in ipairs({ "rm", "flock", "true", "sleep", "flatpak-spawn" }) do
			helpers.assert_contains(plain, helpers.program(program) .. " ")
		end
		helpers.assert_contains(plain, "exec '/opt/app' '--tray' 'two words'")
	end)
end)

--- Runs the Flatpak dispatch with a portal that runs the instance at once.
local function flatpak(dir, args)
	write(dir .. "/flatpak-spawn", "#!/bin/sh\nshift\nexec \"$@\"\n")
	write(dir .. "/app", "#!/bin/sh\nprintf '[%s]' \"$@\" > " .. quote(dir .. "/started") .. "\n")
	assert(os.execute("chmod +x " .. quote(dir .. "/flatpak-spawn") .. " " .. quote(dir .. "/app")))
	local command
	Watch.with_program("flatpak-spawn", dir .. "/flatpak-spawn", function()
		command = Restarter.flatpak_relay_command(dir .. "/gate", dir .. "/app", args, dir .. "/cancel")
	end)
	local ok = os.execute(command)
	return ok == true or ok == 0
end

helpers.describe("Flatpak relay instance", function()
	helpers.it("(command-flatpak-run) starts the launcher with the daemon's arguments", function()
		local dir = os.tmpname()
		os.remove(dir)
		assert(os.execute("mkdir -p " .. quote(dir)))
		helpers.assert_true(flatpak(dir, { "--tray", "two words" }))
		Await.event(function() return read(dir .. "/started") end)
		helpers.assert_eq(read(dir .. "/started"), "[--tray][two words]")
		helpers.assert_nil(read(dir .. "/gate.spawned"), "the acknowledgment is consumed")
		os.execute("rm -rf " .. quote(dir))
	end)
end)

helpers.describe("watcher and inherited process names", function()
	--- Whether the stand-in survives a relay rollback whose environment names it.
	local function survives(variable)
		local s = Watch.scenario({})
		local pid = Await.stand_in()
		local path = s.dir .. "/launcher"
		write(path, "#!/bin/sh\necho run >> " .. quote(s.runs) .. "\n")
		assert(os.execute("chmod +x " .. quote(path)))
		local original = Restarter.WATCH_SCRIPT
		Restarter.WATCH_SCRIPT = original:gsub('%-gt %d+ %]; then failure', "-gt 5 ]; then failure")
		local command = Restarter.watch_command("relay", { root = s.root, token = s.token, log = s.log }, { path })
		Restarter.WATCH_SCRIPT = original
		os.execute(variable .. "=" .. pid .. " " .. command .. " >/dev/null 2>&1")
		local restored = read(s.root .. "/marker")
		local ok = os.execute("kill -0 " .. pid .. " >/dev/null 2>&1")
		Await.end_stand_in(pid)
		Watch.cleanup(s)
		helpers.assert_eq(restored, "old")
		return ok == true or ok == 0
	end

	helpers.it("(watch-inherited) a silent daemon's rollback spares an inherited successor", function()
		helpers.assert_true(survives("successor"), "a process the watcher never started was signaled")
	end)
end)
