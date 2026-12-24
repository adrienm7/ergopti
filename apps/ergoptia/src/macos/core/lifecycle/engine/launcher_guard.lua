--- core/lifecycle/engine/launcher_guard.lua

--- ==============================================================================
--- MODULE: Swift Launcher Liveness Guard
--- DESCRIPTION:
--- Keeps the embedded Hammerspoon process coupled to the exact ErgoptiPlus
--- launcher process that spawned it, including when Activity Monitor delivers
--- SIGKILL and Cocoa therefore cannot run applicationWillTerminate.
---
--- FEATURES & RATIONALE:
--- 1. Exact parent identity: a launcher-exported PID is the primary identity;
---    a live PID lookup must also expose the expected bundle identifier, while
---    its exact termination event remains authoritative after metadata vanishes.
--- 2. Race-free native observation: the application watcher is strongly held
---    and started before an immediate PID lookup closes the boot-time gap.
--- 3. Event-loss backstop: a low-frequency retained-instance probe catches a
---    missed termination event without PID re-trust, shell polling, or eventtap work.
--- 4. One-shot emergency path: all loss signals share one latch, and a throw
---    from injected teardown is caught and persisted through the central logger.
--- 5. Standalone development: a directly launched Hammerspoon without launcher
---    environment variables remains supported and does not invent a parent.
--- 6. Reopen signal: opening ErgoptiPlus again while it runs only activates the
---    running launcher, which has no window, so nothing appears. The same
---    watcher reports that activation of the exact launcher PID to one
---    listener, which lets a waiting boot show its instructions again.
--- 7. Requested quit: a quit the launcher receives from outside (Sparkle's
---    relaunch, a logout, osascript) arrives as a distributed notification
---    naming this runtime's process id. One handler runs the controlled exit,
---    and the launcher's own termination after it is expected, not a liveness
---    failure (MLC-002).
--- ==============================================================================

local M = {}

local hs = hs
local Logger = require("core.logger.engine.logger")

local LOG = "core.lifecycle.engine.launcher_guard"





-- =====================================
-- =====================================
-- ======= 1/ Constants ================
-- =====================================
-- =====================================

local LAUNCHER_PID_ENV = "ERGOPTI_LAUNCHER_PID"
local LAUNCHER_BUNDLE_ID_ENV = "ERGOPTI_LAUNCHER_BUNDLE_ID"

-- The application watcher is the immediate path; this timer only repairs an
-- event that macOS failed to deliver and therefore does not need a hot cadence
local BACKSTOP_INTERVAL_SEC = 2

-- macOS pid_t is a signed 32-bit integer
local MAX_PROCESS_ID = 2147483647





-- =====================================
-- =====================================
-- ======= 2/ Module State =============
-- =====================================
-- =====================================

local _initialized = false
local _managed_launch = false
local _emergency_requested = false
local _launcher_pid = nil
local _launcher_bundle_id = nil
local _launcher_app = nil
local _emergency_quit = nil
local _app_watcher = nil
local _backstop_timer = nil
local _backstop_committed = false
local _activation_listener = nil
local _quit_watcher = nil
local _quit_handler = nil
local _quit_requested = false





-- =====================================
-- =====================================
-- ======= 3/ Resource Lifecycle =======
-- =====================================
-- =====================================

--- Stops one native watcher or timer without allowing teardown failure to
--- abort the emergency path.
--- @param resource table|userdata|nil Native object exposing stop().
--- @param label string Developer-facing resource label.
--- @return boolean stopped Whether native release completed.
local function stop_resource(resource, label)
	if not resource then return true end
	local ok, result_or_err = xpcall(function() return resource:stop() end, debug.traceback)
	if not ok or result_or_err == false then
		Logger.error(LOG, "Failed to stop launcher %s; retaining it for retry: %s",
			label, tostring(result_or_err))
		return false
	end
	return true
end

--- Verifies one recurring native timer's observable running state. The boolean
--- branch exists only for the pure-Lua test adapter; unreadable userdata fails
--- closed because a chainable start/stop result is not a native-state verdict.
--- @param timer_handle table|userdata Native timer candidate.
--- @param expected boolean Required running state.
--- @return boolean matches
--- @return string|nil detail
local function backstop_running_matches(timer_handle, expected)
	local member_ok, member_or_err = pcall(function() return timer_handle.running end)
	if not member_ok then return false, tostring(member_or_err) end
	if type(member_or_err) == "boolean" and type(timer_handle) == "table" then
		if member_or_err == expected then return true end
		return false, string.format("running state was %s", tostring(member_or_err))
	end
	if type(member_or_err) ~= "function" then return false, "running() unavailable" end
	local probe_ok, running_or_err = xpcall(function()
		return member_or_err(timer_handle)
	end, debug.traceback)
	if not probe_ok or type(running_or_err) ~= "boolean" then
		return false, tostring(running_or_err)
	end
	if running_or_err ~= expected then
		return false, string.format("running() returned %s", tostring(running_or_err))
	end
	return true
