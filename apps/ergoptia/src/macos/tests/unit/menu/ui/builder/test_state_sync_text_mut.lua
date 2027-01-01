--- tests/unit/menu/ui/builder/test_state_sync_text_mut.lua

--- ==============================================================================
--- MODULE: Menu State Sync Text Options
--- DESCRIPTION:
--- The second half of the hotstring sync suite: custom terminators, delays, text
--- options and groups.
--- ==============================================================================

local helpers = require("tests.helpers")

local Fixture = require("tests.support.menu.state_sync_transcript_mut")

local World = require("tests.support.menu.state_sync_world_mut")

local Shared = require("tests.support.menu.state_sync_hotstrings_world_mut")
local CUSTOM = Shared.CUSTOM

local REJECTED = "warn menu_state: sync_state_to_modules: rejected one invalid custom terminator."

local CATALOGUE = "hotstrings.engine.catalogue.config"

helpers.describe("menu state sync: custom terminators", function()
	helpers.it("completes an accepted record without sharing it", function()
		Fixture.with_state(function(f)
			World.keymap(f, CUSTOM)
			local saved = { key = "x", char = "X", future = { note = "kept" } }
			f.state.custom_terminators = { saved }
			local committed, report = f.sync()
			helpers.assert_eq(committed, true)
			helpers.assert_eq(report.repairs, {})
			helpers.assert_eq(f.state.custom_terminators,
				{ { key = "x", char = "X", label = "X", consume = false, future = { note = "kept" } } })
			saved.future.note = "changed"
			helpers.assert_eq(f.state.custom_terminators[1].future.note, "kept")
			helpers.assert_eq({ saved.label == nil, saved.consume == nil }, { true, true })
		end)
	end)

	helpers.it("repairs a list with malformed, refused and repeated records", function()
		Fixture.with_state(function(f)
			World.keymap(f, CUSTOM)
			f.answers["keymap.validate_custom_terminator"] = function(key, char) return key ~= "bad" and char ~= "bad" end
			f.state.custom_terminators = { 7, { key = 5, char = "n" }, { key = "bad", char = "b" }, { key = "twice", char = "1" },
				{ key = "twice", char = "2" }, { key = "later", char = "bad" }, { key = "later", char = "L" } }
			f.state.terminator_states = { bad = true, twice = false, later = false, space = true }
			local committed, report = f.sync()
			helpers.assert_eq(committed, true)
			helpers.assert_eq(report.repairs, { "custom_terminators" })
			helpers.assert_eq(f.state.custom_terminators, { { key = "twice", char = "1", label = "1", consume = false },
				{ key = "later", char = "L", label = "L", consume = false } })
			helpers.assert_eq(f.state.terminator_states, { twice = false, later = false, space = true })
			helpers.assert_eq(f.lines(), {
				"keymap.validate_custom_terminator bad b b false", REJECTED,
				"keymap.validate_custom_terminator twice 1 1 false", "keymap.add_custom_terminator twice 1 1 false",
				"keymap.validate_custom_terminator later bad bad false", REJECTED,
				"keymap.validate_custom_terminator later L L false", "keymap.add_custom_terminator later L L false",
			})
		end)
	end)

	helpers.it("reports a repair for each kind of bad record alone", function()
		for _, record in ipairs({ 7, { key = 5, char = "n" }, { key = "bad", char = "b" } }) do
			Fixture.with_state(function(f)
				World.keymap(f, CUSTOM)
				f.answers["keymap.validate_custom_terminator"] = 1
				f.state.custom_terminators = { record }
				f.state.terminator_states = 5
				local committed, report = f.sync()
				helpers.assert_eq({ committed, report.repairs, f.state.custom_terminators }, { true, { "custom_terminators" }, {} })
			end)
		end
	end)

	helpers.it("drops a record without a text key and no switch with it", function()
		for _, record in ipairs({ { char = "n" }, { key = 5, char = "n" } }) do
			Fixture.with_state(function(f)
				World.keymap(f, CUSTOM)
				f.state.custom_terminators = { record }
				f.state.terminator_states = { [5] = true }
				local committed, report = f.sync()
				helpers.assert_eq({ committed, report.repairs, f.state.custom_terminators }, { true, { "custom_terminators" }, {} })
				helpers.assert_eq(f.state.terminator_states[5], true)
			end)
		end
	end)

	helpers.it("drops the switch of a record the owner cannot validate", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "add_custom_terminator" })
			f.state.custom_terminators = { { key = "x", char = "X" } }
			f.state.terminator_states = { x = true }
			local _, report = f.sync()
			helpers.assert_eq(report.repairs, { "custom_terminators" }, "an owner that cannot validate accepts nothing")
			helpers.assert_eq(f.state.terminator_states, {})
			helpers.assert_eq(f.lines(), { REJECTED })
		end)
	end)
