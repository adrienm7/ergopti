--- tests/unit/ai/engine/mlx/server/test_mlx_warmup_keeps_stop.lua

--- ==============================================================================
--- MODULE: MLX warmup — an explicit stop outlives a pause
--- DESCRIPTION:
--- A warmup() call on a ready backend during a pause must keep the pause
--- snapshot that records the user's stop, so the resume restores it.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")
local Steps = require("tests.support.ai.engine.mlx_warmup_steps")





-- =============================
-- =============================
-- ======= 1/ Regression =======
-- =============================
-- =============================

helpers.describe("MLX warmup explicit stop across a pause", function()
	helpers.it("survives a warmup call made while a ready backend is paused", function()
		World.run({ discovery = World.known_discovery() }, function(world, api)
			api.warmup("m", nil)
			world.warmup_client.requests[1].answer(200, '{"choices":[]}')
			helpers.assert_eq(api.stop_warmup(), true)
			helpers.assert_eq(api.pause_warmup(), true)
			api.warmup("m", nil)
			helpers.assert_eq(api.resume_warmup(), true)
			helpers.assert_eq(api.reset_endpoints(), true)
			helpers.assert_eq(api.warmup("m", nil), false, "the user's stop must outlive the pause")
		end)
	end)
end)
