--- tests/unit/settings/preferences/test_preferences_locations_mutation.lua

--- ==============================================================================
--- MODULE: Preferences Locations And In-Memory State
--- DESCRIPTION:
--- Where each menu-state key lives in config.toml, and how the state is built
--- from defaults and overlaid with the saved values. The table below is the
--- file format users already have on disk: a changed line here means a saved
--- setting is silently lost at the next launch.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.preferences_mutation_fixture")

--- Single settings, by menu-state key.
local SCALARS = {
	arrow_resets_word = "hotstrings.arrow_resets_word",
	backspace_restore_enabled = "hotstrings.backspace_restore_enabled",
	backspace_restore_window_ms = "hotstrings.backspace_restore_window_ms",
	caps_word_idle_timeout_seconds = "shortcuts.caps_word.idle_timeout_seconds",
	caps_word_terminators = "shortcuts.caps_word.terminators",
	cascade_max_arrows = "hotstrings.cascade_max_arrows",
	chatgpt_url = "shortcuts.chatgpt_url",
	click_resets_word = "hotstrings.click_resets_word",
	custom_close_on_add = "hotstrings.editor.close_on_add",
	custom_default_section = "hotstrings.editor.default_section",
	dictionary_completion = "hotstrings.dictionary.completion",
	dictionary_correct = "hotstrings.dictionary.correct",
	dictionary_correct_send = "hotstrings.dictionary.correct_send",
	dictionary_disabled_apps = "hotstrings.dictionary.disabled_apps",
	dictionary_grammar = "hotstrings.dictionary.grammar",
	dictionary_languages = "hotstrings.dictionary.languages",
	dictionary_learn = "hotstrings.dictionary.learn",
	dictionary_learn_next = "hotstrings.dictionary.learn_next",
	dictionary_learn_times = "hotstrings.dictionary.learn_times",
	dictionary_words_bold = "hotstrings.dictionary.words_bold",
	dictionary_words_mild = "hotstrings.dictionary.words_mild",
	disabled_entries = "hotstrings.disabled_entries",
	dynamichotstrings_date = "hotstrings.dynamic.date.enabled",
	dynamichotstrings_datefr = "hotstrings.dynamic.datefr",
	dynamichotstrings_datelongfr = "hotstrings.dynamic.datelongfr",
	dynamichotstrings_enabled = "hotstrings.dynamic.enabled",
	dynamichotstrings_ibanprefixes = "hotstrings.dynamic.ibanprefixes",
	dynamichotstrings_phoneprefixes = "hotstrings.dynamic.phoneprefixes",
	dynamichotstrings_ssnprefixes = "hotstrings.dynamic.ssnprefixes",
	dynamichotstrings_user_code_enabled = "hotstrings.dynamic.user_code.enabled",
	dynamichotstrings_user_code_time_activation_seconds = "hotstrings.dynamic.user_code.time_activation_seconds",
	expansion_delay = "hotstrings.expansion_delay",
	gestures = "gestures.enabled",
	hotstrings_disabled_apps = "hotstrings.disabled_apps",
	hotstrings_personal_only_apps = "hotstrings.personal_only_apps",
	idle_reset_seconds = "hotstrings.idle_reset_seconds",
	keymap = "hotstrings.enabled",
	keystats_enabled = "metrics.enabled",
	keystats_float_colors = "metrics.wpm_widget_colors",
	keystats_float_graph = "metrics.wpm_widget_graph",
	keystats_float_wpm = "metrics.wpm_widget_visible",
	keystats_menubar_colors = "metrics.wpm_menubar_colors",
	keystats_menubar_wpm = "metrics.wpm_menubar_visible",
	keystats_never_clear = "metrics.never_clear",
	keystats_private_filter_enabled = "metrics.private_filter_enabled",
	keystats_secure_filter_enabled = "metrics.secure_filter_enabled",
	keystats_system_auth_filter_enabled = "metrics.system_auth_filter_enabled",
	layout_emulate_bottom_row = "layout.emulate_bottom_row",
	layout_emulate_home_row = "layout.emulate_home_row",
	layout_emulate_number_row = "layout.emulate_number_row",
	layout_emulate_top_row = "layout.emulate_top_row",
	layout_emulated_layout = "layout.emulated_layout",
	layout_emulated_layout_recents = "layout.emulated_layout_recents",
	layout_ergopti_alt_gr = "layout.ergopti_alt_gr",
	layout_ergopti_base = "layout.ergopti_base",
	layout_ergopti_variant = "layout.ergopti_variant",
	layout_game_chat_default_keys = "layout.game_chat_default_keys",
	layout_game_chat_keys = "layout.game_chat_keys",
	layout_game_chat_resync_key = "layout.game_chat_resync_key",
	layout_game_chat_vision = "layout.game_chat_vision",
	layout_game_chat_vision_interval_ms = "layout.game_chat_vision_interval_ms",
	layout_game_keys = "layout.game_keys",
	layout_game_keys_apps = "layout.game_keys_apps",
	layout_number_row_mode = "layout.direct_access_digits",
	layout_number_row_reorder_edges = "layout.number_row_reorder_edges",
	layout_on_pause = "layout.on_pause",
	layout_on_resume = "layout.on_resume",
	layout_pause_switch_enabled = "layout.pause_switch_enabled",
	layout_virtual_keyboard = "layout.virtual_keyboard",
	llm_active_profile = "llm.profiles.active",
	llm_after_hotstring = "llm.trigger.after_hotstring",
	llm_agent_mode = "llm.agent_mode",
	llm_agent_system1 = "llm.agent_system1",
	llm_agent_system2 = "llm.agent_system2",
	llm_app_profile_overrides = "llm.app_profile_overrides",
	llm_arrow_nav_enabled = "llm.navigation.arrow_nav_enabled",
	llm_auto_profile_for_model = "llm.profiles.auto_profile_for_model",
	llm_auto_raise_temp = "llm.generation.auto_raise_temp",
	llm_backend = "llm.models.selected",
	llm_context_length = "llm.generation.context_length",
	llm_debounce = "llm.trigger.debounce_ms",
	llm_enabled = "llm.enabled",
	llm_inline_autotype = "llm.trigger.inline_autotype",
	llm_instant_on_word_end = "llm.trigger.instant_on_word_end",
	llm_max_words = "llm.generation.max_words",
	llm_min_request_interval = "llm.trigger.min_request_interval_ms",
	llm_min_words = "llm.generation.min_words",
	llm_model_mlx = "llm.models.mlx",
	llm_model_ollama = "llm.models.ollama",
	llm_num_predictions = "llm.profiles.num_predictions",
	llm_pred_indent = "llm.display.pred_indent",
	llm_reset_on_nav = "llm.generation.reset_on_nav",
	llm_secure_field_filter_enabled = "llm.trigger.secure_filter_enabled",
	llm_sequential_mode = "llm.generation.sequential_mode",
	llm_show_info_bar = "llm.display.show_info_bar",
	llm_streaming = "llm.display.streaming",
	llm_streaming_multi = "llm.display.streaming_multi",
	llm_temperature = "llm.generation.temperature",
	llm_url_bar_filter_enabled = "llm.trigger.url_bar_filter_enabled",
	llm_user_profiles = "llm.user_profiles",
	llm_val_modifiers = "llm.navigation.val_modifiers",
	llm_while_hotstring_tooltip = "llm.trigger.while_hotstring_tooltip",
	magic_key_space_enabled = "hotstrings.magic_key_space_enabled",
	quick_rates_daily = "hotstrings.quick_rates_daily",
	menubar_icon = "ui.menubar_icon",
	personal_info = "hotstrings.modules.personal_info",
	preview_ai_enabled = "hotstrings.preview_ai_enabled",
	preview_announcements = "hotstrings.preview_announcements",
	preview_autocorrect_enabled = "hotstrings.preview_autocorrect_enabled",
	preview_category_glyphs = "hotstrings.preview_category_glyphs",
	preview_colored_tooltips = "hotstrings.preview_colored_tooltips",
	preview_star_enabled = "hotstrings.preview_star_enabled",
	reminder_mode = "hotstrings.reminder_mode",
	repeat_key_enabled = "hotstrings.repeat_key_enabled",
	script_control_enabled = "shortcuts.script_control.chords_enabled",
	shortcut_resets_word = "hotstrings.shortcut_resets_word",
	shortcuts = "shortcuts.enabled",
	tap_hold_resets_word = "hotstrings.tap_hold_resets_word",
	trigger_char = "hotstrings.trigger_char",
	typed_languages = "hotstrings.typed_languages",
	typed_languages_apps = "hotstrings.typed_languages_apps",
	typed_sums = "hotstrings.typed_sums",
	quick_units = "hotstrings.quick_units",
	quick_currencies = "hotstrings.quick_currencies",
	quick_times = "hotstrings.quick_times",
	quick_dates = "hotstrings.quick_dates",
	quick_numbers = "hotstrings.quick_numbers",
	typography_active = "hotstrings.typography.active",
	typography_apostrophe = "hotstrings.typography.apostrophe",
	typography_dashes = "hotstrings.typography.dashes",
	typography_ellipsis = "hotstrings.typography.ellipsis",
	typography_language = "hotstrings.typography.language",
	typography_quotes = "hotstrings.typography.quotes",
	typography_spaces = "hotstrings.typography.spaces",
	update_channel = "updater.channel",
	update_check_interval_seconds = "updater.check_interval_seconds",
}

