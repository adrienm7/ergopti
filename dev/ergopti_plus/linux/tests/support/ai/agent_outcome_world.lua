--- tests/support/ai/agent_outcome_world.lua

--- ==============================================================================
--- MODULE: Agent Settings Outcome World
--- DESCRIPTION:
--- Loads the agent settings owner over recording preference, provider, key,
--- profile and bridge doubles, then restores every module.
--- ==============================================================================

local World = require("tests.support.ai.settings_outcome_world")

local M = {}

M.NAME = "ai.engine.settings.agent_settings"

--- One provider world: id -> format, default model and the uses it serves.
M.PROVIDERS = {
	{ id = "chatter", default_model = "chat-default", uses = { chat = true, system1 = true } },
	{ id = "jev", default_model = "jev-default", uses = { system1 = true }, decision = true },
	{ id = "bare", uses = { chat = true, system1 = true } },
}

local REPLACED = { M.NAME, "settings.engine.migration.outdated", "core.logger.engine.shim", "ai.engine.preferences",
	"ai.engine.api.api_remote", "ai.engine.api.api_ollama", "ai.engine.prediction.vision_request",
	"ai.engine.settings.profiles", "ai.engine.bridge", "core.text.engine.toml_codec.writer", "core.fs.engine.paths",
	"core.process.adapters.shell_runner" }

--- The preference double over the world's stored values.
local function install_preferences(world)
	world.preferences = {
		get = function(path, absent)
			world.gets = world.gets + 1
			local value = world.stored[path]
			if value == nil then return absent end
			return value
		end,
		set = function(path, value) world.sets[#world.sets + 1] = { path, value }; return world.accept end,
		mark_config_read = function(document, path, mark, accepts)
			if document[path] ~= nil and (not accepts or accepts(document[path])) then mark(path) end
		end,
	}
	package.loaded["ai.engine.preferences"] = world.preferences
end

--- The provider, key, profile and bridge doubles.
local function install_backends(world)
	local by_id = {}
	for _, provider in ipairs(M.PROVIDERS) do by_id[provider.id] = provider end
	world.remote = {
		provider = function(id) return by_id[id] end,
		providers = function() return M.PROVIDERS end,
		serves = function(id, use) return by_id[id] ~= nil and by_id[id].uses[use] == true end,
		is_decision_entry = function(entry) return by_id[entry.provider].decision == true end,
	}
	package.loaded["ai.engine.api.api_remote"] = world.remote
	world.ollama = {}
	package.loaded["ai.engine.api.api_ollama"] = world.ollama
	package.loaded["ai.engine.prediction.vision_request"] = {
		entry_for = function(id) return world.entries[id] end,
		backend_choices = function(defaults, use)
			local choices = { { value = "local", defaultModel = defaults["local"] or "" } }
			for _, provider in ipairs(M.PROVIDERS) do
				if provider.uses[use] then
					choices[#choices + 1] = { value = provider.id, defaultModel = defaults[provider.id] or "" }
				end
			end
			world.choice_use = use
			return choices
		end,
	}
	package.loaded["ai.engine.settings.profiles"] = { get_base_url = function() return world.base_url end }
	package.loaded["ai.engine.bridge"] = { resolve_base_url = function() return world.fallback_url end }
end

--- Runs a body with a fresh owner.
--- @param body function (agent, world)
function M.with(body)
	World.isolated(REPLACED, function()
		local world = World.sinks()
		world.stored, world.sets, world.gets, world.accept, world.entries = {}, {}, 0, true, {}
		install_preferences(world)
		install_backends(world)
		package.loaded[M.NAME] = nil
		body(require(M.NAME), world)
	end)
end

return M
