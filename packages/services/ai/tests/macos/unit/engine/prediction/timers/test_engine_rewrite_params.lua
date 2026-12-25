--- tests/unit/ai/engine/prediction/timers/test_engine_rewrite_params.lua

--- ==============================================================================
--- MODULE: Prediction Engine Rewrite Parameters
--- DESCRIPTION:
--- A rewrite prompt replaces the current sentence, so the engine turns the
--- continuation parameters into rewrite ones: the tail is the exact sentence to
--- erase, the context holds all of it, and the budget fits its rewrite.
---
--- FEATURES & RATIONALE:
--- 1. A tail shorter than the sentence would leave its beginning on screen in
---    front of the rewritten text.
--- 2. A budget kept from the continuation (a few words) would truncate the
---    rewrite after the sentence was erased.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.prediction_engine_runtime_fixture")

helpers.describe("prediction engine: rewrite parameters", function()
	helpers.it("rewrites the current sentence and keeps the context sent", function()
		World.run({}, function(world)
			local params = { context_buffer = "It works. see u tmrw", tail = "u tmrw", max_tokens = 5 }
			helpers.assert_eq(world.engine._apply_rewrite_params(params, "Hello. It works. see u tmrw"), nil)
			helpers.assert_eq(params, {
				context_buffer = "It works. see u tmrw", tail = "see u tmrw", max_tokens = 64,
			})
		end)
	end)

	helpers.it("extends a capped context to the whole of a longer sentence", function()
		World.run({}, function(world)
			local sentence = string.rep("word ", 20) .. "end"
			local params = { context_buffer = "word word end", tail = "end", max_tokens = 5 }
			helpers.assert_eq(world.engine._apply_rewrite_params(params, "Done. " .. sentence), nil)
			helpers.assert_eq(params.context_buffer, sentence)
			helpers.assert_eq(params.tail, sentence)
			helpers.assert_eq(params.max_tokens, #sentence * 2 + 16, "two tokens per character and the tag")
		end)
	end)

	helpers.it("refuses a context with no sentence and leaves the parameters alone", function()
		World.run({}, function(world)
			local params = { context_buffer = "   ", tail = "x", max_tokens = 5 }
			helpers.assert_eq(world.engine._apply_rewrite_params(params, "   "), "no sentence to rewrite")
			helpers.assert_eq(params, { context_buffer = "   ", tail = "x", max_tokens = 5 })
		end)
	end)
end)
