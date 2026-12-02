--- adapters/auto_click_native.lua

--- ==============================================================================
--- MODULE: Auto-Click Native Adapter (macOS)
--- DESCRIPTION:
--- The only Hammerspoon calls of the anti-sleep auto-clicker's session ports
--- (platform/system/auto_click_ports.lua owns their logic): the frontmost
--- window, the login session properties, the pointer, the mouse event types,
--- the monotonic clock and the preferred languages.
---
--- FEATURES & RATIONALE:
--- 1. Raw answers, no policy: every function may raise; the pure port decides
---    that an unreadable state fails closed.
--- 2. No captured `hs` upvalue: the global is read at call time, so a cached
---    adapter never keeps a stale native table.
--- ==============================================================================

local M = {}

--- The frontmost window and its application's bundle id.
--- @return table|nil foreground { window = id, app_id = bundle|nil }, nil without a window.
function M.frontmost()
	local window = hs.window.frontmostWindow()
	if not window then return nil end
	local ok_app, app = pcall(window.application, window)
	local bundle = ok_app and app and app:bundleID() or nil
	return { window = window:id(), app_id = bundle }
end

--- The login session properties (CGSSessionScreenIsLocked and the others).
--- @return table|nil properties
function M.session_properties()
	return hs.caffeinate.sessionProperties()
end

--- The pointer's absolute position.
--- @return table|nil point { x, y }
function M.mouse_position()
	return hs.mouse.absolutePosition()
end

--- Moves the pointer.
--- @param point table { x, y }
function M.set_mouse_position(point)
	hs.mouse.absolutePosition(point)
end

--- The event types of a left click.
--- @return table types { down, up }
function M.left_click_types()
	local types = hs.eventtap.event.types
	return { down = types.leftMouseDown, up = types.leftMouseUp }
end

--- The monotonic clock.
--- @return number nanoseconds
function M.absolute_time_ns()
	return hs.timer.absoluteTime()
end

--- The user's preferred languages.
--- @return table languages BCP 47 tags.
function M.preferred_languages()
	return hs.host.locale.preferredLanguages()
end

return M
