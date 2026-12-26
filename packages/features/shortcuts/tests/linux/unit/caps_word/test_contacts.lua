--- tests/unit/shortcuts/caps_word/test_contacts.lua

--- ==============================================================================
--- MODULE: CapsWord Touch Reports (Linux)
--- DESCRIPTION:
--- A touch ends CapsWord when its report lands a finger that is no palm, judged
--- once at the closing frame and per device.
--- ==============================================================================

local helpers = require("tests.helpers")
local Contacts = require("shortcuts.engine.caps_word_contacts")
local Event = require("platform.input.event")

local function line(code, value, slot) return Contacts.landed("contact", code, value, slot) end
local function finger(slot, id) return line(Event.ABS_MT_TRACKING_ID, id or 0, slot) end
local function palm(slot) return line(Event.ABS_MT_TOOL_TYPE, Event.MT_TOOL_PALM, slot) end
local function close(slot) return Contacts.landed("frame", nil, nil, slot) end
local function fresh() Contacts.reset() end

helpers.describe("Linux CapsWord touch reports (capsword-touch-report)", function()
	helpers.it("answers at the frame, never at a line of the report", function()
		fresh()
		helpers.assert_eq(finger("pad"), false)
		helpers.assert_eq(line(Event.BTN_TOUCH, Event.VALUE_DOWN, "pad"), false)
		helpers.assert_eq(close("pad"), true)
		helpers.assert_eq(close("pad"), false, "the report was consumed")
	end)

	helpers.it("counts landings, not lifts, and ignores palms", function()
		fresh()
		finger("pad", -1)
		helpers.assert_eq(close("pad"), false, "a lift lands nothing")
		finger("pad"); palm("pad")
		helpers.assert_eq(close("pad"), false, "the only finger is a palm")
		finger("pad"); finger("pad", 7); palm("pad")
		helpers.assert_eq(close("pad"), true, "one of two fingers is no palm")
		line(Event.ABS_MT_TOOL_TYPE, 0, "pad")
		finger("pad")
		helpers.assert_eq(close("pad"), true, "a finger tool is no palm")
	end)

	helpers.it("takes a pen or a plain touch down for a landing", function()
		fresh()
		line(Event.BTN_TOUCH, Event.VALUE_DOWN, "pen")
		line(Event.BTN_TOUCH, Event.VALUE_UP, "pen")
		helpers.assert_eq(close("pen"), true)
		line(Event.BTN_TOUCH, Event.VALUE_UP, "pen")
		helpers.assert_eq(close("pen"), false, "a lift alone")
		line(Event.BTN_TOUCH, Event.VALUE_DOWN, "pen"); palm("pen")
		helpers.assert_eq(close("pen"), false, "a touch the device names a palm")
	end)

	helpers.it("keeps one report per device and drops it on a restart", function()
		fresh()
		finger("a")
		helpers.assert_eq(close("b"), false)
		helpers.assert_eq(Contacts.landed("move", nil, nil, "a"), false)
		helpers.assert_eq(close("a"), true, "another event kind leaves the report")
		for _, kind in ipairs({ "reset", "dropped" }) do
			finger("a")
			helpers.assert_eq(Contacts.landed(kind, nil, nil, "a"), false, kind)
			helpers.assert_eq(close("a"), false, kind .. " discards the report")
		end
		finger(nil)
		helpers.assert_eq(close(""), true, "an unnamed source is the device with no name")
		finger("a")
		Contacts.reset()
		helpers.assert_eq(close("a"), false, "a new session forgets")
	end)
end)
