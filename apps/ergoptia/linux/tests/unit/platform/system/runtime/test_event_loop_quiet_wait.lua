--- tests/unit/platform/system/runtime/test_event_loop_quiet_wait.lua

--- ==============================================================================
--- MODULE: Event Loop Quiet Wait Tests
--- DESCRIPTION:
--- The idle tick slept 8 ms whatever happened, so an untouched machine woke 125
--- times a second. It now sleeps longer once no input has come for a while.
--- These cases run the real loop over a controlled clock and read the waits it
--- asks for: when they grow, what shortens them again, and that no timer or
--- deferred callback the loop knows is slept past.
--- ==============================================================================

local helpers = require("tests.helpers")
local luv = require("luv")

--- Records the waits the loop asks for over a controlled clock: each wait
--- that times out advances it by its own length.
--- @param options table { waits = count, before? = fun(loop), answer? = fun(call), run? = table }
--- @return table asked The waits in milliseconds, in order.
local function asked_waits(options)
	local Monotonic = require("core.logger.engine.monotonic")
	local native_now, now = Monotonic.now_ms, 1000
	local asked = {}
	local ok, failure = pcall(function()
		-- An earlier file may have left a scheduler over its own double of luv.
		helpers.load_module("core.events.timer_scheduler")
		local loop = helpers.load_module("core.events.loop")
		if options.before then options.before(loop) end
		Monotonic.now_ms = function() return now end
		local run_options = { idleWait = function(timeout_ms)
			asked[#asked + 1] = timeout_ms
			now = now + timeout_ms
			if #asked >= options.waits then loop.stop() end
			if options.answer then return options.answer(#asked) end
			return false
		end, onIdle = function() end }
		for key, value in pairs(options.run or {}) do run_options[key] = value end
		loop.run(run_options)
	end)
	Monotonic.now_ms = native_now
	if not ok then error(failure, 0) end
	return asked
end
local Timings = require("core.timing.engine.timings")
local QUIET_AFTER_MS, QUIET_WAIT_MS = Timings.ms("adapters", "idle_quiet_after_ms"), Timings.ms("adapters", "idle_quiet_wait_ms")
-- The short waits that fill the quiet delay.
local SHORT_WAITS = QUIET_AFTER_MS / 8

helpers.describe("event loop quiet wait", function()
	helpers.it("(idle-quiet-wait) sleeps long only once nothing has happened for the quiet delay", function()
		local asked = asked_waits({ waits = SHORT_WAITS + 4 })
		for index = 1, SHORT_WAITS do helpers.assert_eq(asked[index], 8, "wait " .. index .. " keeps the short cadence") end
		helpers.assert_eq(asked[SHORT_WAITS + 1], QUIET_WAIT_MS)
		helpers.assert_eq(asked[SHORT_WAITS + 4], QUIET_WAIT_MS)
	end)

	helpers.it("(idle-quiet-wait) goes back to the short cadence on input, not on a background completion", function()
		local asked = asked_waits({ waits = SHORT_WAITS + 3, answer = function(call) return call == SHORT_WAITS + 1, true end })
		helpers.assert_eq(asked[SHORT_WAITS + 1], QUIET_WAIT_MS)
		helpers.assert_eq(asked[SHORT_WAITS + 2], 8, "a key ends the quiet")
		asked = asked_waits({ waits = SHORT_WAITS + 3, answer = function(call) return call == SHORT_WAITS + 1 end })
		helpers.assert_eq(asked[SHORT_WAITS + 2], 8, "a wait that cannot say what woke it counts as input")
		asked = asked_waits({ waits = SHORT_WAITS + 3, answer = function(call) return call % 100 == 0 or call > SHORT_WAITS, false end })
		helpers.assert_eq(asked[SHORT_WAITS + 2], QUIET_WAIT_MS, "a child's exit or a socket does not keep an idle machine awake")
	end)

	helpers.it("(preview-draw-late) a short wait ends when a one-shot is due, a repeating timer keeps the cadence", function()
		local function first_wait(schedule)
			local handle
			local asked = asked_waits({ waits = 1, before = function()
				luv.update_time()
				handle = schedule(require("core.events.timer_scheduler"))
			end })
			require("core.events.timer_scheduler").cancel(handle)
			luv.run("nowait")
			return asked[1]
		end
		local once = first_wait(function(Scheduler) return Scheduler.after(0.004, function() end) end)
		helpers.assert_true(once <= 4, "a preview due in 4 ms waited " .. tostring(once))
		helpers.assert_eq(first_wait(function(Scheduler) return Scheduler.every(0.004, function() end) end), 8)
		helpers.assert_eq(first_wait(function(Scheduler) return Scheduler.after(5, function() end) end), 8)
		local cancelled = first_wait(function(Scheduler)
			local handle = Scheduler.after(0.004, function() end)
			Scheduler.cancel(handle)
			return handle
		end)
		helpers.assert_eq(cancelled, 8, "a cancelled one-shot shortens nothing")
	end)

	helpers.it("(idle-quiet-wait) never sleeps past a libuv timer or a deferred callback", function()
		local timer = luv.new_timer()
		local asked = asked_waits({ waits = SHORT_WAITS + 1, before = function()
			luv.update_time()
			luv.timer_start(timer, 100, 0, function() end)
		end })
		luv.close(timer)
		local long = asked[SHORT_WAITS + 1]
		helpers.assert_true(long > 8 and long <= 100, "the wait ends when the timer is due, asked " .. tostring(long))
		asked = asked_waits({ waits = SHORT_WAITS + 1, before = function(loop)
			require("core.logger.engine.monotonic").now_ms = function() return 1000 end
			loop.defer(function() end, QUIET_AFTER_MS + 40)
		end })
		helpers.assert_eq(asked[SHORT_WAITS + 1], 40, "the wait ends when the deferred callback is due")
	end)

	helpers.it("(idle-quiet-wait) keeps the short cadence for work only its ticks do", function()
		local asked = asked_waits({ waits = SHORT_WAITS + 2, run = { onIdle = function() return true end } })
		helpers.assert_eq(asked[SHORT_WAITS + 2], 8, "an idle callback that answers true draws on the cadence")
		asked = asked_waits({ waits = SHORT_WAITS + 2, before = function(loop) loop.add_idle_handler(function() end) end })
		helpers.assert_eq(asked[SHORT_WAITS + 2], 8, "a handler that says nothing keeps the cadence it was written for")
		asked = asked_waits({ waits = SHORT_WAITS + 2, before = function(loop) loop.add_idle_handler(function() return false end) end })
		helpers.assert_eq(asked[SHORT_WAITS + 2], QUIET_WAIT_MS, "a handler with nothing to do lets the loop sleep")
	end)
end)

helpers.describe("event loop quiet wait: older luv", function()
	helpers.it("(idle-quiet-wait) keeps its length on a luv that cannot tell when a timer is due", function()
		local SCHEDULER, native = "core.events.timer_scheduler", package.loaded.luv
		package.loaded.luv = setmetatable({ timer_get_due_in = false }, { __index = luv })
		local ok, failure = pcall(function()
			local scheduler = helpers.load_module(SCHEDULER)
			local handle = scheduler.after(0.002, function() end)
			local asked = scheduler.next_after_ms(8)
			scheduler.cancel(handle)
			helpers.assert_eq(asked, 8)
		end)
		package.loaded.luv = native
		helpers.load_module(SCHEDULER)
		if not ok then error(failure, 0) end
	end)
end)
