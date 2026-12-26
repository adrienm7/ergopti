--- tests/unit/ai/adapters/test_managed_ollama_pull_model_names.lua

--- ==============================================================================
--- MODULE: Managed Model Pull — Accepted Names
--- DESCRIPTION:
--- Every registry name of the closed shape is prepared, whatever word it is.
--- ==============================================================================

local helpers = require("tests.helpers")
local Pull = require("tests.support.ai.managed_pull_receipt_fixture")

helpers.describe("managed pull model names", function()
	for _, model in ipairs({ "llama3:8b", "org/model_v1.2", "a-b", "mutated" }) do
		helpers.it("prepares " .. model, function()
			Pull.with_pull(function(adapter)
				local handle, ready = adapter.prepare(model, 11434, Pull.PYTHON)
				helpers.assert_eq(ready, true)
				helpers.assert_not_nil(handle)
			end)
		end)
	end
end)

return true
