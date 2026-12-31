--- tests/unit/ai/engine/mlx/test_api_mlx_paused_while_arming.lua

--- ==============================================================================
--- MODULE: MLX Warmup Paused While Its Timeout Is Armed (macOS)
--- DESCRIPTION:
--- Arming a timer first retries the cleanups the system refused, which can pause
--- the warmup on the spot: no request leaves then, and the next one is not held.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.ai.engine.api_mlx_pause_ownership_fixture"] = nil
local Fixture = require("tests.support.ai.engine.api_mlx_pause_ownership_fixture")
local requests_matching = Fixture.requests_matching
local with_real_mlx_stack = Fixture.with_real_mlx_stack

helpers.describe("MLX warmup: a pause inside the arming of its timeout", function()
	--- Runs an action inside the next arming of a timer.
	local function while_arming(action)
		local scheduler = require("core.events.timer_scheduler")
		local after = scheduler.after
		scheduler.after = function(...)
			scheduler.after = after
			action()
			return after(...)
		end
		return function() scheduler.after = after end
	end

	helpers.it("sends no POST for a warmup paused while its timeout was armed", function()
		with_real_mlx_stack(function(env)
			local original_is_discovered = env.discovery.is_discovered
			env.discovery.is_discovered = function() return true end
			local restore = while_arming(function() env.api.pause_warmup() end)
			helpers.assert_eq(env.api.warmup("fixture-model", nil), false)
			restore()
			helpers.assert_eq(#requests_matching(env.state, "/v1/completions"), 0, "nothing leaves during a pause")
			env.api.resume_warmup()
			env.api.warmup("fixture-model", nil)
			helpers.assert_eq(#requests_matching(env.state, "/v1/completions"), 1, "the next warmup is not held back")
			env.discovery.is_discovered = original_is_discovered
		end)
	end)
end)

return true
