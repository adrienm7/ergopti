--- core/events/loop.lua

--- ==============================================================================
--- MODULE: EventLoop Adapter (Linux)
--- DESCRIPTION:
--- Abstraction over the daemon event loop. When luv (libuv Lua binding) is
--- available, runs a full async event loop via luv.run() with idle callbacks
--- for keyboard-hook/tray pumping and a repeating timer for process-lifecycle
--- tick. When luv is absent, falls back to a pump-based loop with a 1 ms sleep
--- between iterations to avoid 100 % CPU busy-wait.
---
--- This adapter is the runtime counterpart to the TimerScheduler adapter — the
--- scheduler creates luv timers; the event loop is what runs them.
---
--- FEATURES & RATIONALE:
--- 1. Graceful degradation: the pump-with-sleep fallback works identically to
---    the old tight while loop but without saturating a core.
--- 2. Single run() entry point: callers pass {onIdle, onPeriodic, periodSec}
---    instead of writing their own while loop. The adapter owns the loop.
--- 3. process_lifecycle integration: the periodic callback drives M.tick() at
---    the adapter's own FOCUS_POLL_S interval (250 ms), so the daemon no longer
---    needs to manually thread a tick counter.
--- 4. stop() for clean shutdown: sets a flag; the next loop iteration exits.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local NativeTimer = require("core.timing.engine.native_timer")
local IdleWait = require("core.events.idle_wait")
local Timings = require("core.timing.engine.timings")
local NumberPolicy = require("core.text.engine.number_policy")
local ErrorDescription = require("diagnostics.engine.reports.error_description")
local SystemCommands = require("core.process.engine.system_commands")
local LOG = "core.events.loop"


-- =========================================
-- =========================================
-- ======= 1/ luv Detection ================
-- =========================================
-- =========================================

local ok_luv, luv = pcall(require, "luv")
if not ok_luv then luv = nil end

--- Completes the interpreter fallback wait or propagates its native refusal.
--- @param seconds number Wait duration in seconds.
local function command_nap(seconds)
	local result = os.execute(string.format("%s %.3f",
		SystemCommands.path("sleep"), seconds))
	if result ~= true and result ~= 0 then error("sleep command failed", 0) end
end

--- A sleep that neither forks nor spins, bound once.
---
--- The pump fallback below runs when luv is absent, and it used to fork
--- /bin/sleep once per iteration. FFI is a hard requirement of this driver
--- already, so nanosleep is always available where the daemon actually runs;
--- the forked form survives only for an interpreter with neither.
--- @return function sleep(seconds)
local native_nap = (function()
	local ok_ffi, ffi = pcall(require, "ffi")
	-- The shared binding resumes the remainder after a libuv child's SIGCHLD.
	return require("core.timing.engine.native_sleep").bind(ok_ffi and ffi or nil)
end)()
local nap = native_nap or command_nap

-- How long the luv idle tick yields after its callbacks. libuv polls with a
-- zero timeout while an idle handle is active, so without this wait the daemon
-- spun a whole core (measured 99.997 % of one core, 180 000 ticks/s, with
-- nothing to do). It is the pump fallback's 1 ms, so both loops give the same
-- input latency. Never a forked sleep: only the native wait is used here.
local IDLE_YIELD_S = 0.001

--- True when the luv library is available and the event loop is native.
M.HAS_LUV = (luv ~= nil)

--- Sleeps without forking or spinning.
--- @param ms number Milliseconds to wait.
--- @return boolean True when the wait completed.
function M.sleep_ms(ms)
	if not NumberPolicy.within_timer_ceiling(ms) then
		Logger.error(LOG, "sleep_ms() delay must be finite and within the timer ceiling — got %s; refused.", tostring(ms))
		return false
	end
	if ms < 0 then return false end
	local ok = pcall(nap, ms / 1000)
	return ok
end


-- =========================================
-- =========================================
-- ======= 2/ Internal State ===============
-- =========================================
-- =========================================

