--- tests/unit/ai/engine/mlx/server/test_mlx_warmup_recovery_unobservable.lua

--- ==============================================================================
--- MODULE: MLX warmup — owners that cannot be observed
--- DESCRIPTION:
--- A warmup owner that offers no settlement notice is simply not waited on: the
--- recovery reports no failed attachment for it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Steps = require("tests.support.ai.engine.mlx_warmup_steps")

--- Leaves a resumed activation with an HTTP request it can neither send nor cancel.
local function strand_request(world, api)
	api.warmup("m", nil)
	world.paused = true
	assert(api.pause_warmup() == true)
	assert(api.resume_warmup() == true)
	world.paused = false
	world.warmup_client.post_outcomes = { "false" }
	world.warmup_client.cancel_outcomes = { "ok", "false", "false", "false", "false" }
	world.fire(0)
end

helpers.describe("MLX warmup recovery without a settlement notice", function()
	helpers.it("attaches nothing to a client that offers none", function()
		Steps.with_routes(function(world, api, double)
			world.warmup_client.onSettled = nil
			strand_request(world, api)
			helpers.assert_eq(world.logged("error", "could not observe exact HTTP settlement"), 0)
			helpers.assert_eq(double.calls.onSettled, 1, "discovery is still waited on")
		end)
	end)

	helpers.it("attaches nothing to a discovery that offers none", function()
		Steps.with_routes(function(world, api, double)
			double.onSettled = nil
			strand_request(world, api)
			helpers.assert_eq(world.logged("error", "could not observe discovery settlement"), 0)
			helpers.assert_eq(#world.warmup_client.observers, 1)
		end)
	end)
end)

return true
