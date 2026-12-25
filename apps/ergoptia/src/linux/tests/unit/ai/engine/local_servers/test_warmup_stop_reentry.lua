--- tests/unit/ai/engine/local_servers/test_warmup_stop_reentry.lua

--- ==============================================================================
--- MODULE: Warmup Stop Re-entrancy
--- DESCRIPTION:
--- A request whose cancellation schedules again arms a new timer, which stop()
--- and shutdown() must retire before reporting that nothing is left.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.warmup_world")

local run, begin = World.run, World.begin

--- Builds requests whose first cancellation asks for a new warmup.
local function rescheduling(Warmup, world)
	local scheduled = false
	world.build = function()
		local operation = world.operation(true)
		function operation:cancel()
			self.closed = true
			if not scheduled then
				scheduled = true
				Warmup.schedule("observer")
			end
			return true
		end
		return operation
	end
end

--- How many armed timers were never cancelled.
local function live_timers(world)
	local count = 0
	for _, timer in ipairs(world.armed) do
		if not timer.cancelled and timer ~= world.armed[1] then count = count + 1 end
	end
	return count
end

helpers.describe("Warmup stop re-entrancy", function()
	helpers.it("warmup-stop: the timer armed by the cancellation is disarmed too", function()
		run(function(Warmup, world)
			rescheduling(Warmup, world)
			begin(Warmup, world)
			helpers.assert_eq(Warmup.stop(), true)
			helpers.assert_eq(live_timers(world), 0)
			helpers.assert_eq(Warmup.pending(), false)
		end)
	end)

	helpers.it("warmup-stop: a timer that refuses to be disarmed is not reported retired", function()
		run(function(Warmup, world)
			rescheduling(Warmup, world)
			begin(Warmup, world)
			world.refuse_cancel = true
			helpers.assert_eq(Warmup.shutdown(), false)
			helpers.assert_eq(Warmup.pending(), true)
			world.refuse_cancel = false
			helpers.assert_eq(Warmup.shutdown(), true)
		end)
	end)
end)
