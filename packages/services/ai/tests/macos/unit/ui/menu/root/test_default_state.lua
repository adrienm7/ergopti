--- tests/unit/ai/ui/menu/root/test_default_state.lua

--- ==============================================================================
--- MODULE: AI Menu Default State
--- DESCRIPTION:
--- Each menu default comes from its one owner: the engine's default of the same
--- key, the manifest's default of its config.toml path, or an empty collection.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_root = require("tests.support.ai.ui.menu.root_world")

--- Loads the menu over a manifest that answers each path with its own name.
--- @param apple_silicon boolean
--- @param callback function Receives the world.
local function with_defaults(apple_silicon, callback)
	with_root({
		create = false,
		answers = { ["backend.is_apple_silicon"] = apple_silicon },
		prepare = function()
			package.loaded["menu.engine.manifest_reader"] = {
				default_for = function(path) return "manifest:" .. tostring(path) end,
			}
		end,
	}, callback)
end





-- ==================================
-- ==================================
-- ======= 1/ Default Sources =======
-- ==================================
-- ==================================

helpers.describe("AI menu default state", function()
	helpers.it("takes every default from its one owner", function()
		with_defaults(false, function(world)
			helpers.assert_eq(world.menu.DEFAULT_STATE, {
				llm_enabled = false,
				llm_backend = "manifest:llm.models.selected",
				llm_debounce = 0.35,
				llm_min_request_interval = 1.5,
				llm_model = "default-ollama",
				llm_model_ollama = "default-ollama",
				llm_model_mlx = "default-mlx",
				llm_context_length = 4096,
				llm_reset_on_nav = true,
				llm_temperature = 0.4,
				llm_num_predictions = 3,
				llm_arrow_nav_enabled = "arrow-default",
				llm_nav_modifiers = { "ctrl" },
				llm_show_info_bar = "info-default",
				llm_val_modifiers = { "alt" },
				llm_pred_indent = -2,
				llm_active_profile = "basic",
				llm_user_models = {},
				llm_disabled_apps = {},
				llm_app_profile_overrides = "",
				llm_url_bar_filter_enabled = "manifest:llm.trigger.url_bar_filter_enabled",
				llm_secure_field_filter_enabled = "manifest:llm.trigger.secure_filter_enabled",
				llm_user_profiles = {},
				llm_profile_shortcuts = {},
				llm_after_hotstring = "after-default",
				llm_auto_raise_temp = "raise-default",
				llm_min_words = 2,
				llm_streaming = "stream-default",
				llm_streaming_multi = "multi-default",
				llm_instant_on_word_end = "instant-default",
				llm_inline_autotype = "inline-default",
				llm_agent_system1 = "manifest:llm.agent_system1",
				llm_agent_system2 = "manifest:llm.agent_system2",
				llm_agent_mode = "manifest:llm.agent_mode",
				llm_while_hotstring_tooltip = "manifest:llm.trigger.while_hotstring_tooltip",
				llm_agent_disabled_apps = {},
			})
		end)
	end)

	helpers.it("starts on the MLX model on Apple silicon", function()
		with_defaults(true, function(world)
			helpers.assert_eq(world.menu.DEFAULT_STATE.llm_model, "default-mlx")
			helpers.assert_eq(world.menu.DEFAULT_STATE.llm_model_ollama, "default-ollama")
		end)
	end)
end)
