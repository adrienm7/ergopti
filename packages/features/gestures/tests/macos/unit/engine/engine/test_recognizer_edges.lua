--- tests/unit/gestures/engine/engine/test_recognizer_edges.lua

--- ==============================================================================
--- MODULE: Gesture Recognizer — Sequences Across Counts, Slots And Owners
--- DESCRIPTION:
--- Behavior that only shows when one sequence follows another: a one-shot slot
--- after an incremental one, fingers joining while an action is remembered,
--- verdicts that must not be counted, and natives that are absent or unusual.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.gestures.recognizer_rig")

local hand, touch = Rig.hand, Rig.touch
local eq = helpers.assert_eq

local function at(r, time, dx, dy) r.frame(time, hand(3, dx, dy)) end

--- Plays `frame` at the four times that confirm a joining count.
local function confirm(r, from, touches)
	for _, offset in ipairs({ 0, 0.03125, 0.0625, 0.125 }) do r.frame(from + offset, touches) end
end

--- Rests one finger long enough to confirm the lift.
local function rest(r, from)
	for i = 0, 7 do r.frame(from + i / 64, hand(1)) end
end

local function refuse() return false end

local function recovered(r) return r.logged("debug", "flickering recovered") end

helpers.describe("gestures recognizer: one-shot after incremental", function()

	local MIXED = { ga = { swipe_3_right = "r", swipe_4_right = "r4", swipe_4_left = "l4" },
		modes = { swipe_3_right = "incremental" }, sensitivities = { swipe_3_right = 10 } }

	helpers.it("waits the full rearm from the last incremental step", function()
		Rig.with(MIXED, function(r)
			at(r, 10, 0)
			at(r, 10.125, 15)
			confirm(r, 10.140625, hand(4, 15))
			r.frame(10.375, hand(4, 20))
			eq(r.actions_fired(), "r,r")
			eq(r.logged("debug", "elapsed=0.250s need=0.500s reversal=false"), 1)
		end)
	end)

	helpers.it("an incremental slot after a one-shot one is not a reversal", function()
		Rig.with({ ga = { swipe_3_right = "r", swipe_4_right = "s" }, modes = { swipe_4_right = "incremental" },
			sensitivities = { swipe_4_right = 10 } }, function(r)
			at(r, 10, 0)
			at(r, 10.125, 2)
			confirm(r, 10.140625, hand(4, 2))
			r.frame(10.375, hand(4, 4))
			eq(r.actions_fired(), "r,s")
		end)
	end)

	helpers.it("a reversal leaves no direction behind", function()
		Rig.with(MIXED, function(r)
			at(r, 10, 0)
			at(r, 10.125, 15)
			at(r, 10.140625, 7)
			confirm(r, 10.15625, hand(4, 7))
			r.frame(11, hand(4, 12))
			eq(r.logged("info", "reversal=nil prevSlot=nil action=r4"), 1)
		end)
	end)

	helpers.it("a reversal forgets where it fired", function()
		Rig.with(MIXED, function(r)
			at(r, 10, 0)
			at(r, 10.125, 15)
			at(r, 10.140625, 10)
			confirm(r, 10.15625, hand(4, 10))
			r.frame(11, hand(4, -2))
			eq(r.logged("info", "action=l4"), 1)
			for i = 0, 7 do at(r, 11.125 + i / 64, -2) end
			at(r, 11.5, 20)
			eq(r.logged("info", "INCREMENTAL REVERSAL"), 1)
		end)
	end)

	helpers.it("a new gesture over a resting finger forgets where the old one fired", function()
		Rig.with(MIXED, function(r)
			at(r, 10, 0)
			at(r, 10.125, 15)
			rest(r, 10.140625)
			r.frame(10.5, hand(4, 15))
			r.frame(11, hand(4, 0))
			eq(r.logged("info", "action=l4"), 1)
			for i = 0, 7 do at(r, 11.125 + i / 64, 0) end
			at(r, 11.5, 25)
			eq(r.logged("info", "INCREMENTAL REVERSAL"), 0)
		end)
	end)

end)

