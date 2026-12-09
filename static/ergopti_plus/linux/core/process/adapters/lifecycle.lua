--- core/process/adapters/lifecycle.lua

--- ==============================================================================
--- MODULE: ProcessLifecycle Adapter (Linux)
--- DESCRIPTION:
--- Linux implementation of the ProcessLifecycle port contract defined in
--- static/ergopti_plus/_shared/core/ports/ProcessLifecycle.spec.js. Wraps a polling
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


-- Focus poll interval and process-list poll interval (in seconds)
local FOCUS_POLL_S   = 0.25
local PROCESS_POLL_S = 2.0




-- =========================================
-- =========================================
-- ======= 1/ Internal State ===============
-- =========================================
-- =========================================

local _focus_callbacks  = {}
local _launch_callbacks = {}
local _quit_callbacks   = {}
local _running          = false
local _generation       = 0
local _polling          = false
local _last_focus_key   = nil
-- The application and native window of the last focus key, without its title:
-- whether a change moved the focus or only retitled the same window.
local _last_window_key  = nil
local _last_processes   = {}   -- set: process_name -> true
-- Whether _last_processes came from a real snapshot. Without a baseline the
-- first successful read would report every running process as launched.
local _have_proc_baseline = false

-- Timer handles (LuaJIT/luaposix compatible; we use a simple background thread
-- via coroutine + os.time for portability across LuaJIT versions)
local _focus_thread   = nil
local _process_thread = nil




-- =========================================
-- =========================================
-- ======= 2/ Internal Polling =============
-- =========================================
-- =========================================

--- Returns { appId, windowTitle } for the focused window, both "" when unknown.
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
	if type(native) ~= "string" then native = "" end
	local app_id = type(info.appId) == "string" and info.appId or ""
	local title = type(info.windowTitle) == "string" and info.windowTitle or ""
	return app_id, title, native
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

-- errno a process that exited between the listing and its read answers with.
local ENOENT = 2
local ESRCH = 3

--- The name and scheduler state of one /proc/<pid>/stat line,
--- "<pid> (<comm>) <state> ...". The name sits between the first "(" and the
--- LAST ")": comm may itself hold parentheses, spaces and any byte but NUL.
--- @param line string
--- @return string|nil name, string|nil state
local function _parse_stat(line)
	local open = line:find("(", 1, true)
	local close = line:match("^.*()%)")
	if open == nil or close == nil or close <= open then return nil end
	if line:sub(close + 1, close + 1) ~= " " then return nil end
	local state = line:sub(close + 2, close + 2)
	if not state:match("^[%uxt]$") then return nil end
	return line:sub(open + 1, close - 1), state
end

--- Returns a set (name -> true) of the names of running processes, read from
--- /proc/<pid>/stat in this process, or nil when the snapshot could not be
--- taken. A failed snapshot must never read as an empty machine: diffing one
--- would fire a quit event for every known process, then a launch event for
--- every one of them when the table is readable again. A process that exits
--- between the listing and its read is simply absent; any other refusal fails
--- the whole snapshot. A zombie (Z) or dead (X) process has exited, so its
--- application quit even before its parent reaps it.
local function _snapshot_processes()
	local entries = NativeDirectory.entries(_proc_root)
	if entries == nil then return nil end
	local snapshot = {}
	for _, entry in ipairs(entries) do
		if entry.kind == "directory" and entry.name:match("^%d+$") then
			local file, _, open_errno = io.open(_proc_root .. "/" .. entry.name .. "/stat", "rb")
			if file == nil then
				if open_errno ~= ENOENT and open_errno ~= ESRCH then return nil end
			else
				local read_ok, line, _, read_errno = pcall(file.read, file, "*a")
				local close_ok, closed = pcall(file.close, file)
				if not read_ok or not close_ok or closed ~= true then return nil end
				if line == nil then
					if read_errno ~= ESRCH then return nil end
				elseif line == "" then
					-- An incomplete record is not proof that the process exited.
					return nil
				else
					local name, state = _parse_stat(line)
					if name == nil then return nil end
					if name ~= "" and state ~= "Z" and state ~= "X" and state ~= "x" then snapshot[name] = true end
				end
			end
		end
	end
	if next(snapshot) == nil then return nil end
	return snapshot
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
	local empty = { appId = "", windowTitle = "" }
	local ok, result = pcall(function()
		local app_name, title = _focused_identity()
		return { appId = app_name, windowTitle = title }
	end)
	if not ok then
		Logger.error(LOG, "getForegroundApp(): unexpected error — %s", tostring(result))
		return empty
	end
	return result or empty
end

