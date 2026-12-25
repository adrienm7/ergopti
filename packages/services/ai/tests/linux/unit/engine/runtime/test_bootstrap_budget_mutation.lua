--- tests/unit/ai/engine/runtime/test_bootstrap_budget_mutation.lua

--- ==============================================================================
--- MODULE: Bootstrap Budget Boundary Cases
--- DESCRIPTION:
--- Pins the numeric boundaries, refusal receipts, observer delivery and timer
--- retirement answers of the shared bootstrap budget with controlled ports.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "ai.engine.bootstrap.budget"
local previous = package.loaded[NAME]
local Budget = helpers.load_module(NAME)
package.loaded[NAME] = previous

local MAX_INTEGER = 9007199254740991





-- =============================
-- =============================
-- ======= 1/ Fake Timer =======
-- =============================
-- =============================

--- Builds a budget over a manual clock and a manual timer.
--- @param options table|nil duration, now, and timer behaviour overrides.
--- @return table world
local function world(options)
	options = options or {}
	local w = { now = options.now or 100, closed = false, cancels = 0, listeners = {} }
	local timer = { started = options.started }
	function timer:cancel()
		w.cancels = w.cancels + 1
		if w.on_cancel_call then return w.on_cancel_call() end
		return w.closed
	end
	function timer:is_settled()
		if w.settled_answer then return w.settled_answer() end
		return w.closed
	end
	function timer:on_settled(callback)
		if options.register then return options.register(callback) end
		w.listeners[#w.listeners + 1] = callback
		return true
	end
	w.timer = timer
	function w.close()
		w.closed = true
		for _, callback in ipairs(w.listeners) do callback() end
	end
	local ports = {
		now_ms = function()
			if w.on_now then w.on_now() end
			if w.clock_throws then error("clock refused") end
			return w.now
		end,
		after = function(duration, expire)
			w.duration, w.expire = duration, expire
			if options.after then return options.after(timer, expire) end
			return timer
		end,
	}
	w.owner, w.cap = Budget.new(options.duration or 50, ports)
	return w
end

--- Returns the error text of a refused construction.
--- @return string message
local function refusal(duration, ports)
	local ok, err = pcall(Budget.new, duration, ports)
	helpers.assert_eq(ok, false, "construction must be refused")
	return tostring(err)
end

local function refused_with(message, text)
	helpers.assert_true(message:find(text, 1, true) ~= nil, message)
end





-- ===============================
-- ===============================
-- ======= 2/ Construction =======
-- ===============================
-- ===============================

helpers.describe("bootstrap budget — construction boundaries", function()
	local function ports(now)
		local acquired = { count = 0 }
		return {
			now_ms = function() return now end,
			after = function()
				acquired.count = acquired.count + 1
				return { cancel = function() return true end, is_settled = function() return true end,
					on_settled = function() return true end }
			end,
		}, acquired
	end

	helpers.it("refuses every duration that is not a positive safe integer", function()
		for _, duration in ipairs({ 0, -1, 1.5, "5", false, MAX_INTEGER + 1, math.huge }) do
			local p, acquired = ports(0)
			refused_with(refusal(duration, p), "bootstrap budget ports are invalid")
			helpers.assert_eq(acquired.count, 0)
		end
	end)

	helpers.it("refuses a missing port table, clock or timer constructor", function()
		refused_with(refusal(5, nil), "bootstrap budget ports are invalid")
		refused_with(refusal(5, "ports"), "bootstrap budget ports are invalid")
		refused_with(refusal(5, { after = function() end }), "bootstrap budget ports are invalid")
		refused_with(refusal(5, { now_ms = function() return 0 end }), "bootstrap budget ports are invalid")
	end)

	helpers.it("accepts the shortest duration at clock zero", function()
		local p = ports(0)
		local _, cap = Budget.new(1, p)
		helpers.assert_eq(cap.remaining_ms(), 1)
		helpers.assert_eq(cap.deadline_ms(), 1)
		helpers.assert_true(cap.current())
		helpers.assert_nil(cap.reason())
	end)

	helpers.it("accepts a deadline of exactly the largest safe integer", function()
		local p = ports(0)
		local _, cap = Budget.new(MAX_INTEGER, p)
		helpers.assert_eq(cap.deadline_ms(), MAX_INTEGER)
		local q = ports(1)
		local _, other = Budget.new(MAX_INTEGER - 1, q)
		helpers.assert_eq(other.deadline_ms(), MAX_INTEGER)
	end)

	helpers.it("refuses a deadline one past the largest safe integer", function()
		local p, acquired = ports(1)
		refused_with(refusal(MAX_INTEGER, p), "bootstrap clock is invalid")
		helpers.assert_eq(acquired.count, 0)
	end)

	helpers.it("refuses a negative, fractional, textual or throwing start clock", function()
		for _, now in ipairs({ -1, 0.5, "0" }) do
			local p, acquired = ports(now)
			refused_with(refusal(5, p), "bootstrap clock is invalid")
			helpers.assert_eq(acquired.count, 0)
		end
		refused_with(refusal(5, { now_ms = function() error("no clock") end, after = function() end }),
			"bootstrap clock is invalid")
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Live Capability =======
-- ==================================
-- ==================================

helpers.describe("bootstrap budget — live capability", function()
	helpers.it("remembers the latest clock reading to refuse any step back", function()
		local w = world()
		w.now = 120
		helpers.assert_eq(w.cap.remaining_ms(), 30)
		helpers.assert_eq(w.cap.remaining_ms(), 30, "an unchanged clock is still valid")
		w.now = 119
		helpers.assert_nil(w.cap.remaining_ms())
		helpers.assert_eq(w.cap.reason(), "bootstrap_clock_invalid")
	end)

	helpers.it("refuses a first reading earlier than the construction clock", function()
		local w = world()
		w.now = 99
		helpers.assert_nil(w.cap.remaining_ms())
		helpers.assert_eq(w.cap.reason(), "bootstrap_clock_invalid")
	end)

	helpers.it("revokes on a fractional reading", function()
		local w = world()
		w.now = 100.5
		helpers.assert_nil(w.cap.remaining_ms())
		helpers.assert_eq(w.cap.reason(), "bootstrap_clock_invalid")
	end)

	helpers.it("revokes on a clock that starts throwing", function()
		local w = world()
		w.clock_throws = true
		helpers.assert_nil(w.cap.remaining_ms())
		helpers.assert_eq(w.cap.reason(), "bootstrap_clock_invalid")
		helpers.assert_eq(w.cap.current(), false)
	end)

	helpers.it("expires past the deadline with zero remaining, once", function()
		local w = world()
		w.now = 151
		helpers.assert_eq(w.cap.remaining_ms(), 0)
		helpers.assert_eq(w.cap.reason(), "bootstrap_timeout")
		helpers.assert_nil(w.cap.remaining_ms())
	end)

	helpers.it("hands the master duration to the timer and expires when it fires", function()
		local w = world({ duration = 75 })
		helpers.assert_eq(w.duration, 75)
		w.expire()
		helpers.assert_eq(w.cap.reason(), "bootstrap_timeout")
		helpers.assert_eq(w.cap.current(), false)
		helpers.assert_eq(w.cancels, 1)
	end)

	helpers.it("a clock read that cancels the budget yields no live permission", function()
		local w = world()
		w.on_now = function() w.owner:cancel("reentered") end
		helpers.assert_eq(w.cap.current(), false)
		local other = world()
		other.on_now = function() other.owner:cancel("reentered") end
		helpers.assert_nil(other.cap.deadline_ms())
	end)

	helpers.it("a clock read that completes the budget yields no live permission", function()
		local function completing()
			local w = world()
			w.closed = true
			helpers.assert_true(w.owner:retire())
			w.on_now = function() w.on_now = nil; helpers.assert_true(w.owner:finish()) end
			return w
		end
		helpers.assert_eq(completing().cap.current(), false)
		helpers.assert_nil(completing().cap.deadline_ms())
	end)

	helpers.it("is closed to writes and hides its metatable", function()
		local w = world()
		local ok, err = pcall(function() w.cap.current = nil; w.cap.extra = 1 end)
		helpers.assert_eq(ok, false)
		refused_with(tostring(err), "bootstrap capability is immutable")
		refused_with(tostring(err), "test_bootstrap_budget_mutation.lua")
		helpers.assert_eq(getmetatable(w.cap), false)
	end)
end)





-- ============================
-- ============================
-- ======= 4/ Observers =======
-- ============================
-- ============================

helpers.describe("bootstrap budget — observers", function()
	helpers.it("delivers the first cause once to every observer in order", function()
		local w = world()
		local seen = {}
		w.cap.on_cancel(function(cause) seen[#seen + 1] = "a:" .. cause end)
		w.cap.on_cancel(function(cause) seen[#seen + 1] = "b:" .. cause end)
		w.owner:cancel("first")
		w.owner:cancel("second")
		w.expire()
		helpers.assert_eq(table.concat(seen, ","), "a:first,b:first")
		helpers.assert_eq(w.cap.reason(), "first")
		helpers.assert_nil(w.owner.observer_error)
	end)

	helpers.it("accepts an observer while live and hands a late one the cause at once", function()
		local w = world()
		helpers.assert_eq(w.cap.on_cancel(function() end), true)
		w.owner:cancel("why")
		local seen
		helpers.assert_eq(w.cap.on_cancel(function(cause) seen = cause end), true)
		helpers.assert_eq(seen, "why")
	end)

	helpers.it("defaults a missing or non-text cause", function()
		local w = world()
		w.owner:cancel()
		helpers.assert_eq(w.cap.reason(), "bootstrap_cancelled")
		local other = world()
		other.owner:cancel(42)
		helpers.assert_eq(other.cap.reason(), "bootstrap_cancelled")
	end)

	helpers.it("refuses non-function observers", function()
		local w = world()
		helpers.assert_eq(w.cap.on_cancel(nil), false)
		helpers.assert_eq(w.cap.on_cancel("x"), false)
		helpers.assert_eq(w.owner:on_settled(nil), false)
		helpers.assert_eq(w.owner:on_settled({}), false)
		w.closed = true
		w.owner:cancel()
		helpers.assert_nil(w.owner.observer_error)
	end)

	helpers.it("queues a settlement observer until retirement, then answers at once", function()
		local w = world()
		local count = 0
		helpers.assert_eq(w.owner:on_settled(function() count = count + 1 end), true)
		w.closed = true
		helpers.assert_eq(count, 0, "a closed timer is not yet a retirement")
		helpers.assert_eq(w.owner:retire(), true)
		helpers.assert_eq(count, 1)
		helpers.assert_eq(w.owner:on_settled(function() count = count + 10 end), true)
		helpers.assert_eq(count, 11)
	end)

	helpers.it("records a throwing settlement observer without losing the others", function()
		local w = world()
		local reached = false
		w.owner:on_settled(function() error("observer") end)
		w.owner:on_settled(function() reached = true end)
		w.closed = true
		helpers.assert_eq(w.owner:retire(), true)
		helpers.assert_eq(reached, true)
		helpers.assert_eq(w.owner.observer_error, "bootstrap_observer_refused")
	end)
end)





-- =============================
-- =============================
-- ======= 5/ Retirement =======
-- =============================
-- =============================

helpers.describe("bootstrap budget — timer retirement", function()
	helpers.it("is unsettled until retirement even with an already closed timer", function()
		local w = world()
		w.closed = true
		helpers.assert_eq(w.owner:is_settled(), false)
		helpers.assert_eq(w.owner:finish(), false)
		helpers.assert_eq(w.owner:retire(), true)
		helpers.assert_eq(w.owner:is_settled(), true)
		helpers.assert_eq(w.owner:finish(), true)
		helpers.assert_nil(w.cap.reason())
		helpers.assert_nil(w.cap.remaining_ms())
	end)

	helpers.it("returns the retirement verdict from cancel", function()
		local w = world()
		w.closed = true
		helpers.assert_eq(w.owner:cancel(), true)
		local other = world()
		helpers.assert_eq(other.owner:cancel(), false)
		helpers.assert_eq(other.owner:retire(), false)
	end)

	helpers.it("requires an exact true from the timer for cancel and settlement", function()
		local w = world()
		w.on_cancel_call = function() return "yes" end
		w.settled_answer = function() return "yes" end
		helpers.assert_eq(w.owner:retire(), false)
		helpers.assert_eq(w.owner:is_settled(), false)
		helpers.assert_eq(w.owner.cleanup_error, "bootstrap_timer_cleanup_pending")
	end)

	helpers.it("treats a throwing cancel or settlement query as retained debt", function()
		local w = world()
		w.on_cancel_call = function() error("cancel") end
		helpers.assert_eq(w.owner:retire(), false)
		helpers.assert_eq(w.owner.cleanup_error, "bootstrap_timer_cleanup_pending")
		w.settled_answer = function() error("query") end
		helpers.assert_eq(w.owner:is_settled(), false)
		helpers.assert_eq(w.owner:retire(), false)
	end)

	helpers.it("keeps no cleanup error after an accepted cancel", function()
		local w = world()
		w.on_cancel_call = function() w.closed = true; return true end
		helpers.assert_eq(w.owner:retire(), true)
		helpers.assert_nil(w.owner.cleanup_error)
		local pending = world()
		pending.on_cancel_call = function() return true end
		helpers.assert_eq(pending.owner:retire(), false)
		helpers.assert_nil(pending.owner.cleanup_error)
	end)

	helpers.it("does not reenter the native cancel from inside itself", function()
		local w = world()
		local nested
		w.on_cancel_call = function()
			if w.cancels == 1 then nested = w.owner:retire() end
			return false
		end
		w.owner:retire()
		helpers.assert_eq(nested, false)
		helpers.assert_eq(w.cancels, 1)
		w.owner:retire()
		helpers.assert_eq(w.cancels, 2, "a later retirement cancels again")
	end)

	helpers.it("retires on the timer's own settlement signal", function()
		local w = world()
		local count = 0
		w.owner:on_settled(function() count = count + 1 end)
		w.owner:cancel()
		w.close()
		helpers.assert_eq(count, 1)
		helpers.assert_nil(w.owner.cleanup_error)
	end)
end)





-- ====================================
-- ====================================
-- ======= 6/ Timer Acquisition =======
-- ====================================
-- ====================================

helpers.describe("bootstrap budget — timer acquisition", function()
	local function unknown(after)
		local w = world({ after = after })
		helpers.assert_eq(w.cap.reason(), "bootstrap_timer_acquisition_unknown")
		helpers.assert_eq(w.owner.acquisition_error, "bootstrap_timer_acquisition_unknown")
		helpers.assert_eq(w.owner:is_settled(), false)
		helpers.assert_eq(w.owner:retire(), false)
		helpers.assert_eq(w.owner:finish(), false)
	end

	helpers.it("retains unknown debt for a non-table timer", function()
		unknown(function() return nil end)
		unknown(function() return "timer" end)
	end)

	helpers.it("retains unknown debt for a timer lacking any lifetime method", function()
		for _, missing in ipairs({ "cancel", "is_settled", "on_settled" }) do
			unknown(function()
				local timer = { cancel = function() return true end, is_settled = function() return true end,
					on_settled = function() return true end }
				timer[missing] = nil
				return timer
			end)
		end
	end)

	helpers.it("accepts a timer that reports it started", function()
		local w = world({ started = true })
		helpers.assert_true(w.cap.current())
		helpers.assert_eq(w.cancels, 0)
		helpers.assert_nil(w.owner.acquisition_error)
	end)

	helpers.it("cancels a refused timer exactly once, after acquisition", function()
		local w = world({ started = false })
		helpers.assert_eq(w.cap.reason(), "bootstrap_timer_start_refused")
		helpers.assert_eq(w.cancels, 1)
	end)

	helpers.it("cancels exactly once after a synchronous expiry", function()
		local w = world({ after = function(timer, expire) expire(); return timer end })
		helpers.assert_eq(w.cap.reason(), "bootstrap_timeout")
		helpers.assert_eq(w.cancels, 1)
	end)

	helpers.it("revokes when the timer observer registration answers no exact true or throws", function()
		for _, register in ipairs({ function() return 1 end, function() return nil end,
			function() error("registration") end }) do
			local w = world({ register = register })
			helpers.assert_eq(w.cap.reason(), "bootstrap_timer_observer_refused")
			helpers.assert_eq(w.owner.acquisition_error, "bootstrap_timer_observer_refused")
			helpers.assert_eq(w.cancels, 1)
		end
	end)
end)
