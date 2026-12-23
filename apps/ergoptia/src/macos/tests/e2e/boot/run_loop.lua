--- tests/e2e/boot/run_loop.lua

--- ==============================================================================
--- MODULE: Run Loop of the Boot World
--- DESCRIPTION:
--- The main run loop the booted driver sees: hs.timer over one virtual clock,
--- and the event taps the window server delivers to.
---
--- FEATURES & RATIONALE:
--- 1. Only started timers and taps are listed. A session that types for hours arms
---    hundreds of thousands of timers and opens hundreds of taps; a loop that
---    kept the finished ones would measure itself instead of the driver.
--- 2. Two optional observers serve the benchmarks (tests/bench/probe_*.lua):
---    world.trace_timer_owners names the code that armed each timer, and
---    world.on_timer(timer, cpu_sec) sees every callback.
--- ==============================================================================

local M = {}

-- Frames between a timer's constructor and the code that wanted it.
local OWNER_FIRST_LEVEL, OWNER_LAST_LEVEL = 4, 13
local PLUMBING = { "timer_scheduler", "logger", "run_loop.lua" }





-- ===========================
-- ===========================
-- ======= 1/ Timers =========
-- ===========================
-- ===========================

--- The first caller outside the timer plumbing.
--- @return string|nil owner "source:line"
local function timer_owner()
	for level = OWNER_FIRST_LEVEL, OWNER_LAST_LEVEL do
		local info = debug.getinfo(level, "Sl")
		if info == nil then return nil end
		local plumbing = info.what == "C"
		for _, name in ipairs(PLUMBING) do plumbing = plumbing or info.short_src:find(name, 1, true) ~= nil end
		if not plumbing then return info.source:gsub("^@", "") .. ":" .. info.currentline end
	end
	return nil
end

--- Builds one native-like timer over the loop's clock.
--- @param loop table { clock_ns, timers, sequence }
local function new_timer(loop, interval, fn, repeats)
	loop.sequence = loop.sequence + 1
	local timer = { interval = interval or 0, fn = fn, repeats = repeats, active = false, seq = loop.sequence }
	local function arm(seconds)
		if not timer.listed then
			timer.listed = true
			loop.timers[#loop.timers + 1] = timer
		end
		timer.active = true
		timer.due = loop.clock_ns + math.floor(seconds * 1e9)
		return timer
	end
	function timer:start(delay)
		if delay ~= nil then self.interval = delay end
		return arm(self.interval or 0)
	end
	function timer:stop() self.active = false; return self end
	function timer:running() return self.active end
	timer.isRunning = timer.running
	function timer:nextTrigger() return self.active and (self.due - loop.clock_ns) / 1e9 or nil end
	function timer:setNextTrigger(seconds) return arm(seconds) end
	function timer:setDelay(delay) self.interval = delay; return self end
	function timer:fire() if self.fn then self.fn(self) end return self end
	if loop.world.trace_timer_owners then timer.origin = timer_owner() end
	return timer
end

--- Drops the finished timers and returns the next one due.
--- @param loop table
--- @param stop_at integer Clock reading the search ends at.
--- @return table|nil timer
local function next_due(loop, stop_at)
	local timers, kept, best = loop.timers, 0, nil
	for index = 1, #timers do
		local timer = timers[index]
		timers[index] = nil
		timer.listed = timer.active
		if timer.active then
			kept = kept + 1
			timers[kept] = timer
			if timer.due <= stop_at and (best == nil or timer.due < best.due
				or (timer.due == best.due and timer.seq < best.seq)) then best = timer end
		end
	end
	return best
end

--- Runs one due timer's callback as the native loop does.
--- @param loop table
--- @param timer table
local function fire(loop, timer)
	if timer.due > loop.clock_ns then loop.clock_ns = timer.due end
	if timer.repeats then
		timer.due = loop.clock_ns + math.max(1, math.floor((timer.interval or 0) * 1e9))
	else
		timer.active = false
	end
	local observer = loop.world.on_timer
	local started = observer and os.clock()
	local ok, err = xpcall(function() timer.fn(timer) end, debug.traceback)
	if not ok then loop.record("TIMER_RAISED", err) end
	if observer then observer(timer, os.clock() - started) end
end

--- Installs hs.timer over the loop's clock.
local function install_timers(hs, loop)
	hs.timer.new = function(interval, fn) return new_timer(loop, interval, fn, true) end
	hs.timer.doAfter = function(delay, fn) return new_timer(loop, delay, fn, false):start() end
	hs.timer.doEvery = function(interval, fn) return new_timer(loop, interval, fn, true):start() end
	hs.timer.delayed = { new = function(delay, fn) return new_timer(loop, delay, fn, false) end }
	hs.timer.secondsSinceEpoch = function() return loop.clock_ns / 1e9 end
	hs.timer.absoluteTime = function() return loop.clock_ns end
	hs.timer.usleep = function(microseconds)
		loop.clock_ns = loop.clock_ns + math.floor(microseconds * 1000)
	end
end





-- =============================
-- =============================
-- ======= 2/ Event taps =======
-- =============================
-- =============================

--- Lists a tap in hs.eventtap.__taps while it is started, as the window server
--- delivers to started taps only. The stub keeps every tap ever built.
--- @param hs table The hs stub.
local function list_started_taps(hs)
	local taps, new_tap = hs.eventtap.__taps, hs.eventtap.new
	hs.eventtap.new = function(...)
		local tap = new_tap(...)
		taps[#taps] = nil
		local start, stop, listed = tap.start, tap.stop, false
		tap.start = function(self)
			if not listed then listed = true; taps[#taps + 1] = tap end
			return start(self)
		end
		tap.stop = function(self)
			for index = listed and 1 or #taps + 1, #taps do
				if taps[index] == tap then table.remove(taps, index); break end
			end
			listed = false
			return stop(self)
		end
		return tap
	end
end





-- ===============================
-- ===============================
-- ======= 3/ Installation =======
-- ===============================
-- ===============================

--- Installs the run loop and gives the world its `run`.
--- @param hs table The hs stub.
--- @param world table The world module, which carries the two observers.
--- @param record function (kind, detail) The world's observation line.
function M.install(hs, world, record)
	-- Starts at the real time, so two boots of one scenario never share a
	-- timestamp-derived name (backups are named after absoluteTime).
	local loop = { clock_ns = os.time() * 1000000000, timers = {}, sequence = 0, world = world, record = record }
	install_timers(hs, loop)
	list_started_taps(hs)

	--- Fires every due timer in order until `horizon_sec` of virtual time passed.
	--- @param horizon_sec number Virtual seconds to run.
	--- @param max_fires number Safety bound on callbacks.
	--- @param after_each function|nil Called after every callback.
	--- @return integer fired
	function world.run(horizon_sec, max_fires, after_each)
		local stop_at = loop.clock_ns + math.floor(horizon_sec * 1e9)
		local fired = 0
		while fired < max_fires do
			local timer = next_due(loop, stop_at)
			if not timer then break end
			fired = fired + 1
			fire(loop, timer)
			if after_each then after_each() end
		end
		if loop.clock_ns < stop_at then loop.clock_ns = stop_at end
		return fired
	end
end

return M
