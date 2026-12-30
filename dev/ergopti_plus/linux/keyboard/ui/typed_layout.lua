--- keyboard/ui/typed_layout.lua

--- ==============================================================================
--- MODULE: Typed Layout (Linux)
--- DESCRIPTION:
--- The layout typing uses now and what its keys type, for the windows that draw
--- a keyboard (« My keyboard », the keyboards editor).
--- ==============================================================================

local M = {}

local KeyboardMap = require("keyboard.engine.keyboard_map")
-- The evdev codes a keyboard's own keys lie under (input-event-codes.h).
local LAST_KEY_CODE = 255

--- The layout typing uses now: its name and what its keys type.
--- @return string name
--- @return table levels emulation_levels M.of's shape.
function M.now()
	local Emulation = require("layouts.engine.registry.emulation")
	local Keymap = require("layouts.adapters.keyboard_layout")
	local KeyboardShortcuts = require("shortcuts.engine.keyboard_shortcuts")
	local base = {}
	for evdev = 1, LAST_KEY_CODE do
		local symbol, code = Keymap.base_symbol(evdev), KeyboardShortcuts.physical_code(evdev)
		if symbol ~= nil and code ~= nil then base[code] = symbol.dead and { dead = symbol.text } or symbol.text end
	end
	return KeyboardMap.over_system(Keymap.layout_name(), base, Emulation.status().id, Emulation.levels())
end

return M
