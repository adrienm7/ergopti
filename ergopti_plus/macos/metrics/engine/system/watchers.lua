--- metrics/engine/system/watchers.lua

--- ==============================================================================
--- MODULE: Keystats Hardware Watchers And Sensors
--- DESCRIPTION:
--- Owns the keystats's background sensor layer: the once-per-second maintenance
--- and idle timers, the system sleep/wake/lock caffeinate callback, and the
--- Wi-Fi / battery / spaces / audio hardware watchers. Extracted from
--- keystats/init.lua so the core event-tap engine stays focused on intercepting
--- keystrokes, while this module is the single owner of the sensor handles and
--- their throttle/day-rotation bookkeeping.
---
--- FEATURES & RATIONALE:
--- 1. Single owner of sensor handles — the four hardware watcher handles and the
---    audio-active flag live here only, so ../init.lua can never leave a dangling
---    watcher and teardown happens through one stop_hardware_watchers() path.
--- 2. Pause-aware throughout — every timer and watcher callback gates on the
---    injected _is_paused() predicate so no sensor event reaches the log while
---    the user has explicitly suspended the keystats.
--- 3. Self-contained day rotation — _current_day and the system-load poll throttle
---    are private to this module, keeping the midnight-rotation invariant (flush
---    before rollover, never touching in-flight synth/enabled state) local.
--- ==============================================================================

local M = {}

local hs      = hs
local Logger  = require("core.logger.engine.logger")
local InitGuard = require("core.lifecycle.engine.init_guard")
local Timings = require("core.timing.engine.timings")
local TaskLifecycle = require("core.process.adapters.task_lifecycle")
local TimerScheduler = require("core.events.timer_scheduler")
local LOG     = "keystats.watchers"

-- GC root for live hs.task objects. A task not referenced from a GC root can be
-- collected mid-run, which kills the subprocess so its completion callback never
-- fires. Canonical spelling recognised by tests/meta/lua_safety/test_gc_retention.lua;
-- entries are released when the callback runs or the launch is refused.
local _active_tasks = {}


-- Timing thresholds come from the shared cross-driver registry
-- (_shared/core/timing/data/constants.toml [keystats]) so the AHK and macOS
-- keystatss stay in sync; mirrored from keystats/init.lua.
-- Typing session idle threshold before a "micro-idle" event is logged (30 s)
local MICRO_IDLE_TIMEOUT_MS      = Timings.ms("keystats", "micro_idle_timeout_ms")
-- Detach an unfinished typing run after two idle minutes, before session end.
local AUTO_FLUSH_IDLE_MS         = Timings.ms("keystats", "auto_flush_idle_ms")
-- Typing session idle threshold before the session is considered fully ended (5 min)
local SESSION_TIMEOUT_MS         = Timings.ms("keystats", "session_timeout_ms")
-- Minimum gap between system-load polls to avoid spawning top too often (5 min)
local SYSTEM_LOAD_POLL_INTERVAL_MS = Timings.ms("keystats", "system_load_poll_ms")
-- The two session limits, as the session machine takes them.
local SESSION_LIMITS = { micro_idle_ms = MICRO_IDLE_TIMEOUT_MS, session_timeout_ms = SESSION_TIMEOUT_MS }
-- macOS needs one runloop turn after wake/unlock before AX reports foreground truth
local CONTEXT_REFRESH_DELAY_SEC = 0.05

-- Injected shared state and the pause predicate, both wired in M.init().
local PrivacyContext = require("metrics.engine.privacy.context")
local _state     = nil
local _is_paused = nil

-- Log manager reference; the engine drains all sensor events through it.
local LogManager = require("metrics.engine.journal.log_manager")
local SessionMachine = require("metrics.engine.session_machine")

--- Hands a session row to the log manager bound at call time.
--- @param entry table One events_session entry.
--- @return boolean accepted
local function append_session_log(entry) return LogManager.append_log(entry) end

-- Window topology and capture presence ride the hardware lifecycle and the
-- maintenance tick: it starts and stops with the hardware watchers.
local TopologyWatcher = require("metrics.adapters.topology_watcher")
-- Internet and VPN transitions follow the same lifecycle and tick.
local NetworkWatcher = require("metrics.adapters.network_watcher")

-- Hardware watcher handles owned exclusively by this module
local _wifi_watcher         = nil
local _battery_watcher      = nil
local _spaces_watcher       = nil
local _audio_watcher_active = false
local _audio_callback_installed = false
local _audio_device = nil
local _audio_device_busy = false
local _audio_rearm_needed = false
local _audio_rearm_reported = false
local _audio_rearm_version = 0
local reconcile_audio_device
local _hardware_watchers_enabled = false
local _hardware_generation = 0
local _context_refresh_generation = 0

-- Wake/unlock continuations share the hardware lifecycle. A handle remains in
-- this table until TimerScheduler confirms exact native cancellation.
local _context_refresh_timers = {}

-- Day boundary tracker for the midnight rotation
local _current_day          = os.date("%Y-%m-%d")
local _rotation_announced     = false
local _rotation_wait_reported = false

-- Throttle for the expensive system-load poll
local _last_system_load_poll_ms = 0





-- ===========================================
-- ===========================================
-- ======= 1/ Guard And Initialization =======
-- ===========================================
-- ===========================================