end

--- Stops the exact PID-backstop timer and retains it until running() proves the
--- native capability is inactive.
--- @param timer_handle table|userdata Exact timer owned by this module.
--- @return boolean stopped
local function stop_backstop_timer(timer_handle)
	if not timer_handle then return true end
	local stop_ok, stopped_or_err = xpcall(function()
		return timer_handle:stop()
	end, debug.traceback)
	local state_stopped, state_detail = backstop_running_matches(timer_handle, false)
	if not stop_ok or stopped_or_err == false or not state_stopped then
		Logger.error(LOG,
			"Failed to stop launcher process-instance backstop; retaining it for retry: %s",
			tostring(not stop_ok and stopped_or_err
				or (stopped_or_err == false and "stop returned false")
				or state_detail))
		return false
	end
	return true
end

--- Releases every native liveness handle held strongly by this module.
--- Failed native stops remain retained so a later teardown pass can retry the
--- same object; logical callbacks are fenced separately by lifecycle state.
--- @return boolean complete Whether both native resources were released.
local function release_resources()
	local watcher = _app_watcher
	local timer = _backstop_timer
	local quit_watcher = _quit_watcher
	-- A queued tick must become inert before native stop can throw or refuse
	_backstop_committed = false
	local watcher_stopped = stop_resource(watcher, "application watcher")
	local timer_stopped = stop_backstop_timer(timer)
	local quit_stopped = stop_resource(quit_watcher, "quit request watcher")
	if watcher_stopped and _app_watcher == watcher then _app_watcher = nil end
	if timer_stopped and _backstop_timer == timer then _backstop_timer = nil end
	if quit_stopped and _quit_watcher == quit_watcher then _quit_watcher = nil end
	return watcher_stopped and timer_stopped and quit_stopped
end

--- Requests injected emergency teardown at most once for the whole Lua state.
--- @param reason string Stable machine-readable loss reason.
local function request_emergency_quit(reason)
	if _emergency_requested then return end
	_emergency_requested = true
	_managed_launch = false
	_launcher_app = nil
	release_resources()

	Logger.error(LOG, "Swift launcher liveness lost (%s) — requesting emergency quit.", reason)
	local ok, err = xpcall(function()
		_emergency_quit(reason)
	end, debug.traceback)
	if not ok then
		Logger.error(LOG, "Emergency quit callback raised: %s", tostring(err))
	end
end





-- =====================================
-- =====================================
-- ======= 4/ Identity Verification ====
-- =====================================
-- =====================================

--- Parses a canonical positive pid_t environment value.
--- @param raw string|nil Raw environment value.
--- @return integer|nil pid Validated process identifier.
local function parse_process_id(raw)
	if type(raw) ~= "string" or not raw:match("^[1-9]%d*$") then return nil end
	local pid = tonumber(raw)
	if not pid or pid > MAX_PROCESS_ID or pid % 1 ~= 0 then return nil end
	return pid
end

--- Reads an application PID through the native object without letting an API
--- exception escape an asynchronous watcher callback.
--- @param app table|userdata|nil Native application object.
--- @return integer|nil pid Observable process identifier.
local function read_application_pid(app)
	if not app then return nil end
	local ok, pid_or_err = xpcall(function() return app:pid() end, debug.traceback)
	if not ok then
		Logger.error(LOG, "Failed to read a watched application PID: %s", tostring(pid_or_err))
		return nil
	end
	return type(pid_or_err) == "number" and pid_or_err or nil
end

--- Strictly verifies the expected bundle identifier for one live PID lookup.
--- A terminated-event object may legitimately lose this metadata and therefore
--- does not use this live-process verifier.
--- @param app table|userdata Native application object for the exact live PID.
--- @return boolean matches Whether the observable identity is trustworthy.
--- @return string|nil failure Stable reason when identity cannot be trusted.
local function bundle_identity_matches(app)
	local ok, bundle_or_err = xpcall(function() return app:bundleID() end, debug.traceback)
	if not ok then
		Logger.error(LOG, "Failed to read live launcher bundle ID: %s", tostring(bundle_or_err))
		return false, "launcher_identity_unverifiable"
	end

	if type(bundle_or_err) ~= "string" or bundle_or_err == "" then
		Logger.error(LOG, "Live launcher bundle ID is not observable — refusing PID-only trust.")
		return false, "launcher_identity_unverifiable"
	end

	if bundle_or_err ~= _launcher_bundle_id then
		return false, "launcher_identity_mismatch"
	end
	return true, nil
