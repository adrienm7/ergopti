--- tests/unit/gestures/engine/engine/test_recognizer_lift.lua

--- ==============================================================================
--- MODULE: Gesture Recognizer — Lifting Below Two Fingers And The Peak Count
--- DESCRIPTION:
--- When a lone finger ends a gesture, and when the highest count seen wins the
--- lift over the confirmed one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.gestures.recognizer_rig")

local hand, touch = Rig.hand, Rig.touch
local eq = helpers.assert_eq

local TAPS = { tap_2 = "two", tap_3 = "three", tap_4 = "four", tap_5 = "five" }

local function with(options, scenario)
	options.ga = options.ga or TAPS
	Rig.with(options, scenario)
end

--- Plays `fingers` still contacts at each of the given times.
local function still(r, fingers, times)
	for _, time in ipairs(times) do r.frame(time, hand(fingers)) end
end

--- Returns `count` frame times one 64th of a second apart from `from`.
local function ticks(from, count)
	local times = {}
	for i = 1, count do times[i] = from + (i - 1) / 64 end
	return times
end

helpers.describe("gestures recognizer: lifting below two fingers", function()

	helpers.it("is confirmed at the eighth frame, once", function()
		with({}, function(r)
			still(r, 3, { 10 })
			still(r, 1, ticks(10.015625, 7))
			eq(r.logged("info", "Confirmed gesture lift"), 0)
			still(r, 1, { 10.125, 10.140625 })
			eq(r.logged("info", "Confirmed gesture lift below ownership floor: 3 -> 1 (frames=8, 0.109s)."), 1)
			eq(r.logged("info", "Confirmed gesture lift"), 1)
			r.lift(10.15625)
			eq(r.actions_fired(), "three")
		end)
	end)

	helpers.it("is confirmed after the drop delay, not before", function()
		for _, case in ipairs({ { 0.75, 1 }, { 0.734375, 0 } }) do
			with({}, function(r)
				still(r, 3, { 10 })
				still(r, 1, { 10.0625, 10.0625 + case[1] })
				eq(r.logged("info", "Confirmed gesture lift below ownership floor: 3 -> 1 (frames=2, 0.750s)."), case[2])
			end)
		end
	end)

	helpers.it("releases the scroll and fires nothing by itself", function()
		with({}, function(r)
			still(r, 3, { 10 })
			still(r, 1, { 10.015625 })
			eq(r.engine.is_blocking_scroll(), false)
			eq(#r.fired, 0)
		end)
	end)

	helpers.it("a lone finger with no gesture starts nothing", function()
		with({}, function(r)
			still(r, 1, ticks(10, 10))
			eq(r.logged("info", "Confirmed gesture lift"), 0)
			eq(r.logged("info", "GESTURE START"), 0)
		end)
	end)

	helpers.it("absorbs the jump of fingers that come back elsewhere", function()
		with({}, function(r)
			still(r, 3, { 10 })
			still(r, 1, { 10.015625 })
			r.frame(10.03125, hand(3, 20, 6))
			eq(r.logged("debug", "Centroid jump compensated: n 1 -> 3 (jump: 20.0, 6.0)."), 1)
			r.lift(10.046875)
			eq(r.actions_fired(), "three")
		end)
	end)

end)

helpers.describe("gestures recognizer: the peak finger count", function()

	local function override(r) return r.logged("info", "PEAK OVERRIDE") end

	helpers.it("wins the lift once it was held fifty milliseconds", function()
		with({}, function(r)
			still(r, 3, { 0 })
			still(r, 5, { 0, 0.05 })
			r.lift(0.0625)
			eq(r.logged("info", "commitGesture: PEAK OVERRIDE — using peakN=5 (held 0.050s) over maxFingers=3"), 1)
			eq(r.actions_fired(), "five")
		end)
	end)

	helpers.it("loses when held for less, however late the lift", function()
		with({}, function(r)
			still(r, 3, { 10 })
			still(r, 5, { 10.015625, 10.046875 })
			r.lift(10.5)
			eq(override(r), 0)
			eq(r.actions_fired(), "three")
		end)
	end)

	helpers.it("two momentary spikes are not one long hold", function()
		with({}, function(r)
			still(r, 3, { 10 })
			still(r, 5, { 10.015625 })
			still(r, 3, { 10.03125 })
			still(r, 5, { 10.125 })
			r.lift(10.140625)
			eq(override(r), 0)
			eq(r.actions_fired(), "three")
		end)
	end)

	helpers.it("never lifts a pair to three", function()
		with({}, function(r)
			still(r, 2, { 10 })
			local far = { touch(40, 50), touch(50, 50), touch(120, 50) }
			r.frame(10.015625, far)
			r.frame(10.125, far)
			r.lift(10.140625)
			eq(override(r), 0)
			eq(r.actions_fired(), "two")
		end)
	end)

end)
