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
---    An exit nobody asked for is logged with the role's own reason. Only a
---    streaming hs.task keeps that input open: Hammerspoon closes the input of
---    any other task before it launches it, so the icon read the end of its
---    input and left at every launch, on every Mac (drag-icon-stdin-open).
--- 5. Never a relaunch loop: the assistant asks for the icon on every 500 ms
---    follow tick and every redraw, so an icon process that exits at once was
---    started again twice a second, each start of the AppKit role flashing a
---    Dock tile (field report 2026-12-20). Every launch goes through the shared
---    relaunch breaker: early exits back off, then stop with one error, and
---    gave_up() tells the assistant to show the + path alone until reset().
--- 6. The launcher it belongs to: the role shares the app's bundle, so a quit
---    sent to the app can reach the icon. It is told the launcher's process id
---    and passes that quit on (drag-icon-passes-quit-on).
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local RelaunchBreaker = require("core.process.engine.relaunch_breaker")

local LOG = "onboarding.adapters.privacy_settings_drag_panel"

-- Why show() did not show the icon, besides a launch failure.
M.WAITING = "the icon waits before its next launch"
M.GAVE_UP = "the icon exited early too often and is not launched again"

-- The running icon: { handle, app_path, at, hiding, said }, or nil. Pins the task.
local _panel = nil

-- The relaunch breaker of the icon process, built on first use.
local _breaker = nil

--- The breaker every launch of the icon goes through.
--- @return table breaker
local function breaker()
	if _breaker ~= nil then return _breaker end
	local Timings = require("core.timing.engine.timings")
	local Timer = require("core.events.timer_scheduler")
	_breaker = RelaunchBreaker.new({
		label = "The drag icon",
		max_attempts = Timings.count("ui", "permissions_assistant_drag_relaunch_attempts"),
		backoff_ms = Timings.ms("ui", "permissions_assistant_drag_relaunch_backoff_ms"),
		stable_ms = Timings.ms("ui", "permissions_assistant_drag_stable_ms"),
		now_ms = function() return Timer.now_ns() / 1e6 end,
		logger = Logger,
		tag = LOG,
	})
	return _breaker
end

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
--- @param launcher_pid string|nil Launcher process id, nil in a source run.
--- @return table argv
function M.argv(app_path, x, y, launcher_pid)
	local argv = { "--permission-drag-panel", "--app", app_path, "--at", M.point(x, y) }
	if launcher_pid ~= nil then
		argv[#argv + 1] = "--launcher"
		argv[#argv + 1] = launcher_pid
	end
	return argv
end

--- Terminates the running icon, if any.
function M.hide()
	local panel = _panel
	if panel == nil then return end
	_panel = nil
	panel.hiding = true
	-- A requested end is never a failed launch; settling it now lets another bundle launch at once.
	if panel.breaker ~= nil and panel.breaker == _breaker then panel.breaker.exited(true) end
	panel.breaker = nil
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
	local at = M.point(x, y)
	local guard = breaker()
	local admitted, refusal = guard.admit()
	if not admitted then
		-- Asked on every follow tick: a refusal is silent, the trip logged its one error.
		return false, refusal == RelaunchBreaker.TRIPPED and M.GAVE_UP or M.WAITING
	end
	local launcher, err, environment = require("keyboard.adapters.karabiner.lease_helper").resolve()
	if not launcher then
		guard.abandon()
		Logger.error(LOG, "The drag icon of %s cannot start: launcher unavailable: %s.", app_path, tostring(err))
		return false, "launcher unavailable: " .. tostring(err)
	end
	Logger.start(LOG, "Showing the drag icon of %s…", app_path)
	local panel = { app_path = app_path, at = at, said = "" }
	local launcher_pid = require("updater.engine.release_installer").launcher_pid()
	panel.handle = require("core.process.adapters.shell_runner").spawn(launcher, M.argv(app_path, x, y, launcher_pid),
		function(code, _, stderr)
			if _panel == panel then _panel = nil end
			-- A streaming task hands over what it says as it says it, so the exit alone may carry no reason.
			local detail = (type(stderr) == "string" and stderr ~= "" and stderr or panel.said):gsub("%s+$", "")
			if detail == "" then detail = "the role gave no reason" end
			-- A reset() since this launch started a new breaker generation; this exit is not its.
			if panel.breaker == _breaker then guard.exited(panel.hiding == true, detail) end
			if panel.hiding then
				Logger.info(LOG, "The drag icon of %s exited with %s.", app_path, tostring(code))
			else
				Logger.error(LOG, "The drag icon of %s exited by itself with %s: %s.", app_path, tostring(code), detail)
			end
		end,
		-- Streaming is what keeps the icon's standard input open (FEATURES 4).
		function(_, _, stderr)
			-- The role writes one line at a time and its last one names its end.
			if type(stderr) == "string" and stderr ~= "" then panel.said = stderr end
			return true
		end, environment)
	panel.breaker = guard
	if panel.handle.start() ~= true then
		guard.abandon()
		Logger.error(LOG, "The drag icon of %s could not start.", app_path)
		return false, "the icon process could not start"
	end
	_panel = panel
	Logger.success(LOG, "The drag icon of %s is shown.", app_path)
	return true
end

--- @return boolean shown
function M.is_shown() return _panel ~= nil end

--- @return boolean gave_up True once early exits stopped every launch until reset().
function M.gave_up() return _breaker ~= nil and _breaker.tripped() end

--- Hides the icon and forgets its early exits, for a new request from the user.
function M.reset()
	M.hide()
	_breaker = nil
end

return M
