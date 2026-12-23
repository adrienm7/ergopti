--- core/ui/adapters/dock_tile.lua

--- ==============================================================================
--- MODULE: Dock Tile Adapter (Hammerspoon)
--- DESCRIPTION:
--- The native calls behind the Dock icon setting (core/ui/engine/dock_icon.lua):
--- the icon itself, a click on it, and whether a webview still shows a window.
---
--- FEATURES & RATIONALE:
--- 1. A click brings the app's windows in front. The engine's own answer to a
---    click is to open its console, so that preference is switched off.
--- 2. A window counts as open while macOS shows it, while it is minimized and
---    while the whole app is hidden (Cmd+H): in the last two cases the Dock icon
---    is what brings it back. The window is looked up only when it is not visible.
--- ==============================================================================

local M = {}

local OwnWindow = require("core.ui.adapters.own_window")
local RunningApplication = require("platform.focus.running_application")

--- True while the app has its Dock icon.
--- @return boolean visible
function M.visible()
	return hs.dockicon.visible() == true
end

--- Shows the app's icon in the Dock and in the Cmd+Tab switcher.
function M.show()
	hs.dockicon.show()
end

--- Removes the app's icon from both.
function M.hide()
	hs.dockicon.hide()
end

--- Routes a click on the icon to a callback instead of the engine's console.
--- @param callback function Called with no argument.
function M.on_click(callback)
	hs.openConsoleOnDockClick(false)
	hs.dockIconClickCallback = callback
end

--- Whether a webview's window is open: shown, minimized or hidden with the app.
--- Raises for a deleted webview.
--- @param view userdata The hs.webview.
--- @return boolean open
function M.is_open(view)
	if view:isVisible() then return true end
	local app = RunningApplication.current()
	if app ~= nil and app:isHidden() then return true end
	local window = OwnWindow.for_webview(view)
	return window ~= nil and window:isMinimized() == true
end

--- Brings one webview's window back in front, out of the Dock when minimized.
--- @param view userdata The hs.webview.
function M.present(view)
	local window = OwnWindow.for_webview(view)
	if window == nil then return end
	if window:isMinimized() then window:unminimize() end
	window:raise()
end

--- Makes the app the front one.
function M.activate()
	hs.focus()
end

return M
