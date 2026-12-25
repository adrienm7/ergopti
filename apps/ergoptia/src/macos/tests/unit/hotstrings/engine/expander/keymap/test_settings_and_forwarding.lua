--- tests/unit/hotstrings/engine/expander/keymap/test_settings_and_forwarding.lua

--- ==============================================================================
--- MODULE: Keymap Settings, Signals And Proxies
--- DESCRIPTION:
--- What the keymap answers to the menu: its default delays, the refusals it
--- names, the tap-hold signals it follows and the calls it hands on to its
--- registry and AI bridge.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.keymap_engine_world")
local it = helpers.it

local BRIDGE_PROXIES = {
	"set_llm_model", "set_llm_configuration_model", "set_llm_display_model_name",
	"set_llm_context_length", "set_llm_reset_on_nav", "set_llm_temperature",
	"set_llm_max_words", "set_llm_min_words", "set_llm_backend_name",
	"set_llm_num_predictions", "set_llm_show_info_bar", "set_llm_pred_indent",
	"set_llm_sequential_mode", "set_llm_val_modifiers", "set_llm_nav_modifiers",
	"get_llm_enabled", "get_llm_runtime_setting", "set_llm_disabled_apps",
	"set_llm_app_profile_overrides", "set_llm_enabled", "set_llm_after_hotstring",
	"set_llm_while_hotstring_tooltip", "set_llm_debounce", "set_llm_min_request_interval",
	"set_llm_auto_raise_temp", "set_llm_streaming", "set_llm_streaming_multi",
	"set_llm_url_bar_filter_enabled", "set_llm_secure_field_filter_enabled",
	"set_llm_instant_on_word_end", "set_llm_inline_autotype", "set_llm_agent_system1",
	"set_llm_agent_system2", "set_llm_agent_mode", "set_llm_agent_disabled_apps",
	"set_preview_enabled", "set_preview_star_enabled", "set_preview_autocorrect_enabled",
	"set_preview_ai_enabled", "set_preview_colored_tooltips", "set_preview_category_glyphs",
	"set_preview_announcements", "request_manual_prediction", "test_prediction",
	"request_prompt_prediction", "toggle_live_prompt", "set_live_prompt", "get_live_prompt",
	"request_tone_step", "request_screen_answers", "request_selection_translation",
	"request_agent_selection", "request_agent_command", "toggle_agent_auto",
	"reset_predictions", "reset_predictions_for_pause", "owns_visible_magic_action",
	"invalidate_hotstring_preview",
}

-- Keymap name -> the bridge's own name, where they differ.
local RENAMED_PROXIES = {
	trigger_prediction = "_perform_llm_check",
	reset_predictions_for_configuration = "reset_quarantined_context",
}

