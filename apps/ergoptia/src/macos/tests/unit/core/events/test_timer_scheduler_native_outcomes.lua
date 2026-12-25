--- tests/unit/core/events/test_timer_scheduler_native_outcomes.lua

--- ==============================================================================
--- MODULE: Timer Scheduler Native Outcomes
--- DESCRIPTION:
--- Drives after() and every() through each answer a native timer can give while it
--- is constructed, started, delivered and stopped, and pins the handle, the log
--- line and the ownership each one leaves.
---
--- FEATURES & RATIONALE:
--- 1. Both methods share one contract but not one body: every case runs on both,
---    so neither can lose a guard the other keeps.
--- 2. The log line is asserted by the cause it carries, because a timer that
---    silently never fires is only ever diagnosed from it.
--- 3. Ownership is observed through the native timer and the garbage collector,
---    never through the scheduler's private registry.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.events.timer_scheduler"
local LOGGER = "core.logger.engine.logger"
local METHODS = { "after", "every" }

--- Builds one scripted native timer. `script` may hold start(object), stop(object)
--- and running(object); each replaces the healthy answer.
local function native_timer(script, delay, deliver)
	local object = { delay = delay, fire = deliver, active = false, stops = 0 }
	function object:start()
		self.active = true
		if script.start then return script.start(self) end
		return self
	end
	function object:stop()
		self.stops = self.stops + 1
		if script.stop then return script.stop(self) end
		self.active = false
		return self
	end
	function object:running()
		if script.running then return script.running(self) end
		return self.active
	end
	return object
end

