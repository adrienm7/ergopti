--- gestures/adapters/focused_window.lua

--- ==============================================================================
--- MODULE: Focused Window (macOS)
--- DESCRIPTION:
--- Hands the window actions the window that has the focus.
--- ==============================================================================

local M = {}

local hs = hs

--- Reads the focused window.
--- @return boolean read False when Hammerspoon raised.
--- @return table|string|nil window The window, nil for none, or the error raised.
function M.get()
	return xpcall(hs.window.focusedWindow, debug.traceback)
end

return M
