--- tests/unit/ai/engine/settings/test_scope_source_validation.lua

--- ==============================================================================
--- MODULE: AI Preference Scope, A Value The Manifest No Longer Accepts
--- DESCRIPTION:
--- Such a config.toml value is reported before the reset drops it, and the file
--- as the user saved it stays in the backup.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox

local SOURCE = '[llm.generation]\ntemperature = "brulant"\n'
local OUTDATED = "settings.engine.migration.outdated"
local OWNERS = { "settings", "trigger_settings", "display_settings", "navigation_settings",
	"profile_settings", "agent_settings", "profiles" }

--- An engine and setting readers that acknowledge everything.
local function agreeable()
	local yes = function() return true end
	local engine = { quiesce_configuration = yes, acquire_configuration = yes, release_configuration = yes,
		configuration_snapshot = function() return {} end, apply_configuration = yes }
	local reader = { configuration_snapshot = function() return {} end, restore_configuration = yes,
		reload_configuration = yes, is_enabled = yes }
	return engine, reader
end

helpers.describe("AI scope over a value the manifest no longer accepts", function()
	helpers.it("reports the value the reset drops and backs the file up", function()
		Sandbox.with_config(SOURCE, function(path)
			local names = { "settings.engine.paths", "ai.engine.preferences", "ai.engine.scope", OUTDATED }
			for _, name in ipairs(OWNERS) do names[#names + 1] = "ai.engine.settings." .. name end
			local restore = helpers.keep_loaded(names)
			local ok, err = pcall(function()
				for _, name in ipairs(names) do package.loaded[name] = nil end
				local engine, reader = agreeable()
				local reported = {}
				package.loaded[OUTDATED] = setmetatable(
					{ report = function(key) reported[#reported + 1] = key end }, { __index = require(OUTDATED) })
				package.loaded["settings.engine.paths"] = { config = function() return path end }
				for _, name in ipairs(OWNERS) do package.loaded["ai.engine.settings." .. name] = reader end
				local owner = require("ai.engine.scope").new({ path = path, backup_path = path .. ".bak",
					engine = engine })
				helpers.assert_eq(owner.apply("clear"), true)
				helpers.assert_eq(reported, { "llm.generation.temperature" })
				helpers.assert_eq(Sandbox.read_bytes(path .. ".bak"), SOURCE)
			end)
			restore()
			os.remove(path .. ".bak")
			if not ok then error(err, 0) end
		end)
	end)
end)
