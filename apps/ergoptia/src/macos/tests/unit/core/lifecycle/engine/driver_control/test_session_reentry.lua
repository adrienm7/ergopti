--- tests/unit/core/lifecycle/engine/driver_control/test_session_reentry.lua

--- ==============================================================================
--- MODULE: Driver Control Session Re-entry
--- DESCRIPTION:
--- Proves what the local reload control does when a native call stops it from the
--- inside, and that only its own request file wakes it.
---
--- WHY:
--- The folder watcher and the timer both call back on the run loop. A stop that
--- counts as complete while the watcher still starts leaves a live watcher that
--- nothing owns, and the next session shares its folder with it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.lifecycle.driver_control_session")

local LOGGER = "core.logger.engine.logger"

helpers.describe("driver control: a stop from inside a native call", function()
	helpers.it("is not complete while the watcher starts, and is run again after it", function()
		Fixture.run(function(session, world)
			local inner
			world.watcher.start = function(self) inner = session:stop(); return self end
			helpers.assert_eq(pcall(session.start, session), false)
			helpers.assert_eq({ inner, world.watcher_stops }, { false, 2 })
			helpers.assert_eq(session:stop(), true)
			helpers.assert_eq(world.watcher_stops, 2, "a released watcher is not stopped again")
		end)
	end)

	helpers.it("refuses a second stop while the first one runs", function()
		Fixture.run(function(session, world)
			Fixture.start(session, world)
			local inner
			world.watcher.stop = function(self)
				world.watcher_stops = world.watcher_stops + 1
				if world.watcher_stops == 1 then inner = session:stop() end
				return self
			end
			helpers.assert_eq({ session:stop(), inner, world.watcher_stops }, { true, false, 1 })
		end)
	end)

	helpers.it("starts nothing when the owner was retired before its session", function()
		Fixture.run(function(_, world, DriverControl)
			local opened = 0
			local logger = package.loaded[LOGGER]
			local start = logger.start
			logger.start = function(...) DriverControl.stop(); return start and start(...) end
			helpers.with_fresh_modules({ "core.fs.adapters.file_system", "core.process.adapters.shell_runner" }, function()
				package.loaded["core.fs.adapters.file_system"] = { read = function()
					local file = assert(io.open(helpers.shared("diagnostics/data/control/driver_control.json"), "rb"))
					local text = file:read("a")
					file:close()
					return text
				end }
				package.loaded["core.process.adapters.shell_runner"] = { exec = function() opened = opened + 1 end }
				helpers.assert_eq(DriverControl.start({ pid = 1, request_reload = function() end }), false)
			end)
			helpers.assert_eq(opened, 0)
			helpers.assert_contains(world.log[#world.log], "startup was retired")
		end)
	end)
end)

helpers.describe("driver control: what wakes it", function()
	helpers.it("is its own request file, among any others", function()
		Fixture.run(function(session, world)
			Fixture.start(session, world)
			world.deliver({ Fixture.RESULT, Fixture.SESSION, "/elsewhere/other", 7, {} })
			world.deliver(nil)
			helpers.assert_eq(#world.timers, 0)
			world.deliver({ Fixture.RESULT, Fixture.REQUEST, Fixture.REQUEST })
			helpers.assert_eq(#world.timers, 1)
			world.deliver({ Fixture.REQUEST })
			helpers.assert_eq(#world.timers, 1, "one request waits at a time")
		end)
	end)

	helpers.it("asks the coordinator under its own name", function()
		Fixture.run(function(session, world)
			Fixture.start(session, world)
			Fixture.ring(world, Fixture.request_text(("a"):rep(32)))
			helpers.assert_eq(world.reloads, { "driver_control" })
		end)
	end)
end)

return true