helpers.describe("gestures recognizer: fingers joining an incremental swipe", function()

	for axis, case in pairs({ right = { 15, 0, -60, 0 }, down = { 0, 15, 0, -60 } }) do
		helpers.it("a jump against a " .. axis .. " swipe is not a reversal", function()
			local three, four = "swipe_3_" .. axis, "swipe_4_" .. axis
			Rig.with({ ga = { [three] = "r", [four] = "r4" },
				modes = { [three] = "incremental", [four] = "incremental" },
				sensitivities = { [three] = 10, [four] = 10 } }, function(r)
				at(r, 10, 0, 0)
				at(r, 10.125, case[1], case[2])
				local joined = hand(4, case[1], case[2])
				joined[4] = touch(70 + case[1] + case[3], 50 + case[2] + case[4])
				confirm(r, 10.140625, joined)
				eq(r.logged("info", "Confirmed multi-finger join: 3 → 4"), 1)
				local moved = {}
				for i, c in ipairs(joined) do
					local p = c.absoluteVector.position
					moved[i] = touch(p.x + case[1] / 15, p.y + case[2] / 15)
				end
				r.frame(10.375, moved)
				eq(r.logged("info", "REVERSAL"), 0)
			end)
		end)
	end

	helpers.it("a vertical swipe reverses like a horizontal one", function()
		Rig.with({ ga = { swipe_3_down = "d" }, modes = { swipe_3_down = "incremental" },
			sensitivities = { swipe_3_down = 10 } }, function(r)
			at(r, 10, 0, 0)
			at(r, 10.125, 0, 15)
			at(r, 10.140625, 0, 10)
			eq(r.logged("info", "axis=vert local_delta=-5.00 prevSign=1 newSign=-1"), 1)
		end)
	end)

	for name, sign in pairs({ right = 1, left = -1 }) do
		helpers.it("a " .. name .. " step of one millimeter reverses after exactly one back", function()
			local both = { swipe_3_right = "a", swipe_3_left = "a" }
			local incremental = { swipe_3_right = "incremental", swipe_3_left = "incremental" }
			Rig.with({ ga = both, modes = incremental, sensitivities = { swipe_3_right = 1, swipe_3_left = 1 } },
				function(r)
					at(r, 10, 0)
					at(r, 10.015625, 2 * sign)
					at(r, 10.125, sign)
					eq(#r.fired, 1)
					at(r, 10.140625, 0)
					eq(r.logged("info", "INCREMENTAL REVERSAL"), 1)
				end)
		end)
	end

	helpers.it("a finger that joins at once becomes one of the contacts compared", function()
		Rig.with({ ga = { swipe_4_right = "a" } }, function(r)
			at(r, 10, 0)
			r.frame(10.015625, hand(4))
			r.frame(10.125, hand(4, 6))
			eq(r.actions_fired(), "a")
		end)
	end)

end)

helpers.describe("gestures recognizer: verdicts that count nothing", function()

	for label, options in pairs({
		["macOS holds"] = { system_held = function() return true end, action = "a" },
		["the AI is off for"] = { action = "llm_ask" },
	}) do
		helpers.it("a swipe " .. label .. " is not reported as fired", function()
			Rig.with({ ga = { swipe_3_right = options.action }, system_held = options.system_held }, function(r)
				at(r, 10, 0)
				at(r, 10.015625, 10)
				r.lift(10.03125)
				eq(r.logged("info", "FIRE"), 0)
			end)
		end)
	end

	helpers.it("a live axis action goes forward to the right and backward to the left", function()
		for _, case in ipairs({ { 2, true, "sign=1" }, { -2, false, "sign=-1" } }) do
			Rig.with({ ga = { swipe_3_horiz = "h" }, single = refuse }, function(r)
				at(r, 10, 0)
				at(r, 10.125, case[1])
				eq(r.fired[2][3], case[2])
				eq(r.logged("info", "x1 LIVE FIRE slot=swipe_3_horiz axis=horiz " .. case[3] .. " sd="), 1)
			end)
		end
	end)

	helpers.it("a single step earned at the lift fires", function()
		Rig.with({ ga = { swipe_3_right = "r" }, modes = { swipe_3_right = "incremental" },
			sensitivities = { swipe_3_right = 20 } }, function(r)
			at(r, 10, 0)
			at(r, 10.015625, 10)
			r.lift(10.03125)
			eq(r.actions_fired(), "r")
		end)
	end)

	helpers.it("a vertical swipe never reaches the horizontal axis slot", function()
		Rig.with({ ga = { swipe_3_horiz = "h" } }, function(r)
			at(r, 10, 0)
			at(r, 10.015625, 0, -10)
			r.lift(10.03125)
			eq(#r.fired, 0)
		end)
	end)

end)

helpers.describe("gestures recognizer: lifts, rearms and confirmations", function()

	helpers.it("eight millimeters after a live fire are a swipe, not drift", function()
		Rig.with({ ga = { swipe_3_horiz = "h" } }, function(r)
			at(r, 10, 0)
			at(r, 10.125, 2)
			at(r, 10.140625, -6)
			r.lift(10.15625)
			eq(r.actions_fired(), "h,h")
		end)
	end)

	helpers.it("the first live fire is not held back by a rearm", function()
		Rig.with({ ga = { swipe_3_right = "r" } }, function(r)
			at(r, 1, 0)
			at(r, 1.125, 2)
			eq(r.actions_fired(), "r")
		end)
	end)

	helpers.it("a confirmed third finger may fire however early the clock", function()
		Rig.with({ ga = { swipe_3_right = "r" } }, function(r)
			r.frame(0.5, hand(2))
			r.frame(0.5, hand(3))
			r.frame(0.5 + Rig.SEC.pair_join_confirm_ms, hand(3))
			r.frame(0.546875, hand(3, 4))
			eq(r.actions_fired(), "r")
		end)
	end)

	helpers.it("a direction locked on the confirming frame waits in silence", function()
		Rig.with({ ga = { swipe_3_right = "r" } }, function(r)
			r.frame(10, hand(2))
			r.frame(10.015625, hand(2, 2))
			r.frame(10.03125, hand(3, 2))
			r.frame(10.03125 + Rig.SEC.pair_join_confirm_ms, hand(3, 2))
			eq(r.logged("info", "LOCKED DIR=horiz"), 1)
			eq(#r.fired, 0)
			eq(r.logged("debug", "rejected by"), 0)
		end)
	end)

end)

helpers.describe("gestures recognizer: counts that leave nothing pending", function()

	helpers.it("neither a confirmed drop, a rise, nor a new gesture reads as a flicker", function()
		Rig.with({}, function(r)
			r.frame(10, hand(4))
			for i = 1, 8 do at(r, 10 + i / 64, 0) end
			at(r, 10.25, 0)
			eq(recovered(r), 0, "after a confirmed drop")
			r.lift(10.265625)
			at(r, 11, 0)
			r.frame(11.015625, hand(1))
			r.frame(11.03125, hand(4))
			r.frame(11.046875, hand(4))
			eq(recovered(r), 0, "after a count that rose")
			r.lift(11.0625)
			at(r, 12, 0)
			rest(r, 12.015625)
			at(r, 12.25, 0)
			at(r, 12.265625, 0)
			eq(recovered(r), 0, "after a new gesture")
		end)
	end)

	helpers.it("a confirmed drop forgets the higher count it was held at", function()
		Rig.with({ ga = { tap_3 = "three", tap_4 = "four" } }, function(r)
			r.frame(10, hand(4))
			r.frame(10.0625, hand(4))
			for i = 0, 7 do at(r, 10.078125 + i / 64, 0) end
			r.lift(10.21875)
			eq(r.actions_fired(), "three")
		end)
	end)

	helpers.it("a confirmed drop lets a lower peak count again", function()
		Rig.with({ ga = { tap_3 = "three", tap_5 = "five" } }, function(r)
			r.frame(10, hand(6))
			r.frame(10, hand(6))
			for i = 0, 7 do at(r, 10.015625 + i / 64, 0) end
			r.frame(10.15625, hand(5))
			r.frame(10.21875, hand(5))
			r.lift(10.234375)
			eq(r.actions_fired(), "five")
		end)
	end)

	helpers.it("a count held at its own level overrides nothing", function()
		Rig.with({ ga = { tap_3 = "three" } }, function(r)
			at(r, 10, 0)
			at(r, 10.125, 0)
			r.lift(10.140625)
			eq(r.logged("info", "PEAK OVERRIDE"), 0)
		end)
	end)

	helpers.it("a single late spike is judged on its own time", function()
		Rig.with({ ga = { tap_3 = "three", tap_5 = "five" } }, function(r)
			at(r, 10, 0)
			r.frame(10.25, hand(5))
			r.lift(10.265625)
			eq(r.actions_fired(), "three")
		end)
	end)

end)

helpers.describe("gestures recognizer: the peak and the pair after a change", function()

	helpers.it("frames after a held peak do not erase it", function()
		Rig.with({ ga = { tap_3 = "three", tap_5 = "five" } }, function(r)
			at(r, 10, 0)
			r.frame(10.015625, hand(5))
			r.frame(10.078125, hand(5))
			at(r, 10.09375, 0)
			at(r, 10.109375, 0)
			r.lift(10.125)
			eq(r.actions_fired(), "five")
		end)
	end)

	helpers.it("the peak of an old gesture does not hide a lower one", function()
		Rig.with({ ga = { tap_3 = "three", tap_5 = "five", tap_2 = "two" } }, function(r)
			r.frame(10, hand(6))
			r.frame(10, hand(6))
			rest(r, 10.015625)
			at(r, 10.25, 0)
			r.frame(10.265625, hand(5))
			r.frame(10.328125, hand(5))
			r.lift(10.34375)
			eq(r.actions_fired(), "five,five")
		end)
	end)

	helpers.it("a finger jumping in while two lift leaves the pair where it was", function()
		Rig.with({}, function(r)
			local four = hand(3)
			four[4] = touch(60, 90)
			r.frame(10, four)
			r.frame(10.015625, hand(3))
			r.frame(10.03125, { touch(40, 50), touch(50, 50) })
			eq(r.logged("info", "Gesture aborted"), 0)
		end)
	end)

	helpers.it("a second finger leaving from below leaves the pair where it was", function()
		Rig.with({}, function(r)
			local left, mid, low = touch(40, 50), touch(50, 50), touch(70, 90)
			r.frame(10, { left, mid, touch(60, 50), low })
			r.frame(10.015625, { left, mid, low })
			r.frame(10.03125, { left, mid })
			eq(r.logged("info", "Gesture aborted"), 0)
		end)
	end)

	helpers.it("a pair back from a lone finger has not traveled", function()
		Rig.with({}, function(r)
			at(r, 10, 0)
			r.frame(10.015625, hand(1))
			r.frame(10.8125, hand(2))
			eq(r.logged("info", "Gesture aborted: 3 -> 2 fingers (frames=2, 0.797s, pair travel 0.00)."), 1)
		end)
	end)

end)

helpers.describe("gestures recognizer: quarantine and aborted sequences", function()

	--- Plays a three-finger tap and tells whether it fired.
	local function taps(r, time)
		local before = #r.fired
		at(r, time, 0)
		r.lift(time + 0.015625)
		return #r.fired > before
	end

	helpers.it("quarantines two unreadable contacts, and the guard follows them", function()
		Rig.with({ ga = { tap_2 = "two", tap_3 = "three" } }, function(r)
			r.frame(10, { touch(0 / 0, 50), touch(50, 50) })
			r.frame(10.015625, hand(2))
			eq(r.logged("info", "GESTURE START"), 0)
			r.lift(10.03125)
			eq(taps(r, 10.0625), false)
		end)
	end)

	helpers.it("releases the scroll of a swipe that fired when a position is lost", function()
		Rig.with({ ga = { swipe_3_right = "a" } }, function(r)
			at(r, 10, 0)
			at(r, 10.125, 2)
			r.frame(10.140625, { touch(40, 50), touch(0 / 0, 50), touch(60, 50) })
			eq(r.engine.is_blocking_scroll(), false)
		end)
	end)

	--- A swipe that dropped to a scrolling pair.
	local function abort(r)
		at(r, 10, 0)
		r.frame(10.015625, hand(2))
		r.frame(10.03125, hand(2, 4))
	end

	helpers.it("starts afresh under the finger that stayed", function()
		Rig.with({ ga = { tap_3 = "three" } }, function(r)
			abort(r)
			rest(r, 10.046875)
			eq(taps(r, 11), true)
			eq(r.logged("info", "GESTURE START"), 2)
		end)
	end)

	helpers.it("times a resting finger from when it was last alone", function()
		Rig.with({}, function(r)
			abort(r)
			r.frame(10.046875, hand(1))
			r.frame(10.0625, hand(2))
			r.frame(11, hand(1))
			eq(r.logged("debug", "ownership floor"), 0)
		end)
	end)

end)

helpers.describe("gestures recognizer: late fingers and unjudged contacts", function()

	helpers.it("a refused late finger releases a block left by an earlier one", function()
		Rig.with({}, function(r)
			r.frame(10, hand(2))
			r.frame(10.015625, hand(3))
			r.frame(10.03125, hand(2))
			r.frame(10.046875, hand(2, 4))
			r.frame(10.0625, hand(3, 4))
			eq(r.engine.is_blocking_scroll(), false)
			r.frame(10.078125, hand(2, 4))
			r.frame(10.09375, hand(2, 4))
			eq(r.logged("debug", "returned to its accepted contact count"), 1)
		end)
	end)

	helpers.it("three contacts that are not one hand are not judged again while they stay", function()
		Rig.with({ ga = { tap_3 = "three" } }, function(r)
			local thumb = { touch(40, 50), touch(60, 50), touch(50, -10) }
			r.frame(10, thumb)
			r.frame(10.015625, thumb)
			eq(r.logged("debug", "finger geometry"), 0)
			r.lift(1 + 10)
			eq(r.logged("debug", "finger geometry"), 1)
			eq(r.logged("debug", "tap too slow"), 0, "exactly the budget")
		end)
	end)

end)
