--- tests/unit/core/lifecycle/engine/launcher_guard/test_quit_watcher_retention.lua

--- ==============================================================================
--- MODULE: Launcher Quit Watcher Retention
--- DESCRIPTION:
--- The quit watcher was kept only once its start had returned. A start that
--- turned it on and then raised left a live watcher nobody could stop
--- (quit-watcher-lost). It is owned from its construction on.
--- ==============================================================================

local helpers = require("tests.helpers")
local Identifiers = require("core.text._generated.identifiers")

local MODULE = "core.lifecycle.engine.launcher_guard"
local PID = 4243

--- Runs a guard whose quit watcher turns on, then raises.
--- @param callback function Receives the guard, the watcher and the emergency reasons.
local function with_raising_start(callback)
	helpers.with_stub_scope({ MODULE, "core.logger.engine.logger" }, function()
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		local quit = { active = false, stops = 0 }
		function quit:start() self.active = true; error("center refused") end
		function quit:stop()
			self.stops = self.stops + 1
			if self.refusals and self.refusals > 0 then self.refusals = self.refusals - 1; error("stop refused") end
			self.active = false
			return self
		end
		local app = { pid = function() return PID end, bundleID = function() return Identifiers.bundle_ids.launcher end,
			isRunning = function() return true end }
		local running = { start = function(self) return self end, stop = function(self) return self end }
		_G.hs = {
			processInfo = { processID = 777 },
			application = { applicationForPID = function() return app end,
				watcher = { launched = 1, terminated = 2, activated = 5, new = function() return running end } },
			distributednotifications = { new = function() return quit end },
		}
		local env = { ERGOPTI_LAUNCHER_PID = tostring(PID), ERGOPTI_LAUNCHER_BUNDLE_ID = Identifiers.bundle_ids.launcher }
		local original, reasons = os.getenv, {}
		os.getenv = function(name) return env[name] end
		local ok, err = xpcall(function()
			callback(require(MODULE), quit, reasons, function(reason) reasons[#reasons + 1] = reason end)
		end, debug.traceback)
		os.getenv = original
		if not ok then error(err, 0) end
	end)
end

helpers.describe("launcher quit watcher (quit-watcher-lost)", function()
	helpers.it("stops the watcher its raising start had turned on", function()
		with_raising_start(function(guard, quit, reasons, emergency)
			helpers.assert_eq(guard.init(emergency), false)
			helpers.assert_eq(reasons, { "launcher_quit_watcher_unavailable" })
			helpers.assert_eq({ quit.active, quit.stops }, { false, 1 })
		end)
	end)

	helpers.it("keeps it for a later stop when the first one is refused", function()
		with_raising_start(function(guard, quit, _, emergency)
			quit.refusals = 1
			helpers.assert_eq(guard.init(emergency), false)
			helpers.assert_eq(quit.active, true)
			helpers.assert_eq(guard.stop(), true)
			helpers.assert_eq({ quit.active, quit.stops }, { false, 2 })
		end)
	end)
end)

return true
