--- tests/unit/gestures/engine/engine/test_mt_decoder_timing.lua

--- ==============================================================================
--- MODULE: Multitouch Decoder, Time Limits and the Live Swipe
--- DESCRIPTION:
--- The longest tap, the guard after a two-finger scroll, the dominant direction
--- of a diagonal, and what an incremental slot reads while the fingers move.
--- ==============================================================================

local helpers = require("tests.helpers")
local Pad = require("tests.unit.gestures.engine.decoder_pad")

--- A pad whose two-finger scroll ended at two seconds.
--- @param guard number Seconds.
--- @return table pad
local function scrolled(guard)
	local pad = Pad.new({ scroll_guard_sec = guard })
	pad.land(2, 1)
	pad.move(2, 1, 0, 150)
	helpers.assert_eq(pad.lift(2).direction, "down")
	return pad
end




-- =================================================================
-- =================================================================
-- ======= 1/ Taps and directions ==================================
-- =================================================================
-- =================================================================

helpers.describe("mt decoder: taps and directions", function()
	helpers.it("taps at exactly the longest tap", function()
		local pad = Pad.new({ tap_max_sec = 0.5 })
		pad.land(3, 1)
		helpers.assert_eq(pad.lift(1.5).tap, true)
	end)

	helpers.it("names the dominant direction of a diagonal and of no straight swipe", function()
		local pad = Pad.new()
		pad.land(3, 1)
		pad.move(3, 1, 200, -150)
		local out = pad.lift(1)
		helpers.assert_eq(out.direction, "right_up")
		helpers.assert_eq(out.dominant, "right")
		pad.land(3, 2)
		pad.move(3, 2, 200, 0)
		out = pad.lift(2)
		helpers.assert_eq(out.direction, "right")
		helpers.assert_nil(out.dominant)
	end)
end)




-- =================================================================
-- =================================================================
-- ======= 2/ After a scroll =======================================
-- =================================================================
-- =================================================================

helpers.describe("mt decoder: fingers stopping a scroll", function()
	helpers.it("says how long after the scroll they landed", function()
		local pad = scrolled(1.5)
		pad.land(3, 2.75)
		helpers.assert_nil(pad.lift(2.75))
		helpers.assert_eq(Pad.texts(pad.lines, "debug"), { "Three-finger candidate rejected by scroll guard: "
			.. "3 fingers 750 ms after a two-finger scroll < 1500 ms." })
	end)

	helpers.it("lets three fingers through once the guard has just passed", function()
		local pad = scrolled(0.25)
		pad.land(3, 2.25)
		helpers.assert_eq(pad.lift(2.25).fingers, 3)
	end)

	helpers.it("guards a touch stamped at the very instant the scroll ended", function()
		local pad = scrolled(0.25)
		pad.land(3, 2)
		helpers.assert_nil(pad.lift(2))
	end)

	helpers.it("guards after a three-finger gesture that scrolled on", function()
		local pad = Pad.new({ scroll_guard_sec = 0.25 })
		pad.land(3, 1)
		pad.count(2)
		pad.move(3, 1, 0, 0)
		pad.move(3, 1, 150, 0)
		helpers.assert_nil(pad.lift(2))
		pad.land(3, 2.125)
		helpers.assert_nil(pad.lift(2.125))
	end)
end)




-- =================================================================
-- =================================================================
-- ======= 3/ The swipe in progress ================================
-- =================================================================
-- =================================================================

--- @param pad table
--- @return table|nil
local function live(pad) return pad.decoder:live() end

helpers.describe("mt decoder: the swipe in progress", function()
	helpers.it("gives the travel of two or three held fingers", function()
		for _, fingers in ipairs({ 2, 3 }) do
			local pad = Pad.new()
			pad.land(fingers, 1)
			pad.move(fingers, 1, 70, -30)
			helpers.assert_eq(live(pad), { fingers = fingers, dx = 70, dy = -30 })
		end
	end)

	helpers.it("has none for one finger, no touch or a changing count", function()
		local one = Pad.new()
		one.land(1, 1)
		helpers.assert_nil(live(one))
		local pad = Pad.new()
		pad.land(3, 1)
		pad.count(2)
		helpers.assert_nil(live(pad))
		pad.count(3)
		pad.key(Pad.BTN_TOUCH, 0)
		helpers.assert_nil(live(pad))
	end)

	helpers.it("has none once the pair scrolled on or the clock ran backwards", function()
		local pad = Pad.new()
		pad.land(3, 1)
		pad.count(2)
		pad.move(3, 1, 0, 0)
		pad.move(3, 1, 150, 0)
		pad.count(3)
		pad.frame(1)
		helpers.assert_nil(live(pad))
		local clock = Pad.new()
		clock.land(2, 100)
		clock.frame(99)
		helpers.assert_nil(live(clock))
	end)

	helpers.it("holds three fingers landing to stop a scroll, not a pair or a later hand", function()
		local pad = scrolled(0.25)
		pad.land(3, 2.125)
		helpers.assert_nil(live(pad))
		local later = scrolled(0.25)
		later.land(3, 2.25)
		helpers.assert_eq(live(later).fingers, 3)
		local again = scrolled(0.25)
		again.land(2, 2.125)
		helpers.assert_eq(live(again).fingers, 2)
	end)
end)

return true
