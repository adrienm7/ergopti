--- tests/unit/hotstrings/engine/template/test_chord.lua

--- ==============================================================================
--- MODULE: Template Key Chords (Linux)
--- DESCRIPTION:
--- The keys a `{key:...}` operation presses: every key name of the registry with
--- its kernel code, the live layout asked for the keys that are characters, the
--- held modifiers once each, and the refusal of a name the table lacks.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local Chord = require("hotstrings.engine.template.chord")

-- linux/input-event-codes.h, written out: the oracle of the module's tables.
local LEFTCTRL, LEFTSHIFT, LEFTALT, LEFTMETA, RIGHTALT = 29, 42, 56, 125, 100

local NAMED = {
	escape = 1, backspace = 14, tab = 15, enter = 28, space = 57, home = 102, up = 103,
	page_up = 104, left = 105, right = 106, ["end"] = 107, down = 108, page_down = 109,
	insert = 110, delete = 111,
	f1 = 59, f2 = 60, f3 = 61, f4 = 62, f5 = 63, f6 = 64, f7 = 65, f8 = 66, f9 = 67, f10 = 68,
	f11 = 87, f12 = 88, f13 = 183, f14 = 184, f15 = 185, f16 = 186, f17 = 187, f18 = 188,
	f19 = 189, f20 = 190, f21 = 191, f22 = 192, f23 = 193, f24 = 194,
}

-- name -> { character the layout is asked for, its US position }
local CHARACTERS = {}
-- The marks of the registry: name, character, US position.
for _, mark in ipairs({
	{ "minus", "-", 12 }, { "equal", "=", 13 }, { "bracket_left", "[", 26 }, { "bracket_right", "]", 27 },
	{ "semicolon", ";", 39 }, { "quote", "'", 40 }, { "backquote", "`", 41 }, { "backslash", "\\", 43 },
	{ "comma", ",", 51 }, { "period", ".", 52 }, { "slash", "/", 53 },
}) do
	CHARACTERS[mark[1]] = { mark[2], mark[3] }
end
for _, row in ipairs({ { "qwertyuiop", { 16, 17, 18, 19, 20, 21, 22, 23, 24, 25 } },
	{ "asdfghjkl", { 30, 31, 32, 33, 34, 35, 36, 37, 38 } }, { "zxcvbnm", { 44, 45, 46, 47, 48, 49, 50 } },
	{ "1234567890", { 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 } } }) do
	for index = 1, #row[1] do CHARACTERS[row[1]:sub(index, index)] = { row[1]:sub(index, index), row[2][index] } end
end

--- Resolves a chord against a fake live layout.
--- @param chord any
--- @param answer function|nil (character, us_code) -> code, extra modifiers.
--- @return table|nil resolved
--- @return string|nil failure
--- @return table asked Characters and US codes the layout was asked for.
local function resolve(chord, answer)
	local asked, resolved, failure = {}, nil, nil
	Seams.with_modules({ ["layouts.adapters.keyboard_layout"] = { shortcut_keycode = function(character, us_code)
		asked[#asked + 1] = { character, us_code }
		if answer then return answer(character, us_code) end
		return us_code + 1000
	end } }, function()
		local ok, value = pcall(Chord.resolve, chord)
		if ok then resolved = value else failure = value end
	end)
	return resolved, failure, asked
end

helpers.describe("template key chords (hotstring-templates)", function()
	helpers.it("presses each named key by its own code without asking the layout (hotstring-templates)", function()
		for name, code in pairs(NAMED) do
			local resolved, failure, asked = resolve(name)
			helpers.assert_eq(failure, nil, name)
			helpers.assert_eq(resolved, { mods = {}, key = code }, name)
			helpers.assert_eq(#asked, 0, name)
		end
	end)

	helpers.it("presses each character key where the live layout types it (hotstring-templates)", function()
		for name, expected in pairs(CHARACTERS) do
			local resolved, failure, asked = resolve(name)
			helpers.assert_eq(failure, nil, name)
			helpers.assert_eq(asked, { expected }, name)
			helpers.assert_eq(resolved, { mods = {}, key = expected[2] + 1000 }, name)
		end
	end)

	helpers.it("holds the named modifiers in their order, each once (hotstring-templates)", function()
		helpers.assert_eq(resolve("ctrl+alt+shift+super+enter"),
			{ mods = { LEFTCTRL, LEFTALT, LEFTSHIFT, LEFTMETA }, key = 28 })
		helpers.assert_eq(resolve("shift+ctrl+tab"), { mods = { LEFTSHIFT, LEFTCTRL }, key = 15 })
		helpers.assert_eq(resolve("cmd+super+ctrl+ctrl+tab"), { mods = { LEFTMETA, LEFTCTRL }, key = 15 })
	end)

	helpers.it("adds the level modifier the layout needs, once (hotstring-templates)", function()
		local level = function() return 7, { LEFTSHIFT, RIGHTALT, RIGHTALT } end
		helpers.assert_eq(resolve("ctrl+shift+slash", level), { mods = { LEFTCTRL, LEFTSHIFT, RIGHTALT }, key = 7 })
		helpers.assert_eq(resolve("slash", level), { mods = { LEFTSHIFT, RIGHTALT }, key = 7 })
	end)

	helpers.it("refuses a name the registry table lacks, naming it (hotstring-templates)", function()
		local resolved, failure = resolve("ctrl+hyper+a")
		helpers.assert_eq(resolved, nil)
		helpers.assert_eq(failure, "template chord has an unknown modifier: hyper")
		helpers.assert_eq(select(2, resolve("ctrl+menu")), "template chord has an unknown key: menu")
		helpers.assert_eq(select(2, resolve("a", function() return nil end)), "template chord has an unknown key: a")
		helpers.assert_eq(select(2, resolve("f25")), "template chord has an unknown key: f25")
	end)

	helpers.it("refuses something that is no chord at all (hotstring-templates)", function()
		for _, chord in ipairs({ 12, "" }) do
			local _, failure = resolve(chord)
			helpers.assert_contains(failure, ": a template chord is a non-empty string")
		end
		helpers.assert_contains(select(2, resolve("+")), ": a template chord names a key")
	end)
end)
