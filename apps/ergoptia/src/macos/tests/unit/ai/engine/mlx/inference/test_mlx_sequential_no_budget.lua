--- tests/unit/ai/engine/mlx/inference/test_mlx_sequential_no_budget.lua

--- ==============================================================================
--- MODULE: MLX Sequential Strategy Without A Token Budget
--- DESCRIPTION:
--- A sequence asked for without a token budget retries a failed variant and
--- still answers its caller.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_inference_world")

helpers.describe("MLX sequential strategy without a budget", function()
	helpers.it("retries the failed variant and then reports the failure once", function()
		World.fetch(function(world, fetch)
			fetch.fetch_sequential("full", "tail", "m", 0.4, nil, 1, { id = "p" }, world.on_success, world.on_fail,
				nil, false, nil, function() return 0 end)
			world.calls[1].fail()
			helpers.assert_eq(#world.calls, 2, "the quick retry is sent")
			world.calls[2].fail()
			helpers.assert_eq(world.failures, 1)
		end)
	end)
end)

return true
