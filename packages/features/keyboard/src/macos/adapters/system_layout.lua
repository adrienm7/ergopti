--- keyboard/adapters/system_layout.lua

--- ==============================================================================
--- MODULE: System Keyboard Layout (macOS)
--- DESCRIPTION:
--- What macOS says of the layout it uses now: its name, and what each key types
--- on the first level.
--- ==============================================================================

local M = {}

--- The name of the layout in use.
--- @return string|nil name
function M.name() return hs.keycodes.currentLayout() end

--- What a key types on the first level, or the name of a key that types nothing.
--- @param keycode number macOS virtual keycode.
--- @return string|nil character
function M.key(keycode) return hs.keycodes.map[keycode] end

return M
