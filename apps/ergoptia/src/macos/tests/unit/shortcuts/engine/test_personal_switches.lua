--- tests/unit/shortcuts/engine/test_personal_switches.lua

--- ==============================================================================
--- MODULE: Personal Part Switches (macOS)
--- DESCRIPTION:
--- The preference owner keeps the switches of the parts the user's
--- personal_shortcuts.lua registers under [shortcuts.personal], as Windows
--- does: a switch saved from the state reads back at the next load.
---
--- ROOT CAUSE ENCODED:
--- Only Windows let the personal file register parts with a tray switch.
--- ==============================================================================

local helpers = require("tests.helpers")
local codec = require("core.text.engine.toml_codec")

helpers.describe("personal part switches (macOS preferences)", function()
	helpers.it("loads and saves [shortcuts.personal] (personal-switch-round-trip)", function()
		helpers.with_fresh_modules({ "settings.engine.preferences.preferences", "core.fs.adapters.file_system" }, function()
			local source = "[shortcuts]\nenabled = true\n[shortcuts.personal]\nlock_screen = true\n"
			package.loaded["core.fs.adapters.file_system"] = {
				read_with_status = function() return source, "ok" end,
				write = function() error("unguarded publication") end,
				write_if_unchanged = function(_, content)
					source = content
					return true
				end,
			}
			local prefs = helpers.load_with_stubs("settings.engine.preferences.preferences")
			helpers.assert_eq(prefs.flat_key_for("shortcuts.personal"), "personal_shortcuts")
			local state, status = prefs.load("/personal/config.toml")
			helpers.assert_eq(status, "ok")
			helpers.assert_eq(state.personal_shortcuts.lock_screen, true, "a saved switch is loaded")
			state.personal_shortcuts.music = true
			state.personal_shortcuts.lock_screen = false
			helpers.assert_eq(prefs.save("/personal/config.toml", state, {}, {}), true)
			local saved = codec.decode(source)
			helpers.assert_eq(saved.shortcuts.personal.lock_screen, nil,
				"a switch turned off is its default, so the sparse save removes it")
			helpers.assert_eq(saved.shortcuts.personal.music, true, "a new switch is saved")
			local reloaded = prefs.load("/personal/config.toml")
			helpers.assert_eq(reloaded.personal_shortcuts.music, true, "the saved switch reads back")
		end)
	end)
end)
