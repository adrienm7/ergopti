--- tests/unit/gestures/engine/engine/test_tap_detector_keys.lua

--- ==============================================================================
--- MODULE: Touchpad Tap Detection, Keys and Losses
--- DESCRIPTION:
--- The kernel's finger-count keys, the pad's buttons, which events close a
--- frame, what a lost packet or a reset forgets and the button a tap clicks.
--- ==============================================================================

local helpers = require("tests.helpers")

local Detector = helpers.load_module("gestures.engine.tap_detector")
local TapPad = require("tests.unit.gestures.engine.tap_pad")

local EV_SYN = 0
local SYN_REPORT, SYN_MT_REPORT, SYN_DROPPED = 0, 2, 3
local SLOT, TRACKING = 0x2f, 0x39
local BTN_TOUCH = 0x14a
local TOOL = { [1] = 0x145, [2] = 0x14d, [3] = 0x14e, [4] = 0x14f, [5] = 0x148 }
local pad = TapPad.new




-- =================================================================
-- =================================================================
-- ======= 1/ Finger keys and buttons ==============================
-- =================================================================
-- =================================================================

--- A touch of one positioned contact whose count the finger key states.
--- @param tool number Finger count of the key.
--- @return number|nil taps
local function keyed(tool)
	local p = pad()
	p.key(TOOL[1], 0)
	p.land(0, 7, 100, 100)
	p.key(TOOL[tool], 1)
	p.frame(0)
	p.lift({ 0 }, tool)
	return p.frame(20)
end

helpers.describe("tap detector: the kernel's finger keys and buttons", function()
	helpers.it("counts the fingers the pad cannot position, and refuses four or five", function()
		helpers.assert_eq(keyed(2), 2)
		helpers.assert_eq(keyed(3), 3)
		helpers.assert_nil(keyed(4))
		helpers.assert_nil(keyed(5))
	end)

	helpers.it("keeps the new count when the previous finger key is released after it", function()
		local p = pad()
		p.one()
		p.key(TOOL[2], 1)
		p.key(TOOL[1], 0)
		p.frame(10)
		p.lift({ 0 }, 2)
		helpers.assert_eq(p.frame(20), 2)
	end)

	helpers.it("keeps four fingers down when the kernel releases the five-finger key after them", function()
		local p = pad()
		p.key(TOOL[5], 1)
		p.frame(0)
		p.key(TOOL[4], 1)
		p.key(TOOL[5], 0)
		p.frame(10)
		helpers.assert_eq(p.detector.touching(), true)
	end)

	helpers.it("ends a touch on the release of its finger key alone", function()
		local p = pad()
		p.key(TOOL[2], 1)
		p.frame(0)
		p.key(TOOL[2], 0)
		helpers.assert_eq(p.frame(20), 2)
	end)

	helpers.it("ends a touch on the release of BTN_TOUCH alone", function()
		local p = pad()
		p.key(TOOL[2], 1)
		p.frame(0)
		p.key(BTN_TOUCH, 0)
		helpers.assert_eq(p.frame(20), 2)
	end)

	helpers.it("keeps the finger count through other keys going up or down", function()
		local p = pad()
		p.key(TOOL[2], 1)
		p.frame(0)
		p.key(0x110, 0)
		p.key(BTN_TOUCH, 1)
		p.key(30, 0)
		helpers.assert_nil(p.frame(10), "the fingers are still down")
		p.key(TOOL[2], 0)
		helpers.assert_eq(p.frame(20), 2)
	end)

end)

helpers.describe("tap detector: buttons and what counts as a touch", function()
	helpers.it("kills the tap on a press of a pad button and on no other key", function()
		for _, case in ipairs({ { 0x10f, 1 }, { 0x110, false }, { 0x117, false }, { 0x118, 1 }, { 30, 1 } }) do
			local p = pad()
			p.one()
			p.key(case[1], 1)
			p.frame(10)
			p.lift({ 0 }, 1)
			helpers.assert_eq(p.frame(20) or false, case[2], "key " .. case[1])
		end
		local released = pad()
		released.one()
		released.key(0x110, 0)
		released.lift({ 0 }, 1)
		helpers.assert_eq(released.frame(20), 1, "a release presses nothing")
	end)

	helpers.it("is no touch when a finger key is only seen being released", function()
		local p = pad()
		p.key(TOOL[2], 0)
		p.frame(0)
		helpers.assert_eq(p.detector.touching(), false)
		helpers.assert_eq(p.detector.is_touchpad(), true)
	end)

	helpers.it("says whether the source is a touchpad and whether a finger is down", function()
		local p = pad()
		helpers.assert_eq(p.detector.is_touchpad(), false)
		helpers.assert_eq(p.detector.touching(), false)
		p.one()
		helpers.assert_eq(p.detector.is_touchpad(), true)
		helpers.assert_eq(p.detector.touching(), true)
		p.lift({ 0 }, 1)
		p.frame(20)
		helpers.assert_eq(p.detector.touching(), false)
	end)
end)




