--- tests/unit/settings/preferences/test_nested_switch_tables.lua

--- ==============================================================================
--- MODULE: Switch Tables Below A Sub-Section (macOS)
--- DESCRIPTION:
--- [shortcuts.caps_word.pointer] and [shortcuts.caps_word.keys] hold one manifest
--- setting per child, like [shortcuts.keys], but one level deeper. Only
--- first-level tables were checked child by child, so one bad switch reached the
--- state unreported and the CapsWord owner then refused every CapsWord setting.
--- A bad child is now outdated on its own, whatever the depth of its table.
--- ==============================================================================

local helpers = require("tests.helpers")
local load_fixture_preferences = require("tests.support.settings.preferences_keeps_unowned_sections_fixture").load_preferences

local PATH = "/virtual/nested_switch_tables/config.toml"
local SCOPE = { "settings.engine.preferences.preferences", "core.fs.adapters.file_system",
	"keyboard.engine.capsword_auto_off" }

--- Loads one document and lists what the loader reported as outdated.
--- @param source string config.toml.
--- @return table state Flat state.
--- @return table outdated Set of dotted paths.
--- @return table preferences Preferences owner.
--- @return table disk Virtual disk.
local function load_document(source)
	local disk = { [PATH] = source }
	local preferences = load_fixture_preferences(disk)
	local state, status
	local outdated = require("settings.engine.migration.outdated").collect_reports(function()
		state, status = preferences.load(PATH)
	end)
	helpers.assert_eq(status, "ok")
	return state, outdated, preferences, disk
end

--- The boot state: the CapsWord defaults with the loaded values over them.
local function boot_state(preferences, loaded)
	local Owner = require("keyboard.engine.capsword_auto_off")
	local state = preferences.build_initial_state({}, {}, { capsword = Owner })
	preferences.merge_saved_data(state, loaded)
	return state, Owner
end

helpers.describe("switch tables below a sub-section (nested-switches-2026-12-24)", function()
	local CASES = {
		{ table = "pointer", state = "caps_word_pointer", good = "gesture", bad = "left_click" },
		{ table = "keys", state = "caps_word_keys", good = "deletion", bad = "navigation" },
	}
	for _, case in ipairs(CASES) do
		local section = "shortcuts.caps_word." .. case.table
		helpers.it("reports only the bad switches of " .. section .. " and applies the rest", function()
			helpers.with_stub_scope(SCOPE, function()
				local source = string.format('[shortcuts.caps_word]\nidle_timeout_seconds = 7\n\n[%s]\n%s = false\n%s = "yes"\nretired_kind = true\n',
					section, case.good, case.bad)
				local loaded, outdated, preferences, disk = load_document(source)
				helpers.assert_eq(outdated, { [section .. "." .. case.bad] = true, [section .. ".retired_kind"] = true })
				helpers.assert_eq(loaded[case.state], { [case.good] = false })

				local state, Owner = boot_state(preferences, loaded)
				helpers.assert_eq(Owner.apply_state(state), true, "one bad switch does not refuse the whole state")
				helpers.assert_eq(Owner.current_values()[Owner.IDLE_KEY], 7)
				helpers.assert_eq(Owner.current_values()[case.state][case.good], false)
				helpers.assert_eq(Owner.current_values()[case.state][case.bad], Owner.DEFAULT_STATE[case.state][case.bad])

				state.shortcuts = true
				helpers.assert_eq(preferences.save(PATH, state, {}, {}), true)
				local saved = require("core.text.engine.toml_codec").decode(disk[PATH]).shortcuts.caps_word[case.table]
				helpers.assert_eq(saved[case.bad], "yes", "a save leaves the outdated switch to the cleanup")
				helpers.assert_eq(saved.retired_kind, true)
			end)
		end)

		helpers.it("offers only the bad switch of " .. section .. " to the cleanup", function()
			helpers.with_stub_scope(SCOPE, function()
				local preferences = load_fixture_preferences({})
				local marked = {}
				preferences.mark_config_reads(
					{ shortcuts = { caps_word = { [case.table] = { [case.good] = false, [case.bad] = 3 } } } },
					function(...) marked[table.concat({ ... }, ".")] = true end)
				helpers.assert_eq(marked, { [section .. "." .. case.good] = true })
			end)
		end)

		for label, value in pairs({ scalar = "true", list = '["left_click"]' }) do
			helpers.it("reports a " .. label .. " in place of " .. section, function()
				helpers.with_stub_scope(SCOPE, function()
					local loaded, outdated, preferences = load_document(
						string.format("[shortcuts.caps_word]\nidle_timeout_seconds = 7\n%s = %s\n", case.table, value))
					helpers.assert_eq(outdated, { [section] = true })
					local state, Owner = boot_state(preferences, loaded)
					helpers.assert_eq(state[case.state], Owner.DEFAULT_STATE[case.state])
					helpers.assert_eq(Owner.apply_state(state), true)
					helpers.assert_eq(Owner.current_values()[Owner.IDLE_KEY], 7)
				end)
			end)
		end
	end

	helpers.it("reads a setting beside a table no version of the app knows", function()
		helpers.with_stub_scope(SCOPE, function()
			local loaded, _, preferences, disk = load_document(
				"[hotstrings.dynamic.user_code]\nenabled = true\n\n[hotstrings.dynamic.user_code.future]\nkept = 4\n")
			helpers.assert_eq(loaded.dynamichotstrings_user_code_enabled, true)
			helpers.assert_eq(preferences.save(PATH, preferences.build_initial_state({}, {}, {}), {}, {}), true)
			local saved = require("core.text.engine.toml_codec").decode(disk[PATH])
			helpers.assert_eq(saved.hotstrings.dynamic.user_code.future, { kept = 4 }, "a save keeps the unknown table")
		end)
	end)
end)

return true
