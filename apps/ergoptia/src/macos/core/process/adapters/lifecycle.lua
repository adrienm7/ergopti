--- core/process/adapters/lifecycle.lua

--- ==============================================================================
--- MODULE: ProcessLifecycle Adapter (Hammerspoon)
--- DESCRIPTION:
--- Hammerspoon implementation of the ProcessLifecycle port contract. Owns the
--- application watcher and optional window filter transactionally, and fans out
--- their events without allowing one subscriber exception to disappear or stop
--- healthy sibling subscribers.
---
--- FEATURES & RATIONALE:
--- 1. Transactional start: native handles are published as active only after the
---    corresponding start or subscription operation succeeds.
--- 2. Retryable stop: a failed native teardown retains the exact handle while
---    its ended session makes callbacks from that ambiguous handle inert.
--- 3. Visible callback isolation: subscribers run under xpcall with traceback and
---    every exception reaches the central file logger.
--- ==============================================================================

local M = {}

local hs     = hs
local Logger = require("core.logger.engine.logger")
local LifecycleCallbacks = require("core.process.engine.lifecycle_callbacks")
local ErrorDescription = require("diagnostics.engine.reports.error_description")

local LOG = "core.process.adapters.lifecycle"





-- =========================================
-- =========================================
-- ======= 1/ Internal State ===============
-- =========================================
-- =========================================

local _focus_callbacks    = {}
local _launch_callbacks   = {}
local _quit_callbacks     = {}
local _activate_callbacks = {}

-- One native source of events each: the handle still to be stopped, and the
-- session whose events are delivered. A handle without a session is cleanup debt.
local _apps    = { label = "Application watcher", debt = "application-watcher", release = "stop" }
local _windows = { label = "Window filter", debt = "window-filter", release = "unsubscribeAll" }

--- Calls each subscriber while the session that received the event is live.
--- A raising subscriber is logged and does not stop the next one.
--- @param live function Whether the session still delivers.
--- @param callbacks table Subscribers.
--- @param callback_class string Human-readable callback class for diagnostics.
--- @param ... any Arguments forwarded to the subscribers.
local function deliver(live, callbacks, callback_class, ...)
	for index = 1, #callbacks do
		if not live() then return end
		local ok, err = xpcall(callbacks[index], debug.traceback, ...)
		if not ok then
			Logger.error(LOG, "%s subscriber raised: %s.", callback_class, ErrorDescription.describe(err))
		end
	end
end

--- Ends the session of one source, then stops the exact handle it still owns.
--- @param source table Native source.
--- @return boolean True only when no handle remains.
local function release(source)
	source.session = nil
	local handle = source.handle
	if handle == nil then return true end
	local ok, result = xpcall(function() return handle[source.release](handle) end, debug.traceback)
	if not ok or result ~= handle then
		Logger.error(LOG, "%s stop failed; retaining the exact handle for retry: %s.", source.label,
			ErrorDescription.describe(result))
		return false
	end
	source.handle = nil
	return true
end

--- Builds and starts one source. Its handle is owned before it starts: a native
--- start may raise after it registered the callback, and must still be stopped.
--- @param source table Native source.
--- @param construct function fn(live) building the handle protected, as xpcall answers.
--- @param step string What begin does, for diagnostics.
--- @param begin function fn(handle, live) returning the handle once it runs.
--- @return boolean True once the source delivers its events.
local function acquire(source, construct, step, begin)
	local session = {}
	local function live() return source.session == session end
	local built, handle = construct(live)
	if not built or not handle then
		Logger.error(LOG, "%s creation failed: %s.", source.label, ErrorDescription.describe(handle))
		return false
	end
	source.handle = handle
	local ok, result = xpcall(begin, debug.traceback, handle, live)
	if not ok or result ~= handle then
		release(source)
		Logger.error(LOG, "%s %s failed: %s.", source.label, step, ErrorDescription.describe(result))
		return false
	end
	source.session = session
	return true
end

--- Reads one text of a window, empty when the read raises or gives no text.
local function text_of(read, window)
	local ok, text = pcall(read, window)
	return ok and type(text) == "string" and text or ""
end

--- The application and the title of a window, empty when they cannot be read.
--- @param window userdata|table|nil
--- @return string app_name
--- @return string title
local function describe_window(window)
	return text_of(function(win) return win:application():name() end, window),
		text_of(function(win) return win:title() end, window)