end)

helpers.describe("menu state sync: custom terminators", function()
	helpers.it("stops at the first owner failure and keeps the saved list", function()
		for _, case in ipairs({
			{ method = "keymap.validate_custom_terminator", answer = { raises = "boom" }, detail = "boom",
				calls = { "keymap.validate_custom_terminator x X X false" } },
			{ method = "keymap.add_custom_terminator", answer = { raises = "boom" }, detail = "boom",
				calls = { "keymap.validate_custom_terminator x X X false", "keymap.add_custom_terminator x X X false" } },
			{ method = "keymap.add_custom_terminator", answer = false, detail = "false",
				calls = { "keymap.validate_custom_terminator x X X false", "keymap.add_custom_terminator x X X false" } },
			{ method = "keymap.set_terminator_enabled", answer = false, detail = "false",
				calls = { "keymap.validate_custom_terminator x X X false", "keymap.add_custom_terminator x X X false",
					"keymap.set_terminator_enabled x true" } },
		}) do
			Fixture.with_state(function(f)
				World.keymap(f, CUSTOM)
				f.answers[case.method] = case.answer
				local list = { { key = "x", char = "X" }, { key = "y", char = "Y" } }
				f.state.custom_terminators = list
				f.saved.terminator_states = { x = true }
				local committed, report = f.sync()
				helpers.assert_eq(committed, false)
				helpers.assert_eq(#report.failures, 1)
				local failure = report.failures[1]
				helpers.assert_eq({ failure.feature, failure.step, failure.detail:match("^[^\n]*") },
					{ "hotstrings", case.method, case.detail })
				helpers.assert_eq(report.repairs, {})
				helpers.assert_true(rawequal(f.state.custom_terminators, list))
				local lines = f.lines()
				table.remove(lines)
				helpers.assert_eq(lines, case.calls)
			end)
		end
	end)

	helpers.it("names where a raising owner failed", function()
		for _, method in ipairs({ "keymap.validate_custom_terminator", "keymap.add_custom_terminator" }) do
			Fixture.with_state(function(f)
				World.keymap(f, CUSTOM)
				f.answers[method] = { raises = "boom" }
				f.state.custom_terminators = { { key = "x", char = "X" } }
				local _, report = f.sync()
				helpers.assert_true(report.failures[1].detail:find("stack traceback:", 1, true) ~= nil)
			end)
		end
	end)

	helpers.it("leaves the switches of a saved table that is no table alone", function()
		Fixture.with_state(function(f)
			World.keymap(f, CUSTOM)
			f.state.custom_terminators = { { key = "x", char = "X" } }
			f.saved.terminator_states = 5
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { "keymap.validate_custom_terminator x X X false", "keymap.add_custom_terminator x X X false" })
		end)
	end)
end)

-- ==========================
-- ==========================
-- ======= 4/ Delays ========
-- ==========================
-- ==========================

