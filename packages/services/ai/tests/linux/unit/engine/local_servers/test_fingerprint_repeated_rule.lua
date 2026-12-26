--- tests/unit/ai/engine/local_servers/test_fingerprint_repeated_rule.lua

--- ==============================================================================
--- MODULE: Repeated Local Server Fingerprint
--- DESCRIPTION:
--- Three rows of one shared address declaring the same rule can none of them be
--- told apart, so all three lose it and no listing is named after one of them.
---
--- ROOT CAUSE ENCODED:
--- Each pair cleared its rules as soon as it was compared, so the third row had
--- nothing left to be compared with and kept its rule.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fingerprint = require("ai.engine.local_servers.fingerprint")

local URL = "http://127.0.0.1:8000/v1"





-- =====================================
-- =====================================
-- ======= 1/ Three Equal Rules ========
-- =====================================
-- =====================================

helpers.describe("local fingerprint repeated on three rows", function()
	for _, order in ipairs({ { "a", "b", "c" }, { "c", "b", "a" }, { "b", "c", "a" } }) do
		helpers.it("clears every copy in the order " .. table.concat(order), function()
			local servers = {}
			for _, id in ipairs(order) do
				servers[id] = { base_url = URL, fingerprint = { model_field = "owned_by", equals = "x" } }
			end
			local identities, errors = Fingerprint.parse({ servers = servers }, order)
			helpers.assert_eq(errors, {
				"b.fingerprint repeats the one of a", "c.fingerprint repeats the one of a",
			})
			for _, id in ipairs(order) do helpers.assert_nil(identities[id].rule, id) end
			local server, decision = Fingerprint.identify('{"data":[{"owned_by":"x"}]}', "a", identities)
			helpers.assert_nil(server)
			helpers.assert_eq(decision, "unknown")
		end)
	end
end)
