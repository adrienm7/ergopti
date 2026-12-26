--- tests/unit/core/lifecycle/shutdown/test_quit_single_wait.lua

--- ==============================================================================
--- MODULE: One Quit Waits At A Time (Linux)
--- DESCRIPTION:
--- Runs the shared contract and the tray handler: a second click on Quit during a wait neither
--- starts another wait nor brings a refusal once the driver is quitting.
--- ==============================================================================

local helpers = require("tests.helpers")
local QuitRequest = require("core.lifecycle.engine.shutdown.quit_request")

require("tests.lua.core_lifecycle.quit_single_wait_contract")(helpers)

helpers.describe("Linux tray Quit clicked again during a wait (quit-single-wait)", function()
	helpers.it("(quit-single-wait) answers the click and starts one shutdown", function()
		local writing, requested, timers, notices, requests = true, false, {}, {}, 0
		local quiet = function() end
		local on_quit = QuitRequest.new({
			shutdown = {
				is_requested = function() return requested end,
				request = function() requested, requests = true, requests + 1; return true end,
			},
			reload_in_flight = function() return false end,
			abandon_reload = quiet, apply_pause_layout = quiet, report_update_quit = quiet,
			writer_active = function() return writing end,
			publication_pending = function() return false end,
			schedule = function(_, callback) timers[#timers + 1] = callback; return true end,
			now = function() return 0 end,
			timeout = 10, poll = 1,
			notify_refused = function(decision) notices[#notices + 1] = decision.cause end,
		})
		helpers.assert_eq(on_quit(), true)
		helpers.assert_eq(on_quit(), true, "the first click still owns the exit")
		helpers.assert_eq(notices, { "exit_pending" }, "the second click is told")
		writing = false
		for _, callback in ipairs(timers) do callback() end
		helpers.assert_eq(requests, 1)
		helpers.assert_eq(#notices, 1, "nothing is refused once the daemon quits")
	end)
end)
