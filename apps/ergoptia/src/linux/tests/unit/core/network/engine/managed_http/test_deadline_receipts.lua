--- tests/unit/core/network/engine/managed_http/test_deadline_receipts.lua

--- ==============================================================================
--- MODULE: Managed HTTP Deadline Native Receipts
--- DESCRIPTION:
--- Every way libuv can answer an allocation, an arming, a stop or a close, and
--- what the deadline ledger then says of its timer: armed or not, retired or
--- still owed. Each native answer is scripted; the ledger is the shipped one.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.network.engine.managed_http_deadline"
local STUBBED = { "luv", "core.logger.engine.monotonic", "core.logger.engine.shim" }

--- Loads the ledger over scripted native calls.
--- @param native table|nil Replacements of the native calls, by libuv name.
--- @param now number|nil The monotonic clock, in milliseconds.
--- @return table module
--- @return table state { calls, armed, closes, reports, uv }
local function fresh(native, now)
	local state = { calls = {}, closes = {}, reports = {} }
	local timer = { closing = false }
	state.timer = timer
	local uv = {}
	function uv.new_timer() return timer end
	function uv.update_time() end
	function uv.timer_start(handle, timeout, repeating, callback)
		state.armed = { handle = handle, timeout = timeout, repeating = repeating, fire = callback }
		return 0
	end
	function uv.timer_stop() return 0 end
	function uv.is_closing(handle) return handle.closing end
	-- luv.close answers nothing; only its callback tells the handle is gone.
	function uv.close(handle, callback)
		handle.closing = true
		state.closes[#state.closes + 1] = callback
	end
	for name, replacement in pairs(native or {}) do uv[name] = replacement end
	state.uv = uv
	-- A forwarding table: a case can change one native answer between two calls.
	local recorded = setmetatable({}, { __index = function(_, name)
		local call = uv[name]
		return call and function(...)
			state.calls[#state.calls + 1] = { name = name, handle = (...) }
			return call(...)
		end
	end })
	local restore = helpers.keep_loaded(STUBBED)
	package.loaded.luv = recorded
	package.loaded["core.logger.engine.monotonic"] = { now_ms = function() return now or 0 end }
	package.loaded["core.logger.engine.shim"] = { error = function(source, message)
		state.reports[#state.reports + 1] = { source = source, message = message }
	end }
	local ok, module = pcall(helpers.fresh_module, MODULE)
	restore()
	if not ok then error(module, 0) end
	return module, state
end

--- The native calls made on the timer since a mark, in order.
--- @param state table
--- @param from number|nil First call to name.
--- @return table names
local function calls(state, from)
	local names = {}
	for index = from or 1, #state.calls do
		local call = state.calls[index]
		if call.handle ~= nil then
			helpers.assert_true(rawequal(call.handle, state.timer), call.name .. " must act on the owned timer")
		end
		names[#names + 1] = call.name
	end
	return names
end

--- Checks that one failure was reported by this module.
--- @param state table
local function assert_one_report(state)
	helpers.assert_eq(#state.reports, 1)
	helpers.assert_eq(state.reports[1].source, MODULE)
	helpers.assert_true(#state.reports[1].message > 0, "a report says what failed")
end

local function nothing() end

helpers.describe("managed HTTP deadline: arming", function()
	for _, case in ipairs({
		{ name = "whole budget", now = 100, deadline = 350, timeout = 250 },
		{ name = "a fraction is rounded up, never short", now = 100, deadline = 350.2, timeout = 251 },
		{ name = "one millisecond left", now = 100, deadline = 101, timeout = 1 },
		{ name = "nothing left", now = 100, deadline = 100, timeout = 0 },
		{ name = "a deadline already past", now = 100, deadline = 40, timeout = 0 },
		{ name = "a negative clock reading", now = -100, deadline = -40, timeout = 60 },
	}) do
		helpers.it("arms one single shot: " .. case.name, function()
			local module, state = fresh(nil, case.now)
			local token = module.start(case.deadline, nothing)
			helpers.assert_eq(token.started, true)
			helpers.assert_eq(token:is_settled(), false)
			helpers.assert_true(rawequal(state.armed.handle, state.timer))
			helpers.assert_eq({ state.armed.timeout, state.armed.repeating }, { case.timeout, 0 })
			helpers.assert_eq(#state.closes, 0, "an armed timer stays open")
		end)
	end

	helpers.it("allocates nothing for a deadline or a callback it cannot use", function()
		local cases = { { nil, nothing }, { "1000", nothing }, { 0 / 0, nothing }, { math.huge, nothing },
			{ -math.huge, nothing }, { 1000, nil }, { 1000, "expired" } }
		for index = 1, 7 do
			local module, state = fresh()
			local token = module.start(cases[index][1], cases[index][2])
			helpers.assert_eq({ token.started, token:is_settled(), token:cancel() }, { false, true, true }, "case " .. index)
			helpers.assert_eq(#state.calls, 0, "case " .. index .. " must not reach libuv")
		end
	end)

	helpers.it("answers an unstarted operation on a host without libuv", function()
		local module = helpers.load_module_with_dependency(MODULE, "luv", false)
		local token = module.start(1000, nothing)
		helpers.assert_eq({ token.started, token:is_settled(), token:cancel() }, { false, true, true })
	end)

	for name, allocate in pairs({
		["raises"] = function() error("no handle") end,
		["answers nil"] = function() return nil, "ENOMEM" end,
		["answers false"] = function() return false end,
	}) do
		helpers.it("owes nothing when the allocation " .. name, function()
			local module, state = fresh({ new_timer = allocate })
			local token = module.start(1000, nothing)
			helpers.assert_eq({ token.started, token:is_settled(), token:cancel() }, { false, true, true })
			helpers.assert_eq(calls(state), { "new_timer" })
		end)
	end

	for name, arm in pairs({
		["raises"] = function() error("no arming") end,
		["answers nil"] = function() return nil end,
		["answers false"] = function() return false end,
		["answers an error beside its receipt"] = function() return 0, "EINVAL" end,
	}) do
		helpers.it("closes the timer it allocated when the arming " .. name, function()
			local module, state = fresh({ timer_start = arm })
			local token = module.start(1000, nothing)
			helpers.assert_eq({ token.started, token:is_settled() }, { false, false })
			helpers.assert_eq(#state.closes, 1)
			state.closes[1]()
			helpers.assert_eq(token:is_settled(), true)
		end)
	end
end)

helpers.describe("managed HTTP deadline: retirement", function()
	helpers.it("stops then closes the timer once, and owes it until the close callback", function()
		local module, state = fresh()
		local token = module.start(1000, nothing)
		local mark = #state.calls + 1
		helpers.assert_eq(token:cancel(), true)
		helpers.assert_eq(calls(state, mark), { "is_closing", "timer_stop", "close", "is_closing" })
		helpers.assert_eq(token:is_settled(), false)
		mark = #state.calls + 1
		helpers.assert_eq(token:cancel(), true, "a scheduled close is already accepted")
		helpers.assert_eq(calls(state, mark), {}, "a scheduled close is not asked for again")
		state.closes[1]()
		helpers.assert_eq(token:is_settled(), true)
		helpers.assert_eq(token:cancel(), true)
		helpers.assert_eq(calls(state, mark), {}, "a closed timer is never touched again")
	end)

	helpers.it("accepts a close whose callback runs at once", function()
		local module, state = fresh({ close = function(_, callback) callback() end })
		local token = module.start(1000, nothing)
		local mark = #state.calls + 1
		helpers.assert_eq({ token:cancel(), token:is_settled() }, { true, true })
		helpers.assert_eq(calls(state, mark), { "is_closing", "timer_stop", "close" }, "a freed handle is not inspected")
	end)

	-- Each native answer that leaves the timer open, and the calls it stops at.
	local inspected, stopped = { "is_closing" }, { "is_closing", "timer_stop" }
	local asked, observed = { "is_closing", "timer_stop", "close" }, { "is_closing", "timer_stop", "close", "is_closing" }
	local observations = 0
	for _, case in ipairs({
		{ name = "its state cannot be read", call = "is_closing", answer = function() error("bad handle") end, calls = inspected },
		{ name = "someone else is closing it", call = "is_closing", answer = function() return true end, calls = inspected },
		{ name = "the stop raises", call = "timer_stop", answer = function() error("bad handle") end, calls = stopped },
		{ name = "the stop answers nil", call = "timer_stop", answer = function() return nil end, calls = stopped },
		{ name = "the stop answers false", call = "timer_stop", answer = function() return false end, calls = stopped },
		{ name = "the stop answers an error", call = "timer_stop", answer = function() return 0, "EINVAL" end, calls = stopped },
		{ name = "the close raises", call = "close", answer = function() error("bad handle") end, calls = asked },
		{ name = "the close answers false", call = "close", answer = function() return false end, calls = asked },
		{ name = "the close answers an error", call = "close", answer = function() return nil, "EPERM" end, calls = asked },
		{ name = "the close schedules nothing", call = "close", answer = function() end, calls = observed },
		{ name = "the scheduled close cannot be observed", call = "is_closing", calls = observed, answer = function()
			observations = observations + 1
			if observations % 2 == 0 then error("bad handle") end
			return false
		end },
	}) do
		helpers.it("keeps owing the timer when " .. case.name .. ", and retires it on the next attempt", function()
			local module, state = fresh()
			local token = module.start(1000, nothing)
			local native = state.uv[case.call]
			state.uv[case.call] = case.answer
			local mark = #state.calls + 1
			helpers.assert_eq({ token:cancel(), token:is_settled() }, { false, false })
			helpers.assert_eq(calls(state, mark), case.calls)
			state.uv[case.call], state.timer.closing = native, false
			mark = #state.calls + 1
			helpers.assert_eq(token:cancel(), true)
			helpers.assert_eq(calls(state, mark), observed, "the retry closes the same timer")
			state.closes[#state.closes]()
			helpers.assert_eq(token:is_settled(), true)
		end)
	end

	helpers.it("remembers a timer closed by a call that also answered an error", function()
		local module, state = fresh({ close = function(_, callback) callback(); return nil, "EPERM" end })
		local token = module.start(1000, nothing)
		helpers.assert_eq({ token:cancel(), token:is_settled() }, { false, true })
		local mark = #state.calls + 1
		helpers.assert_eq(token:cancel(), true)
		helpers.assert_eq(calls(state, mark), {}, "a freed handle is never closed twice")
	end)
end)

helpers.describe("managed HTTP deadline: notifications", function()
	helpers.it("expires once, tells its owner first, then retires the timer", function()
		local module, state = fresh()
		local told = {}
		module.start(1000, function()
			told[#told + 1] = #state.closes
			-- A tick delivered while the owner is being told is the same expiry.
			if #told < 3 then state.armed.fire() end
		end)
		state.armed.fire()
		helpers.assert_eq(told, { 0 }, "the owner is told once, before the close is asked")
		helpers.assert_eq(#state.closes, 1)
		helpers.assert_eq(#state.reports, 0)
	end)

	helpers.it("retires the timer of an owner that raises, and reports it", function()
		local module, state = fresh()
		local token = module.start(1000, function() error("owner") end)
		state.armed.fire()
		assert_one_report(state)
		helpers.assert_eq(#state.closes, 1)
		state.closes[1]()
		helpers.assert_eq(token:is_settled(), true)
	end)

	helpers.it("tells nothing after a cancellation", function()
		local module, state = fresh()
		local told = 0
		local token = module.start(1000, function() told = told + 1 end)
		token:cancel()
		state.armed.fire()
		helpers.assert_eq({ told, #state.closes }, { 0, 1 })
	end)

	helpers.it("tells each listener once, in order, past one that raises", function()
		local module, state = fresh()
		local token = module.start(1000, nothing)
		local heard = {}
		helpers.assert_eq(token:on_settled(function() heard[#heard + 1] = "first" end), true)
		helpers.assert_eq(token:on_settled(function() error("listener") end), true)
		helpers.assert_eq(token:on_settled(function()
			heard[#heard + 1] = token:is_settled() and "second, settled" or "second, early"
		end), true)
		token:cancel()
		helpers.assert_eq(heard, {}, "a scheduled close is not a retirement")
		state.closes[1]()
		helpers.assert_eq(heard, { "first", "second, settled" })
		assert_one_report(state)
	end)

	helpers.it("tells a listener once when a refused close completes beside its retry", function()
		local module, state = fresh()
		local heard = 0
		local token = module.start(1000, nothing)
		token:on_settled(function() heard = heard + 1 end)
		local close = state.uv.close
		state.uv.close = function(_, callback) state.closes[1] = callback; return nil, "EPERM" end
		helpers.assert_eq(token:cancel(), false)
		state.uv.close = close
		helpers.assert_eq(token:cancel(), true)
		state.closes[1](); state.closes[2]()
		helpers.assert_eq(heard, 1)
	end)

	helpers.it("tells a late listener at once, and refuses what cannot be called", function()
		local module, state = fresh()
		local token = module.start(1000, nothing)
		helpers.assert_eq(token:on_settled("listener"), false)
		helpers.assert_eq(token:on_settled(nil), false)
		token:cancel(); state.closes[1]()
		local heard = 0
		helpers.assert_eq(token:on_settled(function() heard = heard + 1 end), true)
		helpers.assert_eq(heard, 1)
		helpers.assert_eq(#state.reports, 0, "a refused listener is never called")
		helpers.assert_eq(token:on_settled(function() error("late") end), true)
		assert_one_report(state)
		helpers.assert_eq(token:on_settled(false), false)
	end)
end)

return helpers
