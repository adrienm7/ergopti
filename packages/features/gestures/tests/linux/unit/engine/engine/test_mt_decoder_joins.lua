--- tests/unit/gestures/engine/engine/test_mt_decoder_joins.lua

--- ==============================================================================
--- MODULE: Multitouch Decoder, a Third Finger Joining a Pair
--- DESCRIPTION:
--- When a further finger makes a pair a larger gesture, at each limit, and the
--- one log line that says which rule refused it: the frames held, the landing
--- window, the pair's scroll or the shape of the hand.
--- ==============================================================================

local helpers = require("tests.helpers")
local Pad = require("tests.unit.gestures.engine.decoder_pad")

--- A landed pair, stamped one second.
--- @param opts table|nil
--- @return table pad
local function pair(opts)
	local pad = Pad.new(opts)
	pad.land(2, 1)
	return pad
end

--- A third finger beside the pair, held for `frames` frames at `at`.
--- @param pad table
--- @param at number
--- @param frames number|nil
local function third(pad, at, frames)
	pad.contact(2, 1400, 1000, 12)
	pad.count(3)
	for _ = 1, frames or 2 do pad.frame(at) end
end

--- A thumb far below the pair.
--- @param pad table
--- @param at number
--- @param x number
--- @param id number|nil
local function thumb(pad, at, x, id)
	pad.contact(2, x, 1700, id or 12)
	pad.count(3)
	pad.frame(at)
	pad.frame(at)
end

--- @param pad table
--- @return table
local function debug_lines(pad)
	return Pad.texts(pad.lines, "debug")
end




-- =================================================================
-- =================================================================
-- ======= 1/ Frames held ==========================================
-- =================================================================
-- =================================================================

