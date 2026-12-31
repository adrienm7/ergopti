--- tests/unit/metrics/engine/physical/history/test_end_timer_refused.lua

--- ==============================================================================
--- MODULE: The End Of A History Whose Timer Was Refused (macOS)
--- DESCRIPTION:
--- The end of a key history is announced from a timer. A timer the scheduler
--- hands back without holding it is given up at once: kept as a debt, it would
--- hide the end of the history for good, and the metrics could not start again.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.metrics.engine.history_session_world")

helpers.describe("the end of a history whose timer the scheduler refused", function()
	helpers.it("is told at the next stop, once the refused timer is given up", function()
		world.legacy(function(w)
			local scheduler, given_up = package.loaded["core.events.timer_scheduler"], {}
			local refused = {}
			scheduler.after = function() return refused, false end
			scheduler.cancel = function(handle) given_up[#given_up + 1] = handle; return true end
			world.bound(w)
			w.answers.coordinator_retired = false
			local heard = {}
			local function observer(value) heard[#heard + 1] = value end
			helpers.assert_eq(w.adapter.stop(observer), true)
			w.hint()
			helpers.assert_eq({ #given_up, rawequal(given_up[1], refused) }, { 1, true })
			helpers.assert_eq(heard, {})
			w.answers.coordinator_retired = true
			helpers.assert_eq(w.adapter.stop(observer), true)
			helpers.assert_eq(heard, { true })
		end)
	end)
end)