--- Runs a case over a fresh scheduler and the native timers it creates.
--- @param callback function Receives (scheduler, script, natives, log).
local function with_scheduler(callback)
	helpers.with_stub_scope({ MODULE, LOGGER }, function()
		local script, natives, log = {}, {}, {}
		local logger = helpers.make_logger_stub()
		logger.error = function(module, message, ...)
			log[#log + 1] = module .. ": " .. string.format(message, ...)
		end
		package.loaded[LOGGER] = logger
		_G.hs = { timer = { new = function(delay, deliver)
			if script.new then return script.new(delay, deliver) end
			local object = native_timer(script, delay, deliver)
			natives[#natives + 1] = object
			return object
		end } }
		callback(require(MODULE), script, natives, log)
	end)
end

local function assert_log(log, ...)
	local expected = { ... }
	helpers.assert_eq(#log, #expected, table.concat(log, "\n"))
	for index, fragment in ipairs(expected) do
		helpers.assert_contains(log[index], MODULE .. ": ")
		helpers.assert_contains(log[index], fragment)
	end
end

--- Asserts a handle that owns nothing and never will.
local function assert_settled(handle)
	helpers.assert_eq(handle.fired, true)
	helpers.assert_eq(handle.committed, false)
	helpers.assert_nil(handle.timer)
end

--- A real userdata, as every hs.timer is, exposing only the given methods.
local function userdata_timer(methods)
	-- Any closed file handle will do; this very file is always there to open.
	local object = assert(io.open(debug.getinfo(1, "S").source:sub(2), "rb"))
	object:close()
	return debug.setmetatable(object, { __index = methods })
end

for _, method in ipairs(METHODS) do
	helpers.describe("timer scheduler " .. method .. "(): refused before native work", function()
		helpers.it("creates no timer without a callback or an admissible delay", function()
			with_scheduler(function(scheduler, _, natives, log)
				for _, arguments in ipairs({ { 1, "work" }, { 0 / 0, function() end }, { "1", function() end } }) do
					local handle, committed = scheduler[method](arguments[1], arguments[2])
					helpers.assert_eq(committed, false)
					assert_settled(handle)
				end
				helpers.assert_eq(#natives, 0)
				assert_log(log, method .. "(): callback must be a function", method .. "(): delay ", method .. "(): delay 1 s")
			end)
		end)

		for _, case in ipairs({
			{ "returns nothing", function() return nil end, "failed — returned no handle" },
			{ "returns false", function() return false end, "failed — returned no handle" },
			{ "raises", function() error("no run loop") end, "no run loop" },
		}) do
			helpers.it("settles at once when the constructor " .. case[1], function()
				with_scheduler(function(scheduler, script, _, log)
					script.new = case[2]
					local handle, committed = scheduler[method](1, function() end)
					helpers.assert_eq(committed, false)
					assert_settled(handle)
					helpers.assert_eq(scheduler.activeCount(), 0)
					assert_log(log, case[3])
					helpers.assert_contains(log[1], method .. "(): hs.timer.new")
				end)
			end)
		end
	end)

	helpers.describe("timer scheduler " .. method .. "(): refused activation", function()
		for _, case in ipairs({
			{ "raises after activating", { start = function() error("start interrupted") end }, "start interrupted" },
			{ "returns nil after activating", { start = function() return nil end }, "failed — returned false" },
			{ "leaves the timer stopped", { start = function(object) object.active = false; return object end },
				"failed — running() returned false" },
			{ "delivers before it returns", { start = function(object) object.fire(); return object end },
				"failed — callback delivered before commit" },
		}) do
			helpers.it("stops the exact timer when start " .. case[1], function()
				with_scheduler(function(scheduler, script, natives, log)
					for name, answer in pairs(case[2]) do script[name] = answer end
					local calls = 0
					local handle, committed = scheduler[method](1, function() calls = calls + 1 end)
					helpers.assert_eq(committed, false)
					assert_settled(handle)
					helpers.assert_eq(natives[1].stops, 1)
					helpers.assert_eq(natives[1].active, false)
					natives[1].fire()
					helpers.assert_eq(calls, 0)
					assert_log(log, case[3])
					helpers.assert_contains(log[1], method .. "(): native timer start")
				end)
			end)
		end

		helpers.it("says which method a candidate without start lacks", function()
			with_scheduler(function(scheduler, script, _, log)
				script.new = function() return { stop = function() return true end } end
				local handle, committed = scheduler[method](1, function() end)
				helpers.assert_eq(committed, false)
				assert_settled(handle)
				assert_log(log, "timer candidate has no start method")
			end)
		end)
	end)

	helpers.describe("timer scheduler " .. method .. "(): unproven running state", function()
		for _, case in ipairs({
			{ "raises", function() error("probe broken") end, "probe broken" },
			-- A raised true is not the running state it reads like.
			{ "raises the expected state", function(object) error(object.active) end, "failed — true" },
			{ "answers something else", function() return "yes" end, "failed — yes" },
		}) do
			helpers.it("keeps the timer as cleanup debt while its running state " .. case[1], function()
				with_scheduler(function(scheduler, script, natives, log)
					script.running = case[2]
					local handle, committed = scheduler[method](1, function() end)
					helpers.assert_eq(committed, false)
					helpers.assert_eq(rawequal(handle.timer, natives[1]), true)
					helpers.assert_eq(scheduler.activeCount(), 1)
					helpers.assert_contains(log[#log], case[3])
					script.running = nil
					helpers.assert_eq(scheduler.retryCleanup(), true)
					assert_settled(handle)
				end)
			end)
		end

		helpers.it("fails closed on a native timer whose running state cannot be read", function()
			with_scheduler(function(scheduler, script, _, log)
				local methods = { start = function() return true end, stop = function() return true end }
				local object = userdata_timer(methods)
				script.new = function() return object end
				local handle, committed = scheduler[method](1, function() end)
				helpers.assert_eq(committed, false)
				helpers.assert_eq(rawequal(handle.timer, object), true)
				assert_log(log, "cancel(): native timer stop failed; retained for retry — running method unavailable",
					method .. "(): native timer start failed — running method unavailable")
				methods.running = function() return false end
				helpers.assert_eq(scheduler.cancel(handle), true)

				local unreadable = userdata_timer(nil)
				debug.setmetatable(unreadable, { __index = function(_, key)
					if key == "running" then error("userdata was collected") end
					return methods[key]
				end })
				script.new = function() return unreadable end
				local _, second = scheduler[method](1, function() end)
				helpers.assert_eq(second, false)
				helpers.assert_contains(log[4], "userdata was collected")
			end)
		end)

		helpers.it("accepts a narrow test double that exposes no running state", function()
			with_scheduler(function(scheduler, script, _, log)
				script.new = function() return { start = function() return true end, stop = function() return true end } end
				local handle, committed = scheduler[method](1, function() end)
				helpers.assert_eq(committed, true)
				helpers.assert_eq(scheduler.cancel(handle), true)
				assert_log(log)
			end)
		end)
	end)

	helpers.describe("timer scheduler " .. method .. "(): delivery and ownership", function()
		helpers.it("logs a raising callback under its own name, and a healthy one not at all", function()
			with_scheduler(function(scheduler, _, natives, log)
				scheduler[method](1, function() end)
				natives[1].fire()
				assert_log(log)
				scheduler[method](1, function() error("work failed") end)
				natives[2].fire()
				assert_log(log, method .. "() callback raised: ")
				helpers.assert_contains(log[1], "work failed")
			end)
		end)

		helpers.it("uses a late native delivery to retry a refused cancellation", function()
			with_scheduler(function(scheduler, script, natives)
				local calls = 0
				local handle = scheduler[method](1, function() calls = calls + 1 end)
				script.stop = function() return false end
				helpers.assert_eq(scheduler.cancel(handle), false)
				helpers.assert_eq(handle.committed, false)
				helpers.assert_eq(handle.fired, false)
				script.stop = nil
				natives[1].fire()
				helpers.assert_eq(calls, 0)
				assert_settled(handle)
				helpers.assert_eq(natives[1].active, false)
			end)
		end)

		helpers.it("retries older cleanup debt, and only debt, before a new timer", function()
			with_scheduler(function(scheduler, script, natives)
				local live = scheduler.every(1, function() end)
				local debt = scheduler[method](1, function() end)
				script.stop = function() return false end
				scheduler.cancel(debt)
				helpers.assert_eq(scheduler.retryCleanup(), false)
				script.stop = nil
				local _, committed = scheduler[method](1, function() end)
				helpers.assert_eq(committed, true)
				assert_settled(debt)
				helpers.assert_eq(live.committed, true)
				helpers.assert_eq(natives[1].stops, 0)
				helpers.assert_eq(scheduler.retryCleanup(), true)
			end)
		end)
	end)

	helpers.describe("timer scheduler " .. method .. "(): reentrancy and release", function()
		helpers.it("refuses, and says why, a timer cancelled while it starts", function()
			with_scheduler(function(scheduler, script, _, log)
				script.start = function(object)
					helpers.assert_eq(scheduler.cancelAll(), true)
					object.fire()
					return object
				end
				local handle, committed = scheduler[method](1, function() error("never delivered") end)
				helpers.assert_eq(committed, false)
				assert_settled(handle)
				helpers.assert_eq(#log, 1)
				-- A cancelled one-shot is over: only the stopped state is left to report.
				local cause = method == "after" and "running() returned false" or "callback delivered before commit"
				helpers.assert_contains(log[1], method .. "(): native timer start failed — " .. cause)
			end)
		end)

		helpers.it("keeps neither the handle nor its continuation once settled", function()
			with_scheduler(function(scheduler, _, natives)
				local kept = setmetatable({}, { __mode = "k" })
				local handle = scheduler[method](1, function() end)
				do
					local continuation = function() return kept end
					kept[continuation] = true
					helpers.assert_eq(scheduler.onSettled(handle, continuation), true)
				end
				helpers.assert_eq(scheduler.cancel(handle), true)
				collectgarbage("collect")
				helpers.assert_nil(next(kept), "a kept handle must not keep a delivered continuation")
				kept[handle] = true
				handle, natives[1] = nil, nil
				collectgarbage("collect")
				helpers.assert_nil(next(kept), "a settled handle must leave the registry")
			end)
		end)
	end)
end

helpers.describe("timer scheduler: one-shot and repeating differences", function()
	helpers.it("passes a one-shot delay unchanged and raises a repeat to one millisecond", function()
		with_scheduler(function(scheduler, _, natives)
			scheduler.after(0, function() end)
			for _, interval in ipairs({ -1, 0, 0.001, 0.002, 3 }) do scheduler.every(interval, function() end) end
			local delays = {}
			for index, object in ipairs(natives) do delays[index] = object.delay end
			helpers.assert_eq(delays, { 0, 0.001, 0.001, 0.001, 0.002, 3 })
		end)
	end)

	helpers.it("marks a one-shot fired before its callback, even when its stop is refused", function()
		with_scheduler(function(scheduler, script, natives)
			script.stop = function() return false end
			local handle, seen
			handle = scheduler.after(1, function() seen = { handle.fired, handle.committed } end)
			natives[1].fire()
			helpers.assert_eq(seen, { true, false })
			helpers.assert_eq(handle.fired, true)
			helpers.assert_eq(rawequal(handle.timer, natives[1]), true)
		end)
	end)
end)

helpers.describe("timer scheduler: cancellation and settlement", function()
	for _, case in ipairs({
		{ "raises", { stop = function() error("stop interrupted") end }, "stop interrupted" },
		{ "is refused", { stop = function() return false end }, "retry — returned false" },
		{ "leaves the timer running", { stop = function(object) return object end }, "retry — running() returned true" },
	}) do
		helpers.it("says why a stop " .. case[1], function()
			with_scheduler(function(scheduler, script, natives, log)
				local handle = scheduler.after(1, function() end)
				for name, answer in pairs(case[2]) do script[name] = answer end
				helpers.assert_eq(scheduler.cancel(handle), false)
				assert_log(log, case[3])
				helpers.assert_eq(scheduler.cancelAll(), false)
				helpers.assert_eq(natives[1].stops, 2)
			end)
		end)
	end

	helpers.it("runs each continuation once, in order, only when the stop is proven", function()
		with_scheduler(function(scheduler, script)
			local order = {}
			local function note(name) return function() order[#order + 1] = name end end
			local handle = scheduler.every(1, function() end)
			helpers.assert_eq(scheduler.onSettled(handle, note("first")), true)
			helpers.assert_eq(scheduler.onSettled(handle, note("second")), true)
			script.stop = function() return false end
			scheduler.cancel(handle)
			helpers.assert_eq(order, {})
			script.stop = nil
			scheduler.cancel(handle)
			helpers.assert_eq(order, { "first", "second" })
			helpers.assert_eq(scheduler.onSettled(handle, note("late")), true)
			helpers.assert_eq(order, { "first", "second", "late" })
			scheduler.cancel(handle)
			helpers.assert_eq(#order, 3)
		end)
	end)

	helpers.it("names onSettled for a continuation that raises, waiting or late", function()
		with_scheduler(function(scheduler, _, _, log)
			local function fail() error("continuation failed") end
			local handle = scheduler.after(1, function() end)
			scheduler.onSettled(handle, fail)
			scheduler.cancel(handle)
			scheduler.onSettled(handle, fail)
			assert_log(log, "onSettled() callback raised: ", "onSettled() callback raised: ")
		end)
	end)

	helpers.it("registers nothing without a handle and a function", function()
		with_scheduler(function(scheduler)
			local ran = false
			local handle = scheduler.after(1, function() end)
			helpers.assert_eq(scheduler.onSettled(nil, function() ran = true end), false)
			helpers.assert_eq(scheduler.onSettled("handle", function() ran = true end), false)
			helpers.assert_eq(scheduler.onSettled(handle, "work"), false)
			helpers.assert_eq(scheduler.onSettled({}, nil), false)
			helpers.assert_eq(ran, false)
			helpers.assert_eq(scheduler.cancel(handle), true)
		end)
	end)

	helpers.it("settles a handle built around a native timer elsewhere", function()
		with_scheduler(function(scheduler)
			local ran = 0
			local native = native_timer({}, 1, function() end)
			native:start()
			local handle = { timer = native }
			helpers.assert_eq(scheduler.onSettled(handle, function() ran = ran + 1 end), true)
			helpers.assert_eq(ran, 0)
			helpers.assert_eq(scheduler.cancel(handle), true)
			helpers.assert_eq(ran, 1)
			assert_settled(handle)
			helpers.assert_eq(native.active, false)
		end)
	end)
end)

helpers.describe("timer scheduler: exact ownership", function()
	for _, method in ipairs(METHODS) do
		helpers.it("releases a failed " .. method .. "() activation on its next native delivery", function()
			with_scheduler(function(scheduler, script, natives)
				local calls = 0
				script.start = function() error("start interrupted") end
				script.stop = function() return false end
				local handle, committed = scheduler[method](1, function() calls = calls + 1 end)
				helpers.assert_eq(committed, false)
				helpers.assert_eq(natives[1].active, true, "the refused rollback left the timer running")
				script.stop = nil
				natives[1].fire()
				assert_settled(handle)
				helpers.assert_eq(natives[1].active, false)
				helpers.assert_eq(calls, 0)
			end)
		end)

		helpers.it("cancels every live " .. method .. "() timer, not only the last", function()
			with_scheduler(function(scheduler, _, natives)
				for _ = 1, 3 do scheduler[method](1, function() end) end
				helpers.assert_eq(scheduler.activeCount(), 3)
				helpers.assert_eq(scheduler.cancelAll(), true)
				for _, native in ipairs(natives) do helpers.assert_eq(native.stops, 1) end
				helpers.assert_eq(scheduler.activeCount(), 0)
			end)
		end)
	end

	helpers.it("stops a one-shot when it fires, and has nothing left to cancel", function()
		with_scheduler(function(scheduler, _, natives)
			local handle = scheduler.after(1, function() end)
			natives[1].fire()
			helpers.assert_eq(natives[1].stops, 1)
			helpers.assert_eq(natives[1].active, false)
			assert_settled(handle)
			helpers.assert_eq(scheduler.cancel(handle), true)
			helpers.assert_eq(scheduler.cancel(nil), true)
			helpers.assert_eq(natives[1].stops, 1)
		end)
	end)

	helpers.it("retries a fired one-shot's refused stop on the next delivery, without its callback", function()
		with_scheduler(function(scheduler, script, natives)
			local calls = 0
			script.stop = function() return false end
			local handle = scheduler.after(1, function() calls = calls + 1 end)
			natives[1].fire()
			script.stop = nil
			natives[1].fire()
			assert_settled(handle)
			helpers.assert_eq(natives[1].active, false)
			natives[1].fire()
			helpers.assert_eq(calls, 1)
			helpers.assert_eq(natives[1].stops, 2)
		end)
	end)

	for name, answer in pairs({ raises = function() error("stop interrupted") end, ["returns false"] = function() return false end }) do
		helpers.it("does not trust an inactive timer whose stop " .. name, function()
			with_scheduler(function(scheduler, script, natives)
				local handle = scheduler.after(1, function() end)
				script.stop = function(object) object.active = false; return answer() end
				helpers.assert_eq(scheduler.cancel(handle), false)
				helpers.assert_eq(rawequal(handle.timer, natives[1]), true)
			end)
		end)
	end
end)

return true
