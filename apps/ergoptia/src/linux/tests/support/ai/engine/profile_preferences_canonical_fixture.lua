--- tests/support/ai/engine/profile_preferences_canonical_fixture.lua

--- ==============================================================================
--- MODULE: Shared fixture for test_profile_preferences_canonical
--- DESCRIPTION:
--- Prelude shared by the test_profile_preferences_canonical_* test files: their modules, stubs and
--- helpers. Each part loads it fresh, so no state leaks from one file to the
--- next.
--- ==============================================================================

local helpers = require("tests.helpers")

local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox

local Toml = require("core.text.engine.toml_codec")

local Json = require("core.text.engine.json")

local Base64 = require("core.lifecycle.engine.compat.base64")

local with_idle_live_owner = require("tests.support.ai.engine.idle_live_owner").with_idle_live_owner

local function with_config(source, body)
	Sandbox.with_config(source, function(path)
		local names = { "settings.engine.paths", "ai.engine.preferences", "ai.engine.settings.profile_settings", "core.fs.adapters.storage" }
		local saved = {}
		for _, name in ipairs(names) do saved[name] = package.loaded[name]; package.loaded[name] = nil end
		local ok, err = pcall(function()
			package.loaded["settings.engine.paths"] = { config = function() return path end,
				state = function(name) return path .. "-" .. name end }
			package.loaded["core.fs.adapters.storage"] = require("tests.fakes").storage({ initial = {
				["llm.profiles.active"] = "raw", ["llm.profiles.num_predictions"] = 9,
			} })
			body(require("ai.engine.settings.profile_settings"), path)
		end)
		for _, name in ipairs(names) do package.loaded[name] = saved[name] end
		if not ok then error(err, 0) end
	end)
end

local function profile()
	return { id = "user_canonical", label = "Canonical", system_single = "Continue {context}", batch = false }
end

return {
	helpers = helpers,
	Sandbox = Sandbox,
	Toml = Toml,
	Json = Json,
	Base64 = Base64,
	with_idle_live_owner = with_idle_live_owner,
	with_config = with_config,
	profile = profile,
}
