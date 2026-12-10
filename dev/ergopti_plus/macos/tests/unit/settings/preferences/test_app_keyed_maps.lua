--- tests/unit/settings/preferences/test_app_keyed_maps.lua

--- ==============================================================================
--- MODULE: Application-Keyed Maps (macOS)
--- DESCRIPTION:
--- hotstrings.typed_languages_apps and the layout's game maps are keyed by a
--- bundle identifier such as com.apple.Safari. The sparse save split such a
--- map into one row per application, and the writer wrote that key bare:
--- `com.apple.Safari = ["en"]` is a dotted key, read back as nested tables, so
--- the next boot reported the whole map as outdated (field log of macOS 1.1.3,
--- 2026-12-09). An application removed from the map, or a map emptied, was
--- never written either. The save now writes the whole map as one value, as
--- the Linux and Windows drivers do.
--- ==============================================================================

local helpers   = require("tests.helpers")
local TomlCodec = require("core.text.engine.toml_codec")
local load_fixture_preferences = require("tests.support.infra.preferences.preferences_keeps_unowned_sections_fixture").load_preferences

local PATH = "/virtual/app_keyed_maps/config.toml"

--- Saves a state change through the real preferences owner over a virtual disk.
--- @param source string Initial config.toml.
--- @param change function Receives the loaded state and edits it.
--- @return table decoded The saved file, decoded.
--- @return string text The saved file.
--- @return table preferences The owner, to load the saved file again.
local function save_with(source, change)
	local disk = { [PATH] = source }
	local preferences = load_fixture_preferences(disk)
	local state, status = preferences.load(PATH)
	helpers.assert_eq(status, "ok")
	change(state)
	helpers.assert_eq(preferences.save(PATH, state, {}, {}), true)
	return TomlCodec.decode(disk[PATH]), disk[PATH], preferences
end

helpers.describe("application-keyed maps are saved whole (app-keyed-maps-2026-12-09)", function()
	helpers.it("saves a bundle identifier as one key the next boot reads back", function()
		helpers.with_stub_scope({ "settings.engine.preferences.preferences", "core.fs.adapters.file_system" }, function()
			local decoded, text, preferences = save_with("[hotstrings]\nenabled = true\n", function(state)
				state.typed_languages_apps = { ["com.apple.Safari"] = { "en" } }
			end)
			local apps = decoded.hotstrings.typed_languages_apps
			helpers.assert_eq(apps["com.apple.Safari"], { "en" }, "the bundle identifier stays one key: " .. text)
			helpers.assert_nil(apps.com, "no dotted key splits the identifier into nested tables")
			local reloaded, status = preferences.load(PATH)
			helpers.assert_eq(status, "ok")
			helpers.assert_eq(reloaded.typed_languages_apps, { ["com.apple.Safari"] = { "en" } })
		end)
	end)

	helpers.it("removes an application that follows the global list again", function()
		helpers.with_stub_scope({ "settings.engine.preferences.preferences", "core.fs.adapters.file_system" }, function()
			local source = '[hotstrings]\nenabled = true\ntyped_languages_apps = { "com.apple.Safari" = ["en"], "com.apple.Terminal" = ["de"] }\n'
			local decoded = save_with(source, function(state)
				state.typed_languages_apps = { ["com.apple.Terminal"] = { "de" } }
			end)
			helpers.assert_eq(decoded.hotstrings.typed_languages_apps, { ["com.apple.Terminal"] = { "de" } })
		end)
	end)

	helpers.it("deletes the map when its last application is removed", function()
		helpers.with_stub_scope({ "settings.engine.preferences.preferences", "core.fs.adapters.file_system" }, function()
			local source = '[hotstrings]\nenabled = true\n\n[hotstrings.typed_languages_apps]\n"com.apple.Safari" = ["en"]\n'
			local decoded = save_with(source, function(state) state.typed_languages_apps = {} end)
			helpers.assert_nil(decoded.hotstrings.typed_languages_apps, "an empty map is the default and stays sparse")
			helpers.assert_eq(decoded.hotstrings.enabled, true)
		end)
	end)

	helpers.it("saves a game map keyed by a bundle identifier as one key", function()
		helpers.with_stub_scope({ "settings.engine.preferences.preferences", "core.fs.adapters.file_system" }, function()
			local decoded, text = save_with("[layout]\n", function(state)
				state.layout_game_keys_apps = { ["com.valve.cs2"] = "letters" }
			end)
			local apps = decoded.layout and decoded.layout.game_keys_apps
			helpers.assert_eq(apps and apps["com.valve.cs2"], "letters", "the bundle identifier stays one key: " .. text)
		end)
	end)
end)

return true
