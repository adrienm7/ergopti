--- tests/unit/ai/engine/mlx/discovery/test_discovery_cooldown_owner.lua

--- ==============================================================================
--- MODULE: MLX discovery — the cooldown between two cycles
--- DESCRIPTION:
--- A cycle asked for during the cooldown waits on one timer and starts when that
--- timer fires, a revoked cooldown that resists its cancellation refuses the
--- caller without keeping its callback, and an absent model list names nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")

--- Ends one cycle on missing routes, which opens the cooldown.
local function fail_cycle(world, discovery)
	assert(discovery.discover() == true, "discovery must be admitted")
	World.exhaust_routes(world)
end

helpers.describe("MLX discovery cooldown", function()
	helpers.it("defers a caller to one timer instead of probing at once", function()
		World.discovery(function(world, discovery)
			fail_cycle(world, discovery)
			helpers.assert_eq(discovery.discover(), true)
			helpers.assert_eq(discovery.discover(), true)
			helpers.assert_eq({ #world.live(0), #world.live(5) }, { 0, 1 })
		end)
	end)

	helpers.it("starts the deferred cycle although its timer fired early", function()
		World.discovery(function(world, discovery)
			fail_cycle(world, discovery)
			discovery.discover()
			local entry = world.live(5)[1]
			world.settle_timer(entry.handle)
			entry.fn()
			helpers.assert_eq({ #world.live(0), #world.live() }, { 1, 1 })
		end)
	end)

	helpers.it("refuses a caller while the revoked cooldown cannot be cancelled", function()
		World.discovery(function(world, discovery)
			fail_cycle(world, discovery)
			discovery.discover()
			world.cancel_outcomes = { "false" }
			helpers.assert_eq(discovery.reset(), false)
			local calls = 0
			world.cancel_outcomes = { "false" }
			helpers.assert_eq(discovery.discover(function() calls = calls + 1 end), false)
			local reported = 0
			for _, line in ipairs(world.lines) do
				if line.text:find("stale discovery cooldown", 1, true) then reported = reported + 1 end
			end
			helpers.assert_eq(reported, 1, "the refusal names the cooldown it could not cancel")
			helpers.assert_eq(discovery.discover(), true)
			World.complete_discovery(world, discovery)
			helpers.assert_eq(calls, 0, "a refused caller is not called later")
		end)
	end)
end)

helpers.describe("MLX discovery model list", function()
	helpers.it("warns that an expected model is not listed when the list is absent", function()
		World.discovery(function(world, discovery)
			discovery.set_expected_model_id("t")
			discovery.discover()
			world.fire(0)
			world.tasks[#world.tasks].complete(0, nil)
			local warned = 0
			for _, line in ipairs(world.lines) do
				if line.level == "warn" and line.text:find("expected model 't' not visible", 1, true) then
					warned = warned + 1
				end
			end
			helpers.assert_eq(warned, 1)
		end)
	end)
end)

return true
