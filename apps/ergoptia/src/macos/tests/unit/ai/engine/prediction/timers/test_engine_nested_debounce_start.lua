--- tests/unit/ai/engine/prediction/timers/test_engine_nested_debounce_start.lua

--- ==============================================================================
--- MODULE: Debounce Started While The Previous One Stops
--- DESCRIPTION:
--- Stopping a native timer can let another event in, and that event may start
--- the debounce itself. The newest timer is then the one that must ask.
---
--- ROOT CAUSE ENCODED:
--- The start that lost the race withdrew the plan's current token, which was by
--- then the newer timer's: that timer fired, was told it was superseded and the
--- user never got the prediction.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.prediction_engine_runtime_fixture")

--- Counts the checks the timers run.
local function count_checks(world)
	local checks = { count = 0 }
	world.engine.perform_check = function() checks.count = checks.count + 1 end
	return checks
end

helpers.describe("prediction engine: a debounce started while the previous one stops", function()
	helpers.it("asks once, from the newer timer", function()
		World.run({}, function(world)
			local checks = count_checks(world)
			world.engine.start_timer(0.1)
			local nested
			world.on_running = function() nested = world.engine.start_timer(0.2) end
			helpers.assert_eq(world.engine.start_timer(0.3), false, "the start that lost is refused")
			helpers.assert_eq(nested, true)
			helpers.assert_eq(#world.timers, 2)
			helpers.assert_eq({ world.timers[2].live, world.timers[2].delay }, { true, 0.2 })
			world.timers[2].fire()
			helpers.assert_eq(checks.count, 1)
		end)
	end)

	helpers.it("leaves nothing pending when the previous one cannot stop", function()
		World.run({}, function(world)
			local checks = count_checks(world)
			world.engine.start_timer(0.1)
			world.stop_refused = true
			helpers.assert_eq(world.engine.start_timer(0.3), false)
			world.timers[1].fire()
			helpers.assert_eq(checks.count, 0)
			world.stop_refused = false
			helpers.assert_eq(world.engine.start_timer(0.2), true)
			world.timers[#world.timers].fire()
			helpers.assert_eq(checks.count, 1)
		end)
	end)
end)
