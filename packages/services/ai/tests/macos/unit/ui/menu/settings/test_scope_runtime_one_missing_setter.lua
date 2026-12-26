--- tests/unit/ai/ui/menu/settings/test_scope_runtime_one_missing_setter.lua

--- ==============================================================================
--- MODULE: LLM Scope Runtime With One Missing Setter
--- DESCRIPTION:
--- A scope apply must change no native setting at all when any one setting has
--- no setter. Settings are written in hash order, so each setting is removed in
--- turn: for all but the first of that order, a write would already have landed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Manifest = require("menu.engine.manifest_reader")
local Preferences = require("settings.engine.preferences.preferences")

local SHARED = { "ai.ui.menu.scope_runtime", "core.logger.engine.logger" }

--- Builds a runtime whose keymap records every setting write.
local function world()
	local w = { values = {}, writes = {} }
	local state = {}
	for _, row in ipairs(Manifest.scope_operations("llm", "clear")) do
		local path = row.section .. "." .. row.key
		local key = Preferences.flat_key_for(path)
		state[key] = Preferences.state_value_for(path, Manifest.default_for(path))
		w.values[key] = state[key]
	end
	state.llm_enabled, state.llm_model, state.llm_model_power = true, "old", 2
	state.llm_profile_shortcuts = {}
	w.values.llm_model, w.values.llm_display_model_name, w.values.llm_backend_name = "old", "Old", "Old backend"
	w.keymap = {
		get_llm_enabled = function() return true end,
		set_llm_enabled = function() return true end,
		get_llm_runtime_setting = function(key) return true, w.values[key] end,
	}
	local names = {}
	for key in pairs(state) do names[key] = true end
	for key in pairs(w.values) do names[key] = true end
	names.llm_enabled, names.llm_model = nil, nil
	for key in pairs(names) do
		w.keymap["set_" .. key] = function(value)
			w.writes[#w.writes + 1] = key
			w.values[key] = value
		end
	end
	w.keymap.set_llm_configuration_model = function(value)
		w.writes[#w.writes + 1] = "llm_model"
		w.values.llm_model = value
	end
	w.runtime = require("ai.ui.menu.scope_runtime").new({
		state = state,
		keymap = w.keymap,
		core = {
			configuration_snapshot = function()
				return { backend = "ollama", llm_model_ollama = "o", llm_model_mlx = "m", active_profile_id = "p" }
			end,
			apply_configuration = function() return true end,
		},
		idle = function() return true end,
		shortcuts = {
			configuration_snapshot = function() return { llm_profile_shortcuts = {} } end,
			apply_configuration = function() return true end,
		},
		reset_health = function() return true end,
		model_power = function() return 1 end,
		display_model = function(model) return model end,
		backend_label = function(backend) return backend end,
	})
	return w
end

helpers.describe("LLM scope runtime with one missing setter", function()
	helpers.it("writes no native setting, whichever setter is missing", function()
		helpers.with_fresh_modules(SHARED, function()
			local logger = {}
			for _, level in ipairs({ "debug", "info", "warn", "error", "start", "success", "trace", "done" }) do
				logger[level] = function() end
			end
			logger.callback = function(_, _, callback, ...) return pcall(callback, ...) end
			package.loaded["core.logger.engine.logger"] = logger

			local probe = world()
			probe.runtime.capture()
			helpers.assert_true(probe.runtime.apply({}, {}), "the complete owner accepts the apply")
			local written = probe.writes
			helpers.assert_true(#written > 1, "several settings are written")

			for _, key in ipairs(written) do
				local w = world()
				w.runtime.capture()
				w.keymap[key == "llm_model" and "set_llm_configuration_model" or "set_" .. key] = nil
				helpers.assert_eq(w.runtime.apply({}, {}), false, key)
				helpers.assert_eq(table.concat(w.writes, " "), "", key)
			end
		end)
	end)
end)
