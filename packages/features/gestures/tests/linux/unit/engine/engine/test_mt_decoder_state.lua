--- tests/unit/gestures/engine/engine/test_mt_decoder_state.lua

--- ==============================================================================
--- MODULE: Multitouch Decoder, What One Touch Leaves to the Next
--- DESCRIPTION:
--- Which events count as a frame, a finger or a touch, and what is forgotten or
--- kept between two touches: the contacts, the counts, the flags of a refused
--- or aborted gesture and the registers the kernel does not repeat.
--- ==============================================================================

local helpers = require("tests.helpers")
local Pad = require("tests.unit.gestures.engine.decoder_pad")

--- A one-finger swipe right of 15 mm from a single contact.
--- @param pad table
--- @param at number
--- @return table|nil
local function swipe_one(pad, at)
	pad.land(1, at)
	pad.move(1, at, 150, 0)
	return pad.lift(at)
end




-- =================================================================
-- =================================================================
-- ======= 1/ Keys, frames and touches =============================
-- =================================================================
-- =================================================================

helpers.describe("mt decoder: keys and frames", function()
	helpers.it("starts with no finger and no touch", function()
		local decoder = Pad.new().decoder
		helpers.assert_eq(decoder:fingers_down(), 0)
		helpers.assert_eq(decoder:peak_fingers(), 0)
		helpers.assert_eq(decoder:touching(), false)
		helpers.assert_nil(decoder:feed("not an event"))
	end)

	helpers.it("follows the finger key that is down and no other release", function()
		local pad = Pad.new()
		pad.key(Pad.TOOL[2], 1)
		helpers.assert_eq(pad.decoder:fingers_down(), 2)
		pad.key(Pad.TOOL[3], 0)
		pad.key(Pad.TOOL[2], 2)
		helpers.assert_eq(pad.decoder:fingers_down(), 2)
		pad.key(Pad.TOOL[2], 0)
		helpers.assert_eq(pad.decoder:fingers_down(), 0)
	end)

	helpers.it("takes only BTN_TOUCH for a touch", function()
		local pad = Pad.new()
		pad.key(0x110, 1)
		helpers.assert_eq(pad.decoder:touching(), false)
		pad.key(Pad.BTN_TOUCH, 1)
		helpers.assert_eq(pad.decoder:touching(), true)
		pad.key(0x110, 0)
		helpers.assert_eq(pad.decoder:touching(), true)
		pad.key(Pad.BTN_TOUCH, 0)
		helpers.assert_eq(pad.decoder:touching(), false)
	end)

	helpers.it("counts a frame at SYN_REPORT alone", function()
		local pad = Pad.new()
		pad.contact(0, 1000, 1000, 1)
		pad.key(Pad.BTN_TOUCH, 1)
		pad.count(2)
		pad.frame(1)
		pad.feed(Pad.EV_SYN, 2, 0)
		pad.feed(4, 0, 9)
		pad.feed(2, 0, 9)
		helpers.assert_eq(pad.decoder:peak_fingers(), 0, "one frame is not two")
		pad.frame(1)
		helpers.assert_eq(pad.decoder:peak_fingers(), 2)
	end)

	helpers.it("reads no major axis from another axis of the contact", function()
		local pad = Pad.new()
		for slot = 0, 2 do pad.contact(slot, 1000 + slot * 200, 1000, slot + 1, 8) end
		pad.abs(0x3a, 200)
		pad.key(Pad.BTN_TOUCH, 1)
		pad.count(3)
		pad.frame(1)
		pad.frame(1)
		helpers.assert_eq(pad.decoder:peak_fingers(), 3)
	end)

end)

helpers.describe("mt decoder: contacts of a touch", function()
	helpers.it("takes the first contact of a silent slot register as slot zero", function()
		local pad = Pad.new()
		pad.contact(nil, 1000, 1000, 1)
		pad.key(Pad.BTN_TOUCH, 1)
		pad.count(1)
		pad.frame(1)
		pad.frame(1)
		pad.contact(0, 1200, nil)
		pad.frame(1)
		helpers.assert_eq(pad.lift(1).direction, "right")
	end)

	helpers.it("counts a contact whose tracking id is zero", function()
		local pad = Pad.new()
		pad.contact(0, 1000, 1000, 0)
		pad.key(Pad.BTN_TOUCH, 1)
		pad.count(1)
		pad.frame(1)
		pad.frame(1)
		pad.contact(0, 1200, nil)
		pad.frame(1)
		helpers.assert_eq(pad.lift(1).direction, "right")
	end)
end)