end

--- Resolves and verifies the exact launcher through Hammerspoon's native
--- process lookup.
--- @return table|userdata|nil app Verified application object.
--- @return string|nil failure Stable failure reason when verification fails.
local function resolve_launcher()
	if not hs or not hs.application
		or type(hs.application.applicationForPID) ~= "function" then
		Logger.error(LOG, "Native applicationForPID lookup is unavailable.")
		return nil, "launcher_probe_unavailable"
	end

	local ok, app_or_err = xpcall(function()
		return hs.application.applicationForPID(_launcher_pid)
	end, debug.traceback)
	if not ok then
		Logger.error(LOG, "Native launcher PID lookup raised: %s", tostring(app_or_err))
		return nil, "launcher_probe_failed"
	end
	if not app_or_err then return nil, "launcher_missing" end
	local bundle_matches, bundle_failure = bundle_identity_matches(app_or_err)
	if not bundle_matches then
		if bundle_failure == "launcher_identity_mismatch" then
			Logger.error(LOG,
				"PID %d no longer belongs to launcher bundle %s.",
				_launcher_pid, tostring(_launcher_bundle_id))
		end
		return nil, bundle_failure
	end
	return app_or_err, nil
end

--- Checks the exact parent instance retained at initialization. Hammerspoon
--- application objects remain tied to one process instance even after a later
--- application reuses its PID, so the recurring check must never re-resolve and
--- trust a fresh same-bundle process.
--- @return boolean alive Whether the exact launcher is still live.
local function check_launcher()
	if not _managed_launch or _emergency_requested then return false end
	if not _launcher_app then
		local app, failure = resolve_launcher()
		if not app then
			request_emergency_quit(failure)
			return false
		end
		_launcher_app = app
	end

	local ok, running_or_err = xpcall(function()
		return _launcher_app:isRunning()
	end, debug.traceback)
	if not ok then
		Logger.error(LOG, "Failed to probe exact launcher instance: %s", tostring(running_or_err))
		request_emergency_quit("launcher_probe_failed")
		return false
	end
	if running_or_err ~= true then
		request_emergency_quit("launcher_missing")
		return false
	end
	return true
end





-- =====================================
-- =====================================
-- ======= 5/ Async Boundaries =========
-- =====================================
-- =====================================

--- Handles native application events after matching the exact launcher PID.
--- @param _ string Application name, deliberately not used as identity.
--- @param event_type any Native watcher event constant.
--- @param app table|userdata|nil Native application object.
local function handle_application_event(_, event_type, app)
	if not _managed_launch or _emergency_requested then return end
	if event_type == hs.application.watcher.activated then
		local listener = _activation_listener
		if listener == nil or read_application_pid(app) ~= _launcher_pid then return end
		local ok, err = xpcall(listener, debug.traceback)
		if not ok then
			Logger.error(LOG, "Launcher activation listener raised: %s", tostring(err))
		end
		return
	end
	if event_type ~= hs.application.watcher.terminated then return end

	local pid = read_application_pid(app)
	if pid == nil then
		-- The official watcher contract permits a nil application object. Probe
		-- the retained exact instance immediately so launcher SIGKILL does not wait
		-- for the periodic backstop; unrelated terminations leave it running.
		check_launcher()
		return
	end
	if pid ~= _launcher_pid then return end
	-- The launcher asked for this quit: its end follows the controlled exit
	-- already under way, and is not a liveness failure (MLC-002).
	if _quit_requested then
		Logger.info(LOG, "Swift launcher ended after the quit it requested.")
		_managed_launch = false
		_launcher_app = nil
		release_resources()
		return
	end
	-- macOS may discard bundle metadata before publishing `terminated`; the
	-- matching event PID itself is the exact process whose liveness was lost
	request_emergency_quit("launcher_terminated")
end

