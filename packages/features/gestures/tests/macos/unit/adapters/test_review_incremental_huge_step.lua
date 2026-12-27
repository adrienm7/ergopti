--- tests/unit/gestures/adapters/test_review_incremental_huge_step.lua

--- ==============================================================================
--- MODULE: Incremental Steps Below The First Step (macOS)
--- DESCRIPTION:
--- A swipe short of its first step has earned no action, whatever the step: the
--- rule accepts every finite positive step, including one so large that the
--- division of the missing travel by it rounds to zero.
--- ==============================================================================

local helpers = require("tests.helpers")
local Geometry = require("gestures.engine.geometry")
local Incremental = require("gestures.engine.incremental")

helpers.describe("incremental steps with a very large step", function()
	helpers.it("earns nothing just short of the first step", function()
		-- The largest double below FIRST_STEP, over a step near the double range
		local short = Incremental.FIRST_STEP - 2 ^ -52
		helpers.assert_true(short < Incremental.FIRST_STEP, "the distance is short of the first step")
		helpers.assert_eq(Geometry.incrementalSteps(short, 1e308), 0)
		helpers.assert_eq(Geometry.incrementalSteps(Incremental.FIRST_STEP, 1e308), 1)
	end)
end)
