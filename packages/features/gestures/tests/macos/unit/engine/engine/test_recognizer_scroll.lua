--- tests/unit/gestures/engine/engine/test_recognizer_scroll.lua

--- ==============================================================================
--- MODULE: Gesture Recognizer — Native Scrolling Against Gestures
--- DESCRIPTION:
--- When two fingers belong to macOS scrolling (lock, travel, landing window,
--- scroll phases), the guard that follows a scroll, and what the scroll-blocker
--- tap swallows and records.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.gestures.recognizer_rig")

local hand = Rig.hand
local eq = helpers.assert_eq

local GUARD = Rig.SEC.scroll_momentum_guard_ms
local LANDING = Rig.SEC.multi_finger_landing_ms
local TAPS = { tap_2 = "two", tap_3 = "three" }

local function with(options, scenario)
	options.ga = options.ga or TAPS
	Rig.with(options, scenario)
end

--- Builds a scrollWheel event carrying a scroll and a momentum phase.
local function event(scroll, momentum, owned)
	return { owned = owned, getProperty = function(_, property)
		local names = _G.hs.eventtap.event.properties
		if property == names.scrollWheelEventScrollPhase then return scroll or 0 end
		if property == names.scrollWheelEventMomentumPhase then return momentum or 0 end
		return 0
	end }
end

--- Delivers one event to the scroll-blocker at a time and returns its verdict.
local function deliver(r, time, scroll, momentum, owned)
	r.now = time
	return r.tap.callback(event(scroll, momentum, owned))
end

--- Plays a three-finger tap at a time; true when nothing fired.
local function withheld(r, time)
	local before = #r.fired
	r.frame(time, hand(3))
	r.lift(time + 0.015625)
	return #r.fired == before
end

local function rejected(r, gate, rest)
	return r.logged("debug", "Three-finger candidate rejected by " .. gate .. ": " .. rest)
end

helpers.describe("gestures recognizer: a pair that already scrolls", function()

	helpers.it("a locked pair refuses a third finger, said once", function()
		with({}, function(r)
			r.frame(10, hand(2))
			r.frame(10.015625, hand(2, 4))
			r.frame(10.03125, hand(3, 4))
			r.frame(10.046875, hand(3, 4))
			eq(rejected(r, "pair scroll", "direction horiz locked, travel 4.00 (2 -> 3)."), 1)
			eq(r.engine.is_blocking_scroll(), false)
			eq(r.logged("debug", "returned to its accepted contact count"), 0)
			r.frame(10.0625, hand(2, 4))
			eq(r.logged("debug", "Locked 2-finger scroll returned to its accepted contact count."), 1)
		end)
	end)

	helpers.it("three millimeters of travel without a lock are a scroll", function()
		with({}, function(r)
			r.frame(10, hand(2))
			r.frame(10.015625, hand(2, -1.5, -1.5))
			r.frame(10.03125, hand(3, -1.5, -1.5))
			eq(rejected(r, "pair scroll", "travel 3.00 >= 3.00 (2 -> 3)."), 1)
		end)
		with({}, function(r)
			r.frame(10, hand(2))
			r.frame(10.015625, hand(2, 1.5, 1.25))
			r.frame(10.03125, hand(3, 1.5, 1.25))
			eq(r.logged("debug", "awaiting confirmation: 2 → 3."), 1)
		end)
	end)

	helpers.it("a pair that moved is never refused to itself", function()
		with({ ga = { swipe_2_right_down = "a" } }, function(r)
			r.frame(10, hand(2))
			r.frame(10.015625, hand(2, 6, 6))
			r.frame(10.03125, hand(2, 8, 8))
			eq(r.logged("debug", "rejected by"), 0)
			r.lift(10.046875)
			eq(r.actions_fired(), "a")
		end)
	end)

	helpers.it("a third finger lands within the window, not after it", function()
		with({}, function(r)
			r.frame(10, hand(2))
			r.frame(10 + LANDING, hand(3))
			eq(r.logged("debug", "awaiting confirmation: 2 → 3."), 1)
			-- A count pending since the window keeps its chance after it.
			r.frame(10.40625 + 1 / 64, hand(3))
			eq(r.logged("info", "Confirmed multi-finger join: 2 → 3"), 1)
		end)
		with({}, function(r)
			r.frame(10, hand(2))
			r.frame(10.40649, hand(3))
			eq(rejected(r, "landing window", "406 ms since the pair landed > 375 ms (2 -> 3)."), 1)
		end)
	end)

end)

