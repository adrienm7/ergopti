--- tests/unit/ai/engine/prediction/timers/test_engine_refused_debounce_change.lua

--- ==============================================================================
--- MODULE: Refused Debounce Change
--- DESCRIPTION:
--- A debounce change is refused when the timer already waiting cannot stop.
---
--- ROOT CAUSE ENCODED:
--- The new value was stored before the stop, so a change reported as refused
--- was in force: the menu kept the old delay and the engine waited the new one.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.prediction_engine_runtime_fixture")

helpers.describe("prediction engine: a refused debounce change", function()
	helpers.it("leaves the previous delay in force", function()
		World.run({ defaults = { llm_debounce = 0.3 } }, function(world)
			world.engine.start_timer(0.1)
			world.stop_refused = true
			helpers.assert_eq(world.engine.set_llm_debounce(0.6), false)
			helpers.assert_eq(world.setting("llm_debounce"), 0.3)
			world.stop_refused = false
			helpers.assert_eq(world.engine.start_timer_word_end(), true)
			helpers.assert_eq(world.timers[#world.timers].delay, 0.3)
		end)
	end)

	helpers.it("is accepted once the waiting timer stops", function()
		World.run({ defaults = { llm_debounce = 0.3 } }, function(world)
			world.engine.start_timer(0.1)
			world.stop_refused = true
			world.engine.set_llm_debounce(0.6)
			world.stop_refused = false
			helpers.assert_eq(world.engine.set_llm_debounce(0.6), true)
			helpers.assert_eq(world.setting("llm_debounce"), 0.6)
		end)
	end)
end)
