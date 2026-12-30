--- tests/support/core/event_loop_fixture.lua

--- ==============================================================================
--- MODULE: Event Loop Fixture
--- DESCRIPTION:
--- Loads a private event loop over a libuv double whose turns the test plays by
--- hand, with a controlled clock, a recorded native sleep and recorded counters.
--- The double keeps the binding's argument order and answers: 0 for an accepted
--- start or stop, nothing for close(), stop() and update_time().
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local LOOP = "core.events.loop"
local REPLACED = {
	sleep = "core.timing.engine.native_sleep",
	perf = "core.logger.engine.perf_counters",
	phases = "metrics.engine.perf.phase_stats",
	scheduler = "core.events.timer_scheduler",
}

--- Builds the libuv double.
--- @param state table The state with() describes.
--- @return table backend
local function native(state)
	local backend = {}
	local function handle(kind)
		local created = { kind = kind }
		state.handles[#state.handles + 1] = created
		return created
	end
	local function note(what) state.calls[#state.calls + 1] = what end
	function backend.new_idle() return handle("idle") end
	function backend.new_timer() return handle("timer") end
	function backend.update_time() end
	function backend.idle_start(idle, callback)
		note("start idle"); idle.fire = callback
		return 0
	end
	function backend.timer_start(timer, timeout, interval, callback)
		note("start timer"); timer.timeout, timer.interval, timer.fire = timeout, interval, callback
		return 0
	end
	function backend.idle_stop(idle) assert(idle.kind == "idle"); note("stop idle"); return 0 end
	function backend.timer_stop(timer) assert(timer.kind == "timer"); note("stop timer"); return 0 end
	function backend.close(closed, callback)
		note("close " .. closed.kind)
		state.closing[#state.closing + 1] = { handle = closed, callback = callback }
	end
	function backend.is_closing() return false end
	function backend.walk() end
	-- Present, as on a current luv, so that the quiet wait may grow.
	function backend.timer_get_due_in(timer) return timer.timeout end
	function backend.stop() note("stop loop") end
	function backend.backend_fd() return state.fd end
	-- The full run plays the test's own turns; the cleanup's single turn
	-- delivers the closes, unless the test holds them back.
	function backend.run(mode)
		if mode == "nowait" then
			note("turn")
			if state.hold_closes then return end
			local closing = state.closing
			state.closing = {}
			for _, entry in ipairs(closing) do entry.callback() end
			return
		end
		assert(mode == nil, "unexpected run mode " .. tostring(mode))
		state.turns(state)
	end
	return backend
end

--- The idle handle of the latest run.
--- @param state table
--- @return table handle
function M.idle_handle(state)
	for index = #state.handles, 1, -1 do
		if state.handles[index].kind == "idle" then return state.handles[index] end
	end
	error("no run has an idle handle", 2)
end

--- Runs a case over a private loop.
--- @param options table { luv = false for the pump loop, turns = function(state) played by luv.run(),
---   bindable = false when nothing native can sleep, next_after_ms = the scheduler's answer }
--- @param body function Called with (loop, state). state holds:
---   uv the double; handles, calls, closing what it was asked; now the clock in
---   milliseconds; naps the native sleeps in seconds; counts and spans the
---   counters; errors and warnings the reported lines.
function M.with(options, body)
	local Logger = require("core.logger.engine.shim")
	local Monotonic = require("core.logger.engine.monotonic")
	local names = { LOOP }
	for _, name in pairs(REPLACED) do names[#names + 1] = name end
	-- The timings registry logs and parses at its first load, before the doubles.
	require("core.timing.engine.timings")
	require("core.events.idle_wait")
	local restore = helpers.keep_loaded(names)
	local held = { error = Logger.error, warn = Logger.warn, now_ms = Monotonic.now_ms, resolution_ms = Monotonic.resolution_ms }
	local state = { handles = {}, calls = {}, closing = {}, now = 1000, resolution = 0, fd = 9, naps = {},
		counts = {}, spans = {}, flushes = {}, errors = {}, warnings = {}, turns = options.turns }
	state.uv = options.luv ~= false and native(state) or false
	Logger.error = function(_, format, ...) state.errors[#state.errors + 1] = string.format(format, ...) end
	Logger.warn = function(_, format, ...) state.warnings[#state.warnings + 1] = string.format(format, ...) end
	Monotonic.now_ms = function() return state.now end
	Monotonic.resolution_ms = function() return state.resolution end
	package.loaded[REPLACED.sleep] = { bind = function(ffi)
		state.bound_to = ffi
		if options.bindable == false then return nil end
		return function(seconds)
			state.naps[#state.naps + 1] = seconds
			if state.nap then state.nap(seconds) end
		end
	end }
	package.loaded[REPLACED.perf] = {
		count = function(name) state.counts[name] = (state.counts[name] or 0) + 1 end,
		clock = function() return state.now end,
		span = function(name, started) state.spans[#state.spans + 1] = { name, started } end,
		maybe_flush = function() state.flushes[#state.flushes + 1] = "counters" end,
	}
	package.loaded[REPLACED.phases] = { maybe_flush = function() state.flushes[#state.flushes + 1] = "phases" end }
	package.loaded[REPLACED.scheduler] = { next_after_ms = options.next_after_ms or function(longest) return longest end }
	local ok, failure = pcall(function()
		body(helpers.load_module_with_dependency(LOOP, "luv", state.uv), state)
	end)
	Logger.error, Logger.warn = held.error, held.warn
	Monotonic.now_ms, Monotonic.resolution_ms = held.now_ms, held.resolution_ms
	restore()
	if not ok then error(failure, 0) end
end

return M
