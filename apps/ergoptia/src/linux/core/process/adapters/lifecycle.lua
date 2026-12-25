--- core/process/adapters/lifecycle.lua

--- ==============================================================================
--- MODULE: ProcessLifecycle Adapter (Linux)
--- DESCRIPTION:
--- Linux implementation of the ProcessLifecycle port contract defined in
--- apps/ergoptia/src/_shared/core/ports/ProcessLifecycle.spec.js. Wraps a polling
--- loop backed by xdotool to detect focused-window changes, and a background
--- shell process monitoring loop for app launch/quit events.
---
--- FEATURES & RATIONALE:
--- 1. Polling model: Linux lacks a universal app-launch event API comparable to
---    hs.application.watcher; we poll xdotool getactivewindow at a 250 ms
---    interval and diff against the last known state to emit focus-change events.
--- 2. /proc-based launch/quit: the caller's tick snapshots the names of the
---    running processes from /proc/<pid>/stat every 2 s, in this process, and
---    fires registered callbacks on appearance or disappearance. This is coarse
---    but requires no root privilege, no D-Bus setup and no external program.
--- 3. Idempotent start/stop: calling start() or stop() multiple times is safe.
--- 4. Callback lists: multiple consumers can register for the same event; the
---    adapter fans out to all registered handlers.
---
--- NOTE: The polling approach has a minimum latency of 250 ms for focus events
--- and 2 s for launch/quit events. A future contributor can swap the backend to
--- an AT-SPI2/D-Bus watcher for sub-100 ms latency without touching domain modules.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local LifecycleCallbacks = require("core.process.engine.lifecycle_callbacks")
-- The focused-window question belongs to one adapter. This file used to answer
-- it a second time, with its own xdotool calls, and it was the copy that fed the
-- keystroke path — so teaching WindowInfo about Wayland would have changed
-- nothing a user experiences.
local WindowInfo = require("platform.focus.window_info")
-- The process table is read in this process: minimal Arch, Fedora and
-- openSUSE images ship no `ps`, and a poll every two seconds forked one.
local NativeDirectory = require("core.fs.engine.native_directory")

local LOG = "core.process.adapters.lifecycle"


-- The caller's tick, and how often a tick also reads the process table.
local FOCUS_POLL_S = 0.25
local PROCESS_POLL_S = 2.0
local PROCESS_EVERY_TICKS = PROCESS_POLL_S / FOCUS_POLL_S




-- =========================================
-- =========================================
-- ======= 1/ Internal State ===============
-- =========================================
-- =========================================

local _focus_callbacks  = {}
local _launch_callbacks = {}
local _quit_callbacks   = {}
-- What the running poll last saw, nil while stopped; a restarted poll is another
-- table, so a callback that stops or restarts retires the poll it runs in:
--   focus_key   Changes with the focused window or its title.
--   window_key  The same without the title: whether the focus moved, or only
--               retitled the same window.
--   processes   Set of process names, nil until one snapshot succeeded: diffing
--               a first read would report every running process as launched.
local _run = nil
local _polling = false




-- =========================================
-- =========================================
-- ======= 2/ Internal Polling =============
-- =========================================
-- =========================================

--- Answers for the focused window, every field "" when unknown.
---
--- Delegates rather than asking X11 itself. This file used to carry a second,
--- independent xdotool implementation — and it was the one that fed the
--- keystroke path's application cache, so the WindowInfo adapter could have been
--- made to speak every Wayland compositor without changing anything a user sees.
--- One question, one answer, wherever the answer has to come from.
--- @return string appId, string windowTitle, string nativeIdentity
local function _focused_identity()
	local ok, info, native = pcall(WindowInfo.focused_snapshot)
	if not ok or type(info) ~= "table" then return "", "", "" end
	local function text(value) return type(value) == "string" and value or "" end
	return text(info.appId), text(info.windowTitle), text(native)
end

--- A value that changes exactly when the focused window's identity changes.
---
--- Native identity detects switches between identical titles in one process.
--- The title also detects a browser changing privacy context within one window.
--- @param app_id string
--- @param title string
--- @param native string
--- @return string
local function _focus_key(app_id, title, native)
	-- Lengths distinguish field boundaries even when metadata contains control
	-- bytes, so changing focus cannot collide with a previous concatenation.
	return #native .. ":" .. native .. #app_id .. ":" .. app_id .. title
end

--- The kernel's process table. Tests point it at a fixture tree.
local PROC_ROOT = "/proc"
local _proc_root = PROC_ROOT

-- errno a process that exited between the listing and its read answers with:
-- ENOENT and ESRCH.
local GONE = { [2] = true, [3] = true }
-- Scheduler states of a process that has exited: a zombie, or a dead task.
local EXITED = { Z = true, X = true, x = true }

