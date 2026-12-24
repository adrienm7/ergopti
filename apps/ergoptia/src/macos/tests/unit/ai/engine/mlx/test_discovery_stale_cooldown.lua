--- tests/unit/ai/engine/mlx/test_bug_discovery_stranded_by_refused_cooldown.lua

--- ==============================================================================
--- MODULE: MLX discovery — a waiter parked on a revoked cooldown (open bug)
--- DESCRIPTION:
--- A cooldown whose cancellation was refused belongs to the revoked generation
--- and starts nothing when it fires. discover() retries the cleanup of a retained
--- poll timer or curl, but accepts a new waiter on that dead cooldown.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")

--- Drives one started cycle until every route answered 404.
local function exhaust_routes(world)
	World.reach_probes(world)
	for _ = 1, 4 do world.probe.requests[#world.probe.requests].answer(404) end
end

helpers.describe("MLX discovery behind a revoked cooldown", function()
	helpers.it("answers an accepted waiter although the old cooldown resisted its reset", function()
		World.discovery(function(world, discovery)
			discovery.discover()
			exhaust_routes(world)
			discovery.discover()
			world.cancel_outcomes = { "false" }
			helpers.assert_eq(discovery.reset(), false)
			helpers.assert_eq(discovery.discover(), true)
			exhaust_routes(world)
			helpers.assert_eq(discovery.discover(function() end), true, "the waiter is accepted")
			world.fire(5)
			helpers.assert_eq(#world.live(0), 1, "an accepted waiter must own a cycle once the cooldown ends")
		end)
	end)
end)
