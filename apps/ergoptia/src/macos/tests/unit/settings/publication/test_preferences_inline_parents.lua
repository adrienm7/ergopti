--- tests/unit/settings/publication/test_preferences_inline_parents.lua

--- ==============================================================================
--- MODULE: Saving Below A Hand-Written Inline Table
--- DESCRIPTION:
--- A setting nested under a top-level inline table, or in the inline table of a
--- quoted group name, is saved there: the user's line keeps its inline form and
--- every other line stays.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.preferences_mutation_fixture")

local PATH = Fixture.PATH

--- Loads a source, saves a view over it and returns the written bytes.
local function saved(source, view)
	local bytes
	Fixture.with(source, function(preferences, run)
		preferences.load(PATH)
		local ok = preferences.save(PATH, {}, {}, {}, function() return view end)
		helpers.assert_eq(ok, true, table.concat(Fixture.texts(run, "error"), "\n"))
		bytes = run.disk[PATH]
	end)
	return bytes
end

local function decoded(bytes) return require("core.text.engine.toml_codec").decode(bytes) end

helpers.describe("a save below a quoted group's inline table", function()
	local SOURCE = '# mine\n[hotstrings.modules]\n"ext:p:b" = { x = true }\nother = { z = true } # kept\n'

	helpers.it("adds a section choice", function()
		local bytes = saved(SOURCE, { section_states = { ["ext:p:b"] = { x = true, y = true } } })
		helpers.assert_eq(decoded(bytes).hotstrings.modules["ext:p:b"], { x = true, y = true })
		helpers.assert_contains(bytes, "# mine\n")
		helpers.assert_contains(bytes, "other = { z = true } # kept")
		helpers.assert_contains(bytes, '"ext:p:b" = {')
	end)

	helpers.it("removes a choice that went back to its default", function()
		local bytes = saved(SOURCE, { section_states = { ["ext:p:b"] = { x = false } } })
		helpers.assert_eq((decoded(bytes).hotstrings.modules or {})["ext:p:b"], nil)
		helpers.assert_contains(bytes, "# mine\n")
	end)
end)
