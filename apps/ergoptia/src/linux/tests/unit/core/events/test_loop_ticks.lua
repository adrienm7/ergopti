--- tests/unit/core/events/test_loop_ticks.lua

--- ==============================================================================
--- MODULE: Event Loop Tick Tests
--- DESCRIPTION:
--- What one turn of the loop does, with luv and without it: which callbacks run
--- and in what order, what one of them raising costs the others, how the tick
--- waits at its end, and when the periodic callback is due.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.event_loop_fixture")
local with_loop = Fixture.with
local Timings = require("core.timing.engine.timings")

local SHORT_MS, QUIET_MS = Timings.ms("adapters", "idle_wait_ms"), Timings.ms("adapters", "idle_quiet_wait_ms")
local QUIET_AFTER_MS = Timings.ms("adapters", "idle_quiet_after_ms")

local function noop() end

--- Plays `count` idle turns of a luv loop, then stops it.
--- @param count integer
--- @param prepare function|nil Called with (loop, state) before the run.
--- @param options function|table The run's options, or a function(loop, state) that builds them.
--- @param inspect function Called with (loop, state) after the run.
local function idle_turns(count, prepare, options, inspect)
	local loop_under_test
	with_loop({ turns = function(state)
		for _ = 1, count do Fixture.idle_handle(state).fire() end
		loop_under_test.stop()
	end }, function(loop, state)
		loop_under_test = loop
		if prepare then prepare(loop, state) end
		loop.run(type(options) == "function" and options(loop, state) or options)
		inspect(loop, state)
	end)
end

