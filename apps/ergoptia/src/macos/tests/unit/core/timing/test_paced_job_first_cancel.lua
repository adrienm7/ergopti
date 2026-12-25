--- tests/unit/core/timing/test_paced_job_first_cancel.lua

--- ==============================================================================
--- MODULE: Paced Job First Cancellation
--- DESCRIPTION:
--- Proves that the line saying a job was cancelled is written by the call that
--- cancels it, not by a later one that finds the job already cancelled.
---
--- WHY:
--- A window closed once cancels once: a line that waits for a second call is
--- never written, and the log then shows a job that starts and never ends.
--- ==============================================================================

local helpers = require("tests.helpers")

local RUNNER = "core.timing.engine.paced_job"
local LOGGER, SCHEDULER = "core.logger.engine.logger", "core.events.timer_scheduler"

helpers.describe("paced_job: the line of a cancellation", function()
	helpers.it("is written by the first call", function()
		helpers.with_fresh_modules({ RUNNER, LOGGER, SCHEDULER }, function()
			local lines = {}
			package.loaded[LOGGER] = helpers.make_logger_stub()
			package.loaded[LOGGER].info = function(_, message, ...) lines[#lines + 1] = message:format(...) end
			package.loaded[SCHEDULER] = {
				after = function() return { timer = {} }, true end,
				cancel = function() return true end,
			}
			local job = require(RUNNER).start({ label = "scan", body = function() end, on_done = function() end })
			job.cancel()
			helpers.assert_eq(lines, { "scan cancelled after 0 slice(s)." })
			job.cancel()
			helpers.assert_eq(#lines, 1)
		end)
	end)
end)

return true
