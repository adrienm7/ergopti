--- tests/support/layouts/rows_small_source.lua

--- ==============================================================================
--- MODULE: Small Number-Row Source
--- DESCRIPTION:
--- A layout of the thirteen number-row keys alone, digits unshifted and symbols
--- shifted, for the number-row builds' tests: a build reads and rewrites the
--- whole file several times, which a full layout makes slow for no other proof.
--- ==============================================================================

local M = {}

-- 1 to 0, then the key left of 1, minus and equal, on an ANSI Mac keyboard.
M.CODES = { 18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 50, 27, 24 }
local PLAIN, SHIFT = "1234567890`-=", "!@#$%^*()~~_+"

local function key_map(index, characters)
	local lines = { '\t\t<keyMap index="' .. index .. '">' }
	for position, code in ipairs(M.CODES) do
		lines[#lines + 1] = '\t\t\t<key code="' .. code .. '" output="' .. characters:sub(position, position) .. '"/>'
	end
	lines[#lines + 1] = "\t\t</keyMap>"
	return table.concat(lines, "\n")
end

M.TEXT = table.concat({ '<?xml version="1.1" encoding="UTF-8"?>',
	'<keyboard group="126" id="-1000" name="Small" maxout="1">',
	'\t<layouts><layout first="0" last="0" modifiers="mods" mapSet="set"/></layouts>',
	'\t<modifierMap id="mods" defaultIndex="2">',
	'\t\t<keyMapSelect mapIndex="0"><modifier keys="caps?"/></keyMapSelect>',
	'\t\t<keyMapSelect mapIndex="1"><modifier keys="anyShift caps?"/></keyMapSelect>',
	"\t</modifierMap>", '\t<keyMapSet id="set">', key_map(0, PLAIN), key_map(1, SHIFT),
	'\t\t<keyMap index="2"><key code="0" output="a"/></keyMap>', "\t</keyMapSet>", "</keyboard>", "" }, "\n")

--- The source the number-row options apply to, under Ergo-L's name.
M.SOURCE = { id = "ergol", keyboard_name = "Ergo-L", text = M.TEXT, convention = "ansi" }

return M
