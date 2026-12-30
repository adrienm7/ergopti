--- _shared/tests/lua/ai/policy/provider_config_policy_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Stored Provider Identity Policy Behaviour Contract
--- DESCRIPTION:
--- Pins that a stored provider is called retired only when both catalogues
--- acknowledged a non-empty inventory without it, and that a receipt is detached
--- from the native catalogue it was taken from.
--- ==============================================================================

local M = {}
local Policy = require("ai.engine.policy.provider_config_policy")

--- Publication receipts.
--- @param helpers table Driver assertions and case registration.
local function snapshot_cases(helpers)
	helpers.it("a receipt is published only with both exact acknowledgements and an identity", function()
		local some = { openai = { url = "u" } }
		local cases = {
			{ "both acknowledged", true, true, some, true },
			{ "cloud pending", false, true, some, false },
			{ "local pending", true, false, some, false },
			{ "a truthy cloud answer", 1, true, some, false },
			{ "a truthy local answer", true, "yes", some, false },
			{ "no local answer", true, nil, some, false },
			{ "an empty catalogue", true, true, {}, false },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(Policy.snapshot(case[2], case[3], case[4]).published, case[5], case[1])
		end
	end)
	helpers.it("a receipt keeps the identities only, detached from the catalogue", function()
		local providers = { openai = { url = "u" }, ollama = false }
		local receipt = Policy.snapshot(true, true, providers)
		providers.openai = nil
		providers.later = {}
		helpers.assert_eq(receipt, { published = true, ids = { openai = true, ollama = true } })
	end)
end

--- Stored identity classification.
--- @param helpers table Driver assertions and case registration.
local function classify_cases(helpers)
	helpers.it("an identity is retired only against an admitted inventory", function()
		local full = { published = true, ids = { openai = true } }
		local partial = { published = false, ids = { openai = true } }
		local cases = {
			{ "registered", "openai", full, "known" },
			{ "registered while another catalogue is missing", "openai", partial, "known" },
			{ "absent from a published inventory", "gone", full, "retired" },
			{ "absent from a partial inventory", "gone", partial, "unpublished" },
			{ "a truthy publication", "gone", { published = 1, ids = { openai = true } }, "unpublished" },
			{ "an empty inventory", "gone", { published = true, ids = {} }, "unpublished" },
			{ "no receipt", "openai", nil, "unpublished" },
			{ "a text receipt", "openai", "receipt", "unpublished" },
			{ "a receipt without identities", "openai", { published = true }, "unpublished" },
			{ "identities as text", "openai", { published = true, ids = "openai" }, "unpublished" },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(Policy.classify(case[2], case[3]), case[4], case[1])
		end
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("Stored provider identity policy behaviour", function()
		snapshot_cases(helpers)
		classify_cases(helpers)
	end)
end

return M
