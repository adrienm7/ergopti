--- tests/unit/gestures/engine/engine/test_recognizer_tap.lua

--- ==============================================================================
--- MODULE: Gesture Recognizer — Taps
--- DESCRIPTION:
--- When a lift is a tap and which tap slot it runs: the eight millimeter and one
--- time budget boundaries, the finger count, and every reason a tap is withheld,
--- each said in the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.gestures.recognizer_rig")

local hand, touch = Rig.hand, Rig.touch
local eq = helpers.assert_eq

local TAPS = { tap_2 = "two", tap_3 = "three", tap_4 = "four", tap_5 = "five" }

--- Plays a still hand that lifts after `held` seconds.
local function tap(r, fingers, held)
	r.frame(10, hand(fingers))
	r.lift(10 + (held or 0.0625))
end

helpers.describe("gestures recognizer: tap slots", function()

	for fingers, case in pairs({ [2] = { "two", 2 }, [3] = { "three", 3 }, [4] = { "four", 4 },
		[5] = { "five", 5 }, [6] = { "five", 5 } }) do
		helpers.it(fingers .. " still fingers run tap_" .. case[2], function()
			Rig.with({ ga = TAPS }, function(r)
				tap(r, fingers)
				eq(#r.fired, 1)
				eq(r.fired[1][2], case[1])
				eq(r.fired[1][3], "tap_" .. case[2])
				eq(r.logged("info", "TAP FIRE slot=tap_" .. case[2] .. " action=" .. case[1]
					.. " elapsed=0.062s fingers=" .. fingers), 1)
				eq(r.logged("debug", "finger geometry"), 0)
				eq(r.logged("debug", "tap too slow"), 0)
				eq(r.logged("info", "GESTURE START: fingers=" .. fingers), 1)
			end)
		end)
	end

	helpers.it("writes what it saw at the lift", function()
		Rig.with({ ga = TAPS }, function(r)
			r.frame(10, hand(3))
			eq(r.logged("info", "GESTURE START: fingers=3 pos=(50.0,50.0) ts=10.000"), 1)
			r.frame(10.03125, hand(3, 3, 4))
			r.lift(10.25)
			eq(r.logged("info", "process_frame: n=0 → fingers lifted, calling commitGesture (was active)"), 1)
			eq(r.logged("info", "commitGesture ENTRY: enabled=true maxFingers=3 startPos=(50.0,50.0) "
				.. "endPos=(53.0,54.0) lockedDir=diag liveAxisSign=nil stepsCommitted=0 elapsed=0.250s"), 1)
			eq(r.logged("debug", "commitGesture: dx=3.00 dy=4.00 total_delta=7.00 TAP_MAX_DELTA=8.00 "
				.. "TAP_MAX_SEC=1.00 had_live_fire=false"), 1)
			eq(r.logged("debug", "commitGesture: classified as TAP candidate (lockedDir=diag, total_delta=7.00 < 8.00)"), 1)
			eq(r.actions_fired(), "three")
		end)
	end)

	helpers.it("an idle empty frame commits nothing and says nothing", function()
		Rig.with({ ga = TAPS }, function(r)
			r.lift(10)
			eq(r.logged("debug", "startPos/endPos missing"), 0)
			eq(r.logged("info", "commitGesture"), 0)
			tap(r, 3)
			r.lift(12)
			eq(#r.fired, 1, "one lift commits one gesture")
		end)
	end)

end)

helpers.describe("gestures recognizer: tap budgets", function()

	for label, case in pairs({
		["7.5 mm of travel is still a tap"] = { 7.5, 0, true },
		["8 mm of travel is no longer a tap"] = { 8, 0, false },
		["travel counts both axes, leftward"] = { -4, 4, false },
		["travel counts both axes, upward"] = { 4, -4, false },
		["a negative horizontal travel is travel"] = { -8.5, 0, false },
		["a negative vertical travel is travel"] = { 0, -8.5, false },
	}) do
		helpers.it(label, function()
			Rig.with({ ga = TAPS }, function(r)
				r.frame(10, hand(3))
				r.frame(10.03125, hand(3, case[1], case[2]))
				r.lift(10.046875)
				eq(r.actions_fired(), case[3] and "three" or "")
			end)
		end)
	end

	helpers.it("a tap held exactly the budget still fires", function()
		Rig.with({ ga = TAPS }, function(r)
			tap(r, 3, 1.0)
			eq(r.actions_fired(), "three")
			eq(r.logged("debug", "tap too slow"), 0)
		end)
	end)

	helpers.it("a tap held longer fires nothing and says so", function()
		Rig.with({ ga = TAPS }, function(r)
			tap(r, 3, 1.015625)
			eq(#r.fired, 0)
			eq(r.logged("debug", "commitGesture: tap too slow (elapsed=1.016s > TAP_MAX_SEC=1.00s)"), 1)
		end)
	end)

end)

helpers.describe("gestures recognizer: withheld taps", function()

	helpers.it("an unbound tap dispatches nothing", function()
		Rig.with({ system_held = function() return true end }, function(r)
			tap(r, 3)
			eq(#r.fired, 0)
			eq(r.logged("debug", "commitGesture: tap not fired (slot=tap_3, action=none)"), 1)
			eq(r.logged("debug", "macOS"), 0)
		end)
	end)

	helpers.it("a slot with no binding at all dispatches nothing", function()
		Rig.with({}, function(r)
			r.state.ga.tap_3 = nil
			tap(r, 3)
			eq(#r.fired, 0)
			eq(r.logged("debug", "commitGesture: tap not fired (slot=tap_3, action=nil)"), 1)
		end)
	end)

	helpers.it("a tap macOS uses is left to macOS", function()
		local asked = {}
		Rig.with({ ga = TAPS, system_held = function(slot) asked[#asked + 1] = slot; return true end }, function(r)
			tap(r, 3)
			eq(#r.fired, 0)
			eq(asked[1], "tap_3")
			eq(r.logged("debug", "Gesture tap_3 -> three held back: macOS uses this gesture."), 1)
			eq(r.logged("debug", "commitGesture: tap tap_3 not fired, macOS owns it."), 1)
		end)
	end)

	helpers.it("a system_held that is not a function holds nothing", function()
		Rig.with({ ga = TAPS, system_held = true }, function(r)
			tap(r, 3)
			eq(r.actions_fired(), "three")
		end)
	end)

	helpers.it("an AI tap stays quiet while the AI is off", function()
		Rig.with({ ga = { tap_3 = "llm_ask" } }, function(r)
			tap(r, 3)
			eq(#r.fired, 0)
			eq(r.logged("debug", "commitGesture: tap tap_3 -> llm_ask held back: the AI is off."), 1)
		end)
	end)

	for _, case in ipairs({ { "enabled", false }, { "suspended", true } }) do
		helpers.it("nothing is committed once " .. case[1] .. " is " .. tostring(case[2]), function()
			Rig.with({ ga = TAPS }, function(r)
				r.frame(10, hand(3))
				r.state[case[1]] = case[2]
				r.lift(10.0625)
				eq(#r.fired, 0)
				eq(r.logged("debug", "commitGesture: SKIP (enabled=" .. tostring(r.state.enabled)
					.. " suspended=" .. tostring(r.state.suspended) .. " startPos=(50.0,50.0) endPos=(50.0,50.0))"), 1)
			end)
		end)
	end

end)

helpers.describe("gestures recognizer: taps the dispatcher does not take", function()

	helpers.it("a refused tap is warned with the dispatcher's verdict", function()
		Rig.with({ ga = TAPS, single = function() return false end }, function(r)
			tap(r, 3)
			eq(#r.fired, 1, "a tap has no axis fallback")
			eq(r.logged("warn", "TAP REFUSED slot=tap_3 action=three elapsed=0.062s fingers=3 verdict=false."), 1)
			eq(r.logged("info", "TAP FIRE"), 0)
		end)
	end)

	helpers.it("a dispatcher that answers no boolean is an error, not a fire", function()
		Rig.with({ ga = TAPS, single = function() return nil end }, function(r)
			tap(r, 3)
			eq(r.logged("error", "Gesture action 'three' execute_single returned an invalid verdict: nil."), 1)
			eq(r.logged("info", "TAP FIRE"), 0)
			eq(r.logged("warn", "TAP REFUSED"), 0)
		end)
	end)

	helpers.it("a dispatcher that raises is logged", function()
		Rig.with({ ga = TAPS, single = function() error("action boom") end }, function(r)
			tap(r, 3)
			eq(r.logged("error", "Gesture action 'three' execute_single dispatch failed: "), 1)
			eq(r.logged("error", "action boom"), 1)
		end)
	end)

	helpers.it("a missing dispatcher is logged", function()
		Rig.with({ ga = TAPS }, function(r)
			r.actions.execute_single = nil
			tap(r, 3)
			eq(r.logged("error", "Gesture action dispatcher 'execute_single' is unavailable."), 1)
			eq(r.logged("info", "TAP FIRE"), 0)
		end)
	end)

end)

helpers.describe("gestures recognizer: taps of three contacts that are not one hand", function()

	local function thumb_hand()
		return { touch(40, 50), touch(60, 50), touch(50, -10) }
	end

	helpers.it("a thumb beside a pair never taps as three", function()
		Rig.with({ ga = TAPS }, function(r)
			r.frame(10, thumb_hand())
			r.lift(10.0625)
			eq(#r.fired, 0)
			eq(r.logged("debug", "Three-finger candidate rejected by finger geometry: far: contact 3 is "), 1)
			eq(r.logged("debug", "(tap_3)."), 1)
			eq(r.logged("debug", "tap too slow"), 0)
		end)
	end)

	helpers.it("the refusal of three contacts does not reach a four-finger tap", function()
		Rig.with({ ga = TAPS }, function(r)
			r.frame(0, thumb_hand())
			local four = thumb_hand()
			four[4] = touch(70, 50)
			-- Seen long enough to be meant, never long enough to be confirmed.
			r.frame(0, { touch(40, 50), touch(60, 50), touch(50, -10), touch(70, 50), touch(80, 50) })
			r.frame(0.0625, { touch(40, 50), touch(60, 50), touch(50, -10), touch(70, 50), touch(80, 50) })
			r.lift(0.078125)
			eq(r.actions_fired(), "five")
		end)
	end)

end)