helpers.describe("mt decoder: a count held too briefly", function()
	helpers.it("says a third finger grazed the pad", function()
		local pad = pair()
		third(pad, 1, 1)
		pad.count(2)
		pad.frame(1)
		helpers.assert_eq(debug_lines(pad),
			{ "Three-finger candidate rejected by frames held: 2 -> 3 held 1 frame(s) < 2." })
		helpers.assert_eq(pad.lift(1).fingers, 2)
	end)

	helpers.it("says nothing of a count below the pair, of the pair again or of a single finger", function()
		local pad = pair()
		for _, fingers in ipairs({ 1, 2, 1, 2 }) do
			pad.count(fingers)
			pad.frame(1)
		end
		helpers.assert_eq(debug_lines(pad), {})
		local single = Pad.new()
		single.land(1, 1)
		single.count(2)
		single.frame(1)
		single.count(1)
		single.frame(1)
		helpers.assert_eq(debug_lines(single), {})
	end)

	helpers.it("says nothing of frames for a finger held long enough", function()
		local pad = pair({ landing_sec = 0.25 })
		third(pad, 2)
		pad.count(2)
		pad.frame(2)
		helpers.assert_eq(#debug_lines(pad), 1)
		helpers.assert_contains(debug_lines(pad)[1], "landing window")
	end)
end)




-- =================================================================
-- =================================================================
-- ======= 2/ Too late to join =====================================
-- =================================================================
-- =================================================================

helpers.describe("mt decoder: a finger that comes too late", function()
	helpers.it("joins at the last instant of the landing window", function()
		local pad = pair({ landing_sec = 0.25 })
		third(pad, 1.25, 1)
		pad.frame(1.25)
		helpers.assert_eq(pad.decoder:peak_fingers(), 3)
	end)

	helpers.it("says once that the landing window has passed", function()
		local pad = pair({ landing_sec = 0.75 })
		third(pad, 2.5, 4)
		helpers.assert_eq(debug_lines(pad), { "Three-finger candidate rejected by landing window: "
			.. "2 -> 3, 1500 ms since landing (max 750), travel 0.0 mm (max 10.0)." })
		helpers.assert_eq(pad.decoder:peak_fingers(), 2)
	end)

	helpers.it("says once that the pair scrolled, at exactly the scroll distance", function()
		local pad = pair({ landing_sec = 5 })
		pad.move(2, 1, 100, 0)
		third(pad, 1, 3)
		helpers.assert_eq(debug_lines(pad)[1]:match("^.-: 2 %-> 3"),
			"Three-finger candidate rejected by pair scroll: 2 -> 3")
		helpers.assert_contains(debug_lines(pad)[1], "travel 10.0 mm (max 10.0).")
		helpers.assert_eq(#debug_lines(pad), 1)
		helpers.assert_eq(pad.decoder:peak_fingers(), 2)
	end)

	helpers.it("says it again for the next touch", function()
		local pad = pair({ landing_sec = 0.25 })
		third(pad, 2)
		pad.lift(2)
		pad.land(2, 5)
		third(pad, 6)
		helpers.assert_eq(#debug_lines(pad), 2)
	end)
end)




-- =================================================================
-- =================================================================
-- ======= 3/ The shape of a hand ==================================
-- =================================================================
-- =================================================================

helpers.describe("mt decoder: a contact that is not a third finger", function()
	helpers.it("says once, for each touch, that a far thumb is refused", function()
		local pad = pair()
		thumb(pad, 1, 1100)
		pad.frame(1)
		helpers.assert_eq(#debug_lines(pad), 1)
		helpers.assert_contains(debug_lines(pad)[1], "Three-finger candidate rejected by finger geometry: far, ")
		helpers.assert_contains(debug_lines(pad)[1], "(2 -> 3).")
		helpers.assert_eq(pad.lift(1).fingers, 2)
		pad.land(2, 5)
		thumb(pad, 5, 1100)
		helpers.assert_eq(#debug_lines(pad), 2)
	end)

	helpers.it("judges a thumb whose tracking id is zero, beside a retired slot", function()
		local pad = Pad.new()
		pad.contact(4, 3000, 3000, -1)
		pad.contact(5)
		pad.abs(0x39, 99)
		pad.abs(0x39, -1)
		pad.land(2, 1)
		thumb(pad, 1, 1100, 0)
		helpers.assert_eq(pad.decoder:peak_fingers(), 2)
	end)

	helpers.it("leaves a contact with no position out of the shape", function()
		local pad = Pad.new()
		pad.contact(6, nil, nil, 60)
		pad.contact(7, 1, nil, 61)
		pad.land(2, 1)
		thumb(pad, 1, 1100)
		helpers.assert_eq(pad.decoder:peak_fingers(), 2)
	end)

	helpers.it("judges the shape of exactly three fingers", function()
		local pad = Pad.new()
		pad.contact(0, 1000, 1000, 1)
		pad.contact(1, 1200, 1000, 2)
		pad.contact(2, 1100, 1700, 3)
		pad.key(Pad.BTN_TOUCH, 1)
		pad.count(4)
		pad.frame(1)
		pad.frame(1)
		helpers.assert_eq(pad.decoder:peak_fingers(), 4)
	end)

	helpers.it("keeps the pair's travel beside a refused thumb, so a scroll is no tap", function()
		for _, case in ipairs({ { 150, 0, "right" }, { 0, 150, "down" } }) do
			local pad = pair()
			thumb(pad, 1, 1100)
			pad.move(2, 1, case[1], case[2])
			pad.contact(2, 1100 + case[1], 1700 + case[2])
			pad.frame(1)
			local out = pad.lift(1)
			helpers.assert_eq(out.direction, case[3])
			helpers.assert_eq(out.fingers, 2)
		end
	end)

	helpers.it("keeps the travel of one finger beside two refused contacts", function()
		local pad = Pad.new()
		pad.land(1, 1)
		pad.contact(1, 1200, 1000, 11)
		thumb(pad, 1, 1100)
		pad.contact(0, 1450, 1000)
		pad.frame(1)
		helpers.assert_eq(pad.lift(1).direction, "right")
	end)

	helpers.it("measures each landing of a thumb on its own", function()
		local pad = pair()
		thumb(pad, 1, 200)
		pad.contact(2, nil, nil, -1)
		pad.count(2)
		pad.frame(1)
		thumb(pad, 1, 2200, 13)
		local out = pad.lift(1)
		helpers.assert_eq(out.tap, true, "the two places of the thumb are no travel")
	end)
end)




-- =================================================================
-- =================================================================
-- ======= 4/ Fingers lifting and returning ========================
-- =================================================================
-- =================================================================

helpers.describe("mt decoder: fingers lifting and returning", function()
	helpers.it("counts no motion made while a finger of the pair was up", function()
		local pad = pair()
		pad.count(1)
		pad.contact(1, nil, nil, -1)
		pad.contact(0, 1000, 1000)
		pad.frame(1)
		pad.contact(0, 1400, 1000)
		pad.frame(1)
		pad.contact(1, 1600, 1000, 14)
		pad.count(2)
		pad.frame(1)
		pad.frame(1)
		helpers.assert_eq(pad.lift(1).tap, true)
	end)

	helpers.it("calls a pair scrolling on from three fingers a scroll at exactly its distance", function()
		local pad = Pad.new()
		pad.land(3, 1)
		pad.count(2)
		pad.move(3, 1, 0, 0)
		pad.move(3, 1, 100, 0)
		helpers.assert_nil(pad.lift(1))
		helpers.assert_eq(debug_lines(pad), { "3-finger gesture continued as a scrolling pair; ignored." })
	end)

	helpers.it("measures each drop to a pair on its own", function()
		local pad = Pad.new()
		pad.land(3, 1)
		for _, offset in ipairs({ 0, 60 }) do
			pad.count(2)
			pad.move(3, 1, offset, 0)
			pad.move(3, 1, offset + 60, 0)
			pad.count(3)
			pad.move(3, 1, offset + 60, 0)
		end
		local out = pad.lift(1)
		helpers.assert_eq(out and out.fingers, 3)
	end)
end)

return true