local _running    = false   -- Set by run(), cleared by stop() or on exit.
local _run_active = false   -- Retained until run() retires its owned handles.
local _stop_generation = 0  -- Revokes detached callback batches at stop().
local _idle_handle = nil    -- luv idle handle (only with luv).
local _timer_handle = nil   -- luv timer handle for periodic callback (only with luv).
local _close_acks = {}      -- Owned handles retained until libuv calls their close callbacks.
local _external_closes = {} -- A handle invalidated during startup has another close owner.
local _idle_handlers = {}   -- Extra per-tick idle callbacks (e.g. GTK context pump).
local _deferred = {}        -- One-shot { fn, due_ms } callbacks, see M.defer().
local _idle_wait = nil      -- Optional input wait supplied by run(); see _yield_idle().
local _wake_requested = false -- The next idle tick skips its wait; see M.wake().
local _cadence_needed = false -- An idle handler asked for the short wait this tick.

local Monotonic = require("core.logger.engine.monotonic")
local Perf = require("core.logger.engine.perf_counters")
local PhaseStats = require("metrics.engine.perf.phase_stats")
local _wait_policy = IdleWait.new({ luv = luv, now_ms = function() return Monotonic.now_ms() end,
	next_after_ms = luv and require("core.events.timer_scheduler").next_after_ms or nil,
	short_ms = Timings.ms("adapters", "idle_wait_ms"),
	quiet_after_ms = Timings.ms("adapters", "idle_quiet_after_ms"),
	quiet_ms = Timings.ms("adapters", "idle_quiet_wait_ms") })


-- =========================================
-- =========================================
-- ======= 3/ luv-based Loop ===============
-- =========================================
-- =========================================

--- Runs an idle callback. Exceptions are caught and logged so one bad callback
--- never crashes the event loop. One that answers true keeps the short wait: it
--- draws on this cadence and no descriptor the wait polls announces its work.
--- @param onIdle function|nil
local function _safe_idle(onIdle)
	_cadence_needed = false
	if type(onIdle) ~= "function" then return end
	local ok, result = pcall(onIdle)
	if not ok then
		Logger.error(LOG, "onIdle callback raised: %s", ErrorDescription.describe(result))
	end
	_cadence_needed = ok and result == true
end

