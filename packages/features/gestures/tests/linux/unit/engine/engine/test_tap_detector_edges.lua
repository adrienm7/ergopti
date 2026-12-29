--- tests/unit/gestures/engine/engine/test_tap_detector_edges.lua

--- ==============================================================================
--- MODULE: Touchpad Tap Detection at its Edges
--- DESCRIPTION:
--- Which touches become a click at the exact limits of libinput's rules: the
--- 180 ms timer, the 1.3 mm motion, the kernel's finger-count keys, the pad's
--- buttons, a lost packet, a reset and a pad that says little about itself.
--- ==============================================================================

local helpers = require("tests.helpers")

local Detector = helpers.load_module("gestures.engine.tap_detector")
local TapPad = require("tests.unit.gestures.engine.tap_pad")

local SLOT = 0x2f
local POS_X = 0x35
local POS_Y = 0x36
local TRACKING = 0x39
local TOOL = { [1] = 0x145, [2] = 0x14d, [3] = 0x14e }
local pad = TapPad.new



-- =================================================================
-- =================================================================
-- ======= 1/ The scale of the pad =================================
-- =================================================================
-- =================================================================

helpers.describe("tap detector: the scale of the pad", function()
	helpers.it("prefers the reported resolution, down to one unit per millimeter", function()
		local x, y = Detector.units_per_mm({ x = { minimum = 0, maximum = 690, resolution = 1 },
			y = { minimum = 0, maximum = 500, resolution = 40 } })
		helpers.assert_eq(x, 1)
		helpers.assert_eq(y, 40)
	end)

	helpers.it("derives it from the range on libinput's 69 x 50 mm when none is reported", function()
		local x, y = Detector.units_per_mm({ x = { minimum = 100, maximum = 790, resolution = 0 },
			y = { minimum = 100, maximum = 600 } })
		helpers.assert_eq(x, 10)
		helpers.assert_eq(y, 10)
	end)

	helpers.it("answers nothing for axes it cannot scale", function()
		local good = { minimum = 0, maximum = 690 }
		for name, axes in pairs({
			none = false,
			not_a_table = 5,
			no_x = { y = good },
			no_y = { x = good },
			half_range = { x = { minimum = 0 }, y = good },
			other_half = { x = good, y = { maximum = 100 } },
			empty_range = { x = good, y = { minimum = 4, maximum = 4 } },
		}) do
			local x, y = Detector.units_per_mm(axes or nil)
			helpers.assert_nil(x, name)
			helpers.assert_nil(y, name)
		end
	end)

	helpers.it("refuses a detector without a positive scale", function()
		local ok, detail = pcall(Detector.new, nil)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(detail), "a tap detector needs the pad's scale")
		for _, opts in ipairs({ {}, { units_x = 10 }, { units_y = 10 }, { units_x = 0, units_y = 10 },
			{ units_x = 10, units_y = 0 }, { units_x = -1, units_y = 10 }, { units_x = 10, units_y = -1 } }) do
			ok, detail = pcall(Detector.new, opts)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(detail), "a tap detector needs the pad's units per milli")
		end
		helpers.assert_true(Detector.new({ units_x = 0.5, units_y = 0.5 }) ~= nil)
	end)
end)




-- =================================================================
-- =================================================================
-- ======= 2/ Time and motion ======================================
-- =================================================================
-- =================================================================

helpers.describe("tap detector: time and motion limits", function()
	helpers.it("taps at 180 ms and no longer a tenth of a millisecond later", function()
		for _, case in ipairs({ { 180, 1 }, { 180.1, false }, { 181, false } }) do
			local p = pad()
			p.one()
			p.lift({ 0 }, 1)
			helpers.assert_eq(p.frame(case[1]) or false, case[2], case[1] .. " ms")
		end
	end)

	helpers.it("keeps a touch alive through a frame at exactly 180 ms", function()
		local p = pad()
		p.one()
		p.frame(180)
		p.lift({ 0 }, 1)
		helpers.assert_eq(p.frame(180), 1)
	end)

	helpers.it("restarts the timer when a further finger lands", function()
		local p = pad()
		p.one()
		p.frame(50)
		p.land(1, 8, 400, 100)
		p.key(TOOL[1], 0)
		p.key(TOOL[2], 1)
		p.frame(100)
		p.lift({ 0, 1 }, 2)
		helpers.assert_eq(p.frame(250), 2)
	end)

	helpers.it("reports the most fingers when they lift one at a time", function()
		local p = pad()
		for slot = 0, 2 do p.land(slot, slot + 1, 100 + slot * 200, 100) end
		p.key(TOOL[3], 1)
		p.frame(0)
		p.abs(SLOT, 2)
		p.abs(TRACKING, -1)
		p.key(TOOL[3], 0)
		p.key(TOOL[2], 1)
		p.frame(20)
		p.lift({ 0, 1 }, 2)
		helpers.assert_eq(p.frame(40), 3)
	end)

	helpers.it("allows 1.3 mm of motion on either axis and no more", function()
		for _, case in ipairs({ { 113, 100, 1 }, { 114, 100, false }, { 100, 113, 1 }, { 100, 114, false } }) do
			local p = pad()
			p.one()
			p.abs(SLOT, 0)
			p.abs(POS_X, case[1])
			p.abs(POS_Y, case[2])
			p.frame(20)
			p.lift({ 0 }, 1)
			helpers.assert_eq(p.frame(40) or false, case[3], case[1] .. "," .. case[2])
		end
	end)

end)

helpers.describe("tap detector: contacts and their slots", function()
	helpers.it("judges the motion of a contact whose tracking id is zero", function()
		local p = pad()
		p.land(0, 0, 100, 100)
		p.key(TOOL[1], 1)
		p.frame(0)
		p.abs(POS_X, 300)
		p.frame(20)
		p.lift({ 0 }, 1)
		helpers.assert_nil(p.frame(40))
	end)

	helpers.it("takes the first contact of a silent slot register as slot zero", function()
		local p = pad()
		p.land(nil, 7, 100, 100)
		p.key(TOOL[1], 1)
		p.frame(0)
		p.lift({ 0 }, 1)
		helpers.assert_eq(p.frame(20), 1, "the lift of slot zero ends that finger")
	end)

	helpers.it("measures each new contact from where it lands", function()
		local p = pad()
		p.one(100, 100, 0)
		p.lift({ 0 }, 1)
		helpers.assert_eq(p.frame(20), 1)
		p.one(600, 400, 500)
		p.lift({ 0 }, 1)
		helpers.assert_eq(p.frame(520), 1)
	end)

	helpers.it("still counts a contact that never reports a position", function()
		local p = pad()
		p.land(0, 7)
		p.key(TOOL[1], 1)
		p.frame(0)
		p.lift({ 0 }, 1)
		helpers.assert_eq(p.frame(20), 1)
		p.land(0, 8)
		p.abs(POS_X, 100)
		p.key(TOOL[1], 1)
		p.frame(100)
		p.lift({ 0 }, 1)
		helpers.assert_eq(p.frame(120), 1)
		local y_only = pad()
		y_only.land(0, 9, nil, 100)
		y_only.key(TOOL[1], 1)
		y_only.frame(0)
		y_only.lift({ 0 }, 1)
		helpers.assert_eq(y_only.frame(20), 1)
	end)
end)

return true
