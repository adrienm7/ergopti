--- tests/unit/gestures/engine/engine/test_recognizer_ghost_third.lua

--- ==============================================================================
--- MODULE: Gesture Recognizer — A Refused Third Contact Leaves Scrolling Alone
--- DESCRIPTION:
--- A third contact that is never accepted, a brief touch or a resting thumb, must
--- not leave the scroll blocker armed over the two-finger scroll that follows.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.gestures.recognizer_rig")

local hand = Rig.hand
local eq = helpers.assert_eq

local OPTIONS = { ga = { tap_3 = "three" } }

--- Two fingers plus one contact far outside a hand.
local function pair_and_far_thumb(dx)
	local touches = hand(2, dx)
	touches[3] = Rig.touch(140, 50)
	return touches
end

helpers.describe("gestures recognizer: a third contact that is not accepted", function()

	helpers.it("a one-frame third finger releases the scroll it blocked", function()
		Rig.with(OPTIONS, function(r)
			r.frame(10, hand(2))
			r.frame(10.015625, hand(3))
			r.frame(10.03125, hand(2))
			eq(r.engine.is_blocking_scroll(), false)
			r.frame(10.046875, hand(2, 8))
			eq(r.engine.is_blocking_scroll(), false)
		end)
	end)

	helpers.it("a resting thumb refused by its place blocks nothing", function()
		Rig.with(OPTIONS, function(r)
			r.frame(10, hand(2))
			r.frame(10.015625, pair_and_far_thumb(0))
			eq(r.engine.is_blocking_scroll(), false)
			r.frame(10.03125, hand(2))
			r.frame(10.046875, hand(2, 8))
			eq(r.engine.is_blocking_scroll(), false)
		end)
	end)
end)