-- =================================================================
-- =================================================================
-- ======= 2/ Frames, losses and resets ============================
-- =================================================================
-- =================================================================

helpers.describe("tap detector: frames, losses and resets", function()
	helpers.it("closes a frame on SYN_REPORT alone", function()
		local p = pad()
		p.key(TOOL[1], 1)
		p.frame(0)
		p.key(TOOL[1], 0)
		helpers.assert_nil(p.detector.feed({ type = EV_SYN, code = SYN_MT_REPORT, value = 0 }))
		helpers.assert_nil(p.detector.feed({ type = 2, code = 0, value = 1 }))
		helpers.assert_eq(p.frame(20), 1)
	end)

	helpers.it("requires the kernel's time on a touchpad frame", function()
		for _, stamp in ipairs({ false, 0, -5 }) do
			local p = pad()
			p.key(TOOL[1], 1)
			local ok, detail = pcall(p.detector.feed,
				{ type = EV_SYN, code = SYN_REPORT, value = 0, timestamp_us = stamp or nil })
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(detail), "a touchpad frame needs its kernel time")
		end
		local p = pad()
		p.key(TOOL[1], 1)
		helpers.assert_nil(p.detector.feed({ type = EV_SYN, code = SYN_REPORT, value = 0, timestamp_us = 1 }))
		helpers.assert_eq(p.detector.touching(), true)
	end)

	helpers.it("ignores every event of the packet a SYN_DROPPED lost", function()
		local p = pad()
		p.key(TOOL[1], 1)
		p.key(TOOL[1], 0)
		p.detector.feed({ type = EV_SYN, code = SYN_DROPPED, value = 0 })
		p.abs(SLOT, 0)
		p.detector.feed({ type = EV_SYN, code = SYN_MT_REPORT, value = 0 })
		p.land(nil, 7, 100, 100)
		p.key(TOOL[1], 1)
		helpers.assert_nil(p.frame(0), "the report that ends the lost packet")
		p.lift({ 0 }, 1)
		helpers.assert_nil(p.frame(20))
	end)

	helpers.it("forgets the touch, the contacts and the count a lost packet held", function()
		local p = pad()
		for slot = 0, 1 do p.land(slot, slot + 1, 100 + slot * 200, 100) end
		p.key(TOOL[2], 1)
		p.frame(0)
		p.detector.feed({ type = EV_SYN, code = SYN_DROPPED, value = 0 })
		helpers.assert_eq(p.detector.touching(), false)
		p.frame(10)
		helpers.assert_nil(p.frame(15))
		helpers.assert_eq(p.detector.touching(), false, "no finger is assumed down")
		helpers.assert_eq(p.tap_after_loss(), 1, "one finger, whatever the loss interrupted")
	end)

end)

helpers.describe("tap detector: after a reset", function()
	helpers.it("starts clean after a reset", function()
		local p = pad()
		for slot = 1, 0, -1 do p.land(slot, slot + 1, 100 + slot * 200, 100) end
		p.abs(SLOT, 1)
		p.key(TOOL[2], 1)
		p.frame(0)
		p.detector.reset()
		helpers.assert_eq(p.detector.touching(), false)
		helpers.assert_eq(p.detector.is_touchpad(), true, "the device is the same")
		p.frame(10)
		helpers.assert_eq(p.detector.touching(), false, "no finger is assumed down")
		helpers.assert_eq(p.tap_after_loss(), 1)
	end)

	helpers.it("reads events again after a reset during a loss", function()
		local p = pad()
		p.detector.feed({ type = EV_SYN, code = SYN_DROPPED, value = 0 })
		p.detector.reset()
		p.one()
		p.lift({ 0 }, 1)
		helpers.assert_eq(p.frame(20), 1)
	end)
end)




-- =================================================================
-- =================================================================
-- ======= 3/ The button a tap is ==================================
-- =================================================================
-- =================================================================

helpers.describe("tap detector: the button of a tap", function()
	helpers.it("maps one to three fingers under both libinput maps", function()
		for map, buttons in pairs({ lrm = { "left", "right", "middle" }, lmr = { "left", "middle", "right" } }) do
			for fingers, button in ipairs(buttons) do
				helpers.assert_eq(Detector.button_for(fingers, map), button)
			end
		end
		helpers.assert_eq(Detector.MAP_LRM, "lrm")
		helpers.assert_eq(Detector.MAP_LMR, "lmr")
	end)

	helpers.it("refuses a map or a finger count libinput has not", function()
		local ok, detail = pcall(Detector.button_for, 1, "rlm")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(detail), "unknown tap button map: rlm")
		ok, detail = pcall(Detector.button_for, 4, "lrm")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(detail), "a tap has one to three fingers")
	end)
end)

return true
