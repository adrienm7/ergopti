--- tests/support/ai/agt_tone_fixture.lua

--- ==============================================================================
--- MODULE: Tone Rewrite Port Fixture
--- DESCRIPTION:
--- Loads ai/engine/prediction/tone_rewrite.lua with the real tone ladder and
--- publication receipt over faked ports: the prediction engine, the text
--- actions, the focused window and native destination, and the tooltip.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.ai.agt_selection_ports_fixture")

local M = { logged = Ports.logged }

local MODULES = {
	"ai.engine.prediction.tone_rewrite", "ai.engine.prediction.selection_publication",
	"ai.engine.prediction.engine", "shortcuts.engine.actions.text", "platform.focus.window_info",
	"hotstrings.engine.expander.utils", "core.ui.ui.tooltip", "core.logger.engine.logger",
}

--- Installs the prediction engine's rewrite admission.
local function engine_port(world)
	world.engine = {
		admit_answer_request = function(label)
			world.labels[#world.labels + 1] = label
			return world.admitted
		end,
		current_request_revision = function() return world.revision end,
		get_llm_enabled = function() return world.enabled end,
		request_selection_rewrite = function(profile_id, source, on_raw, on_fail, check)
			world.requests[#world.requests + 1] = {
				profile_id = profile_id, source = source, on_raw = on_raw, on_fail = on_fail, check = check,
			}
			return true
		end,
	}
	package.loaded["ai.engine.prediction.engine"] = world.engine
end

--- Loads the module over fakes.
--- @param scenario function Receives (Rewrite, world).
function M.with(scenario)
	helpers.with_fresh_modules(MODULES, function()
		local world = { revision = 4, enabled = true, admitted = true, requests = {}, labels = {} }
		Ports.notices(world)
		Ports.selection(world)
		engine_port(world)
		world.tone = require("ai.engine.prediction.tone_rewrite")
		scenario(world.tone, world)
	end)
end

return M
