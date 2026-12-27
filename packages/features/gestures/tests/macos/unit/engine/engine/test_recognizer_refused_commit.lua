--- tests/unit/gestures/engine/engine/test_recognizer_refused_commit.lua

--- ==============================================================================
--- MODULE: Gesture Recognizer — A Refused Commit Is Not a Scroll
--- DESCRIPTION:
--- A gesture refused for asking too many incremental steps at once was never a
--- scroll: it must not arm the momentum guard, which would swallow the next
--- gesture of three or more fingers.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.gestures.recognizer_rig")

local hand = Rig.hand
local eq = helpers.assert_eq

local OPTIONS = {
	ga = { swipe_3_right = "step", tap_3 = "three" },
	modes = { swipe_3_right = "incremental" },
	sensitivities = { swipe_3_right = 1 },
}
local REFUSAL = "incremental actions in one frame; gesture aborted."

helpers.describe("gestures recognizer: a commit refused for too many steps", function()

	helpers.it("lets a three-finger tap right after the lift fire", function()
		Rig.with(OPTIONS, function(r)
			r.frame(10, hand(3))
			r.frame(10.015625, hand(3, 200))
			r.lift(10.03125)
			eq(r.logged("error", REFUSAL), 1)
			r.frame(10.0625, hand(3))
			r.lift(10.078125)
			eq(r.actions_fired(), "three")
		end)
	end)

	helpers.it("lets a three-finger tap made by a rapid re-tap fire", function()
		Rig.with(OPTIONS, function(r)
			r.frame(10, hand(3))
			r.frame(10.015625, hand(3, 200))
			for step = 0, 12 do r.frame(10.03125 + step * 0.015625, hand(1)) end
			r.frame(10.25, hand(3))
			eq(r.logged("error", REFUSAL), 1)
			r.lift(10.265625)
			eq(r.actions_fired(), "three")
		end)
	end)

	helpers.it("fires nothing more from the gesture refused while the fingers move", function()
		Rig.with(OPTIONS, function(r)
			r.frame(10, hand(3))
			r.frame(10.25, hand(3))
			r.frame(10.265625, hand(3, 200))
			eq(r.logged("error", REFUSAL), 1)
			r.frame(10.28125, hand(3, 15))
			r.lift(10.296875)
			eq(r.actions_fired(), "")
		end)
	end)
end)
