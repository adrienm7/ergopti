--- tests/unit/ai/engine/mlx/inference/test_mlx_inference_expired_deadline.lua

--- ==============================================================================
--- MODULE: MLX request engine — an exit after the deadline expired
--- DESCRIPTION:
--- A deadline that fired is spent. The exit of the curl it stopped asks the
--- scheduler for nothing more and reports no cancellation trouble, whereas an
--- exit before the deadline revokes exactly that deadline.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_inference_world")

local IDLE = World.IDLE_DEADLINE

helpers.describe("MLX stream exit", function()
	helpers.it("revokes the deadline still armed", function()
		World.inference(function(world)
			local task = world.stream()
			local armed = world.timer(IDLE)
			task.exit(7, "", "")
			helpers.assert_eq(#world.cancels, 1)
			helpers.assert_true(rawequal(world.cancels[1], armed.handle))
			helpers.assert_eq(world.logged("error", "watchdog cancellation"), 0)
		end)
	end)

	helpers.it("has no deadline left to revoke once it expired", function()
		World.inference(function(world)
			local task = world.stream()
			world.fire(world.timer(IDLE))
			task.exit(15, "", "")
			helpers.assert_eq({ #world.cancels, world.failures }, { 0, 1 })
			helpers.assert_eq(world.logged("error", ""), 0)
		end)
	end)
end)

return true
