--- tests/unit/ai/engine/mlx/server/test_mlx_warmup_encode_fallback.lua

--- ==============================================================================
--- MODULE: MLX warmup — the fallback ping goes to its own route
--- DESCRIPTION:
--- When the profile's chat payload cannot be encoded, the warmup sends a
--- minimal completions ping: it must reach the completions route, not the chat
--- route the profile had selected.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")
local Steps = require("tests.support.ai.engine.mlx_warmup_steps")
local Json = require("core.fs.adapters.json_codec")





-- ===========================
-- ===========================
-- ======= 1/ Fallback =======
-- ===========================
-- ===========================

helpers.describe("MLX warmup after a chat payload that cannot be encoded", function()
	helpers.it("sends the completions ping to the completions route", function()
		Steps.with_routes(function(world, api)
			world.encode_outcomes = { "refused" }
			helpers.assert_eq(api.warmup("short", { prompt = "PREFIX then TAIL" }), true)
			local request = Steps.last_post(world)
			helpers.assert_eq(Json.decode(request.body).prompt, " ")
			helpers.assert_eq(request.url, World.BASE_URL .. "/v1/completions")
		end)
	end)
end)

return true