--- Tables of settings, by menu-state key.
local TABLES = {
	caps_word_keys = "shortcuts.caps_word.keys",
	caps_word_pointer = "shortcuts.caps_word.pointer",
	custom_delimiters = "hotstrings.delimiters",
	custom_terminators = "hotstrings.terminators",
	custom_wrap_symbols = "shortcuts.wrap_symbols.custom",
	delays = "hotstrings.delays",
	gesture_action_parameters = "gestures.action_parameters",
	gesture_modes = "gestures.modes",
	gesture_sensitivities = "gestures.sensitivities",
	hotstrings = "hotstrings.groups",
	keystats_disabled_apps = "metrics.disabled_apps",
	llm_agent_disabled_apps = "llm.agent_disabled_apps",
	llm_disabled_apps = "llm.trigger.disabled_apps",
	llm_nav_modifiers = "llm.navigation.nav_modifiers",
	llm_profile_shortcuts = "llm.profiles.shortcuts",
	llm_user_models = "llm.models.user_models",
	personal_shortcuts = "shortcuts.personal",
	script_control_shortcuts = "shortcuts.script_control",
	section_states = "hotstrings.modules",
	shortcut_keys = "shortcuts.keys",
	terminator_consume = "hotstrings.terminator_consume",
	terminator_states = "hotstrings.terminator_states",
	wrap_symbol_states = "shortcuts.wrap_symbols.states",
}

