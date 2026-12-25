--- gestures/engine/window_actions.lua

--- ==============================================================================
--- MODULE: Window Actions (macOS)
--- DESCRIPTION:
--- Places the focused window: in a half or a quarter of its screen, at its
--- centre, on the screen beside it, or in the Dock. The zones are the shared
--- ones (_shared/shortcuts/engine/actions/window_zones.lua), which Windows and Linux use.
--- ==============================================================================

local M = {}

local FocusedWindow = require("gestures.adapters.focused_window")
local Logger = require("core.logger.engine.logger")
local WindowZones = require("shortcuts.engine.actions.window_zones")

local LOG = "gestures.window_actions"

--- Runs one change on the focused window.
--- @param label string What the change does, for the log.
--- @param callback function fn(window) returning a false value when refused.
--- @return boolean applied
function M.apply(label, callback)
	local focused, window_or_error = FocusedWindow.get()
	if not focused then
		Logger.error(LOG, "%s focused-window lookup failed: %s.",
			label, tostring(window_or_error))
		return false
	end
	if window_or_error == nil or window_or_error == false then return false end
	local applied, result = xpcall(callback, debug.traceback, window_or_error)
	if not applied or result == nil or result == false then
		Logger.error(LOG, "%s was refused: %s.", label, tostring(result))
		return false
	end
	return true
end

--- Wraps one change of the focused window as an action.
--- @param label string
--- @param callback function
--- @return function
local function action(label, callback)
	return function() return M.apply(label, callback) end
end

--- Every action of this module, by catalogue id.
M.ACTIONS = {
	center_window = action("Center the window", function(win)
		local size = win:size()
		local x, y = WindowZones.center(win:screen():frame(), size.w, size.h)
		return win:setTopLeft({ x = x, y = y })
	end),
	minimize_window = action("Minimize the window", function(win) return win:minimize() end),
	-- The window keeps its size, and stays inside a smaller screen.
	window_screen_left = action("Window to the screen on the left", function(win)
		return win:moveOneScreenWest(true, true)
	end),
	window_screen_right = action("Window to the screen on the right", function(win)
		return win:moveOneScreenEast(true, true)
	end),
}
for zone_action, zone in pairs(WindowZones.ZONES) do
	M.ACTIONS[zone_action] = action(zone_action, function(win)
		return win:setFrame(WindowZones.place(win:screen():frame(), zone))
	end)
end

return M
