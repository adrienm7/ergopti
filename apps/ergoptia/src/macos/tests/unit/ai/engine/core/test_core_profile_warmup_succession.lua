--- tests/unit/ai/engine/core/test_core_profile_warmup_succession.lua

--- ==============================================================================
--- MODULE: LLM core, one profile warmup succeeding another
--- DESCRIPTION:
--- A warmup whose timer fired but refused to stop still owns its slot. Stopping
--- it at last may let a nested switch arm its own warmup, which then keeps the
--- slot and is the only one that runs.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_core = require("tests.support.ai.engine_core_ports_fixture").with_core

--- A running core on Ollama whose switch to "advanced" fired but never stopped.
local function with_stuck_warmup(body)
	with_core({}, function(core, world)
		helpers.assert_true(core.set_backend("ollama"))
		helpers.assert_true(core.set_llm_model_ollama("fixture-model"))
		helpers.assert_true(core.set_active_profile("basic"))
		helpers.assert_true(core.set_runtime_llm_enabled(true))
		for index = #world.timers, 1, -1 do world.timers[index] = nil end
		helpers.assert_true(core.set_active_profile("advanced"))
		helpers.assert_true(world.timers[1].fire(true))
		helpers.assert_eq(#world.warmups, 0, "nothing runs while its timer is live")
		body(core, world)
	end)
end

helpers.describe("a profile warmup whose timer would not stop", function()
	helpers.it("leaves the slot to the switch made while it is being stopped", function()
		with_stuck_warmup(function(core, world)
			local nested
			world.during_cancel = function(handle)
				world.during_cancel = nil
				handle.timer = nil
				nested = core.set_active_profile("basic")
			end
			helpers.assert_eq(core.set_active_profile("advanced"), false)
			helpers.assert_eq(nested, true)
			helpers.assert_eq(core.get_active_profile().id, "basic")
			helpers.assert_eq(#world.timers, 2)
			helpers.assert_eq(core.pause_deferred_profile_warmup(), true, "the successor is still owned")
			helpers.assert_eq(world.timers[2].fire(), false, "and was stopped with the pause")
			helpers.assert_eq(#world.warmups, 0)
		end)
	end)

	helpers.it("gives the slot back once stopped, without running", function()
		with_stuck_warmup(function(core, world)
			helpers.assert_eq(core.pause_deferred_profile_warmup(), true)
			helpers.assert_eq(#world.cancels, 1)
			helpers.assert_eq(core.pause_deferred_profile_warmup(), true)
			helpers.assert_eq(#world.cancels, 1, "nothing is left to stop")
			helpers.assert_eq(#world.warmups, 0)
		end)
	end)
end)
