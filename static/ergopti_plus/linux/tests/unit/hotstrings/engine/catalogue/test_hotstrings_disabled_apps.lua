--- tests/unit/hotstrings/engine/catalogue/test_hotstrings_disabled_apps.lua

--- ==============================================================================
--- MODULE: Applications Without Hotstrings (Linux)
--- DESCRIPTION:
--- hotstrings.disabled_apps through its Linux owner
--- (hotstrings/engine/catalogue/language_settings.lua): a listed application,
--- any case, has no hotstring; the leaf is marked as read so the unused-key
--- cleanup keeps it, and an outdated value is not.
--- ==============================================================================

local helpers = require("tests.helpers")
local LanguageSettings = require("hotstrings.engine.catalogue.language_settings")
local Conflicts = require("hotstrings.engine.language_conflicts")
local Manifest = require("menu.engine.manifest_reader")

helpers.describe("applications without hotstrings (Linux)", function()
	helpers.it("turns the hotstrings off in a listed application, any case (hotstrings-disabled-apps)", function()
		local settings = Conflicts.resolve({}, Manifest.default_for)
		settings.disabled_apps = { "Steam_App_1", "org.gnome.Terminal" }
		LanguageSettings._adopt_for_tests(settings)
		helpers.assert_true(LanguageSettings.app_disabled("steam_app_1"), "listed, another case")
		helpers.assert_true(LanguageSettings.app_disabled("org.gnome.terminal"))
		helpers.assert_true(not LanguageSettings.app_disabled("firefox"), "not listed")
		helpers.assert_true(not LanguageSettings.app_disabled(nil), "no application in front")
		helpers.assert_eq(LanguageSettings.disabled_apps(), { "Steam_App_1", "org.gnome.Terminal" })
		LanguageSettings._reset_for_tests()
	end)

	helpers.it("marks the leaf it reads, never an outdated one (hotstrings-disabled-apps-marked)", function()
		local marked = {}
		local function mark(...) marked[#marked + 1] = table.concat({ ... }, ".") end
		LanguageSettings.mark_config_reads({ hotstrings = { disabled_apps = { "steam" } } }, mark)
		helpers.assert_eq(marked, { "hotstrings.disabled_apps" })
		marked = {}
		LanguageSettings.mark_config_reads({ hotstrings = { disabled_apps = "steam" } }, mark)
		helpers.assert_eq(marked, {}, "a string is no list of applications")
	end)
end)
