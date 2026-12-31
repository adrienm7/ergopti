--- tests/unit/metrics/ui/typing/test_typing_failure_reports.lua

--- ==============================================================================
--- MODULE: Typing Dashboard, What A Failure Leaves Behind
--- DESCRIPTION:
--- A step that fails must be named in the log and must not stop the steps after
--- it: a user whose export was refused, or whose page answered late, still sees
--- the next refresh.
--- ==============================================================================

local helpers = require("tests.helpers")
local Page = require("tests.support.metrics.ui.typing_page")

--- Makes the next error line raise, as a log that cannot be written does.
local function break_log_once(desk)
	local logger = package.loaded["core.logger.engine.logger"]
	local write = logger.error
	logger.error = function()
		logger.error = write
		error("the log cannot be written")
	end
	return desk
end

helpers.describe("typing dashboard: failures the log names", function()
	helpers.it("names a request the journal broke on", function()
		Page.run(function(desk)
			desk.log_manager.request_metrics_maintenance = function() error("PRIVATE_DETAIL") end
			desk.post({ action = "metrics_purge", maintenance_id = 1 })
			helpers.assert_eq(desk.errors, { "Typing metrics JavaScript delivery failed (request reset; callback;"
				.. " content withheld; repeats suppressed)." })
		end)
	end)

	helpers.it("names a script macOS refused to take", function()
		Page.run(function(desk)
			desk.context.webview.evaluateJavaScript = function() return nil end
			helpers.assert_eq(desk.dashboard.show(), false)
			helpers.assert_eq(desk.errors, { "Typing metrics JavaScript delivery failed (reopen; submission;"
				.. " content withheld; repeats suppressed)." })
		end)
	end)
end)

helpers.describe("typing dashboard: a reading that cannot be stopped", function()
	helpers.it("is named, so the log tells why the window did not close cleanly", function()
		Page.run(function(desk)
			desk.timers[1]()
			desk.scheduler.cancel = function() return false end
			helpers.assert_eq(desk.dashboard.close(), false)
			helpers.assert_contains(table.concat(desk.errors, "\n"), "projection job retained timer cleanup debt")
		end)
	end)
end)

helpers.describe("typing dashboard: the refresh after a failure", function()
	helpers.it("is published although the earlier one broke while waiting for the page", function()
		Page.run(function(desk)
			desk.open()
			local ready = false
			desk.reply = function(code, result)
				if code:sub(1, 7) == "typeof " and not ready then return "undefined" end
				return result
			end
			local after, gap = desk.scheduler.after, require("core.timing.engine.paced_job").DEFAULT_GAP_SEC
			desk.scheduler.after = function(delay, run)
				if delay ~= gap and delay ~= 0 then
					break_log_once(desk)
					return nil, false
				end
				return after(delay, run)
			end
			desk.ingest()
			desk.scheduler.after, ready = after, true
			local before = #Page.publications(desk)
			desk.ingest()
			helpers.assert_eq(#Page.publications(desk), before + 1)
		end)
	end)
end)