--- Guards every public function against being called before M.init().
--- @param func_name string The calling function name for the error message.
--- @return boolean False if dependencies are not ready, true otherwise.
local function require_state(func_name)
	return InitGuard.ready(Logger, LOG, _state and _is_paused, func_name, "M.init()", "dependencies not initialized")
end

--- Returns whether one hardware callback still belongs to the live runtime.
--- @param generation integer Generation captured when its watcher was created.
--- @return boolean allowed True only for the committed, enabled generation.
local function hardware_callback_allowed(generation)
	return _hardware_watchers_enabled == true
		and generation == _hardware_generation
		and _state ~= nil
		and _state.is_enabled == true
		and _state.collection_suspended ~= true
		and not _is_paused()
end

--- Initializes the watcher layer with its two injected dependencies.
--- Must be called before any timer/watcher callback fires.
--- @param core_state table The shared state object from ../init.lua.
--- @param is_paused_fn function Predicate returning true while the script is paused.
function M.init(core_state, is_paused_fn)
	Logger.start(LOG, "Initializing keystats watchers…")
	if type(core_state) ~= "table" then
		Logger.error(LOG, "M.init(): core_state must be a table — watchers non-functional.")
		return false
	end
	if type(is_paused_fn) ~= "function" then
		Logger.error(LOG, "M.init(): is_paused_fn must be a function — watchers non-functional.")
		return false
	end
	if _state then
		Logger.warn(LOG, "M.init() called more than once — ignoring duplicate call.")
		return _state == core_state and _is_paused == is_paused_fn
	end
	_state     = core_state
	_is_paused = is_paused_fn
	Logger.success(LOG, "Keystats watchers initialized.")
	return true
end





-- ================================================
-- ================================================
-- ======= 2/ Hardware Watchers And Sensors =======
-- ================================================
-- ================================================

--- Polls mouse position and accumulates the physical travel distance.
--- Called every second via the maintenance timer.
local function poll_mouse_distance()
	-- The user's metrics pause owns every sensor, not only typing. Forgetting the
	-- last sample makes the first sample after resume a fresh seed, so travel made
	-- while paused is never credited to the next admitted entry.
	if _state.collection_suspended == true then
		_state.last_mouse_pos = nil
		return
	end
	local current_pos = hs.mouse.absolutePosition()
	if _state.last_mouse_pos then
		local dx   = current_pos.x - _state.last_mouse_pos.x
		local dy   = current_pos.y - _state.last_mouse_pos.y
		local dist = math.sqrt(dx * dx + dy * dy)
		if dist > 0 then _state.mouse_distance_px = _state.mouse_distance_px + dist end
	end
	_state.last_mouse_pos = current_pos
end

--- Polls CPU usage via `top` and logs it as a system event.
--- Throttled to at most once per SYSTEM_LOAD_POLL_INTERVAL_MS to avoid spawning
--- a subprocess every 10 seconds.
local function poll_system_load()
	local now_ms = hs.timer.absoluteTime() / 1000000
	if (now_ms - _last_system_load_poll_ms) < SYSTEM_LOAD_POLL_INTERVAL_MS then return end
	_last_system_load_poll_ms = now_ms

	-- Declared before the closure so the callback can release its own pin
	-- (closure-before-local rule) rather than binding a nil global.
	local load_task
	local generation = _hardware_generation
	load_task = TaskLifecycle.native("Keystats system-load sample", "/usr/bin/top", function(exit_status, stdout, _)
		if load_task then _active_tasks[load_task] = nil end
		Logger.pcall(LOG, function()
			if not hardware_callback_allowed(generation) then return end
			-- Poll admission bounds these diagnostics to one completion per interval;
			-- never include subprocess output, which may contain private environment data
			if exit_status ~= 0 then
				Logger.error(LOG, "System-load sample rejected: top exited with exit status %s.",
					tostring(exit_status))
				return
			end
			stdout = type(stdout) == "string" and stdout or ""
			local cpu_user = tonumber(stdout:match("CPU usage:%s*([%d%.]+)%%%s*user"))
			local mem_used = stdout:match("PhysMem:%s*(%S+)%s+used")
			local valid_memory = mem_used and (mem_used:match("^%d+[BKMGTP]?$")
				or mem_used:match("^%d+%.%d+[BKMGTP]?$"))
			if not cpu_user or cpu_user < 0 or cpu_user > 100 or not valid_memory then
				Logger.error(LOG, "System-load sample rejected: top returned incomplete or invalid metrics.")
				return
			end
			LogManager.log_system_event("system_load", {
				cpu_user_percent = cpu_user,
				mem_used         = mem_used,
			})
			Logger.debug(LOG, "System-load sample recorded (CPU user=%.1f%%, memory=%s).",
				cpu_user, mem_used)
		end)
	end, { "-l", "1", "-n", "0" })
	if load_task then
		_active_tasks[load_task] = true
		if not TaskLifecycle.start(load_task, "Keystats system-load sample") then
			_active_tasks[load_task] = nil
		end
	end
end

