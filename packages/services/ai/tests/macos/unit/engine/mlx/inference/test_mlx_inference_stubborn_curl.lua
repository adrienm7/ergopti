--- tests/unit/ai/engine/mlx/inference/test_mlx_inference_stubborn_curl.lua

--- ==============================================================================
--- MODULE: MLX request engine — a payload a live curl holds
--- DESCRIPTION:
--- A curl that neither starts nor terminates keeps its payload file until it
--- settles.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_inference_world")

helpers.describe("MLX payload of a stubborn curl", function()
	helpers.it("keeps the file while the task that reads it cannot be terminated", function()
		World.inference(function(world)
			world.start_outcomes = { "false" }
			world.terminate_outcomes = { "false" }
			local task = world.stream()
			helpers.assert_not_nil(World.read_file(task.path))
			task.settle()
			helpers.assert_nil(World.read_file(task.path))
		end)
	end)
end)

return true