helpers.describe("preferences locations in config.toml", function()
	helpers.it("names the owner of every setting's path", function()
		Fixture.with(nil, function(preferences)
			for key, path in pairs(SCALARS) do helpers.assert_eq(preferences.flat_key_for(path), key, path) end
			for key, path in pairs(TABLES) do helpers.assert_eq(preferences.flat_key_for(path), key, path) end
		end)
	end)

	helpers.it("names no owner for a path without a section or without a setting", function()
		Fixture.with(nil, function(preferences)
			for _, path in ipairs({ "", "gestures", ".enabled", "gestures.", "gestures.tap_3", "llm.future", "future.enabled" }) do
				helpers.assert_eq(preferences.flat_key_for(path), nil, path)
			end
		end)
	end)

	helpers.it("converts a stored value to the unit its owner uses", function()
		Fixture.with(nil, function(preferences)
			helpers.assert_eq(preferences.state_value_for("llm.trigger.debounce_ms", 250), 0.25)
			helpers.assert_eq(preferences.state_value_for("llm.trigger.min_request_interval_ms", 3000), 3)
			helpers.assert_eq(preferences.state_value_for("llm.trigger.debounce_ms", 0), 0)
			helpers.assert_eq(preferences.state_value_for("llm.trigger.debounce_ms", -1), -1, "never is not scaled")
			helpers.assert_eq(preferences.state_value_for("llm.generation.min_words", 7), 7)
			helpers.assert_eq(preferences.state_value_for("hotstrings.groups", "kept"), "kept", "a table has no unit")
		end)
	end)

	helpers.it("refuses a duration that is negative, not a number, infinite or not finite once stored", function()
		Fixture.with(nil, function(preferences)
			for _, value in ipairs({ -2, "5", 0 / 0, math.huge, -math.huge }) do
				Fixture.raises(function() preferences.state_value_for("llm.trigger.debounce_ms", value) end,
					"configuration duration must be a finite non-negative number")
			end
			Fixture.raises(function() preferences.state_value_for("llm.trigger.min_request_interval_ms", -1) end,
				"configuration duration must be a finite non-negative number")
		end)
	end)

	helpers.it("refuses a path nobody owns", function()
		Fixture.with(nil, function(preferences)
			Fixture.raises(function() preferences.state_value_for("llm.trigger.unknown", 1) end,
				"configuration path has no preference owner: llm.trigger.unknown")
		end)
	end)
end)

