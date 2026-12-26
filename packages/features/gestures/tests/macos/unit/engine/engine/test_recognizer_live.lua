--- tests/unit/gestures/engine/engine/test_recognizer_live.lua

--- ==============================================================================
--- MODULE: Gesture Recognizer — Actions Fired While The Fingers Move
--- DESCRIPTION:
--- The stability wait, the one-shot rearm delays, incremental steps and their
--- reversal, each at its exact boundary, and the conditions that hold a live
--- action back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.gestures.recognizer_rig")

local hand, touch = Rig.hand, Rig.touch
local eq = helpers.assert_eq

local X1 = { ga = { swipe_3_right = "r", swipe_3_left = "l", swipe_4_right = "r4" } }
local AXIS = { ga = { swipe_3_horiz = "h" } }
local STEP = {
	ga = { swipe_3_right = "r", swipe_3_left = "l", swipe_4_right = "r4" },
	modes = { swipe_3_right = "incremental", swipe_3_left = "incremental", swipe_4_right = "incremental" },
	sensitivities = { swipe_3_right = 10, swipe_3_left = 10, swipe_4_right = 10 },
}

--- Plays three fingers at a horizontal offset.
local function at(r, time, dx) r.frame(time, hand(3, dx)) end

--- Holds a fourth finger down long enough to be confirmed (10.140625 to 10.265625).
local function join_fourth(r, dx)
	for _, time in ipairs({ 10.140625, 10.171875, 10.203125, 10.265625 }) do r.frame(time, hand(4, dx)) end
end

