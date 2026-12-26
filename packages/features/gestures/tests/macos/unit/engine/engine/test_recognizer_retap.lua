--- tests/unit/gestures/engine/engine/test_recognizer_retap.lua

--- ==============================================================================
--- MODULE: Gesture Recognizer — A New Gesture Over A Resting Finger
--- DESCRIPTION:
--- A confirmed lift to one finger ends a gesture without emptying the pad. The
--- next contacts commit it and start afresh: nothing of the old sequence may
--- weigh on the new one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.gestures.recognizer_rig")

local hand, touch = Rig.hand, Rig.touch
local eq = helpers.assert_eq

local function with(options, scenario)
	options.ga = options.ga or { tap_2 = "two", tap_3 = "three" }
	Rig.with(options, scenario)
end

--- Rests one finger long enough to confirm the lift (0.109 s from `from`).
local function rest(r, from)
	for i = 0, 7 do r.frame(from + i / 64, hand(1)) end
end

helpers.describe("gestures recognizer: rapid re-tap", function()

	helpers.it("commits the old gesture, then starts one from the new contacts", function()
		with({}, function(r)
			r.frame(10, hand(3))
			rest(r, 10.015625)
			r.frame(10.25, hand(2))
			eq(r.logged("debug", "Rapid re-tap detected (2 finger(s)) — committing and restarting."), 1)
			eq(r.actions_fired(), "three")
			r.frame(10.265625, hand(2))
			eq(r.logged("debug", "Rapid re-tap"), 1)
			r.lift(10.28125)
			eq(r.actions_fired(), "three,two")
		end)
	end)

	helpers.it("the new gesture follows its own direction and fires its own live action", function()
		with({ ga = { swipe_3_right = "r", swipe_3_down = "d" } }, function(r)
			r.frame(10, hand(3))
			r.frame(10.125, hand(3, 2))
			rest(r, 10.140625)
			r.frame(10.375, hand(3))
			r.frame(10.390625, hand(3, 0, 2))
			eq(r.actions_fired(), "r", "the new gesture waits for stability")
			r.frame(10.5, hand(3, 0, 2))
			eq(r.actions_fired(), "r,d")
			eq(r.logged("info", "reversal=nil prevSlot=nil action=d"), 1)
		end)
	end)

	helpers.it("the old live fire holds back neither the same swipe nor a tap", function()
		with({ ga = { swipe_3_right = "r", tap_3 = "three" } }, function(r)
			r.frame(10, hand(3))
			r.frame(10.125, hand(3, 2))
			rest(r, 10.140625)
			r.frame(10.25, hand(3))
			r.lift(10.265625)
			eq(r.actions_fired(), "r,three")
			r.frame(11, hand(3))
			r.frame(11.125, hand(3, 2))
			rest(r, 11.140625)
			r.frame(11.25, hand(3))
			r.frame(11.375, hand(3, 2))
			eq(r.actions_fired(), "r,three,r,r")
		end)
	end)

	helpers.it("the new gesture counts its incremental steps from zero", function()
		with({ ga = { swipe_3_right = "r", swipe_3_left = "l" },
			modes = { swipe_3_right = "incremental", swipe_3_left = "incremental" },
			sensitivities = { swipe_3_right = 10, swipe_3_left = 10 } }, function(r)
			r.frame(10, hand(3))
			r.frame(10.125, hand(3, 15))
			rest(r, 10.140625)
			r.frame(10.375, hand(3))
			r.frame(10.5, hand(3, -15))
			eq(r.actions_fired(), "r,r,l,l")
			eq(r.logged("info", "REVERSAL"), 0)
		end)
	end)

end)

helpers.describe("gestures recognizer: what a re-tap forgets", function()

	helpers.it("says its refusals again for the new contact sequence", function()
		with({}, function(r)
			local far = { touch(40, 50), touch(50, 50), touch(120, 50) }
			r.frame(10, hand(2))
			r.frame(10.015625, far)
			rest(r, 10.03125)
			r.frame(10.25, hand(2))
			r.frame(10.265625, far)
			eq(r.logged("debug", "rejected by finger geometry"), 2)
		end)
	end)

	helpers.it("the guard that held the old gesture does not hold the new one", function()
		with({}, function(r)
			r.now = 10
			r.tap.callback({ getProperty = function(_, property)
				return property == _G.hs.eventtap.event.properties.scrollWheelEventMomentumPhase and 1 or 0
			end })
			r.frame(10.0625, hand(3))
			rest(r, 10.078125)
			r.frame(10.5, hand(3))
			r.lift(10.515625)
			eq(r.actions_fired(), "three", "only the new gesture is past the guard")
		end)
	end)

	helpers.it("the old pair's scroll arms the guard for the new gesture", function()
		with({}, function(r)
			r.frame(10, hand(2))
			r.frame(10.015625, hand(2, 4))
			rest(r, 10.03125)
			r.frame(10.15625, hand(2))
			local before = #r.fired
			r.frame(10.171875, hand(3))
			r.frame(10.21875, hand(3))
			r.lift(10.234375)
			eq(#r.fired, before)
			eq(r.logged("debug", "rejected by scroll guard"), 1)
		end)
	end)

	helpers.it("a pending drop or count of the old gesture does not outlive it", function()
		with({ ga = { swipe_3_right = "r" } }, function(r)
			r.frame(10, hand(3))
			rest(r, 10.015625)
			r.frame(10.25, hand(3))
			r.frame(10.265625, hand(3, 10))
			r.lift(10.28125)
			eq(r.actions_fired(), "r", "the end follows the fingers again")
		end)
	end)

end)

helpers.describe("gestures recognizer: the drop origin follows a count change", function()

	helpers.it("is moved by the jump of a finger coming back", function()
		with({}, function(r)
			local four = hand(3)
			four[4] = touch(200, 50)
			r.frame(10, four)
			r.frame(10.015625, hand(3))
			eq(r.logged("debug", "Centroid jump compensated: n 4 -> 3"), 1)
			r.frame(10.03125, { touch(40, 50), touch(50, 50) })
			eq(r.logged("info", "Gesture aborted"), 0)
		end)
	end)

end)
