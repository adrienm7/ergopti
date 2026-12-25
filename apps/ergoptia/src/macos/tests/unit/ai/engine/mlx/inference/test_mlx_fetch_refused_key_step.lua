--- tests/unit/ai/engine/mlx/inference/test_mlx_fetch_refused_key_step.lua

--- ==============================================================================
--- MODULE: MLX Sequential Fetch — Step Named After A Refused Credential
--- DESCRIPTION:
--- A refused credential ends the variant budget. When the request was also
--- superseded, the cancellation line names the step just past that budget.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_inference_world")

helpers.describe("MLX sequential fetch after a refused credential", function()
	helpers.it("counts one step past the budget", function()
		World.fetch(function(world, fetch)
			local id = 1
			fetch.fetch_sequential("full", "tail", "m", 0.4, 8, 2, { id = "p" }, world.on_success, world.on_fail,
				function() return id end, false, nil, function() return 0 end)
			id = 2
			world.calls[1].fail({ reason = "http_401", status = 401, message = "" })
			helpers.assert_eq(world.logged("debug", "at step 5/4"), 1)
		end, { retry_policy = { 2, 0.1, 5 } })
	end)
end)

return true
