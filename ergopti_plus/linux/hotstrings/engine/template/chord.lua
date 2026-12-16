--- hotstrings/engine/template/chord.lua

--- ==============================================================================
--- MODULE: Template Key Chords (Linux)
--- DESCRIPTION:
--- Turns the chord of a template key operation (`ctrl+shift+left`, as the
--- shared renderer emits it: modifiers in the registry order, `mod` and `cmd`
--- already resolved for Linux, key named by the registry) into the evdev codes
--- the injector presses.
---
--- FEATURES & RATIONALE:
--- 1. A letter, a digit or a mark is pressed where the LIVE layout types it
---    (keyboard_layout.shortcut_keycode), like the paste chord and the gesture
---    combos: applications match Ctrl+A by the symbol, and on Ergopti the US
---    position of A types another letter.
--- 2. The level modifier a mark needs on the live layout is held with the
---    chord's own modifiers, once.
--- 3. An unknown key or modifier raises: the registry and this table are one
---    vocabulary, and a name this table lacks is a defect to surface, never a
---    key that quietly does nothing.
--- ==============================================================================

local EvdevCodes = require("platform.input.evdev_codes")

local M = {}

-- The modifier keys a chord holds (left-hand ones, which every layout has).
-- `cmd` and `super` are the Windows key on Linux; the renderer resolves `mod`
-- to ctrl before it reaches the driver.
local MODIFIER_CODE = {
	ctrl  = EvdevCodes.KEY_LEFTCTRL,
	alt   = EvdevCodes.KEY_LEFTALT,
	shift = EvdevCodes.KEY_LEFTSHIFT,
	super = EvdevCodes.KEY_LEFTMETA,
	cmd   = EvdevCodes.KEY_LEFTMETA,
}

-- Keys that are characters on the layout: their US evdev code is the fallback
-- and the character is what the live layout is asked for.
local CHARACTER_KEY = {}
-- Keys that are keys whatever the layout: pressed by code.
local NAMED_KEY = {}

-- The three letter rows and the digit row of a US keyboard, by evdev code
-- (linux/input-event-codes.h KEY_Q = 16, KEY_A = 30, KEY_Z = 44, KEY_1 = 2).
for _, row in ipairs({ { "qwertyuiop", 16 }, { "asdfghjkl", 30 }, { "zxcvbnm", 44 }, { "1234567890", 2 } }) do
	for index = 1, #row[1] do
		local character = row[1]:sub(index, index)
		CHARACTER_KEY[character] = { character = character, us_code = row[2] + index - 1 }
	end
end
-- Punctuation named by the registry, with the character each types.
for name, entry in pairs({
	minus = { "-", 12 }, equal = { "=", 13 }, bracket_left = { "[", 26 }, bracket_right = { "]", 27 },
	semicolon = { ";", 39 }, quote = { "'", 40 }, backquote = { "`", 41 }, backslash = { "\\", 43 },
	comma = { ",", 51 }, period = { ".", 52 }, slash = { "/", 53 },
}) do
	CHARACTER_KEY[name] = { character = entry[1], us_code = entry[2] }
end

for name, code in pairs({
	escape = EvdevCodes.KEY_ESC, backspace = EvdevCodes.KEY_BACKSPACE, tab = EvdevCodes.KEY_TAB,
	enter = EvdevCodes.KEY_ENTER, space = 57, home = 102, up = EvdevCodes.KEY_UP, page_up = 104,
	left = EvdevCodes.KEY_LEFT, right = EvdevCodes.KEY_RIGHT, ["end"] = 107, down = EvdevCodes.KEY_DOWN,
	page_down = 109, insert = 110, delete = 111,
}) do
	NAMED_KEY[name] = code
end
-- F1 to F10, F11 and F12, then F13 to F24 (KEY_F1 = 59, KEY_F11 = 87, KEY_F13 = 183).
for number = 1, 24 do
	local code = number <= 10 and 58 + number or number <= 12 and 76 + number or 170 + number
	NAMED_KEY["f" .. number] = code
end

--- Resolves a chord to evdev codes.
--- @param chord string Registry chord: modifiers then one key, joined by `+`.
--- @return table resolved { mods = { code... }, key = code }
function M.resolve(chord)
	assert(type(chord) == "string" and chord ~= "", "a template chord is a non-empty string")
	local mods, held, key_name = {}, {}, nil
	local parts = {}
	for part in chord:gmatch("[^+]+") do parts[#parts + 1] = part end
	assert(#parts > 0, "a template chord names a key")
	for index, part in ipairs(parts) do
		if index < #parts then
			local code = MODIFIER_CODE[part]
			if not code then error("template chord has an unknown modifier: " .. part, 0) end
			if not held[code] then held[code] = true; mods[#mods + 1] = code end
		else
			key_name = part
		end
	end
	local key = NAMED_KEY[key_name]
	local character = CHARACTER_KEY[key_name]
	if not key and character then
		local extra
		key, extra = require("layouts.adapters.keyboard_layout").shortcut_keycode(character.character, character.us_code)
		for _, code in ipairs(extra or {}) do
			if not held[code] then held[code] = true; mods[#mods + 1] = code end
		end
	end
	if not key then error("template chord has an unknown key: " .. tostring(key_name), 0) end
	return { mods = mods, key = key }
end

return M
