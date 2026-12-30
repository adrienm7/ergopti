--- tests/unit/platform/input/devices/test_evdev_key_codes.lua

--- ==============================================================================
--- MODULE: Physical Keys By Their Kernel Codes
--- DESCRIPTION:
--- The kernel numbers its keys once for every architecture. The cases compare
--- each number, role and name with input-event-codes.h and with what the domain
--- calls the key.
--- ==============================================================================

local helpers = require("tests.helpers")
local Codes = helpers.fresh_module("platform.input.evdev_codes")

--- Checks a table holds exactly the expected entries.
local function assert_same(actual, expected, what)
	for key, value in pairs(expected) do helpers.assert_eq(actual[key], value, what .. " " .. key) end
	for key in pairs(actual) do helpers.assert_true(expected[key] ~= nil, what .. " " .. key .. " is unexpected") end
end

helpers.describe("evdev key codes: the kernel's numbers", function()
	helpers.it("names each key as the header does", function()
		local header = {
			KEY_ESC = 1, KEY_BACKSPACE = 14, KEY_TAB = 15, KEY_ENTER = 28,
			KEY_LEFTCTRL = 29, KEY_LEFTSHIFT = 42, KEY_RIGHTSHIFT = 54, KEY_LEFTALT = 56, KEY_CAPSLOCK = 58,
			KEY_NUMLOCK = 69, KEY_SCROLLLOCK = 70, KEY_RIGHTCTRL = 97, KEY_RIGHTALT = 100,
			KEY_UP = 103, KEY_LEFT = 105, KEY_RIGHT = 106, KEY_DOWN = 108, KEY_INSERT = 110,
			KEY_LEFTMETA = 125, KEY_RIGHTMETA = 126, KEY_COPY = 133, KEY_PASTE = 135, KEY_CUT = 137, KEY_F24 = 194,
			BTN_LEFT = 272, BTN_RIGHT = 273, BTN_MIDDLE = 274, BTN_DIGI_FIRST = 320, BTN_DIGI_LAST = 335,
		}
		for name, number in pairs(header) do helpers.assert_eq(Codes[name], number, name) end
	end)

	helpers.it("gives each modifier key its role, AltGr apart from Alt", function()
		assert_same(Codes.MODIFIER_OF, { [42] = "shift", [54] = "shift", [29] = "ctrl", [97] = "ctrl",
			[56] = "alt", [100] = "altgr", [125] = "meta", [126] = "meta" }, "the role of key")
	end)

	helpers.it("reaches a layout level with the left Shift and AltGr", function()
		assert_same(Codes.LEVEL_MODIFIER_CODE, { shift = 42, altgr = 100 }, "the key of level")
	end)

	helpers.it("numbers the digit row from 1 to 0, not the keypad", function()
		assert_same(Codes.DIGIT_ROW_SLOT, { [2] = 1, [3] = 2, [4] = 3, [5] = 4, [6] = 5, [7] = 6, [8] = 7, [9] = 8,
			[10] = 9, [11] = 10 }, "the slot of key")
	end)
end)

helpers.describe("evdev key codes: the names of the keys", function()
	local CONTROLS = {
		[1] = "escape", [14] = "backspace", [15] = "tab", [28] = "enter", [96] = "enter",
		[59] = "f1", [60] = "f2", [61] = "f3", [62] = "f4", [63] = "f5", [64] = "f6", [65] = "f7", [66] = "f8",
		[67] = "f9", [68] = "f10", [87] = "f11", [88] = "f12",
		[102] = "home", [103] = "up", [104] = "pageup", [105] = "left", [106] = "right", [107] = "end",
		[108] = "down", [109] = "pagedown", [110] = "insert", [111] = "delete",
	}

	helpers.it("calls each control key what the domain calls it", function()
		assert_same(Codes.CONTROL_NAME_OF, CONTROLS, "the name of key")
	end)

	helpers.it("spells the two sides of a modifier apart", function()
		local names = { [42] = "KEY_LEFTSHIFT", [54] = "KEY_RIGHTSHIFT", [29] = "KEY_LEFTCTRL", [97] = "KEY_RIGHTCTRL",
			[56] = "KEY_LEFTALT", [100] = "KEY_RIGHTALT", [125] = "KEY_LEFTMETA", [126] = "KEY_RIGHTMETA",
			[58] = "KEY_CAPSLOCK" }
		for code, name in pairs(names) do helpers.assert_eq(Codes.key_name(code), name) end
	end)

	helpers.it("spells every control key from its name", function()
		for code, name in pairs(CONTROLS) do helpers.assert_eq(Codes.key_name(code), "KEY_" .. name:upper()) end
	end)

	helpers.it("has no name for a key it holds no opinion on", function()
		for _, code in ipairs({ 0, 2, 30, 194, 272 }) do
			helpers.assert_eq(Codes.key_name(code), nil, "key " .. code)
		end
	end)

	helpers.it("spells the names once, not at each key", function()
		Codes.key_name(42)
		local upper, spelled = string.upper, 0
		string.upper = function(text) spelled = spelled + 1; return upper(text) end
		local ok, name = pcall(Codes.key_name, 14)
		string.upper = upper
		helpers.assert_eq({ ok, name, spelled }, { true, "KEY_BACKSPACE", 0 })
	end)
end)