--- Starts the focus and process-list polling loops.
--- Idempotent: has no effect when the loops are already running.
function M.start()
	if _running then return end
	_running = true
	_generation = _generation + 1
	local generation = _generation
	local app_name, title, native = _focused_identity()
	if not _running or generation ~= _generation then return end
	_last_focus_key = _focus_key(app_name, title, native)
	-- The window too: without it the first retitle after start read as a move
	-- to another window and started a word mid-word (same-window-reset-mid-word).
	_last_window_key = _focus_key(app_name, "", native)
	-- The daemon subscribes only to focus. Enumerating the whole machine has
	-- no consumer until a launch/quit observer explicitly asks for it.
	local seed
	if #_launch_callbacks > 0 or #_quit_callbacks > 0 then
		local ok, snapshot = pcall(_snapshot_processes)
		if ok then seed = snapshot else Logger.debug(LOG, "start(): process snapshot failed — retrying on poll.") end
	end
	if not _running or generation ~= _generation then return end
	_last_processes = seed or {}
	_have_proc_baseline = seed ~= nil

	-- Focus polling loop: runs as a background coroutine ticked by the caller.
	-- For environments without an event loop, we spawn a shell background poll
	-- via a detached sub-process that writes to a named pipe — simpler and more
	-- portable than embedding a LuaJIT thread. The coroutine approach is kept
	-- as a comment for future native implementations.
	--
	-- Current implementation: the daemon's main loop must call M.tick() at
	-- FOCUS_POLL_S intervals to drive focus-change detection.
	Logger.debug(LOG, "start(): polling adapters started (call M.tick() at %.2f s).",
		FOCUS_POLL_S)
end

--- Points the process snapshot at a fixture tree laid out like /proc, or back
--- at /proc with nil. Test seam only.
--- @param path string|nil
function M._set_proc_root_for_test(path)
	if path ~= nil and (type(path) ~= "string" or path == "") then
		error("process_lifecycle: the process table root must be a nonempty path", 2)
	end
	_proc_root = path or PROC_ROOT
end

--- Stops the polling loops and releases resources.
--- Idempotent: has no effect when already stopped.
function M.stop()
	if not _running then return end
	_running = false
	_generation = _generation + 1
	_last_focus_key = nil
	_last_window_key = nil
	_last_processes = {}
	_have_proc_baseline = false
	Logger.debug(LOG, "stop(): polling adapters stopped.")
end

--- Drives the focus-change and process-list detection. Must be called periodically
--- by the host event loop (typically at FOCUS_POLL_S intervals for focus,
--- and every PROCESS_POLL_S / FOCUS_POLL_S ticks for process detection).
--- @param tick_count number Monotonically incrementing tick counter (used to throttle process polling).
local function tick_once(tick_count)
	if not _running then return end
	local generation = _generation
	local function current() return _running and _generation == generation end
	tick_count = tonumber(tick_count) or 0

	-- Focus-change check (every tick)
	local ok_f = pcall(function()
		local app_name, title, native = _focused_identity()
		if not current() then return end
		local key = _focus_key(app_name, title, native)
		if key ~= _last_focus_key then
			local window_key = _focus_key(app_name, "", native)
			local moved = window_key ~= _last_window_key
			_last_focus_key = key
			_last_window_key = window_key
			for _, cb in ipairs(_focus_callbacks) do
				if not current() then return end
				pcall(cb, app_name, title, moved)
			end
		end
	end)
	if not ok_f then
		Logger.debug(LOG, "tick(): focus poll error — suppressed.")
	end
	if not current() then return end

	-- Process-list check (every N ticks to stay within PROCESS_POLL_S)
	local process_every = math.max(1, math.floor(PROCESS_POLL_S / FOCUS_POLL_S))
	if (#_launch_callbacks > 0 or #_quit_callbacks > 0) and tick_count % process_every == 0 then
		local ok_p = pcall(function()
			local current = _snapshot_processes()
			if not _running or _generation ~= generation then return end
			-- A failed snapshot keeps the last known set: there is nothing to
			-- diff it against, and diffing an empty set would report the whole
			-- desktop as quit.
			if not current then return end
			if not _have_proc_baseline then
				-- The table was unreadable at start: adopt the first successful read silently.
				-- Diffing it against nothing would report every running process
				-- as launched.
				_last_processes = current
				_have_proc_baseline = true
				return
			end
			-- Launched: in current but not in last
			for name in pairs(current) do
				if not _last_processes[name] then
					for _, cb in ipairs(_launch_callbacks) do
						if not _running or _generation ~= generation then return end
						pcall(cb, name)
					end
				end
			end
			-- Quit: in last but not in current
			for name in pairs(_last_processes) do
				if not current[name] then
					for _, cb in ipairs(_quit_callbacks) do
						if not _running or _generation ~= generation then return end
						pcall(cb, name)
					end
				end
			end
			if _running and _generation == generation then _last_processes = current end
		end)
		if not ok_p then
			Logger.debug(LOG, "tick(): process poll error — suppressed.")
		end
	end
end

function M.tick(tick_count)
	if _polling then return end
	_polling = true
	local ok, err = pcall(tick_once, tick_count)
	_polling = false
	if not ok then Logger.debug(LOG, "tick(): poll error — %s", tostring(err)) end
end

return M