-- =================================================================
-- =================================================================
-- ======= 2/ Between two touches ==================================
-- =================================================================
-- =================================================================

helpers.describe("mt decoder: from one touch to the next", function()
	helpers.it("drops the contacts of a touch that reported no lift", function()
		local pad = Pad.new()
		pad.land(2, 1)
		pad.lift(1)
		helpers.assert_eq(swipe_one(pad, 2).direction, "right", "the second contact must not hold the center back")
	end)

	helpers.it("forgets the finger count of a touch ended by BTN_TOUCH alone", function()
		local pad = Pad.new()
		pad.land(2, 1)
		pad.key(Pad.BTN_TOUCH, 0)
		helpers.assert_eq(pad.frame(1).fingers, 2)
		helpers.assert_eq(pad.decoder:fingers_down(), 0)
		helpers.assert_eq(pad.decoder:peak_fingers(), 0)
		pad.key(Pad.BTN_TOUCH, 1)
		pad.frame(2)
		pad.frame(2)
		pad.key(Pad.BTN_TOUCH, 0)
		helpers.assert_nil(pad.frame(2), "no finger key, no gesture")
	end)

	helpers.it("starts the next touch afresh after one with no finger count", function()
		local pad = Pad.new()
		pad.contact(0, 1000, 1000, 1)
		pad.key(Pad.BTN_TOUCH, 1)
		pad.frame(1)
		pad.key(Pad.BTN_TOUCH, 0)
		helpers.assert_nil(pad.frame(1))
		pad.contact(0, nil, nil, 2)
		pad.key(Pad.BTN_TOUCH, 1)
		pad.count(1)
		pad.frame(20)
		pad.frame(20)
		local tap = pad.lift(20)
		helpers.assert_eq(tap and tap.tap, true, "timed from its own landing, on the kernel's retained position")
	end)

end)

helpers.describe("mt decoder: after a reset, an abort or a clock jump", function()
	helpers.it("starts at slot zero again after a reset", function()
		local pad = Pad.new()
		pad.contact(1)
		pad.decoder:reset()
		pad.contact(nil, 1000, 1000, 1)
		pad.key(Pad.BTN_TOUCH, 1)
		pad.count(1)
		pad.frame(1)
		pad.frame(1)
		pad.contact(0, 1200, nil)
		pad.frame(1)
		helpers.assert_eq(pad.lift(1).direction, "right")
	end)

	helpers.it("completes nothing of a touch thrown away", function()
		local pad = Pad.new()
		pad.land(2, 1)
		pad.decoder:reset()
		helpers.assert_eq(pad.decoder:peak_fingers(), 0)
		helpers.assert_nil(pad.lift(1))
	end)

	helpers.it("judges the next gesture after an aborted one", function()
		local pad = Pad.new()
		pad.land(3, 1)
		pad.count(2)
		pad.move(3, 1, 0, 0)
		pad.move(3, 1, 150, 0)
		helpers.assert_nil(pad.lift(1))
		pad.land(3, 5)
		helpers.assert_eq(pad.lift(5).tap, true)
	end)

	helpers.it("does not judge the clock between two touches", function()
		local pad = Pad.new()
		pad.frame(100)
		pad.land(3, 90)
		helpers.assert_eq(pad.lift(90).tap, true)
	end)

	helpers.it("ignores a touch whose clock ran backwards, from its first frame on", function()
		local pad = Pad.new({ stable_frames = 1 })
		pad.contact(0, 1000, 1000, 1)
		pad.key(Pad.BTN_TOUCH, 1)
		pad.count(1)
		pad.frame(100)
		helpers.assert_nil(pad.lift(99.9))
		helpers.assert_eq(Pad.texts(pad.lines, "debug"), { "Gesture ignored: its frame clock moved backwards." })
	end)
end)

return true
