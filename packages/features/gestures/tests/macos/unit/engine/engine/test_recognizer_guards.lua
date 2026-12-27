--- tests/unit/gestures/engine/engine/test_recognizer_guards.lua

--- ==============================================================================
--- MODULE: Gesture Recognizer — Guards Met Outside The Usual Sequence
--- DESCRIPTION:
--- Frames reaching an engine that was never started, bindings edited while a
--- count waits for confirmation, a pair whose late finger becomes two, and two
--- refusals whose names run together.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.gestures.recognizer_rig")

local hand = Rig.hand
local eq = helpers.assert_eq

helpers.describe("gestures recognizer: guards", function()

	helpers.it("an engine never started treats no finger count as inert", function()
		Rig.with({ no_init = true }, function(r)
			r.frame(10, hand(3))
			r.frame(10.0625, hand(5))
			eq(r.logged("debug", "Observed spurious finger spike, awaiting confirmation: 3 → 5."), 1)
			eq(r.logged("info", "Finger join (fast-path)"), 0)
		end)
	end)

	helpers.it("unbinding the old count lets the pending one join and fire", function()
		Rig.with({ ga = { tap_3 = "three", swipe_5_right = "a" } }, function(r)
			r.frame(10, hand(3))
			r.frame(10.0625, hand(5))
			r.state.ga.tap_3 = "none"
			r.frame(10.078125, hand(5))
			eq(r.logged("info", "Finger join (fast-path): 3 → 5"), 1)
			r.frame(10.25, hand(5, 4))
			eq(r.actions_fired(), "a")
		end)
	end)

	helpers.it("a pair's pending third that becomes four keeps the scroll block", function()
		Rig.with({}, function(r)
			r.frame(10, hand(2))
			r.frame(10.015625, hand(3))
			r.frame(10.03125, hand(4))
			eq(r.engine.is_blocking_scroll(), true)
		end)
	end)

	helpers.it("warns two refusals even when slot and action names run together", function()
		local function refuse() return false end
		Rig.with({ ga = { swipe_3_right = "_upx", swipe_3_right_up = "x" }, single = refuse, axis = refuse },
			function(r)
				r.frame(10, hand(3))
				r.frame(10.015625, hand(3, 10))
				for i = 0, 7 do r.frame(10.03125 + i / 64, hand(1)) end
				r.frame(10.25, hand(3))
				r.frame(10.265625, hand(3, 10, -10))
				r.lift(10.28125)
				eq(r.logged("warn", "Gesture action dispatch refused (slot=swipe_3_right, action=_upx,"), 1)
				eq(r.logged("warn", "Gesture action dispatch refused (slot=swipe_3_right_up, action=x,"), 1)
			end)
	end)

end)
