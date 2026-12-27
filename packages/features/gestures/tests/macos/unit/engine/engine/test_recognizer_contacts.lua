--- tests/unit/gestures/engine/engine/test_recognizer_contacts.lua

--- ==============================================================================
--- MODULE: Gesture Recognizer — Which Contacts Make The Gesture
--- DESCRIPTION:
--- Positions that cannot be read, a click-drag, a third contact that cannot be
--- the same hand, contacts that do not travel together, and the centroid jump
--- absorbed when the count changes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.gestures.recognizer_rig")

local hand, touch = Rig.hand, Rig.touch
local eq = helpers.assert_eq

local ALL = { tap_2 = "two", tap_3 = "three", tap_4 = "four" }

local function with(options, scenario)
	options.ga = options.ga or ALL
	Rig.with(options, scenario)
end

helpers.describe("gestures recognizer: unreadable positions", function()

	helpers.it("quarantines the sequence until the fingers leave", function()
		with({}, function(r)
			r.frame(10, hand(3))
			r.frame(10.015625, { touch(40, 50), touch(0 / 0, 50), touch(60, 50) })
			eq(r.engine.is_blocking_scroll(), false)
			r.frame(10.03125, hand(3))
			r.lift(10.046875)
			eq(#r.fired, 0)
			r.frame(11, hand(3))
			r.lift(11.015625)
			eq(r.actions_fired(), "three")
		end)
	end)

	helpers.it("does not judge a lone finger", function()
		with({}, function(r)
			r.frame(10, hand(3))
			r.frame(10.015625, { touch(0 / 0, 50) })
			r.lift(10.03125)
			eq(r.actions_fired(), "three")
		end)
	end)

end)

helpers.describe("gestures recognizer: a click-drag", function()

	helpers.it("is never a gesture, from the button down to the last lift", function()
		with({}, function(r)
			r.button_down = true
			r.frame(10, hand(2))
			r.button_down = false
			r.frame(10.015625, hand(3))
			r.frame(10.03125, hand(1))
			eq(r.logged("debug", "A mouse button is down — 2 contact(s) are a click-drag, not a gesture."), 1)
			eq(r.logged("debug", "A mouse button is down"), 1)
			eq(r.logged("info", "GESTURE START"), 0)
			r.lift(10.046875)
			eq(#r.fired, 0)
			r.frame(11, hand(3))
			r.lift(11.015625)
			eq(r.actions_fired(), "three")
		end)
	end)

	helpers.it("cancels a gesture already under way, seen on a single contact", function()
		with({}, function(r)
			r.frame(10, hand(3))
			r.button_down = true
			r.frame(10.015625, hand(1))
			eq(r.engine.is_blocking_scroll(), false)
			r.lift(10.03125)
			eq(#r.fired, 0)
			eq(r.logged("info", "commitGesture"), 0)
		end)
	end)

	helpers.it("releases the scroll block as soon as the button goes down", function()
		with({}, function(r)
			r.frame(10, hand(3))
			r.button_down = true
			r.frame(10.015625, hand(3))
			eq(r.engine.is_blocking_scroll(), false)
		end)
	end)

	helpers.it("reads no button for a lone finger with no gesture or for a lift", function()
		with({}, function(r)
			r.button_down = true
			r.frame(10, hand(1))
			r.lift(10.015625)
			eq(r.button_reads, 0)
			eq(r.logged("debug", "A mouse button"), 0)
		end)
	end)

end)

helpers.describe("gestures recognizer: a third contact that is not the same hand", function()

	local function far() return { touch(40, 50), touch(50, 50), touch(120, 50, 3) } end

	helpers.it("never joins a pair, said once with its measures", function()
		with({}, function(r)
			r.frame(10, hand(2))
			r.frame(10.015625, far())
			r.frame(10.125, far())
			eq(r.logged("debug", "Three-finger candidate rejected by finger geometry: far, contact 3 is 70.0 mm "
				.. "from the nearest (max 35) (2 -> 3), contacts (40.0, 50.0 major ?) (50.0, 50.0 major ?) "
				.. "(120.0, 50.0 major 3.00)."), 1)
			eq(r.logged("debug", "awaiting confirmation"), 0)
		end)
	end)

	helpers.it("drops the count that was pending", function()
		with({}, function(r)
			r.frame(10, hand(2))
			r.frame(10.015625, hand(3))
			-- The far thumb keeps the centroid of the hand it replaces.
			r.frame(10.03125, { touch(20, 50), touch(30, 50), touch(100, 50) })
			r.frame(10.25, hand(3))
			eq(r.logged("info", "Confirmed multi-finger join"), 0)
			eq(r.logged("debug", "awaiting confirmation: 2 → 3."), 2)
		end)
	end)

	helpers.it("ends a pending lift", function()
		with({}, function(r)
			r.frame(10, hand(2))
			r.frame(10.015625, hand(1))
			r.frame(10.03125, far())
			r.frame(10.046875, { touch(40, 56), touch(50, 56) })
			r.lift(10.0625)
			eq(r.logged("debug", "flickering recovered"), 0)
		end)
	end)

end)

helpers.describe("gestures recognizer: contacts that must travel together", function()

	local SWIPE = { swipe_3_right = "a", swipe_3_down = "d" }

	--- Three contacts where the last one stays put.
	local function scrolling_beside_thumb(dx, dy)
		return { touch(40 + dx, 50 + dy), touch(50 + dx, 50 + dy), touch(60, 50) }
	end

	for axis, case in pairs({ horiz = { 6, 0, "swipe_3_right" }, vert = { 0, 6, "swipe_3_down" } }) do
		helpers.it("refuses a " .. axis .. " swipe one contact did not follow", function()
			with({ ga = SWIPE }, function(r)
				r.frame(10, hand(3))
				r.frame(10.125, scrolling_beside_thumb(case[1], case[2]))
				r.lift(10.140625)
				eq(#r.fired, 0)
				eq(r.logged("debug", "Three-finger candidate rejected by cohesion: least contact share 0.00 < 0.30 "
					.. "since promotion (3-finger " .. case[3] .. ")."), 1)
			end)
		end)
	end

	helpers.it("lets a diagonal through", function()
		with({ ga = { swipe_3_right_down = "a" } }, function(r)
			r.frame(10, hand(3))
			r.frame(10.125, scrolling_beside_thumb(6, 6))
			eq(r.actions_fired(), "a")
		end)
	end)

	helpers.it("keeps a swipe that traveled together once, even if a finger then stops", function()
		with({ ga = { swipe_3_horiz = "a" } }, function(r)
			r.frame(10, hand(3))
			r.frame(10.125, hand(3, 6))
			r.frame(11, scrolling_beside_thumb(-9, 0))
			eq(r.actions_fired(), "a,a")
		end)
	end)

	helpers.it("judges the contacts again after a finger joins", function()
		with({ ga = { swipe_3_right = "a", swipe_4_right = "b" }, modes = { swipe_4_right = "incremental" } },
			function(r)
				r.frame(10, hand(3))
				r.frame(10.125, hand(3, 6))
				for _, time in ipairs({ 10.140625, 10.171875, 10.203125, 10.265625 }) do r.frame(time, hand(4, 6)) end
				local parked = hand(4, 12)
				parked[4] = hand(4, 6)[4]
				r.frame(10.375, parked)
				eq(r.actions_fired(), "a")
				eq(r.logged("debug", "rejected by cohesion"), 1)
			end)
	end)

	helpers.it("waits in silence while the fingers have not traveled", function()
		with({ ga = { swipe_3_right = "a" } }, function(r)
			r.frame(10, hand(2))
			r.frame(10.015625, hand(3))
			r.frame(10.046875, hand(3, 0))
			eq(r.logged("debug", "rejected by cohesion"), 0)
		end)
	end)

	helpers.it("keeps the confirmed contacts while a higher count is unconfirmed", function()
		with({ ga = { swipe_3_right = "a", tap_5 = "five" } }, function(r)
			r.frame(10, hand(3))
			r.frame(10.015625, hand(3, 10))
			r.frame(10.03125, hand(5, 10))
			r.lift(10.046875)
			eq(r.actions_fired(), "a")
		end)
	end)

end)

helpers.describe("gestures recognizer: the centroid jump of a count change", function()

	helpers.it("is not travel, on either axis", function()
		with({}, function(r)
			r.frame(10, hand(3))
			local four = hand(3)
			four[4] = touch(200, 90)
			r.frame(10.015625, four)
			eq(r.logged("debug", "Centroid jump compensated: n 3 -> 4 (jump: 37.5, 10.0)."), 1)
			r.lift(10.03125)
			eq(r.actions_fired(), "four")
			eq(r.logged("debug", "dx=0.00 dy=0.00"), 1)
		end)
	end)

	helpers.it("moves the end too while a lift is pending", function()
		with({}, function(r)
			local four = hand(3)
			four[4] = touch(200, 90)
			r.frame(10, four)
			r.frame(10.015625, hand(3))
			r.lift(10.03125)
			eq(r.actions_fired(), "four")
			eq(r.logged("debug", "dx=0.00 dy=0.00"), 1)
		end)
	end)

end)
