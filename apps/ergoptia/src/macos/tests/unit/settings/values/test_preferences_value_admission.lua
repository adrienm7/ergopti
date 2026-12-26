--- tests/unit/settings/values/test_preferences_value_admission.lua

--- ==============================================================================
--- MODULE: The Values A Load Admits
--- DESCRIPTION:
--- Every shape of setting the manifest declares must load back, and a value of
--- another shape is reported with the reason that names what is wrong.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.preferences_mutation_fixture")

--- config.toml holding one value at a dotted path.
local function at(path, literal)
	local section, key = path:match("^(.*)%.([^.]+)$")
	return "[" .. section .. "]\n" .. key .. " = " .. literal .. "\n"
end

helpers.describe("the settings of every declared type", function()
	local PATHS = {
		"hotstrings.typed_languages_apps", "layout.game_chat_keys", "layout.game_chat_vision", "layout.game_keys_apps",
		"hotstrings.dictionary.disabled_apps", "hotstrings.dictionary.languages", "hotstrings.disabled_apps",
		"hotstrings.disabled_entries", "hotstrings.personal_only_apps", "hotstrings.typed_languages",
		"layout.emulated_layout_recents", "layout.game_chat_default_keys", "llm.navigation.val_modifiers",
		"shortcuts.caps_word.terminators",
	}
	for _, path in ipairs(PATHS) do
		helpers.it("loads the default table of " .. path, function()
			local Manifest = require("menu.engine.manifest_reader")
			local default = Manifest.default_for(path)
			helpers.assert_eq(type(default), "table")
			local parts = {}
			for index, value in ipairs(default) do parts[index] = string.format("%q", value) end
			local literal = #parts > 0 and "[" .. table.concat(parts, ", ") .. "]"
				or (Manifest.find_entry_by_path(path).type == "map" and "{}" or "[]")
			local values, reasons = Fixture.load(at(path, literal))
			helpers.assert_eq(reasons, {})
			local preferences = require("settings.engine.preferences.preferences")
			helpers.assert_eq(values[preferences.flat_key_for(path)], default)
		end)
	end

	local ENUMS = {
		"hotstrings.reminder_mode", "layout.direct_access_digits", "layout.ergopti_variant", "layout.game_keys",
		"layout.virtual_keyboard", "llm.agent_mode", "llm.trigger.while_hotstring_tooltip", "ui.menubar_icon",
	}
	for _, path in ipairs(ENUMS) do
		helpers.it("loads each choice of " .. path .. " and reports any other", function()
			local choices = require("menu.engine.manifest_reader").find_entry_by_path(path).enum_values
			helpers.assert_eq(#choices > 1, true)
			for _, choice in ipairs(choices) do
				local _, reasons = Fixture.load(at(path, string.format("%q", choice)))
				helpers.assert_eq(reasons, {}, choice)
			end
			local values, reasons = Fixture.load(at(path, '"no_such_choice"'))
			helpers.assert_contains(reasons[path], "no_such_choice")
			helpers.assert_eq(values[require("settings.engine.preferences.preferences").flat_key_for(path)], nil)
		end)
	end

	helpers.it("says what is wrong where a table of settings is nested below a section", function()
		for _, path in ipairs({ "shortcuts.caps_word.pointer", "shortcuts.caps_word.keys" }) do
			local _, reasons = Fixture.load(at(path, "1"))
			helpers.assert_eq(reasons, { [path] = "a table of settings is expected here" })
		end
	end)

	helpers.it("reads a setting three tables deep", function()
		local values, reasons = Fixture.load("[hotstrings.dynamic.user_code]\nenabled = true\ntime_activation_seconds = 2\n")
		helpers.assert_eq({ values.dynamichotstrings_user_code_enabled, values.dynamichotstrings_user_code_time_activation_seconds, reasons },
			{ true, 2, {} })
	end)

	helpers.it("marks nothing for a document that is not a table", function()
		Fixture.with(nil, function(preferences)
			local marks = 0
			for _, document in ipairs({ false, "text", 3 }) do
				preferences.mark_config_reads(document, function() marks = marks + 1 end)
			end
			preferences.mark_config_reads(nil, function() marks = marks + 1 end)
			helpers.assert_eq(marks, 0)
		end)
	end)
end)