helpers.describe("menu state sync: delays", function()
	helpers.it("applies a base delay its declaration accepts", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "set_base_delay" })
			f.state.expansion_delay = 0.3
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { "check declared hotstrings.expansion_delay 0.3", "keymap.set_base_delay 0.3" })
			f.answers["keymap.set_base_delay"] = { raises = "boom" }
			local _, report = f.sync()
			helpers.assert_eq(report.failures, { World.failure("hotstrings", "keymap.set_base_delay", "boom") })
		end)
	end)

	helpers.it("reports a refused base delay and leaves the engine its own", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "set_base_delay" })
			f.state.expansion_delay = 9
			f.checked = { ok = false, reason = "above_maximum", min = 0, max = 2 }
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { "check declared hotstrings.expansion_delay 9",
				"outdated.report hotstrings.expansion_delay 9 is refused (above_maximum, 0..2 s); the default applies" })
		end)
	end)

	helpers.it("checks a base delay no engine can take", function()
		for _, with_keymap in ipairs({ true, false }) do
			Fixture.with_state(function(f)
				if with_keymap then World.keymap(f, {}) end
				f.state.expansion_delay = 0.3
				helpers.assert_eq(f.sync(), true)
				helpers.assert_eq(f.lines(), { "check declared hotstrings.expansion_delay 0.3" })
			end)
		end
	end)

	helpers.it("prefers the saved delay, then the category's, then the default", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "set_delay" }, {
				DELAYS_DEFAULT = { plain = 1, star = 2, text = 3, legacy = 4, silent = 5 },
				DELAY_KEY_TO_CATEGORY = { star = "magic", text = "worded", legacy = "magic", silent = "absent" },
			})
			f.resolved = { magic = { delay = 0.75 }, worded = { delay = "slow" } }
			f.state.delays = { legacy = 9 }
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(World.sorted(f.lines()), {
				"keymap.set_delay legacy 9", "keymap.set_delay plain 1", "keymap.set_delay silent 5",
				"keymap.set_delay star 0.75", "keymap.set_delay text 3",
				"resolve absent nil", "resolve magic nil", "resolve magic nil", "resolve worded nil",
			})
		end)
	end)

	helpers.it("names the delay that raised", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "set_delay" }, { DELAYS_DEFAULT = { plain = 1 } })
			f.answers["keymap.set_delay"] = { raises = "boom" }
			local _, report = f.sync()
			helpers.assert_eq(report.failures, { World.failure("hotstrings", "keymap.set_delay plain", "boom") })
		end)
	end)

	helpers.it("sends no delay for an engine that declares none", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "set_delay" })
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), {})
		end)
	end)
end)

helpers.describe("menu state sync: delays", function()
	helpers.it("asks no category delay for an engine that cannot take one", function()
		for _, with_keymap in ipairs({ true, false }) do
			Fixture.with_state(function(f)
				if with_keymap then
					World.keymap(f, {}, { DELAYS_DEFAULT = { star = 2 }, DELAY_KEY_TO_CATEGORY = { star = "magic" } })
				end
				helpers.assert_eq(f.sync(), true)
				helpers.assert_eq(f.lines(), {})
			end)
		end
	end)

	helpers.it("falls back to the defaults when the category reader cannot load", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "set_delay" }, { DELAYS_DEFAULT = { star = 2 }, DELAY_KEY_TO_CATEGORY = { star = "magic" } })
			local preload = package.preload[CATALOGUE]
			package.loaded[CATALOGUE] = nil
			package.preload[CATALOGUE] = function() error("broken module", 0) end
			local ok, committed = pcall(f.sync)
			package.preload[CATALOGUE] = preload
			helpers.assert_eq({ ok, committed }, { true, true })
			helpers.assert_eq(f.lines(), { "keymap.set_delay star 2" })
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 5/ Text Options =======
-- ===============================
-- ===============================

local TEXT_OPTIONS = {
	{ "set_repeat_feature_enabled", "repeat_key_enabled" },
	{ "set_idle_reset_seconds", "idle_reset_seconds" },
	{ "set_cascade_max_arrows", "cascade_max_arrows" },
	{ "set_reminder_mode", "reminder_mode" },
	{ "set_click_resets_word", "click_resets_word" },
	{ "set_magic_key_space_enabled", "magic_key_space_enabled" },
	{ "set_typed_sums", "typed_sums" },
	{ "set_quick_units", "quick_units" },
	{ "set_quick_currencies", "quick_currencies" },
	{ "set_quick_times", "quick_times" },
	{ "set_quick_dates", "quick_dates" },
	{ "set_quick_numbers", "quick_numbers" },
	{ "set_quick_rates_daily", "quick_rates_daily" },
	{ "set_backspace_restore_enabled", "backspace_restore_enabled" },
	{ "set_backspace_restore_window_ms", "backspace_restore_window_ms" },
	{ "set_arrow_resets_word", "arrow_resets_word" },
	{ "set_shortcut_resets_word", "shortcut_resets_word" },
	{ "set_tap_hold_resets_word", "tap_hold_resets_word" },
	{ "set_preview_star_enabled", "preview_star_enabled" },
	{ "set_preview_autocorrect_enabled", "preview_autocorrect_enabled" },
	{ "set_preview_colored_tooltips", "preview_colored_tooltips" },
	{ "set_preview_category_glyphs", "preview_category_glyphs" },
	{ "set_preview_announcements", "preview_announcements" },
	{ "set_trigger_char", "trigger_char" },
}

