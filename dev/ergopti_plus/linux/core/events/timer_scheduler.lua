--- core/events/timer_scheduler.lua

--- ==============================================================================
--- MODULE: TimerScheduler Adapter (Linux)
--- DESCRIPTION:
--- Linux implementation of the TimerScheduler port contract defined in
--- apps/ergoptia/src/_shared/core/ports/TimerScheduler.spec.js. Provides the four
--- canonical port methods (after, every, cancel, cancelAll) using LuaJIT's
--- luv (libuv) timer handles so domain modules can schedule deferred work
--- without a direct dependency on any OS-level timer API.
---
--- FEATURES & RATIONALE:
--- 1. libuv backend: luv timers are integrated with the event loop and avoid
---    the busy-wait overhead of os.clock-based polling. Each handle maps to
---    a uv_timer_t under the hood.
--- 2. Opaque handles: every scheduled action returns a {timer, fired} table.
---    Callers can hold the handle; cancelAll() drains the scheduler's registry.
--- 3. Exception isolation: the user callback is wrapped in pcall so a crash
---    inside fn never propagates to the libuv event loop.
--- 4. Idempotent cancel: cancel() on a nil, already-fired, or already-cancelled
---    handle is a silent no-op, matching the contract's "ignore" error behavior.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local NativeTimer = require("core.timing.engine.native_timer")
local NumberPolicy = require("core.text.engine.number_policy")
local ErrorDescription = require("diagnostics.engine.reports.error_description")

local LOG = "core.events.timer_scheduler"


-- =========================================
-- =========================================
-- ======= 1/ Internal State ===============
-- =========================================
-- =========================================

-- The scheduler owns armed tokens and refused native rollback cleanup.
-- Weak values let GC erase a fire-and-forget repeater while its native timer
-- remained live, making cancelAll() report success without stopping it.
local _live_timers = {}
-- A scheduled close remains owned until libuv delivers its actual callback.
local _closing_timers = {}

-- Monotonically increasing ID used to key entries in _live_timers.
local _next_id = 0

local function _new_id()
	_next_id = _next_id + 1
	return _next_id
end

--- Converts an admitted duration before any native allocation.
--- @param seconds any Duration in seconds.
--- @param minimum_ms number Existing method-specific finite clamping floor.
--- @return number|nil milliseconds Normalized duration within the shared timer ceiling, or refusal.
local function _duration_ms(seconds, minimum_ms)
	local milliseconds = NumberPolicy.timer_delay_ms(seconds)
	if milliseconds == nil then return nil end
	return math.max(minimum_ms, math.floor(milliseconds))
end

-- luv is the LuaJIT libuv binding (lua-luv package on most Linux distros).
-- TODO(linux): replace this stub loader with the real luv require once the
-- package is declared in the vendor/ directory.
local ok_luv, luv = pcall(require, "luv")
if not ok_luv then luv = nil end

M.HAS_ASYNC = luv ~= nil

--- Schedules close while retaining the exact native handle until its callback.
--- @param timer any Native timer owned by the scheduler.
--- @return boolean accepted, string|nil error
local function _close_timer(timer)
	local receipt = {}
	_closing_timers[timer] = receipt
	local called, ack, detail = pcall(luv.close, timer, function()
		if _closing_timers[timer] == receipt then _closing_timers[timer] = nil end
	end)
	if not called or ack == false or detail ~= nil then
		if _closing_timers[timer] ~= receipt then return true end
		if type(luv.is_closing) == "function" then
			local inspected, closing = pcall(luv.is_closing, timer)
			if inspected and closing == true then return true end
		end
		_closing_timers[timer] = nil
		return false, tostring(detail or ack)
	end
	return true
end

--- Stops and closes an owned timer, retaining it when the backend refuses either operation.
--- luv.timer_stop returns a receipt; luv.close returns void on success.
--- @param timer any Native timer owned by the scheduler.
--- @return boolean accepted, string|nil error
local function _retire_timer(timer)
	if not luv then return false, "luv unavailable" end
	local stopped, ack, detail = pcall(luv.timer_stop, timer)
	if not stopped or ack == nil or ack == false or detail ~= nil then
		return false, tostring(detail or ack)
	end
	return _close_timer(timer)
end

--- Closes an allocated timer that was never successfully started.
--- @param timer any Native timer owned by the scheduler.
--- @return boolean accepted
local function _rollback_timer(timer)
	return _close_timer(timer)
end

-- A live handle whose timer is actually armed.
local function is_armed(handle) return handle and handle.armed == true end

--- Number of timers that are actually armed.
--- @return integer
function M.activeCount()
	return require("core.text.engine.table_util").count_where(_live_timers, is_armed)
end


-- =========================================
-- =========================================
-- ======= 2/ Adapter Methods ==============
-- =========================================
-- =========================================