--- Idle check: runs every IDLE_CHECK_INTERVAL_SEC seconds.
--- Logs micro-idle events and clears abandoned sessions.
function M.check_idle()
	if not require_state("check_idle") then return end
	if _hardware_watchers_enabled and _audio_rearm_needed and reconcile_audio_device then
		reconcile_audio_device(_hardware_generation)
	end
	if _is_paused() then return end
	local now = hs.timer.absoluteTime() / 1000000

	if _state.session_last_active > 0 then
		local idle_ms = now - _state.session_last_active
		-- The typing run is stored before its session can end.
		if (idle_ms > AUTO_FLUSH_IDLE_MS or idle_ms > SESSION_TIMEOUT_MS) and #_state.buffer_events > 0 then
			LogManager.flush_buffer()
		end
		local transition = SessionMachine.tick(_state, append_session_log, SESSION_LIMITS, now)
		if transition == "idle_start" then
			Logger.debug(LOG, "Micro-idle started (%.0f ms since the last input).", idle_ms)
		elseif transition == "session_end" then
			Logger.debug(LOG, "Typing session ended after %.0f ms of inactivity.", idle_ms)
		end
	end

	poll_system_load()
end

--- Splits the foreground-app interval before the old day can be archived.
--- A failed split keeps the rollover transaction open for the next maintenance
--- tick; advancing `_current_day` would otherwise make the lost interval
--- impossible to recover.
--- @return boolean completed True when the split boundary ran without raising.
local function split_active_app_interval()
	local loaded, tracker_or_error = pcall(require, "metrics.engine.context_tracker")
	if not loaded then
		Logger.error(LOG, "Midnight app-interval split failed: context tracker unavailable: %s.",
			tostring(tracker_or_error))
		return false
	end
	local tracker = tracker_or_error
	if type(tracker.split_active_app_at_midnight) ~= "function" then
		Logger.error(LOG,
			"Midnight app-interval split failed: context tracker has no split boundary.")
		return false
	end
	local split_ok, split_error = xpcall(function()
		tracker.split_active_app_at_midnight(_current_day)
	end, debug.traceback)
	if not split_ok then
		Logger.error(LOG, "Midnight app-interval split failed: %s.", tostring(split_error))
		return false
	end
	return true
end

--- Day-rotation check: runs every second via the maintenance timer.
--- When midnight passes, flushes and archives the previous day's data.
function M.perform_maintenance()
	if not require_state("perform_maintenance") then return end
	-- A paused script polls no sensor, and the first poll after the resume is a
	-- fresh seed: kept, the last position credited the travel of the pause.
	if _is_paused() then
		_state.last_mouse_pos = nil
		return
	end
	local today = os.date("%Y-%m-%d")
	if _current_day ~= today then
		-- One START per rotation: a recovery can hold it for many ticks.
		if not _rotation_announced then
			_rotation_announced = true
			Logger.start(LOG, "Midnight rotation: archiving %s…", _current_day)
		end
		-- Credit the part of the current foreground interval that belongs to the
		-- previous calendar day before the log is rotated. Without this split, a
		-- user who stays in one app over midnight has all of that time assigned to
		-- the day of their next app switch.
		if not split_active_app_interval() then return end
		LogManager.flush_buffer()
		-- New model: day_rollover drains today.log into data.sql + sqlite,
		-- then deletes today.log. The in-memory today_idx / ngram context
		-- are reset because the next day starts fresh — but only once the
		-- drain actually completes. A stalled drain returns false, and every
		-- resumption bookmark (today_idx, ngram_context, _current_day) must
		-- stay untouched so the very next maintenance tick retries the same
		-- rollover instead of silently skipping straight to "today" (G1, G2).
		local rolled_over, reason = LogManager.day_rollover()
		if rolled_over then
			_state.today_idx     = {}
			_state.ngram_context = nil
			_current_day = today
			_rotation_announced, _rotation_wait_reported = false, false
			Logger.success(LOG, "Midnight rotation complete — now tracking %s.", today)
		elseif reason == LogManager.ROLLOVER_WAITS_FOR_RECOVERY then
			if not _rotation_wait_reported then
				_rotation_wait_reported = true
				Logger.info(LOG, "Midnight rotation waits for the aggregate cache recovery; today.log keeps every event.")
			end
		else
			Logger.warn(LOG, "Midnight rotation stalled — will retry on next maintenance tick.")
		end
	end
	poll_mouse_distance()
	-- Paced by the watcher itself; only a live, admitted hardware generation records.
	if hardware_callback_allowed(_hardware_generation) then
		local ticked, reason = xpcall(TopologyWatcher.tick, debug.traceback)
		if not ticked then Logger.error(LOG, "Window topology tick failed: %s.", tostring(reason)) end
		local sampled, failure = xpcall(NetworkWatcher.tick, debug.traceback)
		if not sampled then Logger.error(LOG, "Connectivity tick failed: %s.", tostring(failure)) end
	end
end

--- Contains a native hardware callback and routes failures to the file logger.
--- @param label string Hardware source for diagnostics.
--- @param generation integer Generation captured by the callback.
--- @param callback function Callback body.
local function run_hardware_callback(label, generation, callback)
	local ok, err = xpcall(function()
		if not hardware_callback_allowed(generation) then return end
		callback()
	end, debug.traceback)
	if not ok then
		Logger.error(LOG, "%s watcher callback failed: %s.", label, tostring(err))
	end
end

