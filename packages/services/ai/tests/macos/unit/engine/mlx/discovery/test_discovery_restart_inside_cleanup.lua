--- tests/unit/ai/engine/mlx/discovery/test_discovery_restart_inside_cleanup.lua

--- ==============================================================================
--- MODULE: MLX discovery — a cycle started inside the cleanup of another
--- DESCRIPTION:
--- A settlement observer runs as soon as a refused cooldown is released, which
--- happens inside the next discover(). When it starts a cycle itself, the
--- interrupted call must replace that poll timer and never own two.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")

--- Runs one scenario on a cooldown that resisted its reset, whose settlement
--- starts a new cycle and then runs the given step.
local function behind_refused_cooldown(step, scenario)
	World.discovery(function(world, discovery)
		discovery.discover()
		World.exhaust_routes(world)
		discovery.discover()
		world.cancel_outcomes = "false"
		helpers.assert_eq(discovery.reset(), false)
		discovery.onSettled(function()
			helpers.assert_eq(discovery.discover(), true)
			step(world)
		end)
		world.cancel_outcomes = nil
		scenario(world, discovery)
	end)
end

helpers.describe("MLX discovery restarted by a settlement observer", function()
	helpers.it("keeps one poll timer", function()
		behind_refused_cooldown(function() end, function(world, discovery)
			helpers.assert_eq(discovery.discover(), true)
			helpers.assert_eq(#world.live(), 1)
		end)
	end)

	helpers.it("refuses a second poll while the first one resists its cancellation", function()
		behind_refused_cooldown(function(world) world.cancel_outcomes = { "false" } end, function(world, discovery)
			helpers.assert_eq(discovery.discover(), false)
			helpers.assert_eq(#world.live(), 1)
		end)
	end)

	helpers.it("owns nothing once the replacement poll was refused", function()
		behind_refused_cooldown(function(world) world.after_outcomes = { "refuse" } end, function(world, discovery)
			helpers.assert_eq(discovery.discover(), false)
			helpers.assert_eq({ #world.live(), discovery.is_active() }, { 0, false })
		end)
	end)
end)

return true
