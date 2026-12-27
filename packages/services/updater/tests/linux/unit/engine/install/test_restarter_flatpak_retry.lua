--- tests/unit/updater/engine/install/test_restarter_flatpak_retry.lua

--- ==============================================================================
--- MODULE: Flatpak Restart After A Refused Dispatch
--- DESCRIPTION:
--- A portal that starts nothing in time makes the dispatch give up and mark the
--- attempt canceled. The next restart of the same process must still start the
--- application: the daemon exits once its new instance has reported.
--- ==============================================================================

local helpers = require("tests.helpers")
local Restarter = require("updater.engine.restarter")
local Await = require("tests.support.core.await")
local Watch = require("tests.support.updater.watch_scenario")

local read, write = Watch.read, Watch.write

--- Writes an executable script.
local function program(path, body)
	write(path, "#!/bin/sh\n" .. body .. "\n")
	assert(os.execute("chmod +x " .. Watch.quote(path)))
end

helpers.describe("a Flatpak restart asked again after a refused one", function()
	helpers.it("starts the application", function()
		local dir = os.tmpname()
		os.remove(dir)
		assert(os.execute("mkdir " .. Watch.quote(dir)))
		program(dir .. "/refusing", "exit 1")
		program(dir .. "/spawning", 'shift\nexec "$@"')
		program(dir .. "/no-wait", "exit 0")
		program(dir .. "/app", "echo started >> " .. Watch.quote(dir .. "/started"))
		--- Builds the relay with a portal stand-in, and a sleep stand-in when given.
		local function relay(portal, sleep)
			local command
			Watch.with_program("flatpak-spawn", dir .. "/" .. portal, function()
				local function build()
					command = Restarter.flatpak_relay_command(dir .. "/gate", dir .. "/app", {}, dir .. "/cancel")
				end
				if sleep then Watch.with_program("sleep", dir .. "/" .. sleep, build) else build() end
			end)
			return command
		end
		local refused = os.execute(relay("refusing", "no-wait"))
		helpers.assert_true(refused ~= true and refused ~= 0, "the first dispatch gives up")
		local accepted = os.execute(relay("spawning"))
		helpers.assert_true(accepted == true or accepted == 0, "the second dispatch succeeds")
		helpers.assert_true(Await.file(dir .. "/started"), "the new instance starts the application")
		helpers.assert_eq(read(dir .. "/started"), "started\n")
		os.execute("rm -rf " .. Watch.quote(dir))
	end)
end)
