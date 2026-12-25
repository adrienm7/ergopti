--- tests/unit/settings/preferences/test_dotted_group_name.lua

--- ==============================================================================
--- MODULE: Dotted Hotstring Group Name (macOS)
--- DESCRIPTION:
--- A hotstring group is named by its file, which may hold a dot. Saved as a bare
--- key, `my.pack` read back as a table `my` holding `pack`, so the choice was
--- lost at the next load.
--- ==============================================================================

local helpers = require("tests.helpers")
local TomlCodec = require("core.text.engine.toml_codec")
local load_fixture_preferences = require("tests.support.settings.preferences_keeps_unowned_sections_fixture").load_preferences

local PATH = "/virtual/dotted_group/config.toml"
local SCOPE = { "settings.engine.preferences.preferences", "core.fs.adapters.file_system" }

helpers.describe("a hotstring group whose name holds a dot (dotted-group-name)", function()
	helpers.it("keeps a group switched off under its whole name", function()
		helpers.with_stub_scope(SCOPE, function()
			local disk = { [PATH] = "[another_reader]\nkept = 1\n" }
			local preferences = load_fixture_preferences(disk)
			local state = preferences.load(PATH)
			state.hotstrings = { ["my.pack"] = false }
			helpers.assert_eq(preferences.save(PATH, state, {}, {}), true)

			helpers.assert_eq(TomlCodec.decode(disk[PATH]).hotstrings.groups, { ["my.pack"] = false }, disk[PATH])
			helpers.assert_eq(preferences.load(PATH).hotstrings, { ["my.pack"] = false }, disk[PATH])
		end)
	end)

	helpers.it("keeps a section of that group switched off too", function()
		helpers.with_stub_scope(SCOPE, function()
			local disk = { [PATH] = "[another_reader]\nkept = 1\n" }
			local preferences = load_fixture_preferences(disk)
			local state = preferences.load(PATH)
			local keymap = {
				get_sections = function() return { { name = "brands" } } end,
				is_section_enabled = function() return false end,
			}
			helpers.assert_eq(preferences.save(PATH, state, { "my.pack.toml" }, { keymap = keymap }), true)
			helpers.assert_eq(preferences.load(PATH).section_states, { ["my.pack"] = { brands = false } }, disk[PATH])
		end)
	end)
end)
