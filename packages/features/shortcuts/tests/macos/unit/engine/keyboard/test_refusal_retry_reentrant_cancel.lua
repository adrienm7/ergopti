--- tests/unit/shortcuts/engine/keyboard/test_refusal_retry_reentrant_cancel.lua

--- ==============================================================================
--- MODULE: Shortcut Retry Re-Scheduled During A Timer Cancel
--- DESCRIPTION:
--- A native timer cancel can run another schedule. When that one leaves a timer
--- it cannot stop, the outer schedule says it armed nothing.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("shortcut retry: a schedule inside a timer cancel", function()
	helpers.it("answers unarmed while the inner timer is still to be stopped", function()
		helpers.with_fresh_modules({ "shortcuts.engine.refusal_retry", "core.events.timer_scheduler",
			"core.logger.engine.logger" }, function()
			local series, stuck, reentered = nil, nil, false
			local armed = 0
			package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
			package.loaded["core.events.timer_scheduler"] = {
				after = function()
					armed = armed + 1
					local handle = { timer = armed }
					if armed == 2 then
						stuck = handle
						return handle, false
					end
					return handle, true
				end,
				cancel = function(handle)
					if handle == stuck then return false end
					if not reentered then
						reentered = true
						helpers.assert_eq(series.schedule(), false)
					end
					return true
				end,
			}
			series = require("shortcuts.engine.refusal_retry").new("test", function() return true end)
			helpers.assert_eq(series.schedule(), true)
			helpers.assert_eq(series.schedule(), false)
			helpers.assert_eq(armed, 2)
		end)
	end)
end)
