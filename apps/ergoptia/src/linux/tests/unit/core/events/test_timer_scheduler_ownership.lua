--- tests/unit/core/events/test_timer_scheduler_ownership.lua

--- ==============================================================================
--- MODULE: Timer Scheduler Ownership Tests
--- DESCRIPTION:
--- What the scheduler promises around libuv's own answers: which delays reach
--- the native timer, what a caller reads on its token, which refusals keep the
--- native handle owned, and when a pending close is settled. libuv is replaced
--- at its Lua binding, with the binding's own argument order and return values.
--- ==============================================================================

local helpers = require("tests.helpers")
local Logger = require("core.logger.engine.shim")

local SCHEDULER = "core.events.timer_scheduler"

--- A libuv double that holds every close callback until the test delivers it.
--- @return table backend, table state { timers, closes, log }
local function native()
	local state = { timers = {}, closes = {}, log = {} }
	local backend = {}
	function backend.update_time() end
	function backend.new_timer()
		local timer = { index = #state.timers + 1 }
		state.timers[timer.index] = timer
		return timer
	end
	function backend.timer_start(timer, timeout, interval, callback)
		timer.timeout, timer.interval, timer.fire = timeout, interval, callback
		return 0
	end
	function backend.timer_stop(timer)
		state.log[#state.log + 1] = "stop " .. timer.index
		return 0
	end
	function backend.close(timer, callback)
		state.log[#state.log + 1] = "close " .. timer.index
		state.closes[#state.closes + 1] = callback
	end
	return backend, state
end

--- Loads a private scheduler over a backend, recording the errors it reports.
--- @param backend table|false The libuv double, or false when luv is absent.
--- @param body function Called with (scheduler, errors).
local function with_scheduler(backend, body)
	local restore, native_error, errors = helpers.keep_loaded({ SCHEDULER }), Logger.error, {}
	Logger.error = function(tag, format, ...)
		helpers.assert_eq(tag, SCHEDULER, "a report names the module a log search looks for")
		errors[#errors + 1] = string.format(format, ...)
	end
	local ok, failure = pcall(function()
		body(helpers.load_module_with_dependency(SCHEDULER, "luv", backend), errors)
	end)
	Logger.error = native_error
	restore()
	if not ok then error(failure, 0) end
end

local function noop() end

helpers.describe("timer scheduler: admission", function()
	for _, case in ipairs({
		{ method = "after", seconds = 0, timeout = 0, interval = 0 },
		{ method = "after", seconds = -3, timeout = 0, interval = 0 },
		{ method = "after", seconds = 0.0019, timeout = 1, interval = 0 },
		{ method = "after", seconds = 1.5, timeout = 1500, interval = 0 },
		{ method = "every", seconds = 0, timeout = 1, interval = 1 },
		{ method = "every", seconds = -3, timeout = 1, interval = 1 },
		{ method = "every", seconds = 0.0029, timeout = 2, interval = 2 },
		{ method = "every", seconds = 1.5, timeout = 1500, interval = 1500 },
	}) do
		helpers.it(case.method .. "(" .. case.seconds .. ") arms " .. case.timeout .. " ms and reports a live token", function()
			local backend, state = native()
			with_scheduler(backend, function(scheduler, errors)
				helpers.assert_eq(scheduler.HAS_ASYNC, true)
				local token = scheduler[case.method](case.seconds, noop)
				helpers.assert_eq({ state.timers[1].timeout, state.timers[1].interval }, { case.timeout, case.interval })
				helpers.assert_eq({ token.armed, token.fired }, { true, false })
				helpers.assert_eq(token.timer == state.timers[1], true, "the token owns the timer it armed")
				helpers.assert_eq(scheduler.activeCount(), 1)
				helpers.assert_eq(#errors, 0)
			end)
		end)
	end
end)

helpers.describe("timer scheduler: refused schedules", function()
	for _, method in ipairs({ "after", "every" }) do
		helpers.it(method .. "() refuses a callback that is not a function before it allocates", function()
			for _, callback in ipairs({ "name", 7, {}, false }) do
				local backend, state = native()
				with_scheduler(backend, function(scheduler, errors)
					local token = scheduler[method](1, callback)
					helpers.assert_eq({ token.fired, token.armed, token.timer == nil }, { true, false, true })
					helpers.assert_eq(#state.timers, 0)
					helpers.assert_eq(#errors, 1, "the refusal is reported once")
				end)
			end
		end)

		helpers.it(method .. "() reports a delay it cannot arm, and allocates nothing", function()
			for _, delay in ipairs({ math.huge, 0 / 0, "1" }) do
				local backend, state = native()
				with_scheduler(backend, function(scheduler, errors)
					local token = scheduler[method](delay, noop)
					helpers.assert_eq({ token.fired, token.armed, token.timer == nil }, { true, false, true })
					helpers.assert_eq({ #state.timers, #errors }, { 0, 1 })
				end)
			end
		end)

		helpers.it(method .. "() without luv answers a spent token and claims no asynchronous timer", function()
			with_scheduler(false, function(scheduler, errors)
				helpers.assert_eq(scheduler.HAS_ASYNC, false)
				local token = scheduler[method](1, noop)
				helpers.assert_eq({ token.fired, token.armed, token.timer == nil }, { true, false, true })
				helpers.assert_eq(#errors, 1)
				helpers.assert_contains(errors[1], "luv not available")
				helpers.assert_eq(scheduler.activeCount(), 0)
				helpers.assert_eq(scheduler.cancelAll(), true, "nothing is owned, so shutdown is complete")
			end)
		end)
	end
end)

helpers.describe("timer scheduler: refused starts", function()
	for _, method in ipairs({ "after", "every" }) do
		helpers.it(method .. "() reports a libuv that has no timer to give", function()
			local backend = native()
			backend.new_timer = function() return nil end
			with_scheduler(backend, function(scheduler, errors)
				local token = scheduler[method](1, noop)
				helpers.assert_eq({ token.fired, token.armed, token.timer == nil }, { true, false, true })
				helpers.assert_eq(#errors, 1)
				helpers.assert_contains(errors[1], "new_timer returned nil")
				helpers.assert_eq(scheduler.cancelAll(), true)
			end)
		end)

		helpers.it(method .. "() keeps a timer it could neither start nor close until it can be closed", function()
			local backend, state = native()
			local close = backend.close
			backend.timer_start = function() return nil, "EINVAL" end
			backend.close = function() return false end
			with_scheduler(backend, function(scheduler)
				local token = scheduler[method](1, noop)
				helpers.assert_eq({ token.fired, token.armed, token.timer == state.timers[1] }, { true, false, true })
				helpers.assert_eq(scheduler.activeCount(), 0)
				helpers.assert_eq(scheduler.cancelAll(), false)
				backend.close = close
				scheduler.cancelAll()
				helpers.assert_eq(token.timer, nil)
				helpers.assert_eq(#state.closes, 1)
			end)
		end)

		for _, receipt in ipairs({ "nil", "false" }) do
			helpers.it(method .. "() closes the timer whose start answered " .. receipt, function()
				local backend, state = native()
				backend.timer_start = function()
					if receipt == "false" then return false end
					return nil
				end
				with_scheduler(backend, function(scheduler, errors)
					local token = scheduler[method](1, noop)
					helpers.assert_eq({ token.fired, token.armed, token.timer == nil }, { true, false, true })
					helpers.assert_eq(state.log, { "close 1" }, "a timer that never ran is closed, not stopped")
					helpers.assert_eq(#errors, 1)
					helpers.assert_contains(errors[1], "rejected the timer")
					helpers.assert_eq(scheduler.cancelAll(), false, "its close is still pending")
					state.closes[1]()
					helpers.assert_eq(scheduler.cancelAll(), true)
				end)
			end)
		end
	end
end)

helpers.describe("timer scheduler: firing", function()
	helpers.it("a one-shot retires its timer before its callback and leaves a spent token", function()
		local backend, state = native()
		with_scheduler(backend, function(scheduler, errors)
			local token, seen
			token = scheduler.after(1, function()
				seen = { token.fired, token.armed, token.timer == nil, scheduler.activeCount(), table.concat(state.log, ",") }
			end)
			state.timers[1].fire()
			helpers.assert_eq(seen, { true, false, true, 0, "stop 1,close 1" })
			helpers.assert_eq(#errors, 0)
			helpers.assert_eq(scheduler.cancelAll(), false, "libuv has not delivered the close yet")
			state.closes[1]()
			helpers.assert_eq(scheduler.cancelAll(), true)
			helpers.assert_eq(state.log, { "stop 1", "close 1" }, "a fired timer is never retired twice")
		end)
	end)

	helpers.it("a one-shot whose cleanup is refused stays owned until cancelAll retires it", function()
		local backend, state = native()
		local stop = backend.timer_stop
		backend.timer_stop = function() return nil, "EBUSY" end
		with_scheduler(backend, function(scheduler, errors)
			local token = scheduler.after(1, noop)
			state.timers[1].fire()
			helpers.assert_eq({ token.fired, token.armed, token.timer == state.timers[1] }, { true, false, true })
			helpers.assert_eq(scheduler.activeCount(), 0, "a retained cleanup is not an armed timer")
			helpers.assert_eq(#errors, 1)
			helpers.assert_contains(errors[1], "EBUSY")
			backend.timer_stop = stop
			scheduler.cancelAll()
			helpers.assert_eq(state.log, { "stop 1", "close 1" })
			helpers.assert_eq(token.timer, nil)
		end)
	end)

	for _, method in ipairs({ "after", "every" }) do
		helpers.it(method .. "() reports a raising callback once and a healthy one never", function()
			local backend, state = native()
			with_scheduler(backend, function(scheduler, errors)
				local calls = 0
				scheduler[method](1, function() calls = calls + 1 end)
				state.timers[1].fire()
				helpers.assert_eq({ calls, #errors }, { 1, 0 })
				scheduler[method](1, function() error("callback broke", 0) end)
				state.timers[2].fire()
				helpers.assert_eq(#errors, 1)
				helpers.assert_contains(errors[1], "callback broke")
			end)
		end)
	end

	helpers.it("a repeating timer stays armed after it fired", function()
		local backend, state = native()
		with_scheduler(backend, function(scheduler)
			local calls = 0
			local token = scheduler.every(1, function() calls = calls + 1 end)
			state.timers[1].fire()
			state.timers[1].fire()
			helpers.assert_eq({ calls, token.armed, token.fired, scheduler.activeCount() }, { 2, true, false, 1 })
			helpers.assert_eq(state.log, {})
		end)
	end)
end)

helpers.describe("timer scheduler: cancellation", function()
	-- libuv's Lua binding answers 0 or nil/false plus a message, or raises.
	local STOP_REFUSALS = {
		{ name = "nil", answer = function() return nil end, reason = "nil" },
		{ name = "false", answer = function() return false end, reason = "false" },
		{ name = "nil and a message", answer = function() return nil, "EINVAL" end, reason = "EINVAL" },
		{ name = "a message beside a receipt", answer = function() return 0, "EINVAL" end, reason = "EINVAL" },
		{ name = "an exception", answer = function() error("bad handle", 0) end, reason = "bad handle" },
	}
	for _, refusal in ipairs(STOP_REFUSALS) do
		helpers.it("a stop refused by " .. refusal.name .. " keeps the timer owned and unclosed", function()
			local backend, state = native()
			backend.timer_stop = refusal.answer
			with_scheduler(backend, function(scheduler, errors)
				local token = scheduler.every(1, noop)
				helpers.assert_eq(scheduler.cancel(token), false)
				helpers.assert_eq(scheduler.cancelAll(), false)
				helpers.assert_eq({ token.armed, token.fired, token.timer == state.timers[1] }, { true, false, true })
				helpers.assert_eq(state.log, {}, "a running timer must not be closed")
				helpers.assert_eq(#errors, 2)
				helpers.assert_contains(errors[1], refusal.reason, "cancel() reports libuv's own reason")
				helpers.assert_contains(errors[2], refusal.reason, "cancelAll() reports libuv's own reason")
			end)
		end)
	end
end)

helpers.describe("timer scheduler: refused closes", function()
	local CLOSE_REFUSALS = {
		{ name = "false", answer = function() return false end, reason = "false" },
		{ name = "a message", answer = function() return nil, "EINVAL" end, reason = "EINVAL" },
		{ name = "an exception", answer = function() error("bad handle", 0) end, reason = "bad handle" },
	}
	for _, refusal in ipairs(CLOSE_REFUSALS) do
		helpers.it("a close refused by " .. refusal.name .. " keeps the timer owned", function()
			-- is_closing answers false, is missing, or raises: none proves a close.
			for _, inspection in ipairs({ function() return false end, false, function() error("no such handle", 0) end }) do
				local backend, state = native()
				backend.close, backend.is_closing = refusal.answer, inspection or nil
				with_scheduler(backend, function(scheduler, errors)
					local token = scheduler.after(1, noop)
					helpers.assert_eq(scheduler.cancel(token), false)
					helpers.assert_eq(token.timer == state.timers[1], true)
					helpers.assert_eq(#errors, 1)
					helpers.assert_contains(errors[1], refusal.reason)
				end)
			end
		end)

		helpers.it("a close answering " .. refusal.name .. " while libuv is closing the timer is accepted", function()
			local backend, state = native()
			local acknowledge
			backend.close = function(_, callback) acknowledge = callback; return refusal.answer() end
			backend.is_closing = function(timer) return timer == state.timers[1] end
			with_scheduler(backend, function(scheduler, errors)
				local token = scheduler.after(1, noop)
				helpers.assert_eq(scheduler.cancel(token), true)
				helpers.assert_eq({ token.fired, token.armed, token.timer == nil }, { true, false, true })
				helpers.assert_eq(#errors, 0)
				helpers.assert_eq(scheduler.cancelAll(), false, "the close libuv is running is still pending")
				acknowledge()
				helpers.assert_eq(scheduler.cancelAll(), true)
			end)
		end)

		helpers.it("a close already delivered before answering " .. refusal.name .. " is accepted", function()
			local backend = native()
			backend.close = function(_, callback) callback(); return refusal.answer() end
			with_scheduler(backend, function(scheduler, errors)
				local token = scheduler.after(1, noop)
				helpers.assert_eq(scheduler.cancel(token), true)
				helpers.assert_eq({ token.timer == nil, #errors }, { true, 0 })
				helpers.assert_eq(scheduler.cancelAll(), true)
			end)
		end)
	end

	helpers.it("a late acknowledgement of a refused close does not settle the retry", function()
		local backend, state = native()
		local close = backend.close
		backend.close = function(timer, callback) close(timer, callback); return false end
		with_scheduler(backend, function(scheduler)
			local token = scheduler.after(1, noop)
			helpers.assert_eq(scheduler.cancel(token), false)
			backend.close = close
			helpers.assert_eq(scheduler.cancel(token), true)
			state.closes[1]()
			helpers.assert_eq(scheduler.cancelAll(), false, "the accepted close has not been delivered")
			state.closes[2]()
			helpers.assert_eq(scheduler.cancelAll(), true)
		end)
	end)
end)

helpers.describe("timer scheduler: what cancellation retires", function()
	helpers.it("a refused close leaves no pending close behind for a token the registry does not hold", function()
		local backend = native()
		backend.close = function() return false end
		with_scheduler(backend, function(scheduler)
			local foreign = { timer = backend.new_timer() }
			helpers.assert_eq(scheduler.cancel(foreign), false)
			helpers.assert_eq(scheduler.cancelAll(), true, "shutdown must not wait for a close libuv refused")
		end)
	end)

	helpers.it("a token that still names a timer cannot be cancelled without luv", function()
		with_scheduler(false, function(scheduler, errors)
			local token = { timer = {} }
			helpers.assert_eq(scheduler.cancel(token), false)
			helpers.assert_eq(token.timer ~= nil, true)
			helpers.assert_eq(#errors, 1)
			helpers.assert_contains(errors[1], "luv unavailable")
		end)
	end)

	helpers.it("cancel() retires a timer carried by a token without an identity", function()
		local backend, state = native()
		with_scheduler(backend, function(scheduler)
			local token = { timer = backend.new_timer() }
			helpers.assert_eq(scheduler.cancel(token), true)
			helpers.assert_eq({ token.fired, token.timer == nil }, { true, true })
			helpers.assert_eq(state.log, { "stop 1", "close 1" })
		end)
	end)

	helpers.it("a cancelled or fired token is no longer held by the scheduler", function()
		local backend, state = native()
		with_scheduler(backend, function(scheduler)
			for _, retire in ipairs({ scheduler.cancel, function() scheduler.cancelAll() end, function(_, timer) timer.fire() end }) do
				local held = setmetatable({}, { __mode = "v" })
				held[1] = scheduler.after(1, noop)
				local timer = state.timers[#state.timers]
				retire(held[1], timer)
				-- The binding drops a closed timer's callback, which holds the token.
				timer.fire = nil
				collectgarbage("collect")
				collectgarbage("collect")
				helpers.assert_eq(held[1], nil, "retired tokens would accumulate for the daemon's lifetime")
			end
		end)
	end)
end)

helpers.describe("timer scheduler: the reach of a cancellation", function()
	helpers.it("cancel() answers true and touches nothing for a value that owns no timer", function()
		local backend, state = native()
		with_scheduler(backend, function(scheduler, errors)
			local spent = { fired = false }
			for _, value in ipairs({ false, "timer", 3, spent }) do helpers.assert_eq(scheduler.cancel(value), true) end
			helpers.assert_eq(scheduler.cancel(nil), true)
			helpers.assert_eq(spent, { fired = false })
			helpers.assert_eq({ #state.log, #errors }, { 0, 0 })
		end)
	end)

	helpers.it("cancel() retires the one token it is given", function()
		local backend, state = native()
		with_scheduler(backend, function(scheduler, errors)
			local first, second = scheduler.after(1, noop), scheduler.every(1, noop)
			helpers.assert_eq(scheduler.cancel(first), true)
			helpers.assert_eq({ first.fired, first.armed, first.timer == nil }, { true, false, true })
			helpers.assert_eq({ second.fired, second.armed, second.timer == state.timers[2] }, { false, true, true })
			helpers.assert_eq(scheduler.activeCount(), 1)
			helpers.assert_eq(state.log, { "stop 1", "close 1" })
			helpers.assert_eq(#errors, 0)
		end)
	end)

	helpers.it("cancelAll() retires what it can when one timer refuses", function()
		local backend, state = native()
		local stop = backend.timer_stop
		backend.timer_stop = function(timer)
			if timer.index == 2 then return nil, "EBUSY" end
			return stop(timer)
		end
		with_scheduler(backend, function(scheduler, errors)
			local tokens = {}
			for index = 1, 3 do tokens[index] = scheduler.every(1, noop) end
			helpers.assert_eq(scheduler.cancelAll(), false)
			for _, callback in ipairs(state.closes) do callback() end
			for index, token in ipairs(tokens) do
				local kept = index == 2
				helpers.assert_eq({ token.fired, token.armed, token.timer ~= nil }, { not kept, kept, kept }, "token " .. index)
			end
			helpers.assert_eq(scheduler.activeCount(), 1)
			helpers.assert_eq(#errors, 1)
			helpers.assert_eq(scheduler.cancelAll(), false, "the refused timer still holds shutdown")
			helpers.assert_eq(#state.closes, 2, "a retired timer is not closed again")
		end)
	end)
end)

helpers.describe("timer scheduler: next one-shot deadline", function()
	--- The deadline a set of timers gives, each { method, due_in }.
	--- @param rows table[]
	--- @param longest number
	--- @param prepare function|nil Called with (scheduler, tokens, state).
	--- @return number milliseconds
	local function deadline(rows, longest, prepare)
		local backend, state = native()
		backend.timer_get_due_in = function(timer) return timer.due end
		local answer
		with_scheduler(backend, function(scheduler)
			local tokens = {}
			for index, row in ipairs(rows) do
				tokens[index] = scheduler[row[1]](1, noop)
				state.timers[index].due = row[2]
			end
			if prepare then prepare(scheduler, tokens, state, backend) end
			answer = scheduler.next_after_ms(longest)
		end)
		return answer
	end

	helpers.it("answers the soonest armed one-shot, never past the longest wait", function()
		helpers.assert_eq(deadline({}, 8), 8)
		helpers.assert_eq(deadline({ { "after", 9 } }, 8), 8)
		helpers.assert_eq(deadline({ { "after", 7 } }, 8), 7)
		helpers.assert_eq(deadline({ { "after", 6 }, { "after", 2 }, { "after", 5 } }, 8), 2)
		helpers.assert_eq(deadline({ { "every", 1 }, { "after", 5 } }, 8), 5, "a repeating timer keeps the sleep's length")
	end)

	helpers.it("keeps the sleep's length on a luv that cannot tell when a timer is due", function()
		helpers.assert_eq(deadline({ { "after", 1 } }, 8, function(_, _, _, backend) backend.timer_get_due_in = nil end), 8)
	end)

	helpers.it("ignores a fired one-shot whose cleanup is still owed", function()
		helpers.assert_eq(deadline({ { "after", 0 } }, 8, function(_, _, state, backend)
			backend.timer_stop = function() return nil end
			state.timers[1].fire()
		end), 8)
	end)
end)
