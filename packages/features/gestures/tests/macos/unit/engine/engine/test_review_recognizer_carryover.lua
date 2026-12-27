--- tests/unit/gestures/engine/engine/test_review_recognizer_carryover.lua

--- ==============================================================================
--- MODULE: Gesture Recognizer — What One Gesture Leaves To The Next
--- DESCRIPTION:
--- A rapid re-tap starts a gesture over the state of the one it commits, and an
--- action that cancels the gesture returns into a recognizer already idle. These
--- tests pin that nothing left there reaches the next frames.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.gestures.recognizer_rig")

local hand = Rig.hand
local eq = helpers.assert_eq

--- Ends the gesture under way with one resting finger, confirmed as lifted.
local function rest_one_finger(r, from)
	Rig.still(r, 1, Rig.ticks(from, 8))
end

helpers.describe("gestures recognizer: carried over", function()

	helpers.it("judges cohesion on the new contacts, not the previous gesture's", function()
		Rig.with({ ga = { swipe_3_down = "a" } }, function(r)
			r.frame(10, hand(3, 0, 10))
			r.frame(10.015625, hand(3, 0, 10))
			rest_one_finger(r, 10.03125)
			r.frame(11, hand(3))
			-- A pending five-finger spike moves the centroid, not the confirmed three.
			r.frame(11.015625, hand(5))
			r.frame(11.03125, hand(5, 0, 20))
			r.lift(11.046875)
			eq(r.actions_fired(), "")
		end)
	end)

	helpers.it("takes a re-tap whose commit refused an implausible step count", function()
		local ga = { swipe_3_right = "a", tap_2 = "two" }
		local options = { ga = ga, modes = { swipe_3_right = "incremental" },
			sensitivities = { swipe_3_right = 1 } }
		Rig.with(options, function(r)
			r.frame(10, hand(3))
			r.frame(10.015625, hand(3, 200))
			rest_one_finger(r, 10.03125)
			r.frame(10.25, hand(2))
			eq(r.logged("error", "incremental actions in one frame; gesture aborted."), 1)
			r.lift(10.265625)
			eq(r.actions_fired(), "two")
		end)
	end)

	helpers.it("commits nothing at the lift after a live action canceled its gesture", function()
		local rig
		local function cancel()
			rig.engine.cancel_current_gesture()
			return true
		end
		Rig.with({ ga = { swipe_3_right = "a" }, single = cancel }, function(r)
			rig = r
			r.frame(10, hand(3))
			r.frame(10.125, hand(3, 10))
			eq(r.actions_fired(), "a")
			r.lift(10.140625)
			eq(r.logged("info", "calling commitGesture"), 0)
			eq(r.logged("info", "commitGesture ENTRY"), 0)
		end)
	end)

end)