helpers.describe("menu state sync: text options", function()
	helpers.it("sends each option its own state value", function()
		Fixture.with_state(function(f)
			local methods, expected = {}, {}
			for index, option in ipairs(TEXT_OPTIONS) do
				methods[index] = option[1]
				f.state[option[2]] = "value " .. index
				expected[index] = "keymap." .. option[1] .. " value " .. index
			end
			World.keymap(f, methods)
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), expected)
		end)
	end)

	helpers.it("groups the language and dictionary settings", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "set_language_settings", "set_dictionary_settings" })
			for index, key in ipairs({ "typed_languages", "typed_languages_apps", "disabled_entries", "hotstrings_disabled_apps",
				"hotstrings_personal_only_apps", "dictionary_correct", "dictionary_completion", "dictionary_languages",
				"dictionary_disabled_apps", "dictionary_words_mild", "dictionary_learn" }) do f.state[key] = index end
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), {
				"keymap.set_language_settings {disabled_apps=4 disabled_entries=3 personal_only_apps=5 typed_languages=1 typed_languages_apps=2}",
				"keymap.set_dictionary_settings {completion=7 correct=6 disabled_apps=9 languages=8 learn=11 words_mild=10}",
			})
		end)
	end)

	helpers.it("sends the typography read from this state", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "set_typography_settings" })
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { "keymap.set_typography_settings typography" })
		end)
	end)

	helpers.it("names the option that raised and applies the next one", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "set_reminder_mode", "set_trigger_char", "set_typography_settings" })
			f.answers["keymap.set_reminder_mode"] = { raises = "boom" }
			f.answers["keymap.set_typography_settings"] = { raises = "bang" }
			f.state.trigger_char = "*"
			local committed, report = f.sync()
			helpers.assert_eq(committed, false)
			helpers.assert_eq(report.failures, { World.failure("hotstrings", "keymap.set_reminder_mode", "boom"),
				World.failure("hotstrings", "keymap.set_typography_settings", "bang") })
			helpers.assert_eq(f.lines(), { "keymap.set_reminder_mode nil", World.refused("hotstrings", "keymap.set_reminder_mode", "boom"),
				"keymap.set_trigger_char *", "keymap.set_typography_settings typography",
				World.refused("hotstrings", "keymap.set_typography_settings", "bang") })
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 6/ Group Switches =======
-- =================================
-- =================================

helpers.describe("menu state sync: hotstring groups", function()
	helpers.it("calls the one switch each group needs and counts them", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "enable_group", "disable_group" })
			f.state.hotstrings = { accents = true, brands = true, codes = false }
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(World.sorted(f.lines()), {
				"info menu_state: Hotstring group sync: 2 enable / 1 disable in 250.0 ms.",
				"keymap.disable_group codes", "keymap.enable_group accents", "keymap.enable_group brands",
			})
			f.state.hotstrings = { codes = false, dates = false }
			f.sync()
			helpers.assert_eq(World.sorted(f.lines())[1], "info menu_state: Hotstring group sync: 0 enable / 2 disable in 250.0 ms.")
		end)
	end)

	helpers.it("counts no group an engine cannot switch", function()
		Fixture.with_state(function(f)
			World.keymap(f, {})
			f.state.hotstrings = { accents = true, codes = false }
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.take(), { "keymap.set_llm_model nil",
				"info menu_state: Hotstring group sync: 0 enable / 0 disable in 250.0 ms." })
		end)
	end)

	helpers.it("names the group that raised", function()
		for enabled, step in pairs({ [true] = "keymap.enable_group accents", [false] = "keymap.disable_group accents" }) do
			Fixture.with_state(function(f)
				World.keymap(f, { "enable_group", "disable_group" })
				f.answers["keymap.enable_group"], f.answers["keymap.disable_group"] = { raises = "boom" }, { raises = "boom" }
				f.state.hotstrings = { accents = enabled }
				local _, report = f.sync()
				helpers.assert_eq(report.failures, { World.failure("hotstrings", step, "boom") })
			end)
		end
	end)
end)