--- Runs every idle handler registered via M.add_idle_handler(). Each handler is
--- wrapped in pcall so one raising handler (e.g. a GTK context that throws)
--- never starves the others nor crashes the loop.
local function _run_idle_handlers()
	-- Explicit manual pumping before/after run() remains supported; a callback
	-- cannot use it to resume a batch while its stopped run still owns cleanup.
	if _run_active and not _running then return end
	local generation = _stop_generation
	for i = 1, #_idle_handlers do
		local ok, result = pcall(_idle_handlers[i])
		if not ok then
			Logger.error(LOG, "Idle handler #%d raised: %s", i, ErrorDescription.describe(result))
		end
		-- Only an explicit false lets the loop sleep long: a handler that says
		-- nothing keeps the cadence it was written for.
		if result ~= false then _cadence_needed = true end
		if generation ~= _stop_generation then return end
	end
	if #_deferred == 0 then return end
	-- Swapped out before running, so a callback that defers again lands in the
	-- next tick instead of extending this one.
	local now = Monotonic.now_ms()
	local due, waiting = {}, {}
	for _, entry in ipairs(_deferred) do
		if now >= entry.due_ms then due[#due + 1] = entry else waiting[#waiting + 1] = entry end
	end
	_deferred = waiting
	for _, entry in ipairs(due) do
		local ok, err = pcall(entry.fn)
		if not ok then
			Logger.error(LOG, "Deferred callback raised: %s", ErrorDescription.describe(err))
		end
		if generation ~= _stop_generation then return end
	end
end

-- The idle wait's libuv half (handed to the supplied wait): the loop's backend
-- descriptor (epoll on Linux, kqueue on BSD) is readable while a handle libuv
-- watches has an event it has not dispatched yet. The tick sleeps inside an idle
-- callback, before libuv polls, so without it a socket, pipe or thread-pool
-- completion waited out the idle wait first: an owned archive download, which
-- reads one 64 KiB chunk per filesystem write acknowledgement, ran at 3 MB/s.
-- One record, reused, so a wait allocates nothing.
local POLLIN = 1
local _backend_records = { [0] = { fd = -1, events = POLLIN, revents = 0 } }

--- Opens the libuv half of one idle wait.
--- @return table records pollfd-shaped, indexed from 0.
--- @return integer count
local function _backend_begin()
	local fd = luv.backend_fd()
	-- A loop without a pollable backend cannot take part; the wait retires
	-- the companion after this one report and keeps polling the others.
	if type(fd) ~= "number" or fd < 0 then error("libuv exposes no pollable backend descriptor", 0) end
	_backend_records[0].fd = fd
	return _backend_records, 1
end

--- Nothing to release: libuv dispatches the event on its own poll, right after
--- the idle tick that the wait ended.
local function _backend_finish() end

local _backend_companion = luv and { begin = _backend_begin, finish = _backend_finish } or nil

--- Yields the CPU at the end of an idle tick. With a supplied input wait the tick
--- sleeps until a descriptor is readable (at most what core/events/idle_wait.lua allows), the loop's own
--- backend descriptor included; without one, or when the wait declines (nil), it
--- sleeps a fixed millisecond, as the pump fallback does. A stop() from a
--- callback returns at once.
local function _yield_idle()
	if not _running then return end
	if _wake_requested then
		_wake_requested = false
		Perf.count("loop.idle_wakes_requested")
		return
	end
	if _idle_wait then
		local ok, ready, input = pcall(_idle_wait, _wait_policy.next_ms(_cadence_needed, _deferred), _backend_companion)
		if not ok then
			-- Dropped after one report: the fixed yield below keeps the loop
			-- correct, and a raising wait must not log on every tick.
			Logger.error(LOG, "Idle input wait raised: %s; falling back to a fixed yield.",
				ErrorDescription.describe(ready))
			_idle_wait = nil
		elseif ready ~= nil then
			-- A socket or a child's exit announces itself again: only the user's
			-- input leaves work behind that these ticks alone carry on.
			if ready and input ~= false then _wait_policy.note_input() end
			Perf.count(ready and "loop.idle_wakes_input" or "loop.idle_timeouts")
			return
		end
	end
	if native_nap then pcall(native_nap, IDLE_YIELD_S) end
end

--- Runs the periodic callback.  Same exception isolation as _safe_idle.
--- @param onPeriodic function|nil
local function _safe_periodic(onPeriodic)
	if type(onPeriodic) ~= "function" then return end
	local started = Perf.clock()
	Perf.count("loop.periodic_ticks")
	local ok, err = pcall(onPeriodic)
	if not ok then
		Logger.error(LOG, "onPeriodic callback raised: %s", ErrorDescription.describe(err))
	end
	Perf.span("loop.periodic", started)
	-- The interval summary rides the loop's own tick: no extra timer.
	local flushed, flush_error = pcall(Perf.maybe_flush)
	if not flushed then
		Logger.error(LOG, "Counter summary raised: %s", ErrorDescription.describe(flush_error))
	end
	local phases_flushed, phases_error = pcall(PhaseStats.maybe_flush)
	if not phases_flushed then
		Logger.error(LOG, "Phase summary raised: %s", ErrorDescription.describe(phases_error))
	end
end

--- Retires only the handles owned by this loop, including partial startup.
local function _cleanup_luv()
	local function retire(handle, stop)
		if not handle then return true end
		if _close_acks[handle] ~= nil then return _close_acks[handle] end
		if type(luv.is_closing) == "function" then
			local inspected, closing = pcall(luv.is_closing, handle)
			if not inspected then return false end
			if closing then
				if type(luv.walk) ~= "function" then return false end
				_close_acks[handle], _external_closes[handle] = false, true
				return false
			end
		end
		local called, ack, detail = pcall(stop, handle)
		if not called or ack == nil or ack == false or detail ~= nil then return false end
		_close_acks[handle] = false
		called, ack, detail = pcall(luv.close, handle, function() _close_acks[handle] = true end)
		if not called or ack == false or detail ~= nil then _close_acks[handle] = nil; return false end
		return _close_acks[handle]
	end
	retire(_idle_handle, luv.idle_stop)
	retire(_timer_handle, luv.timer_stop)
	-- A close is asynchronous. Pump one nonblocking turn so libuv delivers the
	-- close callbacks before the last references can be collected at exit.
	if (_idle_handle and _close_acks[_idle_handle] == false)
		or (_timer_handle and _close_acks[_timer_handle] == false) then
		pcall(luv.run, "nowait")
	end
	if next(_external_closes) then
		local seen = {}
		local walked = pcall(luv.walk, function(handle) seen[handle] = true end)
		if walked then
			for handle in pairs(_external_closes) do
				if not seen[handle] then _external_closes[handle], _close_acks[handle] = nil, true end
			end
		end
	end
	if _idle_handle and _close_acks[_idle_handle] then _close_acks[_idle_handle] = nil; _idle_handle = nil end
	if _timer_handle and _close_acks[_timer_handle] then _close_acks[_timer_handle] = nil; _timer_handle = nil end
	return _idle_handle == nil and _timer_handle == nil
end

--- Admits a periodic duration in both units before either loop allocates.
--- libuv bindings can turn nonfinite values into a dormant huge timer or an
--- unintended 1 ms repeat; the pump would tick on every iteration or never.
--- @param periodSec number Resolved duration in seconds.
--- @return number milliseconds Finite, not yet clamped.
local function _periodic_ms(periodSec)
	local milliseconds = NumberPolicy.timer_delay_ms(periodSec)
	if milliseconds == nil then
		error("Event loop periodic duration must be finite and within the timer ceiling", 0)
	end
	return milliseconds
end

--- Starts a native luv event loop with idle + periodic callbacks.
--- @param opts table { onIdle = function, onPeriodic = function, periodSec = number }
local function _run_luv(opts)
	local onIdle     = opts.onIdle
	local onPeriodic = opts.onPeriodic
	local periodSec  = tonumber(opts.periodSec) or 0.25
	local periodMs
	if onPeriodic then periodMs = math.max(1, math.floor(_periodic_ms(periodSec))) end

	-- Idle handle: fires whenever the event loop has nothing else to do.
	-- This replaces the tight while loop for keyboard-hook + tray pumping.
	_idle_handle = luv.new_idle()
	if not _idle_handle then error("Unable to allocate event loop idle handle", 0) end
	local idle_started, idle_error = luv.idle_start(_idle_handle, function()
		if not _running then return end
		local started = Perf.clock()
		Perf.count("loop.idle_ticks")
		_safe_idle(onIdle)
		_run_idle_handlers()
		Perf.span("loop.idle", started)
		_yield_idle()
	end)
	if idle_started == nil or idle_started == false then
		error("Unable to start event loop idle handle: " .. tostring(idle_error), 0)
	end

	-- Periodic timer: drives process_lifecycle.tick() at a fixed interval.
	if onPeriodic then
		_timer_handle = luv.new_timer()
		if not _timer_handle then error("Unable to allocate event loop timer handle", 0) end
		local timer_started, timer_error = NativeTimer.start(luv, _timer_handle, periodMs, periodMs, function()
			if not _running then return end
			_safe_periodic(onPeriodic)
		end)
		if timer_started == nil or timer_started == false then
			error("Unable to start event loop timer handle: " .. tostring(timer_error), 0)
		end
	end

	-- stop() returns control even if another component still owns active handles.
	luv.run()
end


-- =========================================
-- =========================================
-- ======= 4/ Pump-based Fallback ==========
-- =========================================
-- =========================================

--- Fallback loop when luv is not available.  Pumps onIdle every iteration,
--- calls onPeriodic every periodSec seconds, and sleeps 1 ms between pumps
--- so the loop does not burn a full core.
--- @param opts table { onIdle = function, onPeriodic = function, periodSec = number }
local function _run_pump(opts)
	local onIdle     = opts.onIdle
	local onPeriodic = opts.onPeriodic
	local periodSec  = tonumber(opts.periodSec) or 0.25

	-- The gate reads the wall clock. os.clock() is CPU time: an iteration whose
	-- callbacks waited on I/O advanced it by almost nothing, so the periodic
	-- tick slipped by as much as the callbacks blocked. Without luv the wall
	-- clock counts whole seconds; its resolution is subtracted so a second
	-- boundary crossed a millisecond after the last tick cannot fire early.
	local period_ms = onPeriodic and _periodic_ms(periodSec) or 0
	local last_tick = Monotonic.now_ms()
	local iteration = 0

	-- Iteration-based cadence for the coarse wall clock: a tiny test value
	-- (0.001 s) fires on the very first idle tick while the default (0.25 s)
	-- fires every ~250 ticks at ~1 ms each — proportional to the interval.
	local PERIODIC_ITER_FALLBACK = math.max(1, math.ceil(period_ms))

	while _running do
		_safe_idle(onIdle)
		_run_idle_handlers()
		if not _running then break end
		iteration = iteration + 1

		-- Drive the periodic callback when enough wall-clock has elapsed.
		local now = Monotonic.now_ms()
		if onPeriodic and (now - last_tick - Monotonic.resolution_ms() >= period_ms
			or iteration >= PERIODIC_ITER_FALLBACK) then
			_safe_periodic(onPeriodic)
			last_tick = now
			iteration = 0
		end

		if not _running then break end

		-- Yield the CPU for ~1 ms.  This drops usage from 100 % to < 1 %
		-- on any modern kernel while keeping latency low enough for real-time
		-- keyboard input.  GNU coreutils sleep accepts fractional seconds.
		--
		-- Note: keyboard_hook.pump() already blocks on pipe:read("*l") when
		-- there is no input, so this sleep only costs cycles during burst
		-- periods (rare).  The pcall guard means a missing sleep binary is
		-- silently tolerated — the loop becomes a controlled busy-wait,
		-- which is still correct (the pipe read provides natural backpressure).
		pcall(function()
			-- nanosleep through FFI, not a fork. This ran once per loop
			-- iteration — a thousand times a second on an idle daemon — and
			-- forking /bin/sleep at that rate is a measurable share of a core
			-- spent doing nothing. LuaJIT FFI is already a hard requirement of
			-- this driver (uinput, evdev), so this is not a new dependency; luv
			-- remains the preferred path and this is what runs without it.
			nap(0.001)
		end)
	end
end


-- =========================================
-- =========================================
-- ======= 5/ Public API ===================
-- =========================================
-- =========================================

--- Starts the event loop.  Blocks until stop() is called from within a
--- callback or the idle/periodic callbacks signal exit (by calling stop()).
---
--- When neither onIdle nor onPeriodic is provided, returns immediately
--- (there is nothing to pump — an empty loop would spin forever).
--- Native startup failures retire owned handles and clear the running state
--- before raising the error, so a later run can retry.
---
--- @param opts table|nil
---   .onIdle     function  Called on every loop iteration (pump keyboard, tray, etc.);
---                         true keeps the short wait after it.
---   .onPeriodic function  Called every periodSec seconds (process_lifecycle.tick, etc.).
---   .periodSec  number    Interval in seconds for onPeriodic (default 0.25).
function M.run(opts)
	-- stop() clears the pumping flag inside callbacks, but the outer run still
	-- owns its native handles until cleanup. Reentry must not replace them.
	if _run_active then
		Logger.warn(LOG, "run() called while already running — no-op.")
		return
	end

	local options = type(opts) == "table" and opts or {}
	if options.idleWait ~= nil and type(options.idleWait) ~= "function" then
		error("idleWait must be a function(timeout_ms, loop_companion) -> boolean|nil", 2)
	end

	-- Guard: an empty loop would spin forever with nothing to stop it.
	if type(options.onIdle) ~= "function" and type(options.onPeriodic) ~= "function" then
		Logger.debug(LOG, "run() called with no callbacks — returning immediately.")
		return
	end

	-- A prior failed native cleanup still owns these exact handles. Retry it
	-- before a new run can replace their references.
	_run_active = true
	if luv and (_idle_handle or _timer_handle) and not _cleanup_luv() then
		_run_active = false
		error("Event loop native cleanup remains pending", 0)
	end
	_running = true
	_wake_requested = false
	_wait_policy.note_input()
	_idle_wait = options.idleWait
	local ran, run_error

	if luv then
		Logger.debug(LOG, "Starting luv native event loop (idle + periodic @ %.2fs).",
			tonumber(options.periodSec) or 0.25)
		ran, run_error = pcall(_run_luv, options)
		if not _cleanup_luv() then
			ran, run_error = false, "Event loop native cleanup remains pending"
		end
	else
		Logger.debug(LOG, "Starting pump fallback loop (1 ms sleep, periodic @ %.2fs).",
			tonumber(options.periodSec) or 0.25)
		ran, run_error = pcall(_run_pump, options)
	end

	_running = false
	_run_active = false
	_idle_wait = nil
	Logger.debug(LOG, "Event loop exited.")
	if not ran then error(run_error, 0) end
end

--- Signals the event loop to stop at the next safe point.
--- Safe to call from callbacks on the owning event-loop thread.
--- Idempotent: has no effect when the loop is not running.
function M.stop()
	if not _running then return end
	_running = false
	_stop_generation = _stop_generation + 1
	_deferred = {}

	-- Retire our callbacks, then request return without closing foreign handles.
	if luv then
		if _idle_handle then
			pcall(function() luv.idle_stop(_idle_handle) end)
		end
		if _timer_handle then
			pcall(function() luv.timer_stop(_timer_handle) end)
		end
		luv.stop()
	end

	Logger.debug(LOG, "stop() called — event loop will exit at next iteration.")
end

--- Ends the next idle tick without its wait.
---
--- libuv registers a watcher started from a callback (a read_start after a
--- pause) only on its next poll, which comes after the idle tick: no descriptor
--- the wait polls can announce it, so the tick slept its whole wait first. A
--- callback that restarts a watcher it expects to be ready at once calls this;
--- the tick after it waits again. Safe from any callback on the loop's thread.
function M.wake()
	if _running then _wake_requested = true end
end

--- Returns true when the event loop is running (blocking in run()).
--- @return boolean
function M.isRunning()
	return _running
end

--- Registers an idle handler invoked on every loop iteration, in addition to the
--- primary onIdle callback. Used to pump secondary event sources — notably the
--- GTK main context (g_main_context_iteration) that keeps WebKit2GTK webviews
--- responsive. Fail-fast: a non-function argument is logged as an ERROR and
--- ignored, never silently stored.
--- @param fn function Callback invoked once per idle tick. It returns false when
---   it had nothing to do, which lets a quiet loop sleep past its short wait.
function M.add_idle_handler(fn)
	if type(fn) ~= "function" then
		Logger.error(LOG, "add_idle_handler() requires a function — got %s; ignoring.", type(fn))
		return
	end
	_idle_handlers[#_idle_handlers + 1] = fn
	Logger.debug(LOG, "Idle handler registered (%d total).", #_idle_handlers)
end

--- Runs a callback once, on the first idle tick at least `delay_ms` from now.
---
--- For work that must not hold up what the current callback returns: a bridge
--- answers a window with what it already has and refreshes it after the page
--- has painted. Runs on the daemon's own loop, with or without luv, so it needs
--- no timer backend. Fail-fast: a non-function, negative, non-finite or
--- above-ceiling delay is refused.
--- @param fn function Zero-arity callback.
--- @param delay_ms number|nil Minimum delay in milliseconds (default 0).
--- @return boolean True when the callback was queued.
function M.defer(fn, delay_ms)
	if type(fn) ~= "function" then
		Logger.error(LOG, "defer() requires a function — got %s; ignoring.", type(fn))
		return false
	end
	local delay = delay_ms == nil and 0 or delay_ms
	if not NumberPolicy.within_timer_ceiling(delay) or delay < 0 then
		Logger.error(LOG, "defer() delay must be non-negative and within the timer ceiling — got %s; ignoring.", tostring(delay_ms))
		return false
	end
	_deferred[#_deferred + 1] = { fn = fn, due_ms = Monotonic.now_ms() + delay }
	return true
end

--- Runs the idle handlers and the due deferred callbacks once (test seam: the
--- loops call the same function every tick).
function M._run_idle_tick()
	_run_idle_handlers()
end

return M
