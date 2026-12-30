--- tests/unit/core/timing/test_owned_timer_settlement.lua

--- ==============================================================================
--- MODULE: Owned Timer Settlement
--- DESCRIPTION:
--- Drives the owned timer slots through the settlement orders a native timer
--- layer can produce and the shared contract does not: a timer that fires
--- before it stops, one stopped by somebody else, a scheduler that refuses or
--- raises at each of its three methods, a continuation that arms again, and a
--- slot whose record the owner replaced. Also pins every diagnostic, and the
--- record fields an owner's idle check reads (provisioning_idle of the macOS
--- Ollama dependency checker).
---
--- ROOT CAUSE ENCODED:
--- The shared contract asserts inside the scheduler double's after(), which
--- the slots run under xpcall: a failed assertion there was swallowed as one
--- more refused start. Results seen during an acquisition are recorded here
--- and asserted once arm() has returned.
--- ==============================================================================

local helpers = require("tests.helpers")
local Slots = require("core.timing.engine.owned_timer_slots")

--- A TimerScheduler double whose methods can refuse or raise, with counters.
--- @return table scheduler
local function new_scheduler()
	local s = { handles = {}, asked = {}, cancelled = {}, observed = 0, observers = {} }
	--- Proves one native timer stopped, without delivering it.
	function s.settle(handle)
		handle.timer = nil
		local observers = s.observers
		s.observers = {}
		for _, observer in ipairs(observers) do observer() end
	end
	function s.after(delay, deliver)
		local handle = { timer = "native", deliver = deliver }
		s.handles[#s.handles + 1] = handle
		s.asked[#s.asked + 1] = delay
		if s.during_after then s.during_after(handle) end
		return handle, s.start_answer == nil or s.start_answer
	end
	function s.cancel(handle)
		s.cancelled[#s.cancelled + 1] = handle
		if s.cancel_refused then return false end
		s.settle(handle)
		return true
	end
	function s.onSettled(handle, observer)
		s.observed = s.observed + 1
		if s.observer_refused then return false end
		if handle.timer == nil then observer() else s.observers[#s.observers + 1] = observer end
		return true
	end
	return s
end

--- One owner's slots over a fresh double, with every line it logs.
--- @return table timers
--- @return table scheduler
--- @return table lines
local function new_owner()
	local scheduler, lines = new_scheduler(), {}
	local function sink(level)
		return function(log, template, ...) lines[#lines + 1] = level .. " " .. log .. " " .. string.format(template, ...) end
	end
	local logger = { error = sink("error"), debug = sink("debug") }
	return Slots.new({ scheduler = scheduler, logger = logger, log = "tests.slots" }), scheduler, lines
end

--- A callback that counts its calls.
--- @return function callback
--- @return function count
local function counter()
	local calls = 0
	return function() calls = calls + 1 end, function() return calls end
end





-- ===============================
-- ===============================
-- ======= 1/ Construction =======
-- ===============================
-- ===============================

helpers.describe("owned timer slots, construction (owned-timer-slots)", function()
	helpers.it("names what is wrong with refused options", function()
		-- LuaJIT prefixes an assert's message with its position, Lua 5.4 does not
		local function refusal(options)
			return (tostring(helpers.assert_throws(function() Slots.new(options) end)):gsub("^[^\n]-%.lua:%d+: ", ""))
		end
		local function options(changes)
			local built = { scheduler = {}, logger = {}, log = "x" }
			for key, value in pairs(changes) do built[key] = value or nil end
			return built
		end
		local plain = "owned timers: options must be a plain table"
		helpers.assert_eq(refusal(nil), plain)
		helpers.assert_eq(refusal("options"), plain)
		helpers.assert_eq(refusal(setmetatable(options({}), {})), plain)
		helpers.assert_eq(refusal(options({ extra = 1 })), "owned timers: unknown option extra")
		helpers.assert_eq(refusal(options({ scheduler = false })), "owned timers: scheduler must be the TimerScheduler port")
		helpers.assert_eq(refusal(options({ logger = false })), "owned timers: logger must be the owner's logger")
		helpers.assert_eq(refusal(options({ log = false })), "owned timers: log must name the owner")
		helpers.assert_eq(refusal(options({ log = "" })), "owned timers: log must name the owner")
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Delivery =======
-- ===========================
-- ===========================

helpers.describe("owned timer slots, delivery (owned-timer-slots)", function()
	helpers.it("a timer that fires before it stops is delivered once, when it stops", function()
		local timers, scheduler, lines = new_owner()
		local callback, calls = counter()
		helpers.assert_eq(timers.arm("hide", 2.5, callback, "Hide"), true)
		helpers.assert_eq(scheduler.asked, { 2.5 })
		local handle = scheduler.handles[1]
		handle.deliver()
		handle.deliver()
		helpers.assert_eq(calls(), 0, "the native timer still runs")
		helpers.assert_not_nil(timers.slots.hide, "it stays owned")
		helpers.assert_eq(scheduler.observed, 1, "one settlement observer is enough")
		scheduler.settle(handle)
		helpers.assert_eq(calls(), 1)
		helpers.assert_nil(timers.slots.hide)
		handle.deliver()
		helpers.assert_eq(calls(), 1)
		helpers.assert_eq(lines, {}, "a normal delivery logs nothing")
	end)

	helpers.it("a timer stopped by somebody else is not delivered, and cancelling it frees the slot", function()
		local timers, scheduler = new_owner()
		local callback, calls = counter()
		timers.arm("hide", 1, callback, "Hide")
		local record = timers.slots.hide
		scheduler.settle(scheduler.handles[1])
		helpers.assert_eq(calls(), 0)
		helpers.assert_eq(timers.slots.hide, record, "the slot is held until its owner acts")
		helpers.assert_eq(timers.cancel("hide", "Hide"), true)
		helpers.assert_nil(timers.slots.hide)
		helpers.assert_eq(record.settled, true)
		helpers.assert_eq(#scheduler.cancelled, 0, "a stopped timer is not cancelled again")
	end)

	helpers.it("a record the owner replaced neither fires nor frees its successor", function()
		local timers, scheduler = new_owner()
		local callback, calls = counter()
		timers.arm("hide", 1, callback, "Hide")
		local successor = { settled = false }
		timers.slots.hide = successor
		scheduler.settle(scheduler.handles[1])
		scheduler.handles[1].deliver()
		helpers.assert_eq(calls(), 0)
		helpers.assert_true(timers.slots.hide == successor)
	end)

	helpers.it("a second arm is refused and logged while the first timer is owned", function()
		local timers, scheduler, lines = new_owner()
		local callback, calls = counter()
		timers.arm("hide", 1, callback, "First")
		helpers.assert_eq(timers.arm("hide", 1, function() end, "Second"), false)
		helpers.assert_eq(#scheduler.handles, 1)
		helpers.assert_eq(lines, {
			"error tests.slots Second timer acquisition refused while its predecessor remains owned.",
		})
		scheduler.settle(scheduler.handles[1])
		scheduler.handles[1].deliver()
		helpers.assert_eq(calls(), 1, "the first timer is untouched")
	end)
end)





-- ==============================
-- ==============================
-- ======= 3/ Acquisition =======
-- ==============================
-- ==============================

helpers.describe("owned timer slots, acquisition (owned-timer-slots)", function()
	helpers.it("a cancellation during the start is joined, not answered as settled", function()
		local timers, scheduler, lines = new_owner()
		local callback, calls = counter()
		local answer, acquiring, joined
		scheduler.during_after = function()
			acquiring = timers.slots.deadline.acquiring
			answer = timers.cancel("deadline", "Stop")
			joined = { timers.slots.deadline.cancel_requested, timers.slots.deadline.acquisition_valid }
		end
		helpers.assert_eq(timers.arm("deadline", 1, callback, "Deadline"), false)
		helpers.assert_eq(acquiring, true, "an idle check sees the start in progress")
		helpers.assert_eq(answer, false, "nothing is proven stopped yet")
		helpers.assert_eq(joined, { true, false }, "an idle check sees the cancellation")
		helpers.assert_eq(lines[1], "debug tests.slots Stop timer cancellation joined an in-flight acquisition.")
		helpers.assert_eq(#scheduler.cancelled, 1, "the timer that started anyway is cancelled")
		helpers.assert_nil(timers.slots.deadline)
		helpers.assert_eq(calls(), 0)
	end)

	helpers.it("a delivery during the start settles nothing before the start returns", function()
		local timers, scheduler = new_owner()
		local callback, calls = counter()
		local continued, continuations = counter()
		local early
		scheduler.cancel_refused = true
		scheduler.during_after = function(handle)
			timers.when_settled("deadline", continued)
			handle.deliver()
			early = continuations()
		end
		helpers.assert_eq(timers.arm("deadline", 1, callback, "Deadline"), false)
		helpers.assert_eq(early, 0)
		helpers.assert_eq(continuations(), 0)
		helpers.assert_not_nil(timers.slots.deadline, "the timer that will not stop stays owned")
		scheduler.settle(scheduler.handles[1])
		helpers.assert_eq(continuations(), 1)
		helpers.assert_nil(timers.slots.deadline)
		helpers.assert_eq(calls(), 0)
	end)

	helpers.it("a refused start that will not stop is debt until it does, and never fires", function()
		for _, refusal in ipairs({ "refuses", "raises" }) do
			local timers, scheduler = new_owner()
			local callback, calls = counter()
			scheduler.start_answer, scheduler.cancel_refused = false, true
			if refusal == "raises" then scheduler.cancel = function() error("modelled stop failure") end end
			helpers.assert_eq(timers.arm("initial", 0, callback, "Initial"), false)
			local record = timers.slots.initial
			helpers.assert_not_nil(record, "a cancel that " .. refusal .. " keeps the timer owned")
			helpers.assert_eq({ record.acquiring, record.cancel_requested, record.acquisition_valid }, { false, true, false },
				"an idle check sees the debt")
			scheduler.settle(scheduler.handles[1])
			helpers.assert_nil(timers.slots.initial)
			helpers.assert_eq(record.settled, true)
			scheduler.handles[1].deliver()
			helpers.assert_eq(calls(), 0)
		end
	end)
end)

helpers.describe("owned timer slots, failed starts (owned-timer-slots)", function()
	helpers.it("a refused start that fires while it will not stop never calls back", function()
		local timers, scheduler = new_owner()
		local callback, calls = counter()
		scheduler.start_answer, scheduler.cancel_refused = false, true
		timers.arm("initial", 0, callback, "Initial")
		scheduler.handles[1].deliver()
		scheduler.settle(scheduler.handles[1])
		helpers.assert_eq(calls(), 0)
		helpers.assert_nil(timers.slots.initial)
	end)

	helpers.it("a cancel that raises after stopping the timer still frees the slot", function()
		for _, delivered in ipairs({ true, false }) do
			local timers, scheduler = new_owner()
			local callback, calls = counter()
			if delivered then scheduler.during_after = function(handle) handle.deliver() end end
			scheduler.start_answer = false
			scheduler.cancel = function(handle)
				handle.timer = nil
				error("modelled failure after the stop")
			end
			helpers.assert_eq(timers.arm("initial", 0, callback, "Initial"), false)
			helpers.assert_nil(timers.slots.initial)
			helpers.assert_eq(scheduler.observed, 0, "a stopped timer needs no observer")
			helpers.assert_eq(calls(), 0)
		end
	end)

	helpers.it("a start that raises, answers no handle or answers a dead one is refused with its reason", function()
		local cases = {
			{ start = function() error("modelled start failure") end, reason = "modelled start failure" },
			-- A raised value is no handle, even when it looks like one
			{ start = function() error({ timer = "native" }) end, reason = "table" },
			{ start = function() return nil, true end, reason = "true" },
			{ start = function() return { timer = nil }, true end, reason = "true" },
		}
		for index, case in ipairs(cases) do
			local timers, scheduler, lines = new_owner()
			local callback, calls = counter()
			local continued, continuations = counter()
			scheduler.after = function()
				timers.when_settled("initial", continued)
				return case.start()
			end
			helpers.assert_eq(timers.arm("initial", 0, callback, "Initial"), false, "case " .. index)
			helpers.assert_nil(timers.slots.initial, "case " .. index)
			helpers.assert_eq({ calls(), continuations(), #scheduler.cancelled }, { 0, 1, 0 }, "case " .. index)
			helpers.assert_eq(#lines, 1)
			helpers.assert_contains(lines[1], "error tests.slots Initial timer acquisition refused: ")
			helpers.assert_contains(lines[1], case.reason, "case " .. index)
		end
	end)

	helpers.it("a start answered false is not logged as committed", function()
		local timers, scheduler, lines = new_owner()
		scheduler.start_answer = false
		timers.arm("initial", 0, function() end, "Initial")
		helpers.assert_eq(#lines, 1)
		helpers.assert_true(lines[1]:find("refused: true", 1, true) == nil, lines[1])
	end)
end)





-- =============================
-- =============================
-- ======= 4/ Settlement =======
-- =============================
-- =============================

helpers.describe("owned timer slots, settlement (owned-timer-slots)", function()
	helpers.it("a refused or raising observer is logged and asked again at the next delivery", function()
		for _, refusal in ipairs({ "refuses", "raises" }) do
			local timers, scheduler, lines = new_owner()
			local callback, calls = counter()
			local observe = scheduler.onSettled
			scheduler.observer_refused = true
			if refusal == "raises" then scheduler.onSettled = function() error("modelled observer failure") end end
			helpers.assert_eq(timers.arm("hide", 1, callback, "Hide"), true, "the timer itself is armed")
			helpers.assert_eq(#lines, 1)
			if refusal == "raises" then
				helpers.assert_contains(lines[1], "error tests.slots Hide timer settlement observer refused: ")
				helpers.assert_contains(lines[1], "modelled observer failure")
			else
				helpers.assert_eq(lines[1], "error tests.slots Hide timer settlement observer refused: false.")
			end
			scheduler.observer_refused, scheduler.onSettled = false, observe
			scheduler.handles[1].deliver()
			helpers.assert_eq(calls(), 0)
			scheduler.settle(scheduler.handles[1])
			helpers.assert_eq(calls(), 1, "a scheduler that " .. refusal .. " once does not lose the delivery")
			helpers.assert_eq(#lines, 1)
		end
	end)

	helpers.it("a cancel frees the slot by itself when no observer was registered", function()
		local timers, scheduler = new_owner()
		local callback, calls = counter()
		scheduler.observer_refused = true
		timers.arm("hide", 1, callback, "Hide")
		local record = timers.slots.hide
		helpers.assert_eq(timers.cancel("hide", "Hide"), true)
		helpers.assert_nil(timers.slots.hide)
		helpers.assert_eq(record.settled, true)
		scheduler.handles[1].deliver()
		helpers.assert_eq(calls(), 0, "a delivery already queued is inert")
	end)

	helpers.it("a refused cancel is logged with its reason and shows as debt", function()
		local timers, scheduler, lines = new_owner()
		timers.arm("hide", 1, function() end, "Hide")
		local record = timers.slots.hide
		helpers.assert_eq({ record.acquiring, record.cancel_requested, record.acquisition_valid }, { false, false, true },
			"an idle check sees a healthy timer")
		scheduler.cancel_refused = true
		helpers.assert_eq(timers.cancel("hide", "Hide"), false)
		helpers.assert_eq(lines, {
			"error tests.slots Hide timer cancellation refused; exact handle retained: false.",
		})
		helpers.assert_eq({ record.acquiring, record.cancel_requested, record.acquisition_valid }, { false, true, false })
		scheduler.cancel = function() error("modelled stop failure") end
		helpers.assert_eq(timers.cancel("hide", "Hide"), false)
		helpers.assert_contains(lines[2], "exact handle retained: ")
		helpers.assert_contains(lines[2], "modelled stop failure")
		helpers.assert_true(timers.slots.hide == record)
	end)
end)

helpers.describe("owned timer slots, continuations (owned-timer-slots)", function()
	helpers.it("a continuation that arms the same slot keeps its new timer", function()
		local timers, scheduler, lines = new_owner()
		local callback, calls = counter()
		timers.arm("deadline", 1, function() end, "Old")
		timers.when_settled("deadline", function() timers.arm("deadline", 2, callback, "New") end)
		helpers.assert_eq(timers.cancel("deadline", "Old"), true)
		helpers.assert_not_nil(timers.slots.deadline, "the cancel frees only the timer it cancelled")
		scheduler.settle(scheduler.handles[2])
		scheduler.handles[2].deliver()
		helpers.assert_eq(calls(), 1)
		helpers.assert_eq(lines, {}, "a continuation that succeeds logs nothing")
	end)

	helpers.it("a continuation that raises is logged with its error", function()
		local timers, scheduler, lines = new_owner()
		timers.arm("deadline", 1, function() end, "Deadline")
		timers.when_settled("deadline", function() error("modelled continuation failure") end)
		scheduler.handles[1].deliver()
		scheduler.settle(scheduler.handles[1])
		helpers.assert_eq(#lines, 1)
		helpers.assert_contains(lines[1], "error tests.slots Deadline timer settlement callback failed: ")
		helpers.assert_contains(lines[1], "modelled continuation failure")
	end)

	helpers.it("a cancel clears a slot that holds no record", function()
		local timers, scheduler = new_owner()
		timers.slots.hide = "marker"
		helpers.assert_eq(timers.cancel("hide", "Hide"), true)
		helpers.assert_nil(timers.slots.hide)
		helpers.assert_eq(#scheduler.cancelled, 0)
	end)
end)