--- Schedules fn to fire once after delaySec seconds.
--- @param delaySec number Delay in seconds (fractional values accepted).
--- @param fn function Zero-arity callback to invoke.
--- @return table Opaque cancellation handle.
function M.after(delaySec, fn)
	local handle = { fired = false, armed = false, id = _new_id() }
	if type(fn) ~= "function" then
		Logger.error(LOG, "after(): callback must be a function — timer rejected.")
		handle.fired = true
		return handle
	end
	local delay_ms = _duration_ms(delaySec, 0)
	if delay_ms == nil then
		Logger.error(LOG, "after(): duration must be finite and within the timer ceiling — timer rejected.")
		handle.fired = true
		return handle
	end
	if not luv then
		Logger.error(LOG, "after(): luv not available — timer was not armed.")
		handle.fired = true
		return handle
	end
	local allocated_timer = nil
	local ok, timer_or_err = pcall(function()
		local t = assert(luv.new_timer(), "luv.new_timer returned nil")
		allocated_timer = t
		local started = NativeTimer.start(luv, t, delay_ms, 0, function()
			handle.fired = true
			handle.armed = false
			_live_timers[handle.id] = nil
			local cleanup_ok, cleanup_error = _retire_timer(t)
			if cleanup_ok then
				handle.timer = nil
			else
				_live_timers[handle.id] = handle
				Logger.error(LOG, "after(): fired timer cleanup retained — %s",
					tostring(cleanup_error))
			end
			local ok_fn, err = pcall(fn)
			if not ok_fn then
				Logger.error(LOG, "after() callback raised: %s", ErrorDescription.describe(err))
			end
		end)
		if started == false or started == nil then error("luv.timer_start rejected the timer") end
		return t
	end)
	if not ok then
		if allocated_timer then
			local closed = _rollback_timer(allocated_timer)
			if not closed then
				handle.timer = allocated_timer
				_live_timers[handle.id] = handle
			end
		end
		Logger.error(LOG, "after(): timer allocation/start failed — %s", tostring(timer_or_err))
		handle.fired = true
		return handle
	end
	handle.timer = timer_or_err
	handle.armed = true
	handle.once = true
	_live_timers[handle.id] = handle
	return handle
end

--- Milliseconds until the next callback of after() is due. The event loop's
--- sleep reads it, so that a one-shot deadline does not wait out a whole sleep;
--- a repeating timer keeps the sleep's own granularity.
--- @param longest number The answer when none is due sooner.
--- @return number milliseconds
function M.next_after_ms(longest)
	-- An older luv cannot tell: the sleep keeps its length, as in idle_wait.lua.
	if type(luv.timer_get_due_in) ~= "function" then return longest end
	local soonest = longest
	for _, handle in pairs(_live_timers) do
		if handle.once and handle.armed then
			local due = luv.timer_get_due_in(handle.timer)
			if due < soonest then soonest = due end
		end
	end
	return soonest
end

--- Schedules fn to fire repeatedly every intervalSec seconds.
--- The first firing happens after intervalSec (not immediately).
--- @param intervalSec number Repeat interval in seconds.
--- @param fn function Zero-arity callback to invoke.
--- @return table Opaque cancellation handle.
function M.every(intervalSec, fn)
	local handle = { fired = false, armed = false, id = _new_id() }
	if type(fn) ~= "function" then
		Logger.error(LOG, "every(): callback must be a function — timer rejected.")
		handle.fired = true
		return handle
	end
	local interval_ms = _duration_ms(intervalSec, 1)
	if interval_ms == nil then
		Logger.error(LOG, "every(): duration must be finite and within the timer ceiling — timer rejected.")
		handle.fired = true
		return handle
	end
	if not luv then
		Logger.error(LOG, "every(): luv not available — timer was not armed.")
		handle.fired = true
		return handle
	end
	local allocated_timer = nil
	local ok, timer_or_err = pcall(function()
		local t = assert(luv.new_timer(), "luv.new_timer returned nil")
		allocated_timer = t
		local started = NativeTimer.start(luv, t, interval_ms, interval_ms, function()
			local ok_fn, err = pcall(fn)
			if not ok_fn then
				Logger.error(LOG, "every() callback raised: %s", ErrorDescription.describe(err))
			end
		end)
		if started == false or started == nil then error("luv.timer_start rejected the timer") end
		return t
	end)
	if not ok then
		if allocated_timer then
			local closed = _rollback_timer(allocated_timer)
			if not closed then
				handle.timer = allocated_timer
				_live_timers[handle.id] = handle
			end
		end
		Logger.error(LOG, "every(): timer allocation/start failed — %s", tostring(timer_or_err))
		handle.fired = true
		return handle
	end
	handle.timer = timer_or_err
	handle.armed = true
	_live_timers[handle.id] = handle
	return handle
end

--- Cancels a previously scheduled timer. Safe to call on a nil or already-fired
--- handle — matches the contract's "ignore" error behavior.
--- @param handle table|nil Cancellation token returned by after() or every().
function M.cancel(handle)
	if type(handle) ~= "table" or not handle.timer then return true end
	local ok, err = _retire_timer(handle.timer)
	if not ok then
		Logger.error(LOG, "cancel(): timer ownership retained — %s", tostring(err))
		return false
	end
	handle.fired = true
	handle.armed = false
	handle.timer = nil
	if handle.id then _live_timers[handle.id] = nil end
	return true
end

--- Cancels every timer owned by this scheduler instance.
--- Safe to call at any time, including before any timers are scheduled.
function M.cancelAll()
	local cancelled = true
	for id, handle in pairs(_live_timers) do
		if handle and handle.timer and luv then
			local ok, err = _retire_timer(handle.timer)
			if ok then
				handle.fired = true
				handle.armed = false
				handle.timer = nil
			else
				cancelled = false
				Logger.error(LOG, "cancelAll(): timer %s ownership retained — %s",
					tostring(id), tostring(err))
			end
		end
		if handle and handle.timer == nil then _live_timers[id] = nil end
	end
	return cancelled and next(_closing_timers) == nil
end

return M