helpers.describe("event loop tick: callbacks", function()
	helpers.it("runs the primary callback, the handlers in order, then the due work, inside one idle span", function()
		local order = {}
		local function note(name) return function() order[#order + 1] = name end end
		idle_turns(1, function(loop, state)
			loop.add_idle_handler(note("first"))
			loop.add_idle_handler(note("second"))
			helpers.assert_eq(loop.defer(note("later"), 1), true)
			helpers.assert_eq(loop.defer(note("due")), true)
			state.now = 1000
		end, { onIdle = note("idle") }, function(_, state)
			helpers.assert_eq(order, { "idle", "first", "second", "due" })
			helpers.assert_eq(state.counts["loop.idle_ticks"], 1)
			helpers.assert_eq(state.spans, { { "loop.idle", 1000 } })
			helpers.assert_eq(state.naps, { 0.001 }, "without an input wait the tick yields one millisecond")
		end)
	end)

	helpers.it("a raising callback costs the others nothing and is reported once", function()
		local order = {}
		local function note(name) return function() order[#order + 1] = name end end
		idle_turns(1, function(loop)
			loop.add_idle_handler(function() error("handler broke", 0) end)
			loop.add_idle_handler(note("handler"))
			loop.defer(function() error("deferred broke", 0) end)
			loop.defer(note("deferred"))
		end, { onIdle = function() error("idle broke", 0) end }, function(_, state)
			helpers.assert_eq(order, { "handler", "deferred" })
			helpers.assert_eq(#state.errors, 3)
			for index, text in ipairs({ "idle broke", "handler broke", "deferred broke" }) do
				helpers.assert_contains(state.errors[index], text)
			end
			helpers.assert_eq(#state.naps, 1)
		end)
	end)

	helpers.it("runs a deferred callback once, no sooner than its delay, and a requeued one on the next tick", function()
		with_loop({ turns = noop }, function(loop, state)
			local at = {}
			loop.defer(function() at[#at + 1] = state.now end, 10)
			for _, now in ipairs({ 1009, 1010, 1011 }) do state.now = now; loop._run_idle_tick() end
			helpers.assert_eq(at, { 1010 })
			local runs = 0
			loop.defer(function() runs = runs + 1; loop.defer(function() runs = runs + 10 end) end)
			loop._run_idle_tick()
			helpers.assert_eq(runs, 1)
			loop._run_idle_tick()
			helpers.assert_eq(runs, 11)
		end)
	end)
end)

helpers.describe("event loop tick: refusals and stops", function()
	helpers.it("defer() refuses what it cannot queue and reports it", function()
		with_loop({ turns = noop }, function(loop, state)
			local runs = 0
			local function count() runs = runs + 1 end
			for index, case in ipairs({ { "name" }, { nil, 5 }, { count, -1 }, { count, "5" }, { count, 2 ^ 54 }, { count, false } }) do
				helpers.assert_eq(loop.defer(case[1], case[2]), false)
				helpers.assert_eq(#state.errors, index)
			end
			state.now = 2 ^ 60
			loop._run_idle_tick()
			helpers.assert_eq({ runs, #state.errors }, { 0, 6 })
		end)
	end)

	helpers.it("add_idle_handler() refuses a value that is not a function and keeps the others", function()
		with_loop({ turns = noop }, function(loop, state)
			local runs = 0
			local Logger, tags = require("core.logger.engine.shim"), {}
			local record = Logger.error
			Logger.error = function(tag, ...) tags[#tags + 1] = tag; record(tag, ...) end
			loop.add_idle_handler("name")
			helpers.assert_eq(tags, { "core.events.loop" }, "a report names the module a log search looks for")
			helpers.assert_eq(#state.errors, 1)
			loop.add_idle_handler(function() runs = runs + 1 end)
			loop._run_idle_tick()
			helpers.assert_eq({ runs, #state.errors }, { 1, 1 })
		end)
	end)

	helpers.it("a stop in a handler ends the batch there, and its stopped run cannot be pumped", function()
		local order = {}
		idle_turns(1, function(loop)
			loop.add_idle_handler(function()
				order[#order + 1] = "stopping"
				if not loop.isRunning() then return end
				loop.stop()
				loop._run_idle_tick()
			end)
			loop.add_idle_handler(function() order[#order + 1] = "after" end)
			loop.defer(function() order[#order + 1] = "deferred" end)
		end, { onIdle = noop }, function(loop, state)
			helpers.assert_eq(order, { "stopping" })
			helpers.assert_eq(state.naps, {}, "a stopped tick does not wait")
			loop._run_idle_tick()
			helpers.assert_eq(order, { "stopping", "stopping", "after" }, "stop() dropped the queued work; pumping by hand works again")
		end)
	end)

	helpers.it("a stop in a deferred callback ends that batch", function()
		local order = {}
		idle_turns(1, function(loop)
			loop.defer(function() order[#order + 1] = "stopping"; loop.stop() end)
			loop.defer(function() order[#order + 1] = "after" end)
		end, { onIdle = noop }, function() helpers.assert_eq(order, { "stopping" }) end)
	end)
end)

--- The waits a run asks for.
--- @param count integer Idle turns.
--- @param options table { onIdle?, handlers?, answers? = function(call), advance? = ms per wait }
--- @return table waits, table state
local function waits(count, options)
	local asked, seen = {}, nil
	idle_turns(count, function(loop)
		for _, handler in ipairs(options.handlers or {}) do loop.add_idle_handler(handler) end
	end, function(loop, state)
		return { onIdle = options.onIdle, onPeriodic = noop, idleWait = function(timeout_ms)
			asked[#asked + 1] = timeout_ms
			state.now = state.now + (options.advance or 0)
			if options.answers then return options.answers(#asked, loop) end
			return false
		end }
	end, function(_, state) seen = state end)
	return asked, seen
end

helpers.describe("event loop tick: the wait at its end", function()
	helpers.it("counts what ended each wait and never adds the fixed yield to it", function()
		local _, state = waits(3, { answers = function(call) return call == 2 end })
		helpers.assert_eq({ state.counts["loop.idle_timeouts"], state.counts["loop.idle_wakes_input"] }, { 2, 1 })
		helpers.assert_eq(state.naps, {})
	end)

	helpers.it("takes the fixed yield, and counts nothing, when the wait declines", function()
		local asked, state = waits(2, { answers = noop })
		helpers.assert_eq({ #asked, #state.naps }, { 2, 2 })
		helpers.assert_eq({ state.counts["loop.idle_timeouts"] == nil, state.counts["loop.idle_wakes_input"] == nil }, { true, true })
	end)

	helpers.it("drops a raising wait after one report and yields from then on", function()
		local asked, state = waits(3, { answers = function() error("poll broke", 0) end })
		helpers.assert_eq({ #asked, #state.errors, #state.naps }, { 1, 1, 3 })
		helpers.assert_contains(state.errors[1], "poll broke")
	end)

	helpers.it("a wake() skips one wait and only while the loop runs", function()
		local loop_under_test, ticks = nil, 0
		local asked, state = waits(3, {
			answers = function(_, loop) loop_under_test = loop; return false end,
			onIdle = function()
				ticks = ticks + 1
				if ticks == 2 then loop_under_test.wake() end
			end,
		})
		helpers.assert_eq({ #asked, #state.naps, state.counts["loop.idle_wakes_requested"] }, { 2, 0, 1 })
		idle_turns(1, function(loop) loop.wake() end, { onIdle = noop }, function(loop, later)
			helpers.assert_eq({ #later.naps, later.counts["loop.idle_wakes_requested"] == nil }, { 1, true })
			loop.wake()
			loop.run({ onIdle = noop })
			helpers.assert_eq(later.counts["loop.idle_wakes_requested"], nil)
		end)
	end)

	helpers.it("a wake() left unused by a stopped run does not reach the next one", function()
		idle_turns(1, nil, function(loop)
			return { onIdle = function() loop.wake(); loop.stop() end }
		end, function(loop, state)
			loop.run({ onIdle = noop })
			helpers.assert_eq({ #state.naps, state.counts["loop.idle_wakes_requested"] == nil }, { 1, true })
		end)
	end)
end)

helpers.describe("event loop tick: the length of the wait", function()
	helpers.it("sleeps long only when no callback draws on the cadence", function()
		local first = true
		for _, case in ipairs({
			{ "nothing to call", { }, QUIET_MS },
			{ "a primary callback without an answer", { onIdle = noop }, QUIET_MS },
			{ "a primary callback answering true", { onIdle = function() return true end }, SHORT_MS },
			{ "a primary callback answering another value", { onIdle = function() return 1 end }, QUIET_MS },
			{ "a raising primary callback", { onIdle = function() error(true, 0) end }, QUIET_MS },
			{ "a handler answering false", { handlers = { function() return false end } }, QUIET_MS },
			{ "a silent handler", { handlers = { noop } }, SHORT_MS },
			{ "a silent handler before one answering false", { handlers = { noop, function() return false end } }, SHORT_MS },
			{ "a handler busy on the first tick alone", { handlers = { function()
				local busy = first
				first = false
				return busy
			end } }, QUIET_MS },
		}) do
			case[2].advance = QUIET_AFTER_MS
			local asked = waits(2, case[2])
			helpers.assert_eq(asked, { SHORT_MS, case[3] }, case[1])
		end
	end)

	helpers.it("goes back to the short wait on input alone", function()
		for _, case in ipairs({
			{ "a key", { true, true }, SHORT_MS },
			{ "a wait that cannot tell", { true }, SHORT_MS },
			{ "a socket or a child", { true, false }, QUIET_MS },
			{ "nothing", { false }, QUIET_MS },
		}) do
			local asked = waits(3, { advance = QUIET_AFTER_MS, answers = function(call)
				if call < 2 then return false end
				return (table.unpack or unpack)(case[2])
			end })
			-- The clock stands past the quiet delay at each wait: only the input
			-- noted by the second one can shorten the third.
			helpers.assert_eq(asked, { SHORT_MS, QUIET_MS, case[3] }, case[1])
		end
	end)

	helpers.it("never sleeps past the scheduler's next one-shot", function()
		local asked = {}
		with_loop({ turns = function(state) state.handles[1].fire() end, next_after_ms = function() return 3 end }, function(loop)
			loop.run({ onIdle = noop, idleWait = function(timeout_ms) asked[1] = timeout_ms; return false end })
			helpers.assert_eq(asked, { 3 })
		end)
	end)
end)

helpers.describe("event loop tick: what a wait shares with a run", function()
	helpers.it("a new run starts on the short wait", function()
		local asked = {}
		idle_turns(2, nil, function(_, state)
			return { onIdle = noop, idleWait = function(timeout_ms)
				asked[#asked + 1] = timeout_ms
				state.now = state.now + QUIET_AFTER_MS
				return false
			end }
		end, function(loop, state)
			loop.run({ onIdle = noop, idleWait = function(timeout_ms)
				asked[#asked + 1] = timeout_ms
				state.now = state.now + QUIET_AFTER_MS
				return false
			end })
			helpers.assert_eq(asked, { SHORT_MS, QUIET_MS, SHORT_MS, QUIET_MS })
			loop.run({ onIdle = noop })
			helpers.assert_eq({ #asked, #state.naps }, { 4, 2 }, "a run without a wait does not inherit one")
		end)
	end)

	helpers.it("lends the wait libuv's descriptor, or a refusal when there is none", function()
		local companion
		idle_turns(1, nil, { onIdle = noop, idleWait = function(_, lent) companion = lent; return false end }, function(_, state)
			for _, fd in ipairs({ 0, 9 }) do
				state.fd = fd
				local records, count = companion.begin()
				helpers.assert_eq({ records[0].fd, records[0].events, records[0].revents, count }, { fd, 1, 0, 1 })
			end
			helpers.assert_eq(companion.finish(), nil)
			for _, fd in ipairs({ -1, "9", false }) do
				state.fd = fd
				local ok, failure = pcall(companion.begin)
				helpers.assert_eq(ok, false)
				helpers.assert_eq(failure, "libuv exposes no pollable backend descriptor")
			end
		end)
	end)
end)

helpers.describe("event loop tick: the periodic callback", function()
	helpers.it("is counted, timed and followed by both summaries, whatever raises", function()
		local loop_under_test, raising = nil, false
		with_loop({ turns = function(state)
			state.handles[2].fire()
			raising = true
			local Perf = package.loaded["core.logger.engine.perf_counters"]
			local Phases = package.loaded["metrics.engine.perf.phase_stats"]
			Perf.maybe_flush = function() error("counters broke", 0) end
			Phases.maybe_flush = function() error("phases broke", 0) end
			state.handles[2].fire()
			loop_under_test.stop()
		end }, function(loop, state)
			loop_under_test = loop
			local calls = 0
			loop.run({ onPeriodic = function()
				calls = calls + 1
				state.now = state.now + 7
				if raising then error("periodic broke", 0) end
			end })
			helpers.assert_eq({ calls, state.counts["loop.periodic_ticks"] }, { 2, 2 })
			helpers.assert_eq(state.spans, { { "loop.periodic", 1000 }, { "loop.periodic", 1007 } })
			helpers.assert_eq(state.flushes, { "counters", "phases" })
			helpers.assert_eq(#state.errors, 3)
			for index, text in ipairs({ "periodic broke", "counters broke", "phases broke" }) do
				helpers.assert_contains(state.errors[index], text)
			end
		end)
	end)

	helpers.it("a value that is not a function is never called nor counted", function()
		with_loop({ turns = function(state) state.handles[2].fire() end }, function(loop, state)
			loop.run({ onIdle = noop, onPeriodic = "name" })
			helpers.assert_eq({ state.counts["loop.periodic_ticks"] == nil, #state.errors }, { true, 0 })
		end)
	end)

	helpers.it("defaults to four times a second", function()
		with_loop({ turns = noop }, function(loop, state)
			loop.run({ onPeriodic = noop })
			helpers.assert_eq({ state.handles[2].timeout, state.handles[2].interval }, { 250, 250 })
		end)
	end)
end)

helpers.describe("event loop without luv", function()
	--- The iterations on which the periodic callback ran.
	--- @param options table { period, iterations, step = ms per iteration, resolution? }
	--- @return table ticks, table state
	local function pump(options)
		local ticks, iteration, seen = {}, 0, nil
		with_loop({ luv = false }, function(loop, state)
			state.resolution = options.resolution or 0
			loop.run({ periodSec = options.period, onIdle = function()
				iteration = iteration + 1
				state.now = state.now + options.step
				if iteration > options.iterations then loop.stop() end
			end, onPeriodic = function() ticks[#ticks + 1] = iteration end })
			seen = state
		end)
		return ticks, seen
	end

	helpers.it("ticks when the period has elapsed, counting again from each tick", function()
		helpers.assert_eq((pump({ period = 0.02, iterations = 9, step = 5 })), { 4, 8 })
		helpers.assert_eq((pump({ period = 0.02, iterations = 9, step = 5, resolution = 5 })), { 5 },
			"the clock's own resolution is not elapsed time")
	end)

	helpers.it("ticks by iterations when the clock stands still", function()
		helpers.assert_eq((pump({ period = 0.003, iterations = 7, step = 0 })), { 3, 6 })
		helpers.assert_eq((pump({ period = 0.0025, iterations = 7, step = 0 })), { 3, 6 }, "a part of a millisecond counts whole")
		helpers.assert_eq((pump({ iterations = 501, step = 0 })), { 250, 500 }, "the default period")
	end)

	helpers.it("ticks every iteration for a period of nothing, even under a coarse clock", function()
		helpers.assert_eq((pump({ period = 0, iterations = 3, step = 0, resolution = 5 })), { 1, 2, 3 })
	end)

	helpers.it("runs the handlers and the due work of each iteration", function()
		with_loop({ luv = false }, function(loop)
			local order = {}
			loop.add_idle_handler(function() order[#order + 1] = "handler" end)
			loop.defer(function() order[#order + 1] = "deferred"; loop.stop() end)
			loop.run({ onIdle = function() order[#order + 1] = "idle" end })
			helpers.assert_eq(order, { "idle", "handler", "deferred" })
		end)
	end)

	helpers.it("sleeps a millisecond after each iteration that did not stop, even when the sleep fails", function()
		local _, state = pump({ period = 1, iterations = 4, step = 0 })
		helpers.assert_eq(state.naps, { 0.001, 0.001, 0.001, 0.001 })
		helpers.assert_eq(state.bound_to == require("ffi"), true, "the sleep is bound through LuaJIT's own FFI")
		with_loop({ luv = false }, function(loop, failing)
			failing.nap = function() error("nanosleep failed", 0) end
			local calls = 0
			loop.run({ onIdle = function() calls = calls + 1; if calls == 3 then loop.stop() end end })
			helpers.assert_eq({ calls, #failing.errors }, { 3, 0 })
			helpers.assert_eq(loop.HAS_LUV, false)
			helpers.assert_eq(loop.isRunning(), false)
		end)
	end)

	helpers.it("a stop in the idle callback skips a due tick, one in the tick skips the sleep", function()
		with_loop({ luv = false }, function(loop, state)
			local ticks = 0
			loop.run({ periodSec = 0, onIdle = function() loop.stop() end, onPeriodic = function() ticks = ticks + 1 end })
			helpers.assert_eq({ ticks, #state.naps }, { 0, 0 })
			loop.run({ periodSec = 0, onPeriodic = function() ticks = ticks + 1; loop.stop() end })
			loop.run({ periodSec = math.huge, onIdle = loop.stop })
			helpers.assert_eq({ ticks, #state.naps }, { 1, 0 })
		end)
	end)
end)

helpers.describe("event loop trace", function()
	--- The debug lines a case writes.
	--- @param options table The fixture's options.
	--- @param body function Called with (loop, state).
	--- @return string[] lines
	local function traced(options, body)
		local Logger, lines = require("core.logger.engine.shim"), {}
		local native_debug = Logger.debug
		Logger.debug = function(tag, format, ...)
			if tag == "core.events.loop" then lines[#lines + 1] = string.format(format, ...) end
		end
		local ok, failure = pcall(with_loop, options, body)
		Logger.debug = native_debug
		if not ok then error(failure, 0) end
		return lines
	end

	helpers.it("a debug log shows each run's start with its period, its stop and its end", function()
		for _, luv in ipairs({ true, false }) do
			for _, case in ipairs({ { nil, "0.25s" }, { 0.5, "0.50s" } }) do
				local loop_under_test
				local lines = traced({ luv = luv, turns = function() loop_under_test.stop() end }, function(loop)
					loop_under_test = loop
					loop.run({ onIdle = loop.stop, onPeriodic = noop, periodSec = case[1] })
				end)
				helpers.assert_eq(#lines, 3, "start, stop and end")
				helpers.assert_contains(lines[1], case[2])
			end
		end
	end)

	helpers.it("a debug log shows a registered handler and a run with nothing to call", function()
		helpers.assert_eq(#traced({ turns = noop }, function(loop) loop.add_idle_handler(noop) end), 1)
		helpers.assert_eq(#traced({ turns = noop }, function(loop) loop.run({}) end), 1)
	end)
end)

helpers.describe("event loop sleep", function()
	helpers.it("falls back to the sleep command, and believes its status, where nothing native can wait", function()
		local native_execute, commands, status = os.execute, {}, nil
		local ok, failure = pcall(with_loop, { turns = noop, bindable = false }, function(loop)
			os.execute = function(command) commands[#commands + 1] = command; return status end
			-- LuaJIT answers the status number, a 5.2-compatible build true or nil.
			for _, case in ipairs({ { 0, true }, { true, true }, { 256, false }, { nil, false }, { false, false } }) do
				status = case[1]
				helpers.assert_eq(loop.sleep_ms(1500), case[2], "status " .. tostring(status))
			end
			helpers.assert_eq(commands[1], helpers.program("sleep") .. " 1.500")
			helpers.assert_eq(#commands, 5)
		end)
		os.execute = native_execute
		if not ok then error(failure, 0) end
	end)

	helpers.it("waits the milliseconds asked for and says whether it did", function()
		with_loop({ turns = noop }, function(loop, state)
			helpers.assert_eq({ loop.sleep_ms(250), loop.sleep_ms(0) }, { true, true })
			helpers.assert_eq(state.naps, { 0.25, 0 })
			helpers.assert_eq(loop.sleep_ms(-1), false)
			helpers.assert_eq({ #state.naps, #state.errors }, { 2, 0 }, "a delay already past is no error")
			helpers.assert_eq({ loop.sleep_ms(0 / 0), loop.sleep_ms("5") }, { false, false })
			helpers.assert_eq({ #state.naps, #state.errors }, { 2, 2 })
			state.nap = function() error("nanosleep failed", 0) end
			helpers.assert_eq(loop.sleep_ms(1), false)
		end)
	end)
end)