helpers.describe("preferences group names", function()
	helpers.it("keeps the file name without its folder or its hotstring extension", function()
		Fixture.with(nil, function(preferences)
			for file, name in pairs({
				["/a/b/rolls.toml"] = "rolls", ["rolls.lua"] = "rolls", ["dir/rolls"] = "rolls", ["rolls"] = "rolls",
				["a.b.toml"] = "a.b", ["rolls.lua.toml"] = "rolls.lua", ["rolls.toml.bak"] = "rolls.toml.bak",
				["rolls.json"] = "rolls.json",
			}) do
				helpers.assert_eq(preferences.get_group_name(file), name, file)
			end
			helpers.assert_eq(preferences.get_group_name(nil), "")
			helpers.assert_eq(preferences.get_group_name(3), "")
		end)
	end)
end)

helpers.describe("preferences initial state", function()
	helpers.it("collects the defaults of every module, the hotstring files and the layout's magic key", function()
		Fixture.with(nil, function(preferences)
			package.loaded["hotstrings.engine.magic_key_display"] = { layout_default = function() return "ù" end }
			local state = preferences.build_initial_state(
				{ "/h/rolls.toml", "plain.lua", 7 },
				{ { DEFAULT_STATE = { from_menu = false, shared = "menu", trigger_char = "x" } }, "not a module", { DEFAULT_STATE = 3 }, {} },
				{ { DEFAULT_STATE = { from_core = 5, shared = "core", delays = { mine = 1 } } } })
			helpers.assert_eq(state, {
				hotstrings = { rolls = false, plain = false },
				terminator_states = {}, terminator_consume = {}, delays = {},
				from_menu = false, shared = "menu", from_core = 5, trigger_char = "ù",
			})
		end)
	end)

	helpers.it("accepts a missing list of hotstring files", function()
		Fixture.with(nil, function(preferences)
			package.loaded["hotstrings.engine.magic_key_display"] = { layout_default = function() return "★" end }
			helpers.assert_eq(preferences.build_initial_state(nil, {}, {}), {
				hotstrings = {}, terminator_states = {}, terminator_consume = {}, delays = {}, trigger_char = "★",
			})
		end)
	end)
end)