helpers.describe("keymap defaults and proxies", function()
	it("keeps the documented default delay of every group", function()
		World.with(function(w)
			local d = w.keymap.DELAYS_DEFAULT
			helpers.assert_eq({ d.STAR_TRIGGER, d.dynamichotstrings, d.autocorrection, d.rolls,
				d.sfbsreduction, d.distancesreduction, d.llm_prediction },
				{ 2.0, 2.0, 0.5, 0.5, 0.5, 0.5, 20.0 })
		end)
	end)

	it("hands every AI setting and request to the bridge", function()
		World.with(function(w)
			for _, name in ipairs(BRIDGE_PROXIES) do
				w.clear()
				w.keymap[name]("value")
				helpers.assert_eq(w.asked(name), 1, name)
			end
			for name, target in pairs(RENAMED_PROXIES) do
				w.clear()
				w.keymap[name]("value")
				helpers.assert_eq(w.asked(target), 1, name)
			end
		end)
	end)

	it("offers the registry's deferred sort and publication owners", function()
		World.with(function(w)
			local Registry = require("hotstrings.engine.expander.registry")
			for _, name in ipairs({ "defer_sort", "flush_sort", "collision_report",
				"capture_publication_owner", "source_priority", "list_groups" }) do
				helpers.assert_eq(type(w.keymap[name]), "function", name)
				helpers.assert_eq(w.keymap[name], Registry[name], name)
			end
		end)
	end)

	it("answers what the registry answered when it adds a custom terminator", function()
		local added = {}
		World.with({ prepare = function()
			local Registry = require("hotstrings.engine.expander.registry")
			Registry.add_custom_terminator = function(...) added = { ... } return "committed" end
			require("layouts.engine.layers.terminators").validate_custom_terminator = function(key)
				return key == "good"
			end
		end }, function(w)
			helpers.assert_eq(w.keymap.add_custom_terminator("bad", "x"), false)
			helpers.assert_eq(#added, 0)
			helpers.assert_eq(w.keymap.add_custom_terminator("good", "x"), "committed")
			helpers.assert_eq(added, { "good", "x" })
		end)
	end)
end)

helpers.describe("keymap setter refusals", function()
	it("asks the base-delay owners and restores the delay when one raises", function()
		World.with(function(w)
			local asked = 0
			w.keymap.on_base_delay_change(function() asked = asked + 1 return true end)
			helpers.assert_eq(w.keymap.set_base_delay(1), true)
			helpers.assert_eq(asked, 1)
			w.keymap.on_base_delay_change(function() error("owner broke") end)
			helpers.assert_eq(w.keymap.set_base_delay(2), false)
			helpers.assert_eq(w.keymap.get_base_delay(), 1)
		end)
	end)

	it("refuses typed-language settings that are not a table", function()
		World.with(function(w)
			helpers.assert_eq(w.keymap.set_language_settings("en"), false)
			helpers.assert_eq(w.keymap.set_language_settings(false), false)
			helpers.assert_eq(w.keymap.set_language_settings(nil), true)
			helpers.assert_eq(w.keymap.set_language_settings({}), true)
		end)
	end)

	it("answers false for a reminder mode it does not know", function()
		World.with(function(w)
			helpers.assert_eq(w.keymap.set_reminder_mode("loud"), false)
			helpers.assert_eq(w.keymap.set_reminder_mode("off"), true)
		end)
	end)

	it("names a refused tap-hold reset and a delay change over a stuck preview", function()
		World.with(function(w)
			helpers.assert_eq(w.keymap.set_tap_hold_resets_word("on"), false)
			helpers.assert_eq(w.logged("error", "Tap-hold reset refused: 'on' is not a boolean."), 1)
			w.answers.invalidate_hotstring_preview = false
			helpers.assert_eq(w.keymap.set_delay("rolls", 1), false)
			helpers.assert_eq(w.logged("error", "Delay change refused because the active hotstring preview"), 1)
		end)
	end)

	it("refuses a recording field without a name", function()
		World.with(function(w)
			helpers.assert_throws(function() w.keymap.set_recording_field("", true) end)
			helpers.assert_throws(function() w.keymap.set_recording_field(7, true) end)
			helpers.assert_throws(function() w.keymap.set_recording_field("editor", "yes") end)
			helpers.assert_eq(w.keymap.is_recording_field_held(), false)
		end)
	end)

	it("follows the navigation layer only on its own two signals", function()
		World.with(function(w)
			local Sentinels = require("hotstrings.engine.expander.control_sentinels")
			w.keymap.observe_tap_hold_signal(Sentinels.NAV_LAYER_ENTERED)
			w.keymap.observe_tap_hold_signal(Sentinels.ONE_SHOT_SHIFT)
			helpers.assert_eq(w.state.nav_layer_active, true)
			w.keymap.observe_tap_hold_signal(Sentinels.NAV_LAYER_EXITED)
			helpers.assert_eq(w.state.nav_layer_active, false)
		end)
	end)

	it("turns latency sampling on only for a true flag", function()
		World.with(function(w)
			w.keymap.perf_enable(true)
			helpers.assert_eq(w.keymap.perf_is_enabled(), true)
			w.keymap.perf_enable("yes")
			helpers.assert_eq(w.keymap.perf_is_enabled(), false)
			helpers.assert_eq(w.logged("info", "Perf sampling disabled."), 1)
			w.keymap.perf_enable(false)
			helpers.assert_eq(w.keymap.perf_is_enabled(), false)
		end)
	end)
end)
