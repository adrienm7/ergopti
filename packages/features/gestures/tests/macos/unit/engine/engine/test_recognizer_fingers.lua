--- tests/unit/gestures/engine/engine/test_recognizer_fingers.lua

--- ==============================================================================
--- MODULE: Gesture Recognizer — Finger Counts Coming And Going
--- DESCRIPTION:
--- When a higher or lower finger count is believed: frame and time thresholds
--- of a joining spike and of a drop at their exact boundaries, the lift below
--- two fingers, the abort of a swipe that became a scroll, and the peak count
--- used at the lift.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.gestures.recognizer_rig")

local hand, touch = Rig.hand, Rig.touch
local eq = helpers.assert_eq

local TAPS = { tap_2 = "two", tap_3 = "three", tap_4 = "four", tap_5 = "five" }
local JOIN = Rig.SEC.pair_join_confirm_ms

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

helpers.describe("gestures recognizer: a jump of two fingers must be confirmed", function()

	helpers.it("confirms at the fourth frame once the time has passed", function()
		with({}, function(r)
			still(r, 3, { 10 })
			still(r, 5, { 10.0625 })
			eq(r.logged("debug", "Observed spurious finger spike, awaiting confirmation: 3 → 5."), 1)
			still(r, 5, { 10.09375, 10.125 })
			eq(r.logged("debug", "Tentative finger spike persists (3 frames, 0.062s): 3 → 5."), 1)
			eq(r.logged("info", "Confirmed multi-finger join"), 0)
			still(r, 5, { 10.1875 })
			eq(r.logged("info", "Confirmed multi-finger join: 3 → 5 (frames=4, 0.125s), contacts (40.0, 50.0 major ?)"), 1)
		end)
	end)

	helpers.it("three frames are not enough however long they last", function()
		with({}, function(r)
			still(r, 3, { 10 })
			still(r, 5, { 10.0625, 10.25, 10.5 })
			eq(r.logged("info", "Confirmed multi-finger join"), 0)
		end)
	end)

	helpers.it("four frames are not enough before the time has passed", function()
		with({}, function(r)
			still(r, 3, { 10 })
			still(r, 5, ticks(10.0625, 5))
			eq(r.logged("info", "Confirmed multi-finger join"), 0)
		end)
	end)

	helpers.it("a finger lifting back to one forgets the pending count", function()
		with({}, function(r)
			still(r, 3, { 10 })
			still(r, 5, { 10.0625, 10.078125, 10.09375 })
			still(r, 1, { 10.109375 })
			still(r, 5, { 10.25 })
			eq(r.logged("info", "Confirmed multi-finger join"), 0)
			eq(r.logged("debug", "Observed spurious finger spike"), 2)
		end)
	end)

	helpers.it("a count that stops matching retires the pending one", function()
		with({}, function(r)
			still(r, 3, { 10 })
			still(r, 5, { 10.0625 })
			still(r, 3, { 10.078125 })
			eq(r.logged("debug", "Finger spike candidate retired (candidate=5, current=3)."), 1)
			eq(r.logged("debug", "frames held"), 0, "only a pair's candidate is explained")
			still(r, 5, { 10.09375 })
			eq(r.logged("debug", "Observed spurious finger spike"), 2)
		end)
	end)

	for label, bound in pairs({
		["a swipe of any direction"] = { "swipe_3_left", "swipe_3_right", "swipe_3_up", "swipe_3_down",
			"swipe_3_left_up", "swipe_3_right_up", "swipe_3_left_down", "swipe_3_right_down" },
		["the horizontal axis slot"] = { "swipe_3_horiz" },
		["the tap"] = { "tap_3" },
	}) do
		helpers.it("three fingers bound to " .. label .. " make five wait", function()
			for _, slot in ipairs(bound) do
				with({ ga = { [slot] = "a" } }, function(r)
					still(r, 3, { 10 })
					still(r, 5, { 10.0625 })
					eq(r.logged("debug", "awaiting confirmation: 3 → 5."), 1, slot)
					eq(r.logged("info", "Finger join (fast-path)"), 0, slot)
				end)
			end
		end)
	end

	helpers.it("three unbound fingers let five join at once", function()
		with({ ga = {} }, function(r)
			still(r, 3, { 10 })
			still(r, 5, { 10.0625 })
			eq(r.logged("info", "Finger join (fast-path): 3 → 5 (inert_at_3_on_nil=true), contacts (40.0, 50.0"), 1)
		end)
	end)

	for axis, case in pairs({
		horiz = { 2, 0, { "swipe_3_left", "swipe_3_right", "swipe_3_horiz" },
			{ "swipe_3_up", "swipe_3_down", "swipe_3_left_up", "tap_3" } },
		vert = { 0, 2, { "swipe_3_up", "swipe_3_down" },
			{ "swipe_3_left", "swipe_3_right", "swipe_3_horiz", "swipe_3_right_down", "tap_3" } },
		diag = { 2, 2, { "swipe_3_left_up", "swipe_3_right_up", "swipe_3_left_down", "swipe_3_right_down" },
			{ "swipe_3_left", "swipe_3_up", "swipe_3_horiz", "tap_3" } },
	}) do
		helpers.it("once locked " .. axis .. ", only that axis makes five wait", function()
			for index = 3, 4 do
				for _, slot in ipairs(case[index]) do
					with({ ga = { [slot] = "a" } }, function(r)
						still(r, 3, { 10 })
						r.frame(10.015625, hand(3, case[1], case[2]))
						r.frame(10.03125, hand(5, case[1], case[2]))
						eq(r.logged("debug", "awaiting confirmation: 3 → 5."), index == 3 and 1 or 0, axis .. " " .. slot)
						eq(r.logged("info", "Finger join (fast-path): 3 → 5 (inert_at_3_on_" .. axis .. "=true)"),
							index == 4 and 1 or 0, axis .. " " .. slot)
					end)
				end
			end
		end)
	end

	helpers.it("six fingers read the five-finger axis slot", function()
		with({ ga = { swipe_5_horiz = "a" } }, function(r)
			still(r, 6, { 10 })
			still(r, 8, { 10.0625 })
			eq(r.logged("debug", "awaiting confirmation: 6 → 8."), 1)
		end)
	end)

	helpers.it("one finger more joins at once unless it is bound on the locked axis", function()
		with({ ga = { swipe_3_right = "a" } }, function(r)
			still(r, 3, { 10 })
			r.frame(10.015625, hand(3, 2))
			r.frame(10.03125, hand(4, 2))
			eq(r.logged("info", "Finger join (fast-path): 3 → 4 (inert_at_3_on_horiz=false)"), 1)
			r.frame(10.0625, hand(4, 6))
			eq(r.logged("debug", "live blocked: finger count unstable (31ms"), 0)
		end)
		with({ ga = { swipe_3_right = "a", swipe_4_right = "b" } }, function(r)
			still(r, 3, { 10 })
			r.frame(10.015625, hand(3, 2))
			r.frame(10.03125, hand(4, 2))
			eq(r.logged("debug", "awaiting confirmation: 3 → 4."), 1)
			r.frame(10.125, hand(4, 6))
			eq(#r.fired, 0)
			eq(r.logged("debug", "live blocked: finger spike confirmation pending (candidate=4, current=3) "
				.. "slot=swipe_3_right"), 2)
		end)
	end)

	helpers.it("a joined finger restarts the stability wait", function()
		with({ ga = { swipe_4_right = "a" } }, function(r)
			still(r, 3, { 10 })
			r.frame(10.125, hand(4))
			r.frame(10.15625, hand(4, 3))
			eq(r.logged("debug", "live blocked: finger count unstable (31ms since change, need 62ms) slot=swipe_4_right"), 1)
			eq(#r.fired, 0)
		end)
	end)

end)

helpers.describe("gestures recognizer: a third finger on a pair", function()

	helpers.it("joins once it has held the pair delay, and may fire at once", function()
		with({ ga = { swipe_3_right = "a" } }, function(r)
			still(r, 2, { 10 })
			still(r, 3, { 10 })
			still(r, 3, { 10 + JOIN })
			eq(r.logged("info", "Confirmed multi-finger join: 2 → 3 (frames=2, 0.031s)"), 1)
			r.frame(10.046875, hand(3, 4))
			eq(r.actions_fired(), "a", "the confirmed count needs no further stability wait")
		end)
	end)

	helpers.it("does not join a moment earlier", function()
		with({}, function(r)
			still(r, 2, { 10 })
			still(r, 3, { 10, 10 + JOIN - 1 / 4096 })
			eq(r.logged("info", "Confirmed multi-finger join"), 0)
		end)
	end)

	helpers.it("says how long a lost third finger was held", function()
		with({}, function(r)
			still(r, 2, { 10 })
			still(r, 3, { 10 })
			still(r, 2, { 10.02548 })
			eq(r.logged("debug", "Three-finger candidate rejected by frames held: 2 -> 3 held 1 frame(s), "
				.. "25 ms < 31 ms."), 1)
		end)
	end)

	helpers.it("locks no direction while the third finger is unconfirmed", function()
		with({}, function(r)
			still(r, 2, { 10 })
			still(r, 3, { 10 })
			r.frame(10.015625, hand(3, 6))
			eq(r.logged("info", "LOCKED DIR"), 0)
		end)
	end)

end)

helpers.describe("gestures recognizer: a finger lifting", function()

	helpers.it("is believed at the eighth frame", function()
		with({}, function(r)
			still(r, 4, { 10 })
			still(r, 3, ticks(10.0625, 7))
			eq(r.logged("info", "Confirmed finger drop"), 0)
			still(r, 3, { 10.171875 })
			eq(r.logged("info", "Confirmed finger drop: 4 -> 3 (frames=8, 0.109s)."), 1)
			r.lift(10.1875)
			eq(r.actions_fired(), "three", "the confirmed count replaces the peak")
			eq(r.logged("info", "PEAK OVERRIDE"), 0)
		end)
	end)

	helpers.it("is believed after the drop delay, not before", function()
		for _, case in ipairs({ { 0.75, 1 }, { 0.734375, 0 } }) do
			with({}, function(r)
				still(r, 4, { 10 })
				still(r, 3, { 10.0625, 10.0625 + case[1] })
				eq(r.logged("info", "Confirmed finger drop: 4 -> 3 (frames=2, 0.750s)."), case[2])
			end)
		end
	end)

	helpers.it("restarts the stability wait and keeps swiping with the remaining fingers", function()
		with({ ga = { swipe_3_right = "a" } }, function(r)
			still(r, 4, { 10 })
			still(r, 3, ticks(10.0625, 8))
			r.frame(10.1875, hand(3, 4))
			eq(r.logged("debug", "live blocked: finger count unstable (16ms"), 1)
			r.frame(10.25, hand(3, 6))
			eq(r.actions_fired(), "a", "the new contacts are the ones compared")
		end)
	end)

	helpers.it("that comes back is a flicker, said once", function()
		with({}, function(r)
			still(r, 4, { 10, 10.015625 })
			still(r, 3, { 10.03125 })
			still(r, 4, { 10.046875, 10.0625 })
			eq(r.logged("debug", "Finger flickering recovered (count restored to 4)."), 1)
			r.lift(10.078125)
			eq(r.actions_fired(), "four")
		end)
	end)

	helpers.it("does not move the swipe's end until it is believed", function()
		with({}, function(r)
			still(r, 4, { 10 })
			still(r, 3, { 10.015625 })
			r.frame(10.03125, hand(3, 20))
			r.lift(10.046875)
			eq(r.actions_fired(), "four")
			eq(r.logged("debug", "dx=0.00 dy=0.00"), 1)
		end)
	end)

end)

helpers.describe("gestures recognizer: a swipe that became a scrolling pair", function()

	--- Three fingers, then two of them: the first pair frame sets the origin.
	local function drop_to_pair(r)
		still(r, 3, { 10 })
		r.frame(10.015625, hand(2))
	end

	helpers.it("aborts when the pair travels three millimeters", function()
		with({}, function(r)
			drop_to_pair(r)
			r.frame(10.03125, hand(2, 1.5, -1.5))
			eq(r.logged("info", "Gesture aborted: 3 -> 2 fingers (frames=2, 0.016s, pair travel 3.00)."), 1)
			eq(r.engine.is_blocking_scroll(), false)
			r.lift(10.046875)
			eq(#r.fired, 0)
			eq(r.logged("info", "commitGesture ENTRY"), 0)
		end)
	end)

	helpers.it("does not abort on less travel", function()
		with({}, function(r)
			drop_to_pair(r)
			r.frame(10.03125, hand(2, 1.5, -1.25))
			eq(r.logged("info", "Gesture aborted"), 0)
			r.lift(10.046875)
			eq(r.actions_fired(), "three")
		end)
	end)

	helpers.it("aborts a pair that stays past the drop confirmation", function()
		with({}, function(r)
			still(r, 3, { 10 })
			still(r, 2, ticks(10.015625, 7))
			eq(r.logged("info", "Gesture aborted"), 0)
			still(r, 2, { 10.125 })
			eq(r.logged("info", "Gesture aborted: 3 -> 2 fingers (frames=8"), 1)
		end)
	end)

	helpers.it("measures the pair from where it was after a further finger left", function()
		with({}, function(r)
			still(r, 4, { 10 })
			still(r, 3, { 10.015625 })
			still(r, 2, { 10.03125 })
			eq(r.logged("info", "Gesture aborted"), 0)
		end)
	end)

	local function abort(r)
		drop_to_pair(r)
		r.frame(10.03125, hand(2, 4))
	end

	--- Plays a three-finger tap and tells whether the scroll guard withheld it.
	local function tap_after(r, time)
		local before = #r.fired
		still(r, 3, { time })
		r.lift(time + 0.015625)
		return #r.fired == before
	end

	helpers.it("ends at the lift and arms the scroll guard", function()
		with({}, function(r)
			abort(r)
			r.lift(10.046875)
			eq(tap_after(r, 10.0625), true)
		end)
	end)

	helpers.it("ends once one finger has rested for eight frames, and arms the guard", function()
		with({}, function(r)
			abort(r)
			still(r, 1, ticks(10.046875, 7))
			eq(r.logged("debug", "Aborted gesture ended below the ownership floor"), 0)
			still(r, 1, { 10.15625 })
			eq(r.logged("debug", "Aborted gesture ended below the ownership floor (frames=8, 0.109s)."), 1)
			eq(tap_after(r, 10.171875), true)
			eq(tap_after(r, 11), false)
		end)
	end)

	helpers.it("ends once one finger has rested for the drop delay", function()
		with({}, function(r)
			abort(r)
			still(r, 1, { 10.0625, 10.0625 + 0.734375 })
			eq(r.logged("debug", "ownership floor"), 0)
			still(r, 1, { 10.8125 })
			eq(r.logged("debug", "Aborted gesture ended below the ownership floor (frames=3, 0.750s)."), 1)
		end)
	end)

	helpers.it("counts the resting finger again after two came back", function()
		with({}, function(r)
			abort(r)
			still(r, 1, ticks(10.046875, 5))
			still(r, 2, { 10.125 })
			still(r, 1, ticks(10.140625, 7))
			eq(r.logged("debug", "ownership floor"), 0)
			still(r, 1, { 11 })
			eq(r.logged("debug", "ownership floor"), 1)
		end)
	end)

	helpers.it("after a live fire keeps the pair from scrolling and arms no guard", function()
		with({ ga = { swipe_3_right = "a", tap_3 = "three" } }, function(r)
			still(r, 3, { 10 })
			r.frame(10.125, hand(3, 2))
			r.frame(10.140625, hand(2, 2))
			r.frame(10.15625, hand(2, 8))
			eq(r.logged("info", "Gesture aborted"), 1)
			r.frame(10.171875, hand(2, 12))
			eq(r.engine.is_blocking_scroll(), true)
			r.lift(10.1875)
			eq(r.engine.is_blocking_scroll(), false)
			eq(tap_after(r, 10.203125), false)
		end)
	end)

	helpers.it("after a live fire releases the scroll when one finger is left", function()
		with({ ga = { swipe_3_right = "a" } }, function(r)
			still(r, 3, { 10 })
			r.frame(10.125, hand(3, 2))
			r.frame(10.140625, hand(2, 2))
			r.frame(10.15625, hand(2, 8))
			r.frame(10.171875, hand(1))
			eq(r.engine.is_blocking_scroll(), false)
		end)
	end)

end)