--- Cancels every wake/unlock continuation while retaining refused handles.
--- @return boolean settled True only when every exact timer was released.
local function cancel_context_refresh_timers()
	local snapshot = {}
	for handle in pairs(_context_refresh_timers) do
		snapshot[#snapshot + 1] = handle
	end
	local settled = true
	for _, handle in ipairs(snapshot) do
		local ok, cancelled = xpcall(function()
			return TimerScheduler.cancel(handle)
		end, debug.traceback)
		if ok and cancelled == true then
			_context_refresh_timers[handle] = nil
		else
			settled = false
			Logger.error(LOG,
				"Context-refresh timer cleanup failed; exact timer retained: %s.",
				tostring(ok and cancelled or cancelled))
		end
	end
	return settled
end

--- Schedules one lifecycle-owned post-wake foreground-context refresh.
--- @param reason string Wake or unlock diagnostic label.
--- @return boolean committed True only when a timer owns the continuation.
local function schedule_context_refresh(reason)
	_context_refresh_generation = _context_refresh_generation + 1
	local refresh_generation = _context_refresh_generation
	local hardware_generation = _hardware_generation
	local timer_committed = false
	if not cancel_context_refresh_timers() then
		_state.is_secure_field = true
		Logger.error(LOG, "%s context refresh blocked by prior timer cleanup debt.", reason)
		return false
	end

	local handle
	local scheduled, candidate, committed = xpcall(function()
		return TimerScheduler.after(CONTEXT_REFRESH_DELAY_SEC, function()
			if timer_committed ~= true then return end
			-- TimerScheduler fences the user callback before native stop. A refused
			-- stop leaves handle.timer live; retain it and fail closed until teardown
			if handle and handle.timer ~= nil then
				_state.is_secure_field = true
				Logger.error(LOG,
					"%s context refresh blocked by timer cleanup debt.", reason)
				return
			end
			if handle then _context_refresh_timers[handle] = nil end
			if refresh_generation ~= _context_refresh_generation
			or hardware_generation ~= _hardware_generation
			or _hardware_watchers_enabled ~= true
			or _state == nil
			or _state.is_enabled ~= true
			or _is_paused()
			then
				return
			end
			if _state.active_app_name then return end

			local ok_tracker, tracker = pcall(require, "metrics.engine.context_tracker")
			if not ok_tracker or type(tracker) ~= "table"
			or type(tracker.capture_frontmost_app) ~= "function"
			then
				_state.is_secure_field = true
				Logger.error(LOG, "%s context refresh could not load the context tracker.", reason)
				return
			end
			local ok_capture, captured = xpcall(tracker.capture_frontmost_app, debug.traceback)
			if not ok_capture or captured ~= true then
				_state.is_secure_field = true
				Logger.error(LOG, "%s context refresh failed: %s.", reason,
					tostring(ok_capture and captured or captured))
			end
		end)
	end, debug.traceback)
	handle = candidate
	if type(handle) == "table" then _context_refresh_timers[handle] = true end
	if not scheduled or type(handle) ~= "table" or committed ~= true then
		if type(handle) == "table" then
			local cancel_ok, cancelled = xpcall(function()
				return TimerScheduler.cancel(handle)
			end, debug.traceback)
			if cancel_ok and cancelled == true then
				_context_refresh_timers[handle] = nil
			end
		end
		_state.is_secure_field = true
		Logger.error(LOG, "%s context refresh timer was not committed: %s.", reason,
			tostring(scheduled and committed or candidate))
		return false
	end
	timer_committed = true
	return true
end

--- Stops one retained object watcher and clears it only after exact success.
--- Hammerspoon's object watchers return themselves from start() and stop().
--- @param handle table|userdata|nil Native watcher candidate.
--- @param clear function Clears the owning field after stop commitment.
--- @return boolean settled True only when no native watcher remains owned.
local function stop_object_watcher(handle, clear)
	if not handle then return true end
	local ok, result = xpcall(function()
		if type(handle.stop) ~= "function" then error("watcher has no stop method") end
		return handle:stop()
	end, debug.traceback)
	if not ok or (result ~= true and result ~= handle) then
		Logger.error(LOG, "Hardware watcher stop failed; exact handle retained: %s.",
			tostring(ok and result or result))
		return false
	end
	clear()
	return true
end

--- Stops the exact device watcher; an ambiguous native result remains retryable.
local function stop_audio_device()
	local owner = _audio_device
	if not owner then return true end
	owner.committed = false
	if owner.may_run then
		local ok, result = pcall(function() return owner.device:watcherStop() end)
		local checked, running = pcall(function() return owner.device:watcherIsRunning() end)
		if not ok or not rawequal(result, owner.device) or not checked or running ~= false then return false end
		owner.may_run = false
	end
	if owner.callback_installed then
		local ok, result = pcall(function() return owner.device:watcherCallback(nil) end)
		if not ok or not rawequal(result, owner.device) then return false end
		owner.callback_installed = false
	end
	if _audio_device == owner then _audio_device = nil end
	return true
end

--- Stops the singleton audio watcher and removes its installed callback.
--- @return boolean settled True only when both resources are released.
local function stop_audio_watcher()
	local watcher = hs.audiodevice and hs.audiodevice.watcher
	if not _audio_watcher_active and not _audio_callback_installed then return true end
	if not watcher then return false end

	if _audio_watcher_active then
		local ok_stop, stop_err = xpcall(watcher.stop, debug.traceback)
		local ok_state, running = xpcall(watcher.isRunning, debug.traceback)
		if not ok_stop or not ok_state or running ~= false then
			Logger.error(LOG, "Audio watcher stop failed; ownership retained: %s.",
				tostring(not ok_stop and stop_err or running))
			return false
		end
		_audio_watcher_active = false
	end

	if _audio_callback_installed then
		local ok_callback, callback_err = xpcall(function()
			watcher.setCallback(nil)
		end, debug.traceback)
		if not ok_callback then
			Logger.error(LOG, "Audio watcher callback removal failed: %s.",
				tostring(callback_err))
			return false
		end
		_audio_callback_installed = false
	end
	return true
end

--- Releases every hardware capability independently so one refusal cannot hide
--- cleanup opportunities for its siblings.
--- @return boolean settled True only when every exact capability was released.
local function cleanup_hardware_resources()
	local settled = true
	if _audio_device_busy or not stop_audio_device() then settled = false end
	if not stop_audio_watcher() then settled = false end
	if not stop_object_watcher(_spaces_watcher, function() _spaces_watcher = nil end) then
		settled = false
	end
	if not stop_object_watcher(_battery_watcher, function() _battery_watcher = nil end) then
		settled = false
	end
	if not stop_object_watcher(_wifi_watcher, function() _wifi_watcher = nil end) then
		settled = false
	end
	return settled
end

--- Creates and starts one object watcher while publishing ownership first.
--- @param label string Hardware source for diagnostics.
--- @param constructor function Native watcher constructor.
--- @param publish function Stores the candidate in its lifecycle field.
--- @return boolean committed True only when native start returned its handle.
local function start_object_watcher(label, constructor, publish)
	local ok_new, candidate = xpcall(constructor, debug.traceback)
	if not ok_new or candidate == nil or candidate == false then
		Logger.error(LOG, "%s watcher construction failed: %s.", label, tostring(candidate))
		return false
	end
	publish(candidate)
	local ok_start, result = xpcall(function()
		if type(candidate.start) ~= "function" then error("watcher has no start method") end
		return candidate:start()
	end, debug.traceback)
	if not ok_start or (result ~= true and result ~= candidate) then
		Logger.error(LOG, "%s watcher start failed: %s.", label,
			tostring(ok_start and result or result))
		return false
	end
	return true
end

--- Replaces the exact output-device watcher after the previous one settles.
--- A failed cleanup/acquisition stays pending for the next idle maintenance tick.
reconcile_audio_device = function(generation)
	if _audio_device_busy then return false end
	_audio_device_busy = true
	local version = _audio_rearm_version
	local ok, result = pcall(function()
		if not stop_audio_device() then return false end
		local device = hs.audiodevice.defaultOutputDevice()
		if not device then return false end
		local uid = device:uid()
		if uid ~= nil and (type(uid) ~= "string" or uid == "") then return false end
		local owner = { device = device, uid = uid, committed = false,
			callback_installed = true, may_run = false }
		_audio_device = owner
		local callback = function(event_uid, event_code, scope)
			if _audio_device ~= owner or not owner.committed or event_uid ~= uid
				or (event_code ~= "vmvc" and event_code ~= "mute")
				or (scope ~= "outp" and scope ~= "glob") then return end
			run_hardware_callback("Audio device", generation, function()
				local current = hs.audiodevice.defaultOutputDevice()
				if not current or current ~= device or _audio_device ~= owner then return end
				local volume, muted = device:volume(), device:muted()
				_state.current_audio_volume = volume
				LogManager.log_system_event("audio_change", { volume = volume, muted = muted, event_code = event_code })
			end)
		end
		if not rawequal(device:watcherCallback(callback), device) then return false end
		owner.may_run = true
		if not rawequal(device:watcherStart(), device) or device:watcherIsRunning() ~= true then return false end
		local current = hs.audiodevice.defaultOutputDevice()
		if _audio_device ~= owner or generation ~= _hardware_generation or not current or current ~= device then return false end
		owner.committed = true
		return true
	end)
	_audio_device_busy = false
	if not ok or result ~= true then
		_audio_rearm_needed = true
		if not _audio_rearm_reported then
			_audio_rearm_reported = true
			Logger.error(LOG, "Audio output device watcher could not settle; retry remains pending.")
		end
		return false
	end
	_audio_rearm_reported = false
	_audio_rearm_needed = version ~= _audio_rearm_version
	return true
end

--- Handles system sleep, wake, lock, and unlock events.
--- @param event number The caffeinate watcher event constant.
function M.caffeinate_cb(event)
	if not require_state("caffeinate_cb") then return false end
	local callback_ok, result_or_err = xpcall(function()
		if _state.is_enabled ~= true or _hardware_watchers_enabled ~= true or _is_paused() then
			return true
		end
		-- A passive interval must not straddle the user's metrics pause: the edge
		-- that would close it later would credit time that was never collected.
		if _state.collection_suspended == true then
			_state.passive_started_at, _state.passive_kind = nil, nil
			return true
		end
		local now = hs.timer.absoluteTime() / 1000000
		local passive_now = TimerScheduler.hotstring_time() * 1000
		if event == hs.caffeinate.watcher.systemWillSleep
		or event == hs.caffeinate.watcher.screensDidSleep
		then
			LogManager.log_system_event("sleep", { battery_level = _state.current_battery_level })
			-- Display and system sleep can both arrive for the same interval.
			-- Keep its first timestamp so the display-off period is not lost.
			if _state.passive_kind ~= "lock" then
				if _state.passive_kind ~= "sleep" or _state.passive_started_at == nil then
					_state.passive_started_at = passive_now
				end
				_state.passive_kind = "sleep"
			end
			if _state.active_app_name then
				LogManager.log_app_switch(
					_state.active_app_name, "SYSTEM_SLEEP",
					now - (_state.active_app_start or now)
				)
				_state.active_app_name = nil
			end

		elseif event == hs.caffeinate.watcher.systemDidWake
		or     event == hs.caffeinate.watcher.screensDidWake
		then
			LogManager.log_system_event("wake")
			-- Waking the machine does not unlock an already locked screen.
			if _state.passive_kind == "lock" then return true end
			if _state.passive_started_at then
				LogManager.log_passive_period(
					_state.passive_kind or "sleep",
					math.floor(passive_now - _state.passive_started_at)
				)
				_state.passive_started_at = nil
				_state.passive_kind       = nil
			end
			_state.active_app_start = now
			schedule_context_refresh("Wake")

		elseif event == hs.caffeinate.watcher.screensDidLock then
			LogManager.log_system_event("lock")
			-- One owner at a time, and no lost segment: an open display or system
			-- sleep is closed at the lock edge, and a repeated lock keeps its first
			-- start. A lock owns any later sleep until unlock (see the wake branch).
			if _state.passive_kind == "sleep" and _state.passive_started_at then
				LogManager.log_passive_period("sleep",
					math.floor(passive_now - _state.passive_started_at))
				_state.passive_started_at = nil
			end
			if _state.passive_kind ~= "lock" or _state.passive_started_at == nil then
				_state.passive_started_at = passive_now
			end
			_state.passive_kind       = "lock"
			if _state.active_app_name then
				LogManager.log_app_switch(
					_state.active_app_name, "SYSTEM_LOCK",
					now - (_state.active_app_start or now)
				)
				_state.active_app_name = nil
			end

		elseif event == hs.caffeinate.watcher.screensDidUnlock then
			LogManager.log_system_event("unlock")
			if _state.passive_started_at then
				LogManager.log_passive_period(
					_state.passive_kind or "lock",
					math.floor(passive_now - _state.passive_started_at)
				)
				_state.passive_started_at = nil
				_state.passive_kind       = nil
			end
			_state.active_app_start = now
			schedule_context_refresh("Unlock")
		end
		return true
	end, debug.traceback)
	if not callback_ok then
		_state.is_secure_field = true
		Logger.error(LOG, "Caffeinate watcher callback failed: %s.", tostring(result_or_err))
		return false
	end
	return result_or_err == true
end

--- Starts Wi-Fi, battery, spaces, and audio device watchers as one transaction.
--- @return boolean committed True only when every available watcher committed.
function M.init_hardware_watchers()
	if not require_state("init_hardware_watchers") then return false end
	if _hardware_watchers_enabled then return true end
	Logger.debug(LOG, "Starting hardware watcher transaction…")

	_hardware_generation = _hardware_generation + 1
	_context_refresh_generation = _context_refresh_generation + 1
	if not cancel_context_refresh_timers() or not cleanup_hardware_resources() then
		Logger.error(LOG, "Hardware watcher start refused: prior cleanup remains pending.")
		return false
	end
	local generation = _hardware_generation

	local committed, commit_err = xpcall(function()
		if hs.wifi and hs.wifi.watcher then
			if not start_object_watcher("Wi-Fi", function()
				return hs.wifi.watcher.new(function()
					run_hardware_callback("Wi-Fi", generation, function()
						local ssid = hs.wifi.currentNetwork()
						LogManager.log_system_event("wifi_change", {
							ssid = ssid or "Disconnected",
						})
						Logger.debug(LOG, "Wi-Fi changed: %s.", ssid or "Disconnected")
					end)
				end)
			end, function(candidate) _wifi_watcher = candidate end) then
				error("Wi-Fi watcher refused startup")
			end
		end

		if hs.battery and hs.battery.watcher then
			if not start_object_watcher("Battery", function()
				return hs.battery.watcher.new(function()
					run_hardware_callback("Battery", generation, function()
						local level       = hs.battery.percentage()
						local is_charging = hs.battery.isCharging()
						local source      = hs.battery.powerSource()
						_state.current_battery_level = level
						LogManager.log_system_event("power_change", {
							source      = source,
							level       = level,
							is_charging = is_charging,
						})
						Logger.debug(LOG, "Battery: %s%% (%s, charging=%s).",
							tostring(level), tostring(source), tostring(is_charging))
					end)
				end)
			end, function(candidate) _battery_watcher = candidate end) then
				error("battery watcher refused startup")
			end
			local ok_level, level = pcall(hs.battery.percentage)
			if ok_level then _state.current_battery_level = level end
		end

		if hs.spaces and hs.spaces.watcher then
			if not start_object_watcher("Spaces", function()
				return hs.spaces.watcher.new(function(space_id)
					run_hardware_callback("Spaces", generation, function()
						LogManager.log_system_event("space_change", { space_id = space_id })
					end)
				end)
			end, function(candidate) _spaces_watcher = candidate end) then
				error("spaces watcher refused startup")
			end
		end

		if hs.audiodevice and hs.audiodevice.watcher then
			local watcher = hs.audiodevice.watcher
			if type(watcher.setCallback) ~= "function"
			or type(watcher.start) ~= "function"
			or type(watcher.stop) ~= "function"
			or type(watcher.isRunning) ~= "function"
			then
				error("audio watcher lifecycle API is incomplete")
			end
			-- Publish possible ownership first because setCallback may install the
			-- function and then throw, leaving rollback as the only remover
			_audio_callback_installed = true
			watcher.setCallback(function(event_code)
				if event_code == "dOut" and _hardware_watchers_enabled and generation == _hardware_generation then
					_audio_rearm_version = _audio_rearm_version + 1
					_audio_rearm_needed = true
					reconcile_audio_device(generation)
				end
				run_hardware_callback("Audio", generation, function()
					-- The global Hammerspoon watcher reports default output changes
					-- as dOut; vOut/mOut belong to device-specific notifications.
					if event_code ~= "dOut" and event_code ~= "vOut " and event_code ~= "mOut " then return end
					local device = hs.audiodevice.defaultOutputDevice()
					if not device then return end
					local volume = device:volume()
					local muted = device:muted()
					_state.current_audio_volume = volume
					LogManager.log_system_event("audio_change", {
						volume     = volume,
						muted      = muted,
						event_code = event_code,
					})
					Logger.debug(LOG, "Audio: volume=%.0f%%, muted=%s.",
						volume or 0, tostring(muted))
				end)
			end)
			-- Publish possible ownership before start because native activation can
			-- precede a thrown error and the singleton exposes no returned handle
			_audio_watcher_active = true
			watcher.start()
			if watcher.isRunning() ~= true then error("audio watcher did not start") end

			local ok_device, device = pcall(hs.audiodevice.defaultOutputDevice)
			if not ok_device then error("default output device could not be read") end
			if device then
				if not reconcile_audio_device(generation) then error("audio device watcher refused startup") end
				local ok_volume, volume = pcall(function() return device:volume() end)
				if ok_volume then _state.current_audio_volume = volume end
			else
				_audio_rearm_needed = true
			end
		end
	end, debug.traceback)

	if not committed then
		_hardware_generation = _hardware_generation + 1
		_hardware_watchers_enabled = false
		local rolled_back = cleanup_hardware_resources()
		Logger.error(LOG, "Hardware watcher transaction failed: %s.", tostring(commit_err))
		if not rolled_back then
			Logger.error(LOG, "Hardware watcher rollback remains incomplete.")
		end
		return false
	end

	_hardware_watchers_enabled = true
	-- The whole privacy context (private window, secure field, system-auth
	-- prompt, disabled app, metrics pause), as every other keystats sink.
	local function logging_refused() return not PrivacyContext.allows_logging(_state) end
	if not TopologyWatcher.is_running() then
		TopologyWatcher.start({
			-- Late-bound: the log manager owns its own initialisation.
			append = function(entry) return LogManager.append_log(entry) end,
			app = function() return _state.session_app_name end,
			private = logging_refused,
		})
	end
	if not NetworkWatcher.is_running() then
		local started, reason = xpcall(NetworkWatcher.start, debug.traceback, {
			append = function(entry) return LogManager.append_log(entry) end,
			app = function() return _state.session_app_name end,
			private = logging_refused,
		})
		if not started then Logger.error(LOG, "Connectivity transitions did not start: %s.", tostring(reason)) end
	end
	Logger.debug(LOG, "Hardware watcher transaction committed.")
	return true
end

--- Stops all hardware watchers and post-wake continuations cleanly.
--- @return boolean settled True only when every owned capability was released.
function M.stop_hardware_watchers()
	if not require_state("stop_hardware_watchers") then return false end
	Logger.debug(LOG, "Stopping hardware watcher transaction…")
	_hardware_watchers_enabled = false
	_hardware_generation = _hardware_generation + 1
	_context_refresh_generation = _context_refresh_generation + 1
	_audio_rearm_needed = false
	-- A stopped watcher can miss the matching wake or unlock. Never carry an
	-- unfinished interval into a later generation or charge disabled time to it.
	_state.passive_started_at, _state.passive_kind = nil, nil
	-- Pointer movement while stopped must not be charged to the next run.
	_state.last_mouse_pos = nil
	-- An open capture interval ends with the collector, as on Windows.
	TopologyWatcher.stop()
	NetworkWatcher.stop()
	local timers_stopped = cancel_context_refresh_timers()
	local watchers_stopped = cleanup_hardware_resources()
	local settled = timers_stopped and watchers_stopped
	if settled then
		Logger.debug(LOG, "Hardware watcher transaction stopped.")
	else
		Logger.error(LOG, "Hardware watcher cleanup remains pending.")
	end
	return settled
end

--- A bound actor observes existing writers; binding does not activate sensors.
local PhysicalLifecycle = require("metrics.engine.capture.physical_lifecycle_observation")
local _physical_lifecycle = PhysicalLifecycle.new("system", function()
	return require("shortcuts.adapters.physical_observation_clock").now()
end, function(reason) Logger.error(LOG, "Physical lifecycle observer retired: %s.", tostring(reason)) end)

local function physical_lifecycle_snapshot(initial)
	if initial then
		local generation, refresh_generation = _hardware_generation, _context_refresh_generation
		local state, pause_port, hardware = _state, _is_paused, _hardware_watchers_enabled
		local enabled = state and state.is_enabled
		local refreshing = next(_context_refresh_timers) ~= nil
		local function cleanup_pending()
			return not hardware and (_wifi_watcher ~= nil or _battery_watcher ~= nil
				or _spaces_watcher ~= nil or _audio_watcher_active or _audio_callback_installed or _audio_device ~= nil)
		end
		local cleanup_owed = cleanup_pending()
		if type(pause_port) ~= "function" then return {} end
		local function stable()
			return generation == _hardware_generation and refresh_generation == _context_refresh_generation
				and rawequal(state, _state) and rawequal(pause_port, _is_paused)
				and enabled == (state and state.is_enabled) and hardware == _hardware_watchers_enabled
				and refreshing == (next(_context_refresh_timers) ~= nil)
				and cleanup_owed == cleanup_pending()
		end
		local paused = pause_port()
		if not stable() then return {} end
		local paused_after = pause_port()
		if not stable() or paused ~= paused_after then return {} end
		return { enabled = enabled, paused = paused, hardware_committed = hardware,
			hardware_generation = generation, context_refresh_generation = refresh_generation,
			settled = not refreshing and not cleanup_owed }
	end
	local generation, refresh_generation = _hardware_generation, _context_refresh_generation
	local paused = _is_paused and _is_paused()
	if generation ~= _hardware_generation or refresh_generation ~= _context_refresh_generation then return {} end
	return { enabled = _state and _state.is_enabled, paused = paused,
		hardware_committed = _hardware_watchers_enabled, hardware_generation = generation,
		context_refresh_generation = refresh_generation }
end
local function physical_system_source(event)
	return require("shortcuts.adapters.physical_lifecycle_event").classify(event)
end

--- Binds a dormant lifecycle consumer; no hardware handle or state is acquired.
---@param owner table Exact observer owner.
---@param capacity integer Positive native receipt budget.
---@param receive function Literal-true receipt acknowledger.
---@param on_refused function|nil Receives terminal reason and the exact source token.
---@param initial_snapshot boolean|nil Opt-in readonly state at an actual observed clock point.
---@return table|nil token Exact observer token.
---@return string|nil reason Explicit binding refusal.
---@return table|nil scope Exact callback current, detach and post-frame retirement ports.
function M.bind_physical_lifecycle_observer(owner, capacity, receive, on_refused, initial_snapshot)
	if initial_snapshot ~= nil and type(initial_snapshot) ~= "boolean" then return nil, "Invalid initial lifecycle observation option" end
	if math.type(capacity) ~= "integer" then return nil, "Invalid native lifecycle receipt budget" end
	return _physical_lifecycle.bind(owner, capacity, receive, on_refused,
		initial_snapshot == true and function() return physical_lifecycle_snapshot(true) end or nil)
end

--- Detaches only the exact lifecycle owner and token.
---@param owner table Exact observer owner.
---@param token table Exact observer token.
---@return boolean detached Whether the owned observer was detached.
function M.unbind_physical_lifecycle_observer(owner, token) return _physical_lifecycle.unbind(owner, token) end

local original_init, original_start, original_stop, original_caffeinate =
	M.init, M.init_hardware_watchers, M.stop_hardware_watchers, M.caffeinate_cb
--- Observes the existing init writer only while explicitly bound.
---@param state table Existing core state.
---@param ... any Unchanged legacy arguments.
---@return boolean initialized Unchanged legacy result.
function M.init(...) return _physical_lifecycle.run("initialization", original_init, physical_lifecycle_snapshot, ...) end
--- Observes the existing init hardware watchers writer only while explicitly bound.
---@param ... any Unchanged legacy arguments.
---@return boolean committed Unchanged legacy result.
function M.init_hardware_watchers(...) return _physical_lifecycle.run("hardware_start", original_start, physical_lifecycle_snapshot, ...) end
--- Observes the existing stop hardware watchers writer only while explicitly bound.
---@param ... any Unchanged legacy arguments.
---@return boolean settled Unchanged legacy result.
function M.stop_hardware_watchers(...) return _physical_lifecycle.run("hardware_stop", original_stop, physical_lifecycle_snapshot, ...) end
--- Observes the existing caffeinate cb writer only while explicitly bound.
---@param event any Existing native event.
---@param ... any Unchanged legacy arguments.
---@return boolean handled Unchanged legacy result.
function M.caffeinate_cb(event, ...)
	return _physical_lifecycle.run(physical_system_source(event), original_caffeinate, physical_lifecycle_snapshot, event, ...)
end

--- Observes current-generation system boundaries before the root enabled guard.
---@param event any Actual native callback event.
---@param callback function Existing generation-qualified callback invocation.
---@param ... any Original callback arguments.
---@return any result Unchanged legacy invocation result tuple.
function M.observe_caffeinate_callback(event, callback, ...)
	return _physical_lifecycle.bridge(physical_system_source(event), callback, physical_lifecycle_snapshot, event, ...)
end

return M