helpers.describe("preferences overlay of the saved values", function()
	helpers.it("replaces plain values and leaves the tables their own owners replay", function()
		Fixture.with(nil, function(preferences)
			local state = { kept = 1, replaced = "old", hotstrings = {}, shortcut_keys = "state" }
			preferences.merge_saved_data(state, {
				replaced = "new", off = false, delays = { a = 1 },
				section_states = { x = {} }, gesture_actions = {}, gesture_modes = {}, gesture_sensitivities = {},
				gesture_action_parameters = {}, shortcut_keys = {},
			})
			helpers.assert_eq(state, { kept = 1, replaced = "new", off = false, delays = { a = 1 }, hotstrings = {},
				shortcut_keys = "state" })
			local tables = { hotstrings = {}, terminator_states = { space = true }, terminator_consume = { tab = true } }
			preferences.merge_saved_data(tables, {})
			helpers.assert_eq(tables, { hotstrings = {}, terminator_states = { space = true }, terminator_consume = { tab = true } },
				"nothing saved changes nothing")
		end)
	end)

	helpers.it("ignores anything that is not a table of saved values", function()
		Fixture.with(nil, function(preferences)
			local state = { kept = 1 }
			for _, saved in ipairs({ "text", 3, true }) do preferences.merge_saved_data(state, saved) end
			preferences.merge_saved_data(state, nil)
			helpers.assert_eq(state, { kept = 1 })
		end)
	end)

	helpers.it("overlays only the hotstring files the state knows, off included", function()
		Fixture.with(nil, function(preferences)
			local state = { hotstrings = { a = true, b = false, c = true } }
			preferences.merge_saved_data(state, { hotstrings = { a = false, b = true, gone = true } })
			helpers.assert_eq(state, { hotstrings = { a = false, b = true, c = true } })
			preferences.merge_saved_data(state, { hotstrings = "broken" })
			helpers.assert_eq(state, { hotstrings = { a = false, b = true, c = true } })
		end)
	end)

	helpers.it("overlays script-control slots over the defaults, one by one", function()
		Fixture.with(nil, function(preferences)
			local state = { script_control_shortcuts = { reload = "script_reload", quit = "script_quit" } }
			preferences.merge_saved_data(state, { script_control_shortcuts = { quit = "none" } })
			helpers.assert_eq(state, { script_control_shortcuts = { reload = "script_reload", quit = "none" } })
			local empty = {}
			preferences.merge_saved_data(empty, { script_control_shortcuts = { quit = "none" } })
			helpers.assert_eq(empty, { script_control_shortcuts = { quit = "none" } })
			local untouched = {}
			preferences.merge_saved_data(untouched, { script_control_shortcuts = "broken" })
			helpers.assert_eq(untouched, {})
		end)
	end)

	helpers.it("replaces the terminator tables whole", function()
		Fixture.with(nil, function(preferences)
			local state = { terminator_states = { star = true }, terminator_consume = { star = true } }
			preferences.merge_saved_data(state, { terminator_states = { space = false }, terminator_consume = { tab = true } })
			helpers.assert_eq(state, { terminator_states = { space = false }, terminator_consume = { tab = true } })
		end)
	end)

	helpers.it("overlays each CapsWord kind over its default without changing the saved table", function()
		Fixture.with(nil, function(preferences)
			local defaults = { click = true, scroll = false }
			local saved = { caps_word_pointer = { scroll = true }, caps_word_keys = { arrows = false } }
			local state = { caps_word_pointer = defaults, caps_word_keys = "none yet" }
			preferences.merge_saved_data(state, saved)
			helpers.assert_eq(state, { caps_word_pointer = { click = true, scroll = true }, caps_word_keys = { arrows = false } })
			helpers.assert_eq(defaults, { click = true, scroll = false }, "the shared default table is not written to")
			helpers.assert_eq(saved.caps_word_pointer, { scroll = true })
			local kinds = { caps_word_keys = { arrows = true, deletion = false } }
			preferences.merge_saved_data(kinds, saved)
			helpers.assert_eq(kinds.caps_word_keys, { arrows = false, deletion = false })
			preferences.merge_saved_data(state, { caps_word_pointer = "broken" })
			helpers.assert_eq(state.caps_word_pointer, { click = true, scroll = true })
		end)
	end)
end)
