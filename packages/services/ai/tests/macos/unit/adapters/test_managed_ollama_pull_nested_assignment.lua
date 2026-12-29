--- tests/unit/ai/adapters/test_managed_ollama_pull_nested_assignment.lua

--- ==============================================================================
--- MODULE: Managed Pull Nested Assignment
--- DESCRIPTION:
--- An assignment asked again from inside the task's own input call, once the
--- dispatch was attempted, is refused and moves nothing: the slot still answers
--- for the owner that is crossing the call, and the outer assignment completes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Pull = require("tests.support.ai.managed_pull_anchor_fixture")

helpers.describe("managed pull nested assignment", function()
	helpers.it("leaves the slot with its owner when refused after the dispatch attempt", function()
		Pull.with_pull(function(adapter, world)
			local handle = adapter.prepare_owned("m", 11434, Pull.PYTHON)
			local receipt = Json.decode(handle.input).receipt_path
			local exact, seen = {}, nil
			function exact:setInput()
				local dispatched, nested = handle.mark_start_attempted(), handle.bind_input(self)
				world.put(receipt, "")
				seen = { dispatched, nested, adapter.retire(self, 0) }
				return self
			end
			helpers.assert_eq(handle.bind_input(exact), true)
			helpers.assert_eq(seen, { true, false, false, "receipt_replaced" })
			local settled, reason = adapter.retire(exact, 0)
			helpers.assert_eq({ settled, reason }, { false, "receipt_unreadable" }, "the outer assignment took the slot")
		end)
	end)
end)

return true
