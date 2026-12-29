--- tests/unit/ai/engine/mlx/server/test_mlx_warmup_resume_inside_discovery_stop.lua

--- ==============================================================================
--- MODULE: MLX warmup — lifecycle calls made while discovery settles
--- DESCRIPTION:
--- An observer of the discovery settlement runs inside the resume that finally
--- releases the poll timer. Pins that its own resume, pause or restart is
--- neither doubled nor lost by the resume it interrupts.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")

--- Runs one scenario on a discovery whose poll timer refused to stop, with the
--- observer waiting for its settlement.
--- @param revoke string Controller function that meets the refusal.
--- @param observer function Receives the controller.
--- @param scenario table { run = function(world, api), paused = true adds a pause }.
local function behind_refused_poll(revoke, observer, scenario)
	World.run({}, function(world, api, discovery)
		assert(api.warmup("m", nil) == true)
		world.paused = revoke == "pause_warmup"
		world.cancel_outcomes = "false"
		helpers.assert_eq(api[revoke](), false)
		if revoke == "stop_warmup" and scenario.paused then helpers.assert_eq(api.pause_warmup(), false) end
		assert(discovery.onSettled(function() observer(api) end) == true)
		world.cancel_outcomes = nil
		scenario.run(world, api)
	end)
end

helpers.describe("MLX warmup resume interrupted by a discovery observer", function()
	helpers.it("arms one stage when the observer already resumed", function()
		local nested
		behind_refused_poll("pause_warmup", function(api) nested = api.resume_warmup() end, {
			run = function(world, api)
				helpers.assert_eq(api.resume_warmup(), true)
				helpers.assert_eq({ nested, #world.live() }, { true, 1 })
			end,
		})
	end)

	helpers.it("restores the stopped state although the observer reopened the warmup", function()
		behind_refused_poll("stop_warmup", function(api)
			helpers.assert_eq(api.reset_endpoints(), true)
			helpers.assert_eq(api.resume_warmup(), true)
		end, {
			paused = true,
			run = function(_, api)
				helpers.assert_eq(api.resume_warmup(), true)
				helpers.assert_eq(api.warmup("m", nil), false)
			end,
		})
	end)

	helpers.it("keeps the pause the observer took while the warmup was reopened", function()
		behind_refused_poll("stop_warmup", function(api) helpers.assert_eq(api.pause_warmup(), true) end, {
			run = function(_, api)
				helpers.assert_eq(api.resume_warmup(), true)
				helpers.assert_eq(api.resume_warmup(), true)
				helpers.assert_eq(api.warmup("m", nil), false, "the pause found a stopped warmup and restores it")
			end,
		})
	end)
end)

return true