end




-- =========================================
-- =========================================
-- ======= 2/ Adapter Methods ==============
-- =========================================
-- =========================================

--- Registers a callback to be fired whenever the focused window changes.
--- @param callback function Called with an application name and window title.
function M.onFocusChange(callback)
	LifecycleCallbacks.add(_focus_callbacks, callback, Logger, LOG, "onFocusChange")
end

--- Registers a callback to be fired whenever an application is launched.
--- @param callback function Called with the application name.
function M.onAppLaunch(callback)
	LifecycleCallbacks.add(_launch_callbacks, callback, Logger, LOG, "onAppLaunch")
end

--- Registers a callback to be fired whenever an application terminates.
--- @param callback function Called with the application name.
function M.onAppQuit(callback)
	LifecycleCallbacks.add(_quit_callbacks, callback, Logger, LOG, "onAppQuit")
end

--- Registers a callback for application activation with the native app object.
--- @param callback function Called with the application name and object.
function M.onAppActivate(callback)
	LifecycleCallbacks.add(_activate_callbacks, callback, Logger, LOG, "onAppActivate")
end

--- Returns identity information about the currently focused application window.
--- @return table Identity fields, both empty strings on failure.
function M.getForegroundApp()
	local ok, window = pcall(function() return hs.window.focusedWindow() end)
	if not ok then
		Logger.error(LOG, "getForegroundApp(): unexpected error — %s", ErrorDescription.describe(window))
	end
	local app_name, title = describe_window(window)
	return { appId = app_name, windowTitle = title }
end

--- Watches the launch, the end and the activation of applications.
--- @return boolean started
local function watch_applications()
	return acquire(_apps, function(live)
		return xpcall(function()
			return hs.application.watcher.new(function(app_name, event_type, app_obj)
				if event_type == hs.application.watcher.launched then
					deliver(live, _launch_callbacks, "Application launch", app_name)
				elseif event_type == hs.application.watcher.terminated then
					deliver(live, _quit_callbacks, "Application quit", app_name)
				elseif event_type == hs.application.watcher.activated then
					deliver(live, _activate_callbacks, "Application activation", app_name, app_obj)
				end
			end)
		end, debug.traceback)
	end, "start", function(watcher) return watcher:start() end)
end

--- Watches the focused window.
--- @return boolean started
local function watch_windows()
	return acquire(_windows, function()
		return xpcall(function() return hs.window.filter.new() end, debug.traceback)
	end, "subscription", function(filter, live)
		return filter:subscribe(hs.window.filter.windowFocused, function(window)
			if live() then deliver(live, _focus_callbacks, "Window focus", describe_window(window)) end
		end)
	end)
end

--- Starts every watcher required by the currently registered callback classes.
--- @return boolean True only when every required native capability is active.
function M.start()
	local focus_required = #_focus_callbacks > 0
	local apps_live = _apps.session ~= nil
	if apps_live and (not focus_required or _windows.session) then return true end

	Logger.start(LOG, "Starting process lifecycle watchers…")
	for _, source in ipairs({ _apps, _windows }) do
		if not source.session and not release(source) then
			Logger.error(LOG, "start(): prior %s cleanup is still pending.", source.debt)
			return false
		end
	end

	if not apps_live and not watch_applications() then return false end
	if focus_required and not _windows.session and not watch_windows() then
		-- Only what this attempt started is given back.
		if not apps_live then release(_apps) end
		return false
	end
	Logger.success(LOG, "Process lifecycle watchers started.")
	return true
end

--- Stops the native watchers while retaining any handle whose teardown fails.
--- @return boolean True only when every exact native handle was released.
function M.stop()
	if not _apps.handle and not _windows.handle then return true end
	Logger.start(LOG, "Stopping process lifecycle watchers…")
	-- Both are released even when the first refuses: a single refusal must not
	-- leave two live watchers.
	local apps_stopped, windows_stopped = release(_apps), release(_windows)
	if not apps_stopped or not windows_stopped then
		Logger.error(LOG, "stop(): native watcher cleanup remains pending.")
		return false
	end
	Logger.success(LOG, "Process lifecycle watchers stopped.")
	return true
end

return M
