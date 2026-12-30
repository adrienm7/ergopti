--- _shared/tests/lua/ai/model_identifier_contract.lua

--- ==============================================================================
--- MODULE: Model Identifier Contract
--- DESCRIPTION:
--- Replays _shared/tests/corpus/llm/model_identifiers.json on the shared rule
--- (ai/engine/local_servers/model_identifier.lua), for both Lua drivers: an
--- identifier the user adds reaches a download command line.
---
--- ROOT CAUSE ENCODED: the module and the corpus both said these two suites
--- replayed the file, and until 2026-12-24 neither did: only the selector page
--- and Windows were held to it.
--- ==============================================================================

local M = {}

--- Registers the contract with a driver's test helpers.
--- @param helpers table Test helpers of the driver suite.
--- @param env table { corpus = decoded model_identifiers.json }
function M.register(helpers, env)
	local Identifier = require("ai.engine.local_servers.model_identifier")

	helpers.describe("model identifiers of the shared corpus", function()
		for _, backend in ipairs({ "ollama", "mlx" }) do
			local cases = env.corpus[backend]
			for expected, identifiers in pairs({ [true] = cases.valid, [false] = cases.invalid }) do
				helpers.it(backend .. (expected and " accepts" or " refuses") .. " every one of its list", function()
					helpers.assert_true(#identifiers > 0, "the corpus lists some")
					for _, identifier in ipairs(identifiers) do
						helpers.assert_eq(Identifier.valid(backend, identifier), expected, "'" .. identifier .. "'")
					end
				end)
			end
			helpers.it(backend .. " refuses a name longer than the limit", function()
				local prefix = backend == "mlx" and "owner/" or ""
				local longest = prefix .. string.rep("a", Identifier.MAX_LENGTH - #prefix)
				helpers.assert_true(Identifier.valid(backend, longest))
				helpers.assert_eq(Identifier.valid(backend, longest .. "a"), false)
			end)
		end

		helpers.it("knows no other backend", function()
			helpers.assert_eq(Identifier.valid("other", env.corpus.ollama.valid[1]), false)
		end)
	end)
end

return M
