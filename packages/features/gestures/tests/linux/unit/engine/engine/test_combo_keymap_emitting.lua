--- tests/unit/gestures/engine/engine/test_combo_keymap_emitting.lua

--- ==============================================================================
--- MODULE: Every Key Name a Combo May Use, and Where the Layout Types It
--- DESCRIPTION:
--- Each keysym name of a combo must press the evdev key of that name, and a
--- character must be pressed where the live layout types it.
--- ==============================================================================

local helpers = require("tests.helpers")

local LAYOUT = "layouts.adapters.keyboard_layout"
local Emitter = helpers.load_module("gestures.engine.combo_emitter")

--- Parses with a substituted layout adapter (false: the adapter cannot load).
--- @param layout table|boolean
--- @param combo string
--- @return table|nil parsed, string|nil reason
local function parse_with(layout, combo)
	local saved, saved_preload = package.loaded[LAYOUT], package.preload[LAYOUT]
	package.loaded[LAYOUT] = layout or nil
	if not layout then package.preload[LAYOUT] = function() error("controlled load failure") end end
	local called, parsed, reason = pcall(Emitter.parse, combo)
	package.loaded[LAYOUT], package.preload[LAYOUT] = saved, saved_preload
	assert(called, parsed)
	return parsed, reason
end

--- A layout that types every character on its US key.
local US = { shortcut_keycode = function(_, code) return code, {} end }

-- include/uapi/linux/input-event-codes.h.
local NAMED = {
	Left = 105, Right = 106, Up = 103, Down = 108, Home = 102, End = 107, Insert = 110,
	Prior = 104, Next = 109, Return = 28, Escape = 1, Tab = 15, Caps_Lock = 58,
	BackSpace = 14, Delete = 111, space = 57, F4 = 62, F11 = 87, period = 52, comma = 51,
	XF86AudioMute = 113, XF86AudioLowerVolume = 114, XF86AudioRaiseVolume = 115,
	XF86AudioNext = 163, XF86AudioPlay = 164, XF86AudioPrev = 165, XF86AudioStop = 166,
	XF86MonBrightnessDown = 224, XF86MonBrightnessUp = 225, Print = 99,
	a = 30, b = 48, c = 46, d = 32, e = 18, f = 33, g = 34, h = 35, i = 23, j = 36, k = 37,
	l = 38, m = 50, n = 49, o = 24, p = 25, q = 16, r = 19, s = 31, t = 20, u = 22, v = 47,
	w = 17, x = 45, y = 21, z = 44, ["1"] = 2, ["2"] = 3, ["3"] = 4, ["4"] = 5, ["5"] = 6,
	["6"] = 7, ["7"] = 8, ["8"] = 9, ["9"] = 10, ["0"] = 11,
}

local MODIFIERS = { ctrl = 29, shift = 42, alt = 56, super = 125 }

helpers.describe("combo names press their evdev keys (combo-keymap)", function()
	helpers.it("every key name presses the key of that name", function()
		for name, code in pairs(NAMED) do
			local parsed = parse_with(US, name)
			helpers.assert_eq(parsed, { mods = {}, keys = { code } }, name)
		end
	end)

	helpers.it("publishes that same table, and nothing else, to the other producers", function()
		local published = {}
		for name, code in pairs(NAMED) do published[name] = code end
		for name, code in pairs(MODIFIERS) do published[name] = code end
		helpers.assert_eq(Emitter.KEYSYM_TO_CODE, published)
	end)

	helpers.it("the four modifiers are held, not struck", function()
		for name, code in pairs(MODIFIERS) do
			local parsed = parse_with(US, name .. "+Tab")
			helpers.assert_eq(parsed, { mods = { code }, keys = { 15 } }, name)
		end
	end)

	helpers.it("modifiers and keys keep the order written, spaces aside", function()
		helpers.assert_eq(parse_with(US, "super + alt+Left+Right"),
			{ mods = { 125, 56 }, keys = { 105, 106 } })
	end)

	helpers.it("answers why nothing can be pressed", function()
		for _, combo in ipairs({ "", 12, false }) do
			local parsed, reason = Emitter.parse(combo)
			helpers.assert_nil(parsed)
			helpers.assert_eq(reason, "empty combo", tostring(combo))
		end
		for _, combo in ipairs({ "ctrl+alt", "+" }) do
			local parsed, reason = parse_with(US, combo)
			helpers.assert_nil(parsed)
			helpers.assert_eq(reason, "combo has no non-modifier key", combo)
		end
		local parsed, reason = parse_with(US, "ctrl+Home+Bogus")
		helpers.assert_nil(parsed)
		helpers.assert_eq(reason, "Bogus")
	end)
end)

helpers.describe("combo characters follow the live layout (combo-keymap)", function()
	--- Every character asked of the layout, which moves it by 100 keys.
	local function moving(asked, extra)
		return { shortcut_keycode = function(char, code)
			asked[#asked + 1] = char .. "=" .. code
			return code + 100, extra or {}
		end }
	end

	helpers.it("asks for letters, digits, period and comma, never for named keys", function()
		local asked = {}
		local parsed = parse_with(moving(asked), "ctrl+w+1+period+comma+Return+F4+space+Left")
		helpers.assert_eq(asked, { "w=17", "1=2", ".=52", ",=51" })
		helpers.assert_eq(parsed.keys, { 117, 102, 152, 151, 28, 62, 57, 105 })
		helpers.assert_eq(parsed.mods, { 29 })
	end)

	helpers.it("holds the level modifiers after the chord's own, each once", function()
		local parsed = parse_with(moving({}, { 42, 100 }), "ctrl+shift+a+b")
		helpers.assert_eq(parsed.mods, { 29, 42, 100 })
		parsed = parse_with(moving({}, { 42 }), "a")
		helpers.assert_eq(parsed, { mods = { 42 }, keys = { 130 } })
	end)

	helpers.it("presses the US key when no layout adapter can load", function()
		helpers.assert_eq(parse_with(false, "ctrl+w"), { mods = { 29 }, keys = { 17 } })
	end)
end)
