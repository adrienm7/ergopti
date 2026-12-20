--- onboarding/adapters/privacy_settings_drag_panel.lua

--- ==============================================================================
--- MODULE: Privacy Settings Drag Panel
--- DESCRIPTION:
--- Shows, moves and hides the launcher's app icon that the permissions
--- assistant places over its guided row, which the user drags into a System
--- Settings privacy list (PermissionDragPanel.swift).
---
--- FEATURES & RATIONALE:
--- 1. A native icon: Hammerspoon has no drag source, and a web page's drag
---    carries a URL string where the privacy lists want the file URL of an app
---    bundle. The launcher's role is a real NSDraggingSource.
--- 2. In the row: the icon is placed at a point in global coordinates (origin
---    at the top left of the primary screen) and moved there again through
---    its standard input whenever the row moves.
--- 3. One icon: showing another bundle retires the current one first.
--- 4. Owned process: the task is pinned until its exit, its standard input is
---    left open so the icon leaves with the runtime, and hide() terminates it.
---    An exit nobody asked for is logged with the role's own reason.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")

local LOG = "onboarding.adapters.privacy_settings_drag_panel"

-- The running icon: { handle, app_path, at, hiding }, or nil. Pins the task.
local _panel = nil

--- Formats a point as the role reads it.
--- @param x number Global x, top-left origin.
--- @param y number Global y, top-left origin.
--- @return string text
function M.point(x, y)
	if type(x) ~= "number" or type(y) ~= "number" or x ~= x or y ~= y or x == math.huge or y == math.huge
		or x == -math.huge or y == -math.huge then
		error("privacy_settings_drag_panel.point: x and y must be finite numbers", 2)
	end
	return string.format("%.1f,%.1f", x, y)
end

--- The arguments of the launcher role.
--- @param app_path string App bundle to drag.
--- @param x number Global x of the slot's top left corner.
--- @param y number Global y of the slot's top left corner.
--- @return table argv
function M.argv(app_path, x, y)
	return { "--permission-drag-panel", "--app", app_path, "--at", M.point(x, y) }
end

--- Terminates the running icon, if any.
function M.hide()
	local panel = _panel
	if panel == nil then return end
	_panel = nil
	panel.hiding = true
	local ok, accepted = pcall(panel.handle.terminate)
	if not ok or accepted ~= true then
		Logger.warn(LOG, "The drag icon of %s did not accept termination: %s.", panel.app_path, tostring(accepted))
	else
		Logger.info(LOG, "The drag icon of %s was hidden.", panel.app_path)
	end
end

--- Moves the running icon.
--- @param x number Global x of the slot's top left corner.
--- @param y number Global y of the slot's top left corner.
--- @return boolean moved
function M.move(x, y)
	local panel = _panel
	if panel == nil then return false end
	local at = M.point(x, y)
	if at == panel.at then return true end
	if panel.handle.set_input("at " .. at .. "\n") ~= true then
		Logger.error(LOG, "The drag icon of %s could not be moved.", panel.app_path)
		return false
	end
	panel.at = at
	return true
end

--- Shows the icon of one app bundle at a point, or moves it when it already shows that bundle.
--- @param app_path string Absolute .app path.
--- @param x number Global x of the slot's top left corner.
--- @param y number Global y of the slot's top left corner.
--- @return boolean shown True when the icon process runs.
--- @return string|nil detail Exact failure.
function M.show(app_path, x, y)
	if type(app_path) ~= "string" or not app_path:match("^/.+%.app$") then
		error("privacy_settings_drag_panel.show: app_path must be an absolute .app path", 2)
	end
	if _panel ~= nil and _panel.app_path == app_path then return M.move(x, y) end
	M.hide()
	local launcher, err, environment = require("keyboard.adapters.karabiner.lease_helper").resolve()
	if not launcher then
		Logger.error(LOG, "The drag icon of %s cannot start: launcher unavailable: %s.", app_path, tostring(err))
		return false, "launcher unavailable: " .. tostring(err)
	end
	Logger.start(LOG, "Showing the drag icon of %s…", app_path)
	local panel = { app_path = app_path, at = M.point(x, y) }
	panel.handle = require("core.process.adapters.shell_runner").spawn(launcher, M.argv(app_path, x, y),
		function(code, _, stderr)
			if _panel == panel then _panel = nil end
			if panel.hiding then
				Logger.info(LOG, "The drag icon of %s exited with %s.", app_path, tostring(code))
			else
				Logger.error(LOG, "The drag icon of %s exited by itself with %s: %s.", app_path, tostring(code),
					tostring(stderr))
			end
		end, nil, environment)
	if panel.handle.start() ~= true then
		Logger.error(LOG, "The drag icon of %s could not start.", app_path)
		return false, "the icon process could not start"
	end
	_panel = panel
	Logger.success(LOG, "The drag icon of %s is shown.", app_path)
	return true
end

--- @return boolean shown
function M.is_shown() return _panel ~= nil end

return M
