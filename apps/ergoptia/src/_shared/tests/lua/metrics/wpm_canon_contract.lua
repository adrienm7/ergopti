--- _shared/tests/lua/metrics/wpm_canon_contract.lua

--- ==============================================================================
--- MODULE: Words Per Minute Canon Contract
--- DESCRIPTION:
--- Replays _shared/tests/corpus/keystats/wpm_vectors.json on the shared Lua
--- rule (metrics.lua compute_wpm_from_events), for both Lua drivers; the web
--- pages' twin (metrics_wpm.js) replays the same file in
--- the test-metrics-wpm-canon.cjs gate, so the two cannot drift.
--- ==============================================================================

local M = {}

--- Registers the contract with a driver's test helpers.
--- @param helpers table Test helpers of the driver suite.
--- @param env table { vectors = decoded wpm_vectors.json }
function M.register(helpers, env)
	local Metrics = require("metrics.engine.metrics")
	local corpus = env.vectors

	helpers.describe("words per minute canon", function()
		helpers.it("counts the corpus's characters per word", function()
			helpers.assert_eq(Metrics.DEFAULT_CHARS_PER_WORD, corpus.chars_per_word)
		end)

		helpers.it("computes every vector of the corpus", function()
			for _, vector in ipairs(corpus.vectors) do
				local wpm = Metrics.compute_wpm_from_events(vector.chars, vector.ms, vector.chars_per_word)
				helpers.assert_true(math.abs(wpm - vector.wpm) < 1e-9, vector.id .. ": " .. tostring(wpm))
			end
		end)
	end)
end

return M