helpers.describe("gestures recognizer: what keeps or refuses a late finger", function()

	helpers.it("a second reason for the same refusal is not logged again", function()
		with({}, function(r)
			r.frame(10, hand(2))
			r.frame(10.5, hand(3))
			deliver(r, 10.5, 1)
			r.frame(10.515625, hand(3))
			eq(r.logged("debug", "rejected by landing window"), 1)
			eq(r.logged("debug", "rejected by pair scroll"), 0)
		end)
	end)

	for _, phase in ipairs({ 1, 2 }) do
		helpers.it("scroll phase " .. phase .. " reported for the pair refuses the third finger", function()
			with({}, function(r)
				r.frame(10, hand(2))
				deliver(r, 10, phase)
				r.frame(10.015625, hand(3))
				eq(rejected(r, "pair scroll", "macOS reported a scroll phase for the pair (2 -> 3)."), 1)
			end)
		end)
	end

	for label, case in pairs({
		["a phase from before the pair landed"] = { 9.984375, 1 },
		["an ended scroll phase"] = { 10, 4 },
	}) do
		helpers.it(label .. " leaves the pair free", function()
			with({}, function(r)
				deliver(r, case[1], case[2])
				r.frame(10, hand(2))
				if case[1] == 10 then deliver(r, 10, case[2]) end
				r.frame(10.015625, hand(3))
				eq(r.logged("debug", "awaiting confirmation: 2 → 3."), 1)
			end)
		end)
	end

end)

