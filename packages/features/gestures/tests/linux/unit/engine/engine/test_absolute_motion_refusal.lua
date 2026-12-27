--- tests/unit/gestures/engine/engine/test_absolute_motion_refusal.lua

--- ==============================================================================
--- MODULE: Absolute Pointer Motion Refusals
--- DESCRIPTION:
--- A coordinate that is not a number is a programming error of the caller: the
--- message names what is missing and points at the caller's line, so the log
--- leads to the reader that fed it and not to the tracker.
--- ==============================================================================

local helpers = require("tests.helpers")

local AbsoluteMotion = helpers.load_module("gestures.engine.absolute_motion")

helpers.describe("absolute pointer motion: a refused coordinate", function()
	helpers.it("names the missing coordinate and blames the caller's line", function()
		local tracker = AbsoluteMotion.new()
		local line
		local ok, detail = pcall(function()
			line = debug.getinfo(1, "l").currentline + 1
			tracker.observe("p", 0, "12")
		end)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(detail), "absolute_motion: a numeric coordinate is required")
		helpers.assert_contains(tostring(detail), "test_absolute_motion_refusal.lua:" .. line .. ":")
	end)

	helpers.it("never takes another axis for a pointer movement, however its value changes", function()
		local tracker = AbsoluteMotion.new()
		-- 24 is ABS_PRESSURE: a finger pressing harder has not moved.
		helpers.assert_eq(tracker.observe("p", 24, 10), false)
		helpers.assert_eq(tracker.observe("p", 24, 90), false)
	end)
end)

return true