--- Reads the names of the running processes from /proc/<pid>/stat, in this
--- process. Raises when any of it cannot be read: a failed snapshot must never
--- read as an empty machine, since diffing one would fire a quit event for every
--- known process, then a launch event for every one of them when the table is
--- readable again. A process that exits between the listing and its read is
--- simply absent. A zombie or dead process has exited, so its application quit
--- even before its parent reaps it.
--- @return table snapshot name -> true
local function _read_processes()
	local snapshot = {}
	for _, entry in ipairs(assert(NativeDirectory.entries(_proc_root))) do
		if entry.name:match("^%d+$") then
			local file, _, errno = io.open(_proc_root .. "/" .. entry.name .. "/stat", "rb")
			local read, line = true, nil
			if file then
				read, line, _, errno = pcall(file.read, file, "*a")
				assert(file:close() and read)
			end
			if line then
				-- "<pid> (<comm>) <state> ...": the name ends at the LAST ")", since
				-- comm may itself hold parentheses, spaces and any byte but NUL. An
				-- incomplete record is not proof that the process exited.
				local name, state = line:match("^%d+ %((.*)%) ([%uxt])")
				if assert(name) ~= "" and not EXITED[state] then snapshot[name] = true end
			else
				assert(GONE[errno])
			end
		end
	end
	assert(next(snapshot)) -- This process at least is running.
	return snapshot
end

--- @return table|nil snapshot nil when the table could not be read.
local function _snapshot_processes()
	local read, snapshot = pcall(_read_processes)
	return read and snapshot or nil
end




-- =========================================
-- =========================================
-- ======= 3/ Adapter Methods ==============
-- =========================================
-- =========================================

--- Registers a callback to be fired whenever the focused window changes.
--- @param callback function Called with (appName: string, windowTitle: string,
---   moved: boolean), `moved` false when only the title of the same window changed.
function M.onFocusChange(callback)
	LifecycleCallbacks.add(_focus_callbacks, callback, Logger, LOG, "onFocusChange")
end

--- Registers a callback to be fired whenever an application is launched.
--- @param callback function Called with (appName: string).
function M.onAppLaunch(callback)
	LifecycleCallbacks.add(_launch_callbacks, callback, Logger, LOG, "onAppLaunch")
end

--- Registers a callback to be fired whenever an application terminates.
--- @param callback function Called with (appName: string).
function M.onAppQuit(callback)
	LifecycleCallbacks.add(_quit_callbacks, callback, Logger, LOG, "onAppQuit")
end

--- Returns identity information about the currently focused application window.
--- @return table { appId: string, windowTitle: string } — fields are "" on error.
function M.getForegroundApp()
	local app_name, title = _focused_identity()
	return { appId = app_name, windowTitle = title }
end

--- Whether anyone asked for the process table. The daemon subscribes only to
--- focus: enumerating the whole machine has no consumer until then.
--- @return boolean
local function _processes_wanted() return #_launch_callbacks + #_quit_callbacks > 0 end

--- Starts the polling, which the daemon's main loop drives by calling M.tick()
--- every FOCUS_POLL_S seconds.
--- Idempotent: has no effect when it already runs.
function M.start()
	if _run then return end
	local run = {}
	_run = run
	local app_name, title, native = _focused_identity()
	run.focus_key = _focus_key(app_name, title, native)
	-- The window too: without it the first retitle after start read as a move
	-- to another window and started a word mid-word (same-window-reset-mid-word).
	run.window_key = _focus_key(app_name, "", native)
	if _processes_wanted() then run.processes = _snapshot_processes() end
	Logger.debug(LOG, "start(): polling adapters started (call M.tick() at %.2f s).", FOCUS_POLL_S)
end

--- Points the process snapshot at a fixture tree laid out like /proc, or back
--- at /proc with nil. Test seam only.
--- @param path string|nil
function M._set_proc_root_for_test(path) _proc_root = path or PROC_ROOT end

--- Stops the polling and forgets what it saw.
--- Idempotent: has no effect when already stopped.
function M.stop()
	if not _run then return end
	_run = nil
	Logger.debug(LOG, "stop(): polling adapters stopped.")
end

--- Tells callbacks something, until one of them ends this poll.
--- @param run table The poll that tells.
--- @param callbacks table
local function _tell(run, callbacks, ...)
	for _, callback in ipairs(callbacks) do
		if _run ~= run then return end
		pcall(callback, ...)
	end
end

--- Tells callbacks each name one set holds and the other does not.
local function _tell_missing(run, callbacks, names, others)
	for name in pairs(names) do
		if not others[name] then _tell(run, callbacks, name) end
	end
end

--- One poll: the focus each time, the process table every PROCESS_EVERY_TICKS.
--- @param tick_count number
local function tick_once(tick_count)
	local run = _run
	if not run then return end
	local app_name, title, native = _focused_identity()
	local key, window_key = _focus_key(app_name, title, native), _focus_key(app_name, "", native)
	if key ~= run.focus_key then
		local moved = window_key ~= run.window_key
		run.focus_key, run.window_key = key, window_key
		_tell(run, _focus_callbacks, app_name, title, moved)
	end

	if _run ~= run or not _processes_wanted() or tick_count % PROCESS_EVERY_TICKS ~= 0 then return end
	local processes, known = _snapshot_processes(), run.processes
	-- A failed snapshot keeps the last known set, and the first one is only learnt.
	if not processes then return end
	run.processes = processes
	if not known then return end
	_tell_missing(run, _launch_callbacks, processes, known)
	_tell_missing(run, _quit_callbacks, known, processes)
end

--- Drives the focus-change and process-list detection. Called by the host event
--- loop every FOCUS_POLL_S seconds.
--- @param tick_count number Monotonically incrementing tick counter (used to throttle process polling).
function M.tick(tick_count)
	if _polling then return end
	_polling = true
	local ok, err = pcall(tick_once, tick_count)
	_polling = false
	if not ok then Logger.debug(LOG, "tick(): poll error — %s", tostring(err)) end
end

return M
