--- shortcuts/adapters/sequence_host.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Host (macOS)
--- DESCRIPTION:
--- What the double taps and sequences ask Hammerspoon: the time and the name of
--- a key under the live layout.
--- ==============================================================================

local M = {}

--- The monotonic time.
--- @return number ms Whole milliseconds.
function M.now_ms() return math.floor(hs.timer.absoluteTime() / 1000000) end

--- What the live layout names a key code.
--- @param keycode number macOS virtual keycode.
--- @return string|nil name
function M.key_name(keycode) return hs.keycodes.map[keycode] end

return M
