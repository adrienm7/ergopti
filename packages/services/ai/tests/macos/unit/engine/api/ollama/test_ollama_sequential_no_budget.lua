--- tests/unit/ai/engine/api/ollama/test_ollama_sequential_no_budget.lua

--- ==============================================================================
--- MODULE: Local Backend Sequential Strategy Without A Token Budget
--- DESCRIPTION:
--- A sequence asked for without a token budget retries a failed variant and
--- still answers its caller.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.ai.engine.api.ollama.world")

helpers.describe("Ollama sequential strategy without a budget", function()
	helpers.it("retries the failed variant and then reports the failure once", function()
		World.run(nil, function(world)
			local failures = 0
			world.api.fetch_sequential("f", "t", "m", 0.1, nil, 1, {}, function() end,
				function() failures = failures + 1 end, nil, nil, nil, function() return 0 end)
			world.infer.answer({ status = 500 })
			helpers.assert_eq(#world.infer.requests, 2, "the quick retry is sent")
			world.infer.answer({ status = 500 })
			helpers.assert_eq(failures, 1)
		end)
	end)
end)

return true
