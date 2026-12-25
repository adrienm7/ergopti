--- _shared/tests/lua/ai/prompt_messages_contract.lua

--- ==============================================================================
--- MODULE: Prediction Messages Contract
--- DESCRIPTION:
--- Replays _shared/tests/corpus/llm/prompt_messages_vectors.json on the shared
--- prompt builder, for both Lua drivers: the instructions are the system turn and
--- the typed text comes last, so the server keeps what two requests share.
--- ==============================================================================

local M = {}

--- Registers the contract with a driver's test helpers.
--- @param helpers table Test helpers of the driver suite.
--- @param env table { corpus = decoded prompt_messages_vectors.json }
function M.register(helpers, env)
	local PromptBuilder = require("ai.engine.prediction.prompt_builder_core")

	helpers.describe("prediction messages of the shared corpus", function()
		helpers.it("the corpus holds vectors", function()
			helpers.assert_true(#env.corpus.vectors > 0)
		end)
		for _, vector in ipairs(env.corpus.vectors) do
			helpers.it("composes " .. vector.id, function()
				-- The engine resolves the profile with an empty {context}, as every driver does.
				local system = vector.template:gsub("{context}", "")
				helpers.assert_eq(PromptBuilder.build_messages(system, vector.context, vector.tail), vector.expect, vector.id)
			end)
		end
	end)
end

return M