helpers.describe("gestures recognizer: the stability wait", function()

	helpers.it("waits after the fingers land, then fires", function()
		Rig.with(X1, function(r)
			at(r, 10, 0)
			at(r, 10.05948, 2)
			eq(#r.fired, 0)
			eq(r.logged("debug", "live blocked: finger count unstable (59ms since change, need 62ms) slot=swipe_3_right"), 1)
			at(r, 10.0625, 2)
			eq(r.actions_fired(), "r", "the boundary itself is stable")
		end)
	end)

	for _, case in ipairs({ { "enabled", false }, { "suspended", true } }) do
		helpers.it("fires nothing live once " .. case[1] .. " is " .. tostring(case[2]), function()
			Rig.with(X1, function(r)
				at(r, 10, 0)
				r.state[case[1]] = case[2]
				at(r, 10.125, 5)
				eq(#r.fired, 0)
				eq(r.logged("debug", "live blocked"), 0)
			end)
		end)
	end

	helpers.it("an unbound slot blocks and fires nothing", function()
		Rig.with({}, function(r)
			at(r, 10, 0)
			at(r, 10.015625, 5)
			eq(r.logged("debug", "live blocked"), 0)
			eq(#r.fired, 0)
		end)
	end)

end)

helpers.describe("gestures recognizer: one-shot live fire", function()

	helpers.it("fires once from one millimeter of travel and says what it did", function()
		Rig.with(X1, function(r)
			at(r, 10, 0)
			at(r, 10.015625, 2)
			at(r, 10.125, 0.5)
			eq(#r.fired, 0, "locked, but back under a millimeter")
			at(r, 10.140625, 1.0)
			eq(r.actions_fired(), "r")
			eq(r.logged("info", "x1 LIVE FIRE slot=swipe_3_right axis=horiz sign=1 sd=1.00 reversal=nil "
				.. "prevSlot=nil action=r"), 1)
		end)
	end)

	helpers.it("does not repeat the same slot and direction", function()
		Rig.with(X1, function(r)
			at(r, 10, 0)
			at(r, 10.125, 2)
			at(r, 11, 4)
			eq(r.actions_fired(), "r")
			eq(r.logged("debug", "x1 live blocked: same slot+sign as previous (slot=swipe_3_right sign=1 sd=2.00)"), 1)
		end)
	end)

	helpers.it("the lift after a live fire repeats nothing and taps nothing", function()
		local options = { ga = { swipe_3_right = "r", tap_3 = "tap" } }
		Rig.with(options, function(r)
			at(r, 10, 0)
			at(r, 10.125, 2)
			at(r, 10.140625, 3)
			r.lift(10.15625)
			eq(r.actions_fired(), "r")
			eq(r.logged("debug", "commitGesture: tap-zone hit AFTER a live fire — refusing to fire spurious tap "
				.. "(residual=lift-off drift)"), 1)
		end)
		Rig.with(options, function(r)
			at(r, 10, 0)
			at(r, 10.125, 2)
			at(r, 10.140625, 12)
			r.lift(10.15625)
			eq(r.actions_fired(), "r", "travel counted from the fire point")
			eq(r.logged("warn", "commitGesture x1: BLOCKED — same slot+sign as previous live fire "
				.. "(slot=swipe_3_right sign=1)"), 1)
		end)
	end)

	helpers.it("the lift fires the reverse direction of the slot that fired live", function()
		Rig.with(AXIS, function(r)
			at(r, 10, 0)
			at(r, 10.125, 2)
			at(r, 10.140625, -10)
			r.lift(10.15625)
			eq(r.actions_fired(), "h,h")
			eq(r.logged("info", "COMMIT X1 FIRE slot=swipe_3_horiz action=h sign=-1 sd=-12.00 "
				.. "(prevLiveSlot=swipe_3_horiz prevLiveSign=1)"), 1)
		end)
	end)

	helpers.it("the lift fires the slot of a fourth finger that joined after a live fire", function()
		Rig.with(X1, function(r)
			at(r, 10, 0)
			at(r, 10.125, 2)
			join_fourth(r, 2)
			r.frame(10.28125, hand(4, 14))
			r.lift(10.296875)
			eq(r.actions_fired(), "r,r4")
		end)
	end)

end)

helpers.describe("gestures recognizer: rearm and refusals", function()

	for label, case in pairs({
		["a reversal of a millimeter and a half rearms fast"] = { -1.5, 0.25, "true" },
		["a small reversal waits the full rearm"] = { -1.25, 0.5, "true" },
	}) do
		helpers.it(label, function()
			Rig.with(AXIS, function(r)
				at(r, 10, 0)
				at(r, 10.125, 2)
				local dx = 2 + case[1]
				at(r, 10.125 + case[2] - 0.125, dx)
				eq(#r.fired, 1)
				eq(r.logged("debug", string.format("x1 live blocked: rearm delay (slot=swipe_3_horiz "
					.. "elapsed=%.3fs need=%.3fs reversal=%s)", case[2] - 0.125, case[2], case[3])), 1)
				at(r, 10.125 + case[2], dx)
				eq(#r.fired, 2)
				eq(r.fired[2][3], "swipe_3_horiz")
				eq(r.logged("info", "reversal=true prevSlot=swipe_3_horiz action=h"), 1)
			end)
		end)
	end

	helpers.it("a new slot in the same direction waits the full rearm", function()
		Rig.with(X1, function(r)
			at(r, 10, 0)
			at(r, 10.125, 2)
			join_fourth(r, 2)
			r.frame(10.375, hand(4, 6))
			eq(r.actions_fired(), "r")
			eq(r.logged("debug", "elapsed=0.250s need=0.500s reversal=false"), 1)
			r.frame(10.625, hand(4, 6))
			eq(r.actions_fired(), "r,r4")
			eq(r.logged("info", "reversal=false prevSlot=swipe_3_right action=r4"), 1)
		end)
	end)

	helpers.it("a refused dispatch is retried and warned once", function()
		Rig.with({ ga = X1.ga, single = function() return false end, axis = function() return false end },
			function(r)
				at(r, 10, 0)
				at(r, 10.125, 2)
				at(r, 10.140625, 3)
				eq(#r.fired, 4)
				eq(r.logged("warn", "Gesture action dispatch refused"), 1)
				eq(r.logged("info", "x1 LIVE FIRE"), 0)
				r.state.ga.swipe_3_right = "other"
				at(r, 10.15625, 4)
				eq(r.logged("warn", "action=other"), 1, "another action is warned again")
			end)
	end)

	for _, verdict in ipairs({ "single", "axis" }) do
		helpers.it("a refusal is warned again after an accepted " .. verdict .. " dispatch", function()
			local accept = false
			local function single() return accept and verdict == "single" end
			local function axis() return accept and verdict == "axis" end
			local options = { ga = STEP.ga, modes = STEP.modes, sensitivities = STEP.sensitivities,
				single = single, axis = axis }
			Rig.with(options, function(r)
				at(r, 10, 0)
				at(r, 10.125, 2)
				accept = true
				at(r, 10.140625, 3)
				accept = false
				at(r, 10.15625, 13)
				eq(r.logged("warn", "Gesture action dispatch refused"), 2)
			end)
		end)
	end

end)

helpers.describe("gestures recognizer: incremental live fire", function()

	helpers.it("fires one action per step, holds on shrinking travel, and never taps", function()
		local options = { ga = { swipe_3_right = "r", tap_3 = "tap" }, modes = STEP.modes,
			sensitivities = STEP.sensitivities }
		Rig.with(options, function(r)
			at(r, 10, 0)
			at(r, 10.125, 15)
			eq(r.actions_fired(), "r,r")
			eq(r.logged("info", "INCREMENTAL FIRE slot=swipe_3_right axis=horiz sd=15.00 sensitivity=10.00 "
				.. "targetSteps=2 prevSteps=0 requested=2 fired=2 action=r"), 1)
			at(r, 10.140625, 12)
			at(r, 10.15625, 15)
			eq(#r.fired, 2)
			at(r, 10.171875, 25)
			eq(#r.fired, 3)
			eq(r.logged("info", "targetSteps=3 prevSteps=2 requested=1 fired=1"), 1)
			at(r, 10.1875, 7)
			at(r, 10.203125, 1)
			r.lift(10.21875)
			eq(r.logged("info", "INCREMENTAL REVERSAL"), 1)
			eq(r.actions_fired(), "r,r,r", "no tap after incremental fires")
		end)
	end)

	helpers.it("a refused step is not counted", function()
		local calls = 0
		local options = { ga = STEP.ga, modes = STEP.modes, sensitivities = STEP.sensitivities,
			single = function() calls = calls + 1; return calls ~= 2 end, axis = function() return false end }
		Rig.with(options, function(r)
			at(r, 10, 0)
			at(r, 10.125, 15)
			eq(r.logged("info", "requested=2 fired=1"), 1)
			at(r, 10.140625, 15)
			eq(r.logged("info", "prevSteps=1 requested=1 fired=1"), 1)
		end)
	end)

	helpers.it("nothing accepted leaves the gesture without a live fire", function()
		local options = { ga = { swipe_3_right = "r" }, modes = STEP.modes, sensitivities = STEP.sensitivities,
			single = function() return false end, axis = function() return false end }
		Rig.with(options, function(r)
			at(r, 10, 0)
			at(r, 10.125, 15)
			r.lift(10.140625)
			eq(r.logged("info", " INCREMENTAL FIRE"), 0)
			eq(r.logged("debug", "had_live_fire=false"), 1)
		end)
	end)

	helpers.it("half a step back is a reversal, rebased where the fingers are", function()
		Rig.with(STEP, function(r)
			at(r, 10, 0)
			at(r, 10.125, 15)
			at(r, 10.140625, 10.5)
			eq(r.logged("info", "REVERSAL"), 0)
			at(r, 10.15625, 10)
			eq(r.logged("info", "INCREMENTAL REVERSAL DETECTED slot=swipe_3_right axis=horiz local_delta=-5.00 "
				.. "prevSign=1 newSign=-1 — rebasing startPos to (60.0,50.0)"), 1)
			eq(#r.fired, 2)
			at(r, 10.171875, -5)
			eq(r.actions_fired(), "r,r,l,l", "counted again from the reversal point")
		end)
	end)

	helpers.it("drift forward again is not a reversal of a leftward fire", function()
		Rig.with(STEP, function(r)
			at(r, 10, 0)
			at(r, 10.125, -15)
			at(r, 10.140625, -25)
			at(r, 10.15625, -26)
			eq(r.logged("info", "REVERSAL"), 0)
			eq(r.actions_fired(), "l,l,l")
		end)
	end)

end)

helpers.describe("gestures recognizer: what moves or aborts a count", function()

	helpers.it("a small step still needs a whole millimeter to reverse", function()
		Rig.with({ ga = STEP.ga, modes = STEP.modes, sensitivities = { swipe_3_right = 1, swipe_3_left = 1 } },
			function(r)
				at(r, 10, 0)
				at(r, 10.125, 3)
				at(r, 10.140625, 2.25)
				eq(r.logged("info", "REVERSAL"), 0)
				at(r, 10.15625, 2)
				eq(r.logged("info", "REVERSAL"), 1)
			end)
	end)

	helpers.it("a finger joining elsewhere is not read as a reversal", function()
		Rig.with(STEP, function(r)
			at(r, 10, 0)
			at(r, 10.125, 15)
			local four = hand(3, 15)
			four[4] = touch(-100, 50)
			r.frame(10.140625, four)
			eq(r.logged("debug", "Centroid jump compensated: n 3 -> 4 (jump: -41.2, 0.0)."), 1)
			r.frame(10.25, four)
			eq(r.logged("info", "REVERSAL"), 0)
		end)
	end)

	helpers.it("an implausible jump aborts and releases the scroll it had not used", function()
		Rig.with({ ga = STEP.ga, modes = STEP.modes, sensitivities = { swipe_3_right = 1 } }, function(r)
			at(r, 10, 0)
			at(r, 10.125, 101)
			eq(#r.fired, 0)
			eq(r.logged("error", "requested 101 incremental actions"), 1)
			eq(r.engine.is_blocking_scroll(), false)
		end)
	end)

	helpers.it("an implausible jump after a fire keeps the scroll blocked until one finger is left", function()
		Rig.with({ ga = STEP.ga, modes = STEP.modes, sensitivities = { swipe_3_right = 1 } }, function(r)
			at(r, 10, 0)
			at(r, 10.125, 3)
			at(r, 10.140625, 120)
			eq(r.logged("error", "incremental actions"), 1)
			eq(r.engine.is_blocking_scroll(), true)
			r.frame(10.15625, hand(2))
			eq(r.engine.is_blocking_scroll(), true)
			r.frame(10.171875, hand(1))
			eq(r.engine.is_blocking_scroll(), false)
		end)
	end)

	helpers.it("a one-shot slot after an incremental one restarts the step count", function()
		Rig.with({ ga = STEP.ga, modes = { swipe_3_right = "incremental" }, sensitivities = STEP.sensitivities },
			function(r)
				at(r, 10, 0)
				at(r, 10.125, 15)
				join_fourth(r, 15)
				r.frame(10.75, hand(4, 20))
				r.lift(10.765625)
				eq(r.actions_fired(), "r,r,r4")
				eq(r.logged("info", "stepsCommitted=0"), 1)
			end)
	end)

end)
