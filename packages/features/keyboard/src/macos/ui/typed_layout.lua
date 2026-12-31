--- keyboard/ui/typed_layout.lua

--- ==============================================================================
--- MODULE: Typed Layout (macOS)
--- DESCRIPTION:
--- The layout typing uses now and what its keys type, for the windows that draw
--- a keyboard (« My keyboard », the keyboards editor).
--- ==============================================================================

local M = {}

local KeyboardMap = require("keyboard.engine.keyboard_map")
-- The virtual keycodes of a Mac keyboard's own keys (HIToolbox Events.h).
local LAST_KEYCODE = 127
local SystemLayout = require("keyboard.adapters.system_layout")

--- The layout typing uses now: its name and what its keys type.
--- @return string name
--- @return table levels emulation_levels M.of's shape.
function M.now()
	local Emulation = require("layouts.engine.registry.emulation")
	local KeyboardShortcuts = require("shortcuts.engine.keyboard_shortcuts")
	local base = {}
	for keycode = 0, LAST_KEYCODE do
		local character, code = SystemLayout.key(keycode), KeyboardShortcuts.physical_code(keycode)
		-- A named key reads by its name there (« return »), never by one character.
		if type(character) == "string" and utf8.len(character) == 1 and code ~= nil then base[code] = character end
	end
	return KeyboardMap.over_system(SystemLayout.name(), base, Emulation.status().id, Emulation.levels())
end

return M
