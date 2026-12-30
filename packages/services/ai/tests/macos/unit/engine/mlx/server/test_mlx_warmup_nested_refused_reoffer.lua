--- tests/unit/ai/engine/mlx/server/test_mlx_warmup_nested_refused_reoffer.lua

--- ==============================================================================
--- MODULE: MLX warmup — a re-offer refused inside the resume that offers it
--- DESCRIPTION:
--- An older timer can settle while the resumed warmup arms its timeout, and its
--- observer may ask for a warmup itself. When that nested call is refused, the
--- refusal withdraws the intention: a pause that lands before the next retry is
--- armed has nothing to restore.
--- ==============================================================================

local helpers = require("tests.helpers")
local Steps = require("tests.support.ai.engine.mlx_warmup_steps")

--- Settles an older timer inside the next arming, as the real scheduler does.
local function settle_while_arming(world, observer)
	local scheduler = package.loaded["core.events.timer_scheduler"]
	local older = scheduler.after(9, function() end)
	scheduler.onSettled(older, observer)
	local after = scheduler.after
	scheduler.after = function(...)
		scheduler.after = after
		world.settle_timer(older)
		return after(...)
	end
end

helpers.describe("MLX warmup re-offer refused inside its resume", function()
	helpers.it("leaves nothing to restore before the next retry is armed", function()
		Steps.with_routes(function(world, api)
			api.warmup("m", nil)
			helpers.assert_eq(api.pause_warmup(), true)
			settle_while_arming(world, function()
				world.warmup_client.cancel_outcomes = { "false" }
				helpers.assert_eq(api.warmup("m", nil), false)
			end)
			helpers.assert_eq(api.resume_warmup(), true)
			helpers.assert_eq(world.logged("error", "Warmup re-offer refused"), 1)
			settle_while_arming(world, function() api.pause_warmup() end)
			Steps.last_post(world).answer(500, "")
			local before = Steps.sent(world)
			helpers.assert_eq(api.resume_warmup(), true)
			helpers.assert_eq(Steps.sent(world), before)
		end)
	end)
end)

return true
