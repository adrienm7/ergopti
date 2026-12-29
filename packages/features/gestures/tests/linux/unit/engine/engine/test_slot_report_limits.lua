--- tests/unit/gestures/engine/engine/test_slot_report_limits.lua

--- ==============================================================================
--- MODULE: Gesture Slot Reach at its Limits
--- DESCRIPTION:
--- A pad that counts one finger still counts it, a slot name that is not text
--- answers instead of crashing the menu, and a report asked without its slots or
--- bindings is refused with a message that says so.
--- ==============================================================================

local helpers = require("tests.helpers")

local SlotReport = helpers.load_module("gestures.engine.slot_report")

helpers.describe("gesture slot report: limits", function()
	helpers.it("grays the three-finger slots of a one-finger pad", function()
		helpers.assert_eq(SlotReport.slot_is_reachable("swipe_3_up", 1), false)
		helpers.assert_eq(SlotReport.slot_is_reachable("tap_2", 1), false)
		helpers.assert_eq(SlotReport.slot_is_reachable("tap_1", 1), true)
	end)

	helpers.it("answers false for the two-finger question on a missing slot name", function()
		helpers.assert_eq(SlotReport.slot_is_two_finger(nil), false)
		helpers.assert_eq(SlotReport.slot_held_by_desktop(nil), false)
	end)

	helpers.it("refuses a report without its slots or its bindings", function()
		local needed = "slot report needs the slots and the bindings"
		local ok, detail = pcall(SlotReport.report, {}, nil, 3)
		helpers.assert_eq(ok, false, "bindings are required even with no slot to read")
		helpers.assert_contains(tostring(detail), needed)
		ok, detail = pcall(SlotReport.report, nil, {}, 3)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(detail), needed)
	end)
end)

return true
