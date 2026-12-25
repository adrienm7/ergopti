--- tests/unit/core/events/test_loop_native_handles.lua

--- ==============================================================================
--- MODULE: Event Loop Native Handle Tests
--- DESCRIPTION:
--- run() owns two libuv handles. These cases give each answer libuv can give at
--- their start, their stop and their close, and read what the loop then owes:
--- which error reaches the caller, which handle is still owned, and whether a
--- later run may start.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_loop = require("tests.support.core.event_loop_fixture").with

local PENDING = "Event loop native cleanup remains pending"

local function noop() end

--- Turns that do nothing: luv.run() returns at once.
local function no_turns() end

--- Runs a loop that is expected to raise.
--- @return any failure The raised value.
local function refused(loop, options)
	local ok, failure = pcall(function() loop.run(options) end)
	helpers.assert_eq(ok, false, "the run must be refused")
	helpers.assert_eq(loop.isRunning(), false)
	return failure
end

helpers.describe("event loop handles: start", function()
	helpers.it("arms the idle handle, then the periodic timer, and closes both when the run ends", function()
		with_loop({ turns = no_turns }, function(loop, state)
			helpers.assert_eq(loop.HAS_LUV, true)
			loop.run({ onIdle = noop, onPeriodic = noop, periodSec = 0.0057 })
			helpers.assert_eq(state.calls, { "start idle", "start timer", "stop idle", "close idle", "stop timer", "close timer", "turn" })
			helpers.assert_eq({ state.handles[2].timeout, state.handles[2].interval }, { 5, 5 })
			helpers.assert_eq(loop.isRunning(), false)
		end)
	end)

	helpers.it("arms no timer when nothing is periodic, whatever the unused period says", function()
		with_loop({ turns = no_turns }, function(loop, state)
			loop.run({ onIdle = noop, periodSec = math.huge })
			helpers.assert_eq(state.calls, { "start idle", "stop idle", "close idle", "turn" })
		end)
	end)

	helpers.it("arms at least one millisecond and refuses a period no timer can hold", function()
		with_loop({ turns = no_turns }, function(loop, state)
			loop.run({ onPeriodic = noop, periodSec = 0 })
			helpers.assert_eq({ state.handles[2].timeout, state.handles[2].interval }, { 1, 1 })
			for _, period in ipairs({ math.huge, 0 / 0 }) do
				helpers.assert_eq(refused(loop, { onPeriodic = noop, periodSec = period }),
					"Event loop periodic duration must be finite and within the timer ceiling")
			end
			helpers.assert_eq(#state.handles, 2, "a refused period takes nothing from libuv")
		end)
	end)

	for _, case in ipairs({
		{ name = "no idle handle", port = "new_idle", answer = noop, message = "Unable to allocate event loop idle handle",
			calls = {} },
		{ name = "no timer handle", port = "new_timer", answer = noop, message = "Unable to allocate event loop timer handle",
			calls = { "start idle", "stop idle", "close idle", "turn" } },
		{ name = "an idle start answering nil", port = "idle_start", answer = function() return nil, "EINVAL" end,
			message = "Unable to start event loop idle handle: EINVAL", calls = { "stop idle", "close idle", "turn" } },
		{ name = "an idle start answering false", port = "idle_start", answer = function() return false, "EINVAL" end,
			message = "Unable to start event loop idle handle: EINVAL", calls = { "stop idle", "close idle", "turn" } },
		{ name = "a timer start answering nil", port = "timer_start", answer = function() return nil, "EINVAL" end,
			message = "Unable to start event loop timer handle: EINVAL",
			calls = { "start idle", "stop idle", "close idle", "stop timer", "close timer", "turn" } },
		{ name = "a timer start answering false", port = "timer_start", answer = function() return false, "EINVAL" end,
			message = "Unable to start event loop timer handle: EINVAL",
			calls = { "start idle", "stop idle", "close idle", "stop timer", "close timer", "turn" } },
	}) do
		helpers.it("raises on " .. case.name .. ", releases what it took and can run again", function()
			with_loop({ turns = no_turns }, function(loop, state)
				local port = state.uv[case.port]
				state.uv[case.port] = case.answer
				helpers.assert_eq(refused(loop, { onIdle = noop, onPeriodic = noop }), case.message)
				helpers.assert_eq(state.calls, case.calls)
				state.uv[case.port], state.calls = port, {}
				loop.run({ onIdle = noop })
				helpers.assert_eq(state.calls[1], "start idle")
			end)
		end)
	end

	helpers.it("raises what the native run raised, after its cleanup", function()
		with_loop({ turns = function() error("loop broke", 0) end }, function(loop, state)
			helpers.assert_eq(refused(loop, { onIdle = noop }), "loop broke")
			helpers.assert_eq(state.calls, { "start idle", "stop idle", "close idle", "turn" })
		end)
	end)
end)

helpers.describe("event loop handles: cleanup", function()
	local STOP_REFUSALS = {
		{ "nil", function() return nil end }, { "false", function() return false end },
		{ "a message beside a receipt", function() return 0, "EBUSY" end }, { "an exception", function() error("EBUSY", 0) end },
	}
	-- close() answers nothing when it accepts.
	local CLOSE_REFUSALS = {
		{ "false", function() return false end }, { "a message", function() return nil, "EBUSY" end },
		{ "an exception", function() error("EBUSY", 0) end },
	}
	for _, group in ipairs({
		{ port = "idle_stop", refusals = STOP_REFUSALS, retry = { "stop idle", "close idle", "turn" } },
		{ port = "timer_stop", refusals = STOP_REFUSALS, retry = { "stop timer", "close timer", "turn" } },
		{ port = "close", refusals = CLOSE_REFUSALS,
			retry = { "stop idle", "close idle", "stop timer", "close timer", "turn" } },
	}) do
		for _, refusal in ipairs(group.refusals) do
			helpers.it(group.port .. " refused by " .. refusal[1] .. " keeps the handle until a later run retires it", function()
				with_loop({ turns = no_turns }, function(loop, state)
					local port = state.uv[group.port]
					state.uv[group.port] = refusal[2]
					helpers.assert_eq(refused(loop, { onIdle = noop, onPeriodic = noop }), PENDING)
					state.calls = {}
					helpers.assert_eq(refused(loop, { onIdle = noop, onPeriodic = noop }), PENDING)
					helpers.assert_eq(#state.handles, 2, "no handle may replace one still owned")
					state.uv[group.port], state.calls = port, {}
					loop.run({ onIdle = noop })
					for index, call in ipairs(group.retry) do helpers.assert_eq(state.calls[index], call) end
					helpers.assert_eq(state.calls[#group.retry + 1], "start idle")
					helpers.assert_eq(#state.warnings, 0, "a refused run is over: the next is not a reentry")
				end)
			end)
		end
	end
end)

helpers.describe("event loop handles: pending closes", function()
	helpers.it("a finished run holds neither its handles nor its wait, and never lists libuv's handles", function()
		with_loop({ turns = no_turns }, function(loop, state)
			local walks = 0
			state.uv.walk = function() walks = walks + 1 end
			local held = setmetatable({}, { __mode = "v" })
			do
				local anchor = {}
				held.wait = function() return anchor end
				loop.run({ onIdle = noop, onPeriodic = noop, idleWait = held.wait })
				held.idle, held.timer = state.handles[1], state.handles[2]
			end
			state.handles = {}
			-- LuaJIT's compiled traces hold the closures they were specialised on, and
			-- through the close callback the idle handle: which one is a matter of timing.
			if jit then jit.flush() end
			collectgarbage("collect")
			collectgarbage("collect")
			helpers.assert_eq({ held.wait == nil, held.idle == nil, held.timer == nil }, { true, true, true })
			helpers.assert_eq(walks, 0)
		end)
	end)

	helpers.it("does not turn libuv when both closes were delivered at once", function()
		with_loop({ turns = no_turns }, function(loop, state)
			state.uv.close = function(_, callback) callback() end
			loop.run({ onIdle = noop, onPeriodic = noop })
			helpers.assert_eq(state.calls, { "start idle", "start timer", "stop idle", "stop timer" })
			state.calls = {}
			loop.run({ onIdle = noop })
			helpers.assert_eq(state.calls, { "start idle", "stop idle" }, "nothing was left to retire")
		end)
	end)

	helpers.it("turns libuv for a timer close that is still pending beside a delivered idle close", function()
		with_loop({ turns = no_turns }, function(loop, state)
			local close = state.uv.close
			state.uv.close = function(handle, callback)
				if handle.kind == "idle" then callback() else close(handle, callback) end
			end
			loop.run({ onIdle = noop, onPeriodic = noop })
			helpers.assert_eq(state.calls[#state.calls], "turn")
		end)
	end)

	helpers.it("an undelivered close is waited for, never asked twice", function()
		with_loop({ turns = no_turns }, function(loop, state)
			state.hold_closes = true
			helpers.assert_eq(refused(loop, { onIdle = noop, onPeriodic = noop }), PENDING)
			state.calls = {}
			helpers.assert_eq(refused(loop, { onIdle = noop }), PENDING)
			helpers.assert_eq(state.calls, { "turn" })
			state.hold_closes = false
			loop.run({ onIdle = noop })
			helpers.assert_eq(#state.handles, 3)
		end)
	end)

	helpers.it("a raising turn leaves the close pending instead of escaping the cleanup", function()
		with_loop({ turns = no_turns }, function(loop, state)
			local run = state.uv.run
			state.uv.run = function(mode) if mode == "nowait" then error("EBADF", 0) end return run(mode) end
			helpers.assert_eq(refused(loop, { onIdle = noop }), PENDING)
		end)
	end)
end)

helpers.describe("event loop handles: handles another owner closes", function()
	helpers.it("a handle whose state cannot be read is neither stopped nor closed", function()
		with_loop({ turns = no_turns }, function(loop, state)
			state.uv.is_closing = function() error("bad handle", 0) end
			helpers.assert_eq(refused(loop, { onIdle = noop }), PENDING)
			helpers.assert_eq(state.calls, { "start idle" })
		end)
	end)

	helpers.it("a luv without is_closing still retires its handles", function()
		with_loop({ turns = no_turns }, function(loop, state)
			state.uv.is_closing = nil
			loop.run({ onIdle = noop })
			helpers.assert_eq(state.calls, { "start idle", "stop idle", "close idle", "turn" })
		end)
	end)

	helpers.it("a handle someone else is closing is released once libuv no longer lists it", function()
		with_loop({ turns = no_turns }, function(loop, state)
			local listed = true
			state.uv.is_closing = function(handle) return handle == state.handles[1] end
			state.uv.walk = function(visit) if listed then visit(state.handles[1]) end end
			helpers.assert_eq(refused(loop, { onIdle = noop, onPeriodic = noop }), PENDING)
			helpers.assert_eq(state.calls, { "start idle", "start timer", "stop timer", "close timer", "turn" },
				"a handle another owner closes is left alone")
			helpers.assert_eq(refused(loop, { onIdle = noop }), PENDING, "it is still listed")
			listed = false
			loop.run({ onIdle = noop })
			helpers.assert_eq(#state.handles, 3)
		end)
	end)

	helpers.it("a handle someone else is closing stays owned while libuv cannot list its handles", function()
		for _, case in ipairs({
			{ walk = nil, calls = { "start idle" } },
			{ walk = function() error("walk refused", 0) end, calls = { "start idle", "turn" } },
		}) do
			with_loop({ turns = no_turns }, function(loop, state)
				state.uv.is_closing, state.uv.walk = function() return true end, case.walk
				helpers.assert_eq(refused(loop, { onIdle = noop }), PENDING)
				helpers.assert_eq(state.calls, case.calls, "libuv is only turned for a close it can report")
				helpers.assert_eq(refused(loop, { onIdle = noop }), PENDING)
				helpers.assert_eq(#state.handles, 1)
			end)
		end
	end)
end)

helpers.describe("event loop handles: run and stop", function()
	helpers.it("refuses a wait that is not a function, at the caller's line, and stays usable", function()
		with_loop({ turns = no_turns }, function(loop, state)
			local failure = refused(loop, { onIdle = noop, idleWait = 5 })
			helpers.assert_contains(failure, "test_loop_native_handles.lua:", "the error names the caller")
			helpers.assert_contains(failure, "idleWait must be a function")
			helpers.assert_eq(state.calls, {})
			loop.run({ onIdle = noop })
			helpers.assert_eq(state.calls[1], "start idle")
		end)
	end)

	helpers.it("returns at once when it has nothing to call", function()
		with_loop({ turns = no_turns }, function(loop, state)
			for _, options in ipairs({ {}, "options", { onIdle = "f", onPeriodic = 3 } }) do loop.run(options) end
			loop.run(nil)
			helpers.assert_eq(state.calls, {})
		end)
	end)

	helpers.it("a reentrant run is refused with one warning and disturbs nothing", function()
		local loop_under_test
		with_loop({ turns = function(state)
			state.handles[1].fire()
			loop_under_test.stop()
			loop_under_test.run({ onIdle = noop })
		end }, function(loop, state)
			loop_under_test = loop
			loop.run({ onIdle = function()
				helpers.assert_eq(loop.isRunning(), true)
				loop.run({ onIdle = noop })
			end })
			helpers.assert_eq({ #state.handles, #state.warnings }, { 1, 2 }, "running, then stopped but not yet over")
		end)
	end)

	helpers.it("stop() stops both handles and the native loop once, and silences late callbacks", function()
		local idles, periods = 0, 0
		local loop_under_test
		with_loop({ turns = function(state)
			state.handles[1].fire()
			state.handles[2].fire()
			state.calls = {}
			loop_under_test.stop()
			loop_under_test.stop()
			helpers.assert_eq(state.calls, { "stop idle", "stop timer", "stop loop" })
			helpers.assert_eq(loop_under_test.isRunning(), false)
			local counted = state.counts["loop.idle_ticks"]
			state.handles[1].fire()
			state.handles[2].fire()
			helpers.assert_eq(state.counts["loop.idle_ticks"], counted, "a late idle callback does nothing at all")
		end }, function(loop)
			loop_under_test = loop
			loop.run({ onIdle = function() idles = idles + 1 end, onPeriodic = function() periods = periods + 1 end })
			helpers.assert_eq({ idles, periods }, { 1, 1 })
		end)
	end)

	helpers.it("stop() still ends the native loop when a handle refuses to stop", function()
		local loop_under_test
		with_loop({ turns = function(state)
			state.uv.idle_stop = function() error("EBUSY", 0) end
			state.uv.timer_stop = function() error("EBUSY", 0) end
			state.calls = {}
			loop_under_test.stop()
			helpers.assert_eq(state.calls, { "stop loop" })
		end }, function(loop)
			loop_under_test = loop
			helpers.assert_eq(refused(loop, { onIdle = noop, onPeriodic = noop }), PENDING)
		end)
	end)
end)
