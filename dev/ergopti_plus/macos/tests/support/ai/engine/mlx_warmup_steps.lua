--- tests/support/ai/engine/mlx_warmup_steps.lua

--- ==============================================================================
--- MODULE: Shared steps of the MLX warmup scenarios
--- DESCRIPTION:
--- Runs the real MLX controller over a discovery whose routes are already known
--- and holds the steps the warmup test files have in common.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")

local M = {}

M.SCRIPT_CONTROL = "shortcuts.engine.script_control"
M.READY_BODY = '{"choices":[{"text":"a"}]}'

-- Every way an owner can fail to answer true; `missing` removes its function.
M.REFUSALS = {
	["false"] = function() return false end,
	["nil"] = function() return nil end,
	["throw"] = function() error("SCRIPTED") end,
	["missing"] = false,
}

--- Runs one scenario with routes already discovered.
--- @param scenario function Receives (world, api, discovery_double).
function M.with_routes(scenario)
	local double = World.known_discovery()
	World.run({ discovery = double }, function(world, api) scenario(world, api, double) end)
end

--- Returns every warmup POST sent so far.
function M.posts(world) return world.warmup_client.requests end

--- Returns the latest warmup POST.
function M.last_post(world) return world.warmup_client.requests[#world.warmup_client.requests] end

--- Returns the number of warmup POSTs sent so far.
function M.sent(world) return #world.warmup_client.requests end

--- Tells whether a pause then a resume would restart the warmup: the public
--- effect of the intention the controller still owns.
function M.keeps_intention(world, api, double)
	local before = M.sent(world) + (double.calls.discover or 0)
	assert(api.pause_warmup() == true, "the pause must settle")
	api.resume_warmup()
	return M.sent(world) + (double.calls.discover or 0) > before
end

--- Pauses a running warmup behind a paused script.
function M.pause_active(world, api)
	api.warmup("m", { prompt = "plain" })
	world.paused = true
	helpers.assert_eq(api.pause_warmup(), true)
	helpers.assert_eq(#world.live(), 0)
end

--- Publishes the global resume and fires the staged activation.
function M.commit_resume(world)
	world.paused = false
	return world.fire(0)
end

return M