helpers.describe("gestures recognizer: the guard after a scroll", function()

	for _, phase in ipairs({ 1, 2 }) do
		helpers.it("momentum phase " .. phase .. " refuses a gesture until the guard passed", function()
			with({ ga = { tap_3 = "three", swipe_3_right = "a" } }, function(r)
				eq(deliver(r, 10, 0, phase), false, "a scroll with no gesture passes")
				r.frame(10.17047, hand(3))
				r.frame(10.25, hand(3, 10))
				r.lift(10.265625)
				eq(#r.fired, 0)
				eq(rejected(r, "scroll guard", "170 ms since the last scroll < 187 ms (3-finger swipe_3_right)."), 1)
			end)
		end)
	end

	helpers.it("the guard ends exactly at its delay, and an ended momentum arms nothing", function()
		with({}, function(r)
			deliver(r, 10, 0, 1)
			eq(withheld(r, 10 + GUARD), false)
			deliver(r, 11, 0, 3)
			eq(withheld(r, 11.015625), false)
		end)
	end)

	helpers.it("names the tap it withheld", function()
		with({}, function(r)
			deliver(r, 10, 0, 1)
			eq(withheld(r, 10.0625), true)
			eq(rejected(r, "scroll guard", "62 ms since the last scroll < 187 ms (3-finger tap_3)."), 1)
		end)
	end)

	helpers.it("never withholds a two-finger action", function()
		with({}, function(r)
			deliver(r, 10, 0, 1)
			r.frame(10.0625, hand(2))
			r.lift(10.078125)
			eq(r.actions_fired(), "two")
		end)
	end)

	helpers.it("is armed by lifting a pair that locked a direction", function()
		with({}, function(r)
			r.frame(10, hand(2))
			r.frame(10.015625, hand(2, 4))
			r.lift(10.03125)
			eq(withheld(r, 10.0625), true)
		end)
	end)

	helpers.it("is not armed by a still pair or a three-finger swipe", function()
		with({}, function(r)
			r.frame(10, hand(2))
			r.lift(10.03125)
			eq(withheld(r, 10.046875), false)
			r.frame(10.125, hand(3))
			r.frame(10.140625, hand(3, 10))
			r.lift(10.15625)
			eq(withheld(r, 10.1875), false)
		end)
	end)

end)

helpers.describe("gestures recognizer: what the scroll blocker swallows", function()

	helpers.it("swallows the fingers' scroll during a gesture and no scroll of its own", function()
		with({}, function(r)
			eq(deliver(r, 9, 1), false)
			r.frame(10, hand(3))
			eq(deliver(r, 10, 1), true)
			eq(deliver(r, 10, 1, 0, true), false)
			eq(r.tap.callback({ owned = false }), true, "an event with no properties is still swallowed")
		end)
	end)

	for _, phase in ipairs({ 1, 2 }) do
		helpers.it("momentum after swallowed phase " .. phase .. " belongs to the gesture", function()
			with({}, function(r)
				r.frame(10, hand(3))
				eq(deliver(r, 10, phase), true)
				r.lift(10.015625)
				eq(deliver(r, 10.03125, 0, 1), false)
				eq(withheld(r, 10.0625), false)
				deliver(r, 11, 1)
				deliver(r, 11.015625, 0, 1)
				eq(withheld(r, 11.0625), true, "a native scroll phase ends the exemption")
			end)
		end)
	end

	helpers.it("a swallowed ending phase does not exempt the next momentum", function()
		with({}, function(r)
			r.frame(10, hand(3))
			deliver(r, 10, 4)
			r.lift(10.015625)
			deliver(r, 10.03125, 0, 1)
			eq(withheld(r, 10.0625), true)
		end)
	end)

	helpers.it("ignores what is not an event", function()
		with({}, function(r)
			eq(r.tap.callback(nil), false)
			eq(r.tap.callback(7), false)
			eq(r.tap.callback({}), false)
			eq(withheld(r, 10), false)
		end)
	end)

end)

helpers.describe("gestures recognizer: what a restart forgets", function()

	helpers.it("a tap replaced by a restart neither swallows nor records", function()
		with({}, function(r)
			local old = r.tap
			r.engine.stop()
			r.engine.init(r.state, r.actions)
			r.frame(10, hand(3))
			eq(old.callback(event(1)), false)
			r.lift(10.015625)
			r.now = 10.03125
			eq(old.callback(event(0, 1)), false)
			eq(withheld(r, 10.0625), false)
		end)
	end)

	helpers.it("stop forgets the last scroll, its swallowed state and the pair's phase", function()
		with({}, function(r)
			deliver(r, 10, 0, 1)
			r.engine.stop()
			r.engine.init(r.state, r.actions)
			eq(withheld(r, 10.0625), false)
			r.frame(10.125, hand(3))
			deliver(r, 10.125, 1)
			r.engine.stop()
			r.engine.init(r.state, r.actions)
			deliver(r, 10.25, 0, 1)
			eq(withheld(r, 10.3125), true, "the momentum arrives with nothing swallowed")
			deliver(r, 11, 1)
			r.engine.stop()
			r.engine.init(r.state, r.actions)
			r.frame(11, hand(2))
			r.frame(11.015625, hand(3))
			eq(r.logged("debug", "rejected by pair scroll"), 0)
		end)
	end)

	helpers.it("stop forgets the device clock anchor", function()
		with({}, function(r)
			r.frame(10, hand(3), 10)
			r.engine.stop()
			r.engine.init(r.state, r.actions)
			r.frame(20, hand(3), 19.5)
			eq(r.logged("info", "ts=20.000"), 1)
		end)
	end)

	helpers.it("times a frame at its capture, not at its delivery", function()
		with({}, function(r)
			r.frame(10, hand(2), 10)
			r.frame(10.5, hand(3), 10.015625)
			eq(r.logged("debug", "awaiting confirmation: 2 → 3."), 1)
		end)
	end)

end)
