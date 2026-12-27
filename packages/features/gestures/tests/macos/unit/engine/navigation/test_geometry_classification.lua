--- tests/unit/gestures/engine/navigation/test_geometry_classification.lua

--- ==============================================================================
--- MODULE: Gesture Geometry Classification
--- DESCRIPTION:
--- The swipe minimums the macOS engine reads, the direction and lock decisions
--- at the pair and three-finger limits, the slot of a direction, and the share
--- every contact must travel with the centroid.
--- ==============================================================================

local helpers = require("tests.helpers")
local Geometry = require("gestures.engine.geometry")
local Incremental = require("gestures.engine.incremental")
local Timings = require("core.timing.engine.timings")
local eq = helpers.assert_eq

local SWIPE = Timings.count("gestures", "swipe_minimum_mm")
local PAIR = Timings.count("gestures", "pair_swipe_minimum_mm")
local PAIR_DIAG = Timings.count("gestures", "pair_diagonal_minimum_mm")

helpers.describe("gesture geometry: swipe minimums", function()
	helpers.it("takes them from the shared timings registry", function()
		eq(Geometry.SWIPE_MIN, SWIPE)
		eq(Geometry.SWIPE_DIAG_MIN, SWIPE * 1.5)
		eq(Geometry.SWIPE_MIN_2, PAIR)
		eq(Geometry.DIAG_MIN_2, PAIR_DIAG)
		helpers.assert_true(SWIPE < PAIR and PAIR < PAIR_DIAG, "the cases below rely on this order")
	end)

	helpers.it("shares the step rule of the incremental mode", function()
		eq(Geometry.INCREMENTAL_FIRST_STEP, Incremental.FIRST_STEP)
		eq(Geometry.MAX_INCREMENTAL_ACTIONS_PER_FRAME, 100)
		eq(Geometry.incrementalSteps(4.5, 3), 2)
		eq(Geometry.incrementalReverseMin(9, 1), 4.5)
		eq(Geometry.COHESION_MIN_SHARE, 0.3)
	end)
end)

helpers.describe("gesture geometry: direction", function()
	helpers.it("gives a pair its own, longer minimums", function()
		for _, decide in ipairs({ Geometry.computeDir, Geometry.lockDir }) do
			eq(decide(SWIPE, 0, 3), "horiz")
			eq(decide(SWIPE, 0, 2), nil)
			eq(decide(PAIR, 0, 2), "horiz")
			eq(decide(SWIPE - 0.1, 0, 4), nil)
			eq(decide(PAIR_DIAG / 2, PAIR_DIAG / 2, 2), "diag")
			eq(decide(SWIPE * 0.75, SWIPE * 0.75, 3), "diag")
		end
	end)

	helpers.it("names the straight axis of a short diagonal when finished, and waits while moving", function()
		-- A pair just short of its diagonal minimum, past its straight one.
		local half = (PAIR_DIAG - 0.2) / 2
		eq(Geometry.computeDir(half, half, 2), "horiz")
		eq(Geometry.lockDir(half, half, 2), nil)
		local short = (SWIPE * 1.5 - 0.1) / 2
		eq(Geometry.computeDir(short, short, 3), "horiz")
		eq(Geometry.lockDir(short, short, 3), nil)
		eq(Geometry.computeDir(half, half, 3), "diag")
		eq(Geometry.lockDir(half, half, 3), "diag")
	end)

	helpers.it("resolves a finger count and direction into a slot", function()
		eq(Geometry.slotForDir(3, "horiz", -4, 1), "swipe_3_left")
		eq(Geometry.slotForDir(4, "diag", 4, -4), "swipe_4_right_up")
		eq(Geometry.slotForDir(2, nil, 4, 4), nil)
		eq(Geometry.slotForDir(2, "circle", 4, 4), nil)
	end)
end)

--- Two contacts at the origin moved by a and b along one axis.
local function moved(axis, a, b)
	local origin = { { x = 0, y = 0 }, { x = 0, y = 0 } }
	local current = { { x = 0, y = 0 }, { x = 0, y = 0 } }
	local along = axis == "horiz" and "x" or "y"
	current[1][along], current[2][along] = a, b
	return Geometry.movedTogether(origin, current, axis)
end

helpers.describe("gesture geometry: contacts moving together", function()
	helpers.it("admits the least share at 0.3 of the centroid's travel, either way", function()
		for _, axis in ipairs({ "horiz", "vert" }) do
			for _, sign in ipairs({ 1, -1 }) do
				local together, share = moved(axis, 3 * sign, 17 * sign)
				eq(together, true, axis)
				eq(share, 0.3)
				together, share = moved(axis, 2 * sign, 18 * sign)
				eq(together, false, axis)
				eq(share, 0.2)
			end
		end
	end)

	helpers.it("reports a contact going against the centroid as a negative share", function()
		local together, share = moved("horiz", -1, 5)
		eq(together, false)
		eq(share, -0.5)
	end)

	helpers.it("reads only the swipe axis", function()
		local origin = { { x = 0, y = 0 } }
		local current = { { x = 0, y = 4 } }
		eq({ Geometry.movedTogether(origin, current, "vert") }, { true, 1 })
		local together, share = Geometry.movedTogether(origin, current, "horiz")
		eq(together, false)
		helpers.assert_nil(share, "nothing travelled horizontally")
		current = { { x = 4, y = 0 } }
		eq({ Geometry.movedTogether(origin, current, "horiz") }, { true, 1 })
	end)

	helpers.it("cannot pair lists that are missing, empty or of different sizes", function()
		local one = { { x = 1, y = 1 } }
		local two = { { x = 1, y = 1 }, { x = 2, y = 2 } }
		for _, case in ipairs({ { nil, one }, { one, nil }, { "a", one }, { one, "a" },
				{ {}, {} }, { one, two }, { two, one } }) do
			eq({ Geometry.movedTogether(case[1], case[2], "horiz") }, { false, 0 })
		end
	end)
end)
