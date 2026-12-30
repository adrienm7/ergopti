--- tests/unit/hotstrings/engine/expander/engine_life/test_public_surface.lua

--- ==============================================================================
--- MODULE: What The Menu And The Editor Reach Through The Keymap
--- DESCRIPTION:
--- Each setting, query and request made on the keymap reaches the registry or
--- the AI that owns it, and every change of the hotstrings first takes down the
--- preview that shows the old ones.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local it = helpers.it

local CHANGES = [[reload_toml reroute_toml unregister_group replace_personal_source disable_section
	enable_section set_sections_enabled set_groups_sections_enabled set_category_scope_enabled
	apply_hotstring_preferences disable_group register_lua_group registry_transaction
	with_hotstring_delays enable_group sort_mappings set_repeat_feature_enabled set_terminator_enabled
	set_terminators_enabled set_terminators_consume remove_custom_terminator]]

local QUERIES = [[source_priority personal_file_scope_binding capture_publication_owner is_section_enabled
	migrate_legacy_section_settings get_sections get_meta_description set_group_context set_post_load_hook
	is_group_enabled list_groups palette_mappings list_toml_groups hotstring_delay_inventory defer_sort
	flush_sort collision_report is_repeat_feature_enabled is_terminator_enabled is_terminator_consume
	get_terminator_defs validate_custom_terminator classify_trigger has_exact_trigger is_known_trigger
	has_trigger_prefix has_trigger_suffix]]

local AI = [[set_llm_model set_llm_configuration_model set_llm_display_model_name set_llm_context_length
	set_llm_reset_on_nav set_llm_temperature set_llm_max_words set_llm_min_words set_llm_backend_name
	set_llm_num_predictions set_llm_show_info_bar set_llm_pred_indent set_llm_sequential_mode
	set_llm_val_modifiers set_llm_nav_modifiers get_llm_enabled get_llm_runtime_setting
	set_llm_disabled_apps set_llm_app_profile_overrides set_llm_enabled set_llm_after_hotstring
	set_llm_while_hotstring_tooltip set_llm_debounce set_llm_min_request_interval set_llm_auto_raise_temp
	set_llm_streaming set_llm_streaming_multi set_llm_url_bar_filter_enabled
	set_llm_secure_field_filter_enabled set_llm_instant_on_word_end set_llm_inline_autotype
	set_llm_agent_system1 set_llm_agent_system2 set_llm_agent_mode set_llm_agent_disabled_apps
	set_preview_enabled set_preview_star_enabled set_preview_autocorrect_enabled set_preview_ai_enabled
	set_preview_colored_tooltips set_preview_category_glyphs set_preview_announcements
	request_manual_prediction test_prediction request_prompt_prediction toggle_live_prompt set_live_prompt
	get_live_prompt request_tone_step request_screen_answers request_selection_translation
	request_agent_selection request_agent_command toggle_agent_auto reset_predictions
	reset_predictions_for_pause]]

local function names(list) return list:gmatch("%S+") end

--- A keymap over a registry whose every public function records its call.
local function with_recorded_registry(body)
	local calls = {}
	World.with({ prepare = function()
		local Registry = require("hotstrings.engine.expander.registry")
		for _, list in ipairs({ CHANGES, QUERIES, "add_custom_terminator" }) do
			for name in names(list) do
				Registry[name] = function(...)
					calls[#calls + 1] = { name, ... }
					return "answer of " .. name
				end
			end
		end
	end }, function(w) body(w, calls) end)
end

helpers.describe("keymap registry surface", function()
	it("hands each query to the registry and returns its answer", function()
		with_recorded_registry(function(w, calls)
			for name in names(QUERIES) do
				calls[#calls + 1] = nil
				local before = #calls
				helpers.assert_eq(w.keymap[name]("a", 2), "answer of " .. name, name)
				helpers.assert_eq(calls[before + 1], { name, "a", 2 }, name)
			end
		end)
	end)

	it("takes the preview down before each change of the hotstrings", function()
		with_recorded_registry(function(w, calls)
			for name in names(CHANGES) do
				w.clear()
				local before = #calls
				w.keymap[name]("a", 2)
				helpers.assert_eq(calls[before + 1], { name, "a", 2 }, name)
				helpers.assert_eq(w.asked("invalidate_hotstring_preview"), 1, name)
			end
		end)
	end)

	it("adds only a valid custom end character", function()
		with_recorded_registry(function(w, calls)
			local Terminators = require("layouts.engine.layers.terminators")
			local valid = false
			Terminators.validate_custom_terminator = function() return valid end
			helpers.assert_eq(w.keymap.add_custom_terminator("x"), false)
			helpers.assert_eq(#calls, 0)
			valid = true
			w.keymap.add_custom_terminator("x")
			helpers.assert_eq(calls[1], { "add_custom_terminator", "x" })
		end)
	end)
end)

helpers.describe("keymap AI surface", function()
	it("hands each setting and request to the AI", function()
		World.with(function(w)
			for name in names(AI) do
				w.clear()
				w.keymap[name]("a", 2)
				helpers.assert_eq(w.bridge, { { name, "a", 2 } }, name)
			end
			for public, owner in pairs({ trigger_prediction = "_perform_llm_check",
				reset_predictions_for_configuration = "reset_quarantined_context" }) do
				w.clear()
				w.keymap[public]()
				helpers.assert_eq(w.bridge, { { owner } }, public)
			end
		end)
	end)
end)
