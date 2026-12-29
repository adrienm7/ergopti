--- tests/unit/ai/engine/prediction/selection/test_tone_rewrite_moved_destination.lua

--- ==============================================================================
--- MODULE: Tone Rewrite, a destination that moves while the step is planned
--- DESCRIPTION:
--- The focused field can change at any moment. A step whose text destination is
--- lost right after the selection was accepted sends no text to the model.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.agt_tone_fixture")
local Tone = require("ai.engine.prediction.tone")

helpers.describe("tone rewrite: a destination lost while the step is planned", function()
	helpers.it("requests nothing", function()
		Fixture.with(function(Rewrite, world)
			helpers.assert_eq(Rewrite.step(Tone.MORE_FORMAL, false), true)
			local plan = Tone.plan
			Tone.plan = function(...)
				world.destination = false
				return plan(...)
			end
			local ran, failure = pcall(world.reads[1].on_selection, "merci")
			Tone.plan = plan
			helpers.assert_eq(ran, true, tostring(failure))
			helpers.assert_eq(#world.requests, 0)
		end)
	end)

	helpers.it("requests the rewrite when the destination stays", function()
		Fixture.with(function(Rewrite, world)
			helpers.assert_eq(Rewrite.step(Tone.MORE_FORMAL, false), true)
			world.reads[1].on_selection("merci")
			helpers.assert_eq(#world.requests, 1)
		end)
	end)
end)
