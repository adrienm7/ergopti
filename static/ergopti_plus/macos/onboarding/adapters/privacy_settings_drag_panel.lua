--- onboarding/adapters/privacy_settings_drag_panel.lua

--- ==============================================================================
--- MODULE: Privacy Settings Drag Panel
--- DESCRIPTION:
--- Shows and hides the launcher's floating panel whose app icon the user drags
--- into a System Settings privacy list (PermissionDragPanel.swift).
---
--- FEATURES & RATIONALE:
--- 1. A native panel: Hammerspoon has no drag source, and a web page's drag
---    carries a URL string where the privacy lists want the file URL of an app
---    bundle. The launcher's role is a real NSDraggingSource.
--- 2. One panel: showing another target retires the current one first.
--- 3. Owned process: the task is pinned until its exit, its standard input is
---    left open so the panel leaves with the runtime, and hide() terminates it.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")

local LOG = "onboarding.adapters.privacy_settings_drag_panel"

-- The running panel: { handle, app_path }, or nil. Pins the task.
local _panel = nil

--- The arguments of the launcher role.
--- @param app_path string App bundle to drag.
--- @param name string Name shown under the icon.
--- @param hint string One-line instruction.
--- @return table argv
function M.argv(app_path, name, hint)
	return { "--permission-drag-panel", "--app", app_path, "--hint", hint, "--name", name }
end

--- Terminates the running panel, if any.
function M.hide()
	local panel = _panel
	if panel == nil then return end
	_panel = nil
	local ok, accepted = pcall(panel.handle.terminate)
	if not ok or accepted ~= true then
		Logger.warn(LOG, "The drag panel of %s did not accept termination: %s.", panel.app_path, tostring(accepted))
	else
		Logger.info(LOG, "The drag panel of %s was hidden.", panel.app_path)
	end
end

--- Shows the panel of one app bundle, replacing any other.
--- @param app_path string Absolute .app path.
--- @param name string Name shown under the icon.
--- @param hint string One-line instruction.
--- @return boolean shown True when the panel process started.
--- @return string|nil detail Exact failure.
function M.show(app_path, name, hint)
	if type(app_path) ~= "string" or not app_path:match("^/.+%.app$") then
		error("privacy_settings_drag_panel.show: app_path must be an absolute .app path", 2)
	end
	M.hide()
	local launcher, err, environment = require("keyboard.adapters.karabiner.lease_helper").resolve()
	if not launcher then return false, "launcher unavailable: " .. tostring(err) end
	Logger.start(LOG, "Showing the drag panel of %s…", app_path)
	local panel = { app_path = app_path }
	panel.handle = require("core.process.adapters.shell_runner").spawn(launcher, M.argv(app_path, name, hint),
		function(code)
			if _panel == panel then _panel = nil end
			Logger.info(LOG, "The drag panel of %s exited with %s.", app_path, tostring(code))
		end, nil, environment)
	if panel.handle.start() ~= true then
		Logger.error(LOG, "The drag panel of %s could not start.", app_path)
		return false, "the panel process could not start"
	end
	_panel = panel
	Logger.success(LOG, "The drag panel of %s is shown.", app_path)
	return true
end

--- @return boolean shown
function M.is_shown() return _panel ~= nil end

return M
