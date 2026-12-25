--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_pause_transition.lua

--- ==============================================================================
--- MODULE: Engine Runtime, A Pause Transition
--- DESCRIPTION:
--- A pause stops the enable probe in progress and turns live mode off; a resume
--- warms the model again and stops nothing of the app's runtime.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.runtime_world")
local with_engine = World.with_engine

helpers.describe("engine runtime: a pause transition", function()
	helpers.it("a pause stops the enable probe and the runtime, and schedules no warmup", function()
		with_engine({ enabled = false }, function(world)
			world.build_owner()
			local revision, warmups = world.engine.streaming_revision(), #world.warmups
			local cancels, stops = world.admission_cancels, world.stops
			world.paused = true
			helpers.assert_eq(world.engine.on_pause_change(true), true)
			helpers.assert_eq({ world.admission_cancels, world.stops, #world.warmups }, { cancels + 1, stops + 1, warmups })
			helpers.assert_eq(world.engine.streaming_revision(), revision + 1)
		end)
	end)

	helpers.it("a resume warms the model and leaves the runtime running", function()
		with_engine({ enabled = false }, function(world)
			world.build_owner()
			local warmups, stops = #world.warmups, world.stops
			helpers.assert_eq(world.engine.on_pause_change(false), true)
			helpers.assert_eq({ #world.warmups, world.warmups[#world.warmups], world.stops }, { warmups + 1, "resume", stops })
		end)
	end)

	helpers.it("a pause reports a stop that was not acknowledged", function()
		with_engine(nil, function(world)
			world.warmup_stop = false
			helpers.assert_eq(world.engine.on_pause_change(true), false)
		end)
	end)
end)
