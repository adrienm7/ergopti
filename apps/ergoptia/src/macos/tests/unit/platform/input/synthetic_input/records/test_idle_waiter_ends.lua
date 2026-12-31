--- tests/unit/platform/input/synthetic_input/records/test_idle_waiter_ends.lua

--- ==============================================================================
--- MODULE: How A Wait For Idle Ends
--- DESCRIPTION:
--- A waiter accepted by the adapter is told when the last work ends, even when
--- every timer was stopped meanwhile, and none of several waiters stays in memory.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.synthetic_input_records_world")

local assert_eq = helpers.assert_eq

helpers.describe("synthetic input: a waiter whose timer was stopped by somebody else", function()
	helpers.it("is told all the same when the work ends", function()
		World.run(nil, function(synthetic, fixture)
			local calls = 0
			local tx = synthetic.begin("unit.work", "action")
			assert_eq(synthetic.when_idle(function() calls = calls + 1 end), true)
			assert_eq(require("core.events.timer_scheduler").cancelAll(), true)
			World.settle(fixture)
			assert_eq(calls, 0, "the work is not over")
			synthetic.seal(tx)
			World.settle(fixture)
			assert_eq(calls, 1)
			helpers.assert_not_nil(synthetic.acquire_admission_fence("pause"), "nothing is left to wait for")
		end)
	end)
end)

helpers.describe("synthetic input: a waiter while several works are under way", function()
	helpers.it("is told as soon as the last one ends, without waiting for its own timer", function()
		World.run(nil, function(synthetic, fixture)
			local calls = 0
			local first = synthetic.begin("unit.first", "action")
			local last = synthetic.begin("unit.last", "action")
			assert_eq(synthetic.when_idle(function() calls = calls + 1 end), true)
			synthetic.seal(first)
			-- Only one-shot timers fire here: the waiter's own recurring one never does.
			World.settle(fixture)
			assert_eq(calls, 0, "the last work is not over")
			synthetic.seal(last)
			World.settle(fixture)
			assert_eq(calls, 1)
		end)
	end)
end)

helpers.describe("synthetic input: several waiters served by their own timers", function()
	helpers.it("leave none of their callbacks in memory", function()
		World.run(nil, function(synthetic, fixture)
			local alive = setmetatable({}, { __mode = "k" })
			-- Deferred work ends without waking the waiters: their timers serve them.
			synthetic.defer_after_callback("unit", function() end)
			local calls = 0
			for _ = 1, 3 do
				local function served() calls = calls + 1 end
				alive[served] = true
				synthetic.when_idle(served)
			end
			World.settle(fixture)
			local due = {}
			for _, entry in ipairs(fixture.timers) do due[#due + 1] = entry end
			for _, entry in ipairs(due) do if not entry.stopped then entry.callback() end end
			assert_eq(calls, 3)
			due, fixture.timers = nil, {}
			collectgarbage()
			collectgarbage()
			assert_eq(next(alive), nil)
		end)
	end)
end)