--- Runs the controlled exit the launcher asked this exact runtime for.
--- @param _ string Notification name.
--- @param object any The requested runtime's process id, as text.
local function handle_quit_request(_, object)
	if not _managed_launch or _emergency_requested or _quit_requested then return end
	local own_ok, own_pid = pcall(function() return hs.processInfo.processID end)
	if not own_ok or tostring(object) ~= tostring(own_pid) then return end
	_quit_requested = true
	local handler = _quit_handler
	if handler == nil then
		Logger.error(LOG, "The launcher requested a quit before its handler was registered.")
		return
	end
	Logger.info(LOG, "The Swift launcher requested the controlled exit.")
	local ok, err = xpcall(handler, debug.traceback)
	if not ok then Logger.error(LOG, "Launcher quit handler raised: %s", tostring(err)) end
end

--- Guards the native application callback because Hammerspoon otherwise sends
--- callback exceptions only to its Console, bypassing the file logger.
--- @param ... any Native application watcher callback arguments.
local function guarded_application_event(...)
	local ok, err = xpcall(handle_application_event, debug.traceback, ...)
	if not ok then
		Logger.error(LOG, "Uncaught launcher application-watcher callback error: %s", tostring(err))
	end
end

--- Guards the recurring backstop for the same async error-visibility reason.
local function guarded_backstop_check()
	local ok, err = xpcall(check_launcher, debug.traceback)
	if not ok then
		Logger.error(LOG, "Uncaught launcher PID-backstop callback error: %s", tostring(err))
	end
end

--- Creates and starts the strongly retained native application watcher.
--- @return boolean started Whether the watcher is active.
--- Starts the watcher of the launcher's quit requests (Identifiers).
--- @return boolean armed
local function arm_quit_watcher()
	local notifications = hs.distributednotifications
	if type(notifications) ~= "table" or type(notifications.new) ~= "function" then
		Logger.error(LOG, "hs.distributednotifications is unavailable — no launcher quit request is heard.")
		return false
	end
	local name = require("core.text.engine.identifiers").macos_notifications.launcher_quit_request
	local ok, start_err = xpcall(function()
		-- Owned before its start: one that turns it on and then raises must still be
		-- stopped by release_resources().
		_quit_watcher = notifications.new(function(...)
			local guarded_ok, err = xpcall(handle_quit_request, debug.traceback, ...)
			if not guarded_ok then Logger.error(LOG, "Launcher quit request raised: %s", tostring(err)) end
		end, name)
		_quit_watcher:start()
	end, debug.traceback)
	if not ok then
		Logger.error(LOG, "Launcher quit request watcher could not start: %s", tostring(start_err))
		return false
	end
	return true
end

local function arm_application_watcher()
	if not hs or not hs.application or not hs.application.watcher
		or type(hs.application.watcher.new) ~= "function" then
		Logger.error(LOG, "Native application watcher is unavailable.")
		return false
	end

	local ok, err = xpcall(function()
		local watcher = hs.application.watcher.new(guarded_application_event)
		if not watcher then error("watcher constructor returned nil") end
		_app_watcher = watcher
		if not watcher:start() then error("watcher start returned a false value") end
	end, debug.traceback)
	if not ok then
		Logger.error(LOG, "Failed to arm launcher application watcher: %s", tostring(err))
		release_resources()
		return false
	end
	return true
end

--- Creates the strongly retained low-frequency exact-instance backstop. The native
--- terminated callback may legally receive a nil application object, so the
--- retained liveness probe is part of the safety mechanism, not optional telemetry.
--- @return boolean armed Whether the backstop is retained.
local function arm_backstop_timer()
	if not hs or not hs.timer or type(hs.timer.new) ~= "function" then
		Logger.error(LOG, "Launcher process-instance backstop is unavailable.")
		return false
	end

	local candidate = nil
	local construct_ok, candidate_or_err = xpcall(function()
		return hs.timer.new(BACKSTOP_INTERVAL_SEC, function()
			if _backstop_committed ~= true or _backstop_timer ~= candidate then return end
			guarded_backstop_check()
		end)
	end, debug.traceback)
	if not construct_ok or not candidate_or_err then
		Logger.error(LOG, "Failed to arm launcher process-instance backstop: %s",
			tostring(candidate_or_err or "timer constructor returned nil"))
		return false
	end

	candidate = candidate_or_err
	-- This raw timer is required before the runtime callback wrapper and adapter
	-- exist. Publish exact ownership before start so partial activation remains
	-- stoppable even if start() then raises
	_backstop_timer = candidate
	local start_ok, started_or_err = xpcall(function()
		if type(candidate.start) ~= "function" then
			error("timer candidate has no start method")
		end
		return candidate:start()
	end, debug.traceback)
	local state_started, state_detail = backstop_running_matches(candidate, true)
	if not start_ok or not started_or_err or not state_started then
		Logger.error(LOG, "Failed to start launcher process-instance backstop: %s",
			tostring(not start_ok and started_or_err
				or (not started_or_err and "timer start returned false")
				or state_detail))
		release_resources()
		return false
	end
	_backstop_committed = true
	return true
