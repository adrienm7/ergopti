--- tests/unit/ai/engine/mlx/discovery/test_discovery_probe_after_stop.lua

--- ==============================================================================
--- MODULE: MLX discovery — a waiter that revokes discovery (open bug)
--- DESCRIPTION:
--- The background chat probe is sent after the waiters ran, without checking
--- that one of them stopped or reset discovery. A settled stop() must leave
--- no request behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")

helpers.describe("MLX discovery revoked by its own waiter", function()
	for _, revoke in ipairs({ "stop", "reset" }) do
		helpers.it("sends no chat probe after a waiter's " .. revoke, function()
			World.discovery(function(world, discovery)
				local settled
				discovery.discover(function() settled = discovery[revoke]() end)
				World.reach_probes(world)
				world.probe.requests[1].answer(200)
				helpers.assert_eq(settled, true, "the waiter was told that nothing remains")
				helpers.assert_eq(#world.probe.requests, 1, "a revoked cycle must not send a new request")
				helpers.assert_eq(discovery.is_active(), false)
			end)
		end)
	end
end)
