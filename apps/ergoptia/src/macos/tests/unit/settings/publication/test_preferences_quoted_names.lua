--- tests/unit/settings/publication/test_preferences_quoted_names.lua

--- ==============================================================================
--- MODULE: Saving Names That Need Quoting
--- DESCRIPTION:
--- A profile id or a personal shortcut name is the user's text: a space or an
--- accent in it is one TOML key to quote, never a refused save.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.preferences_mutation_fixture")

local PATH = Fixture.PATH

--- Loads a source, saves a state over it and returns the decoded file.
local function saved(source, state)
	local document
	Fixture.with(source, function(preferences, run)
		preferences.load(PATH)
		helpers.assert_eq(preferences.save(PATH, state, {}, {}), true, table.concat(Fixture.texts(run, "error"), "\n"))
		document = Fixture.decoded(run)
	end)
	return document
end

helpers.describe("a save of names that need quoting", function()
	for _, name in ipairs({ "my profile", "écrit" }) do
		helpers.it("keeps the shortcut of the profile '" .. name .. "'", function()
			local shortcut = { key = "b", mods = { "cmd" } }
			local document = saved("", { llm_profile_shortcuts = { [name] = shortcut } })
			helpers.assert_eq(document.llm.profiles.shortcuts[name], shortcut)
		end)

		helpers.it("keeps the personal shortcut switch named '" .. name .. "'", function()
			local document = saved("", { personal_shortcuts = { [name] = true, plain = true } })
			helpers.assert_eq(document.shortcuts.personal[name], document.shortcuts.personal.plain,
				"a quoted name is saved as a bare one is")
			-- A switch back at its default leaves the file, as a bare name's does.
			local off = saved('[shortcuts.personal]\n"' .. name .. '" = true\nplain = true\n',
				{ personal_shortcuts = { [name] = false, plain = false } })
			local kept = off.shortcuts and off.shortcuts.personal or {}
			helpers.assert_eq(kept[name], kept.plain)
		end)
	end
end)