end





-- =====================================
-- =====================================
-- ======= 6/ Public Lifecycle =========
-- =====================================
-- =====================================

--- Initializes and arms the launcher guard when the Swift launcher exported an
--- exact PID. Without that variable this module is intentionally inert so its
--- lifecycle can be tested in isolation; root boot independently requires the
--- complete native logger authority before it can arm the full driver.
--- @param emergency_quit function Callback invoked once with a reason string.
--- @return boolean started Whether the isolated no-parent mode or guard committed.
function M.init(emergency_quit)
	if _initialized then
		Logger.warn(LOG, "init() called more than once — ignoring duplicate call.")
		return false
	end
	Logger.start(LOG, "Initializing Swift launcher liveness guard…")
	if type(emergency_quit) ~= "function" then
		Logger.error(LOG, "init(): emergency_quit must be a function — guard not armed.")
		return false
	end

	_initialized = true
	_emergency_quit = emergency_quit
	local raw_pid = os.getenv(LAUNCHER_PID_ENV)
	if raw_pid == nil or raw_pid == "" then
		Logger.success(LOG, "Swift launcher liveness guard disabled: no parent PID was supplied.")
		return true
	end

	_launcher_pid = parse_process_id(raw_pid)
	if not _launcher_pid then
		_managed_launch = true
		Logger.error(LOG, "Invalid %s value %q — failing closed.",
			LAUNCHER_PID_ENV, tostring(raw_pid))
		request_emergency_quit("launcher_pid_invalid")
		return false
	end

	local raw_bundle_id = os.getenv(LAUNCHER_BUNDLE_ID_ENV)
	if type(raw_bundle_id) ~= "string" or raw_bundle_id == "" then
		_managed_launch = true
		Logger.error(LOG, "Missing %s value for managed launch — failing closed.",
			LAUNCHER_BUNDLE_ID_ENV)
		request_emergency_quit("launcher_bundle_id_invalid")
		return false
	end
	_launcher_bundle_id = raw_bundle_id
	_managed_launch = true

	if not arm_application_watcher() then
		request_emergency_quit("launcher_watcher_unavailable")
		return false
	end
	if not arm_quit_watcher() then
		request_emergency_quit("launcher_quit_watcher_unavailable")
		return false
	end

	-- Starting the watcher before this lookup closes both sides of the boot race
	if not check_launcher() then return false end
	if not arm_backstop_timer() then
		request_emergency_quit("launcher_backstop_unavailable")
		return false
	end

	Logger.success(LOG, "Swift launcher liveness guard armed for PID %d.", _launcher_pid)
	return true
end

--- Calls a listener each time the exact launcher is activated, which is what
--- opening ErgoptiPlus again does while it runs. One listener at a time.
--- @param listener function Called with no argument on each activation.
--- @return function|nil stop Removes this listener; nil when refused.
--- @return string|nil detail Exact refusal when stop is nil.
function M.watch_activation(listener)
	if type(listener) ~= "function" then return nil, "listener must be a function" end
	if not _managed_launch or _emergency_requested then
		return nil, "no launcher is being watched"
	end
	if _activation_listener ~= nil then
		return nil, "a launcher activation listener is already registered"
	end
	_activation_listener = listener
	return function()
		if _activation_listener == listener then _activation_listener = nil end
	end
end

--- Registers the controlled exit run when the launcher requests a quit.
--- @param handler function Called once, with no argument.
--- @return boolean registered
--- @return string|nil detail Exact refusal.
function M.watch_quit_request(handler)
	if type(handler) ~= "function" then return false, "handler must be a function" end
	if _quit_handler ~= nil then return false, "a launcher quit handler is already registered" end
	_quit_handler = handler
	return true
end

--- Detaches native liveness resources before an ordinary Hammerspoon shutdown.
--- Without this explicit transition, the launcher's normal termination event
--- can race Hammerspoon's own shutdown callback and invoke teardown twice.
--- Idempotent so emergency teardown may call it after the guard already released
--- its resources.
function M.stop()
	_managed_launch = false
	_launcher_app = nil
	_activation_listener = nil
	return release_resources()
end

return M
