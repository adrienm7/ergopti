--- _shared/tests/lua/ai/remote_base_url_contract.lua

--- ==============================================================================
--- MODULE: Remote Provider Base URL Contract
--- DESCRIPTION:
--- Replays _shared/tests/corpus/llm/remote_base_url_vectors.json for both Lua
--- drivers, as the Windows twin does: bracketed IPv6 hosts stay separate from
--- their ports, and schemes, paths, credentials and malformed addresses keep
--- their policies. These pure boundary tests simulate no native networking.
--- ==============================================================================

local M = {}

--- Registers the contract with a driver's test helpers.
--- @param helpers table Test helpers of the driver suite.
--- @param env table { corpus = decoded vectors, normalize = the driver's boundary }
function M.register(helpers, env)
	local corpus = env.corpus

	helpers.describe("Remote bracketed IPv6 base URL admission", function()
		assert(#corpus.accepted >= 13 and #corpus.refused >= 29, "every independent base URL vector executes")
		for _, row in ipairs(corpus.accepted) do
			helpers.it("IPv6 URL boundary accepts " .. row.raw, function()
				local url, reason = env.normalize(row.raw)
				helpers.assert_eq(url, row.url)
				helpers.assert_eq(reason, "ok")
			end)
		end
		for index, row in ipairs(corpus.refused) do
			helpers.it("IPv6 URL boundary refuses invalid input " .. index, function()
				local url, reason = env.normalize(row.raw)
				helpers.assert_nil(url)
				helpers.assert_eq(reason, row.reason)
			end)
		end
	end)
end

return M
