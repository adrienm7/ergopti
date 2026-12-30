--- tests/unit/core/ui/editors/test_hotstring_editor_broken_line.lua

--- ==============================================================================
--- MODULE: Editor Beside a Line Nobody Can Read (Linux)
--- DESCRIPTION:
--- One broken line of the personal file must not empty the editor: the other
--- hotstrings stay listed, the save is refused and the file is not rewritten.
--- ==============================================================================

local Fixture = require("tests.support.core.ui.bridge_handlers_fixture")
local helpers, with_opening_file, opening_model = Fixture.helpers, Fixture.with_opening_file, Fixture.opening_model

local function row(trigger)
	return '"' .. trigger .. '" = { output = "y", is_word = false, auto_expand = false }'
end

-- What a user may leave in the file, each between two hotstrings that are fine.
local BROKEN = {
	'"half = { output = 1 }', "k ] = 3", "broken line",
	'"late" = { output = "never closed, is_word = true }', "'open = 'x'",
	'"a\\q" = { output = "x" }', '"long" = { output = \'\'\'never closed }',
	'"list" = { output = "x", alternatives = [ "y" }',
}

local function source(broken)
	return table.concat({ "[_meta]", 'sections_order = ["a"]', "[[a]]", row("first"), broken, row("last"), "" }, "\n")
end

helpers.describe("hotstring editor: a broken line of the personal file (personal-broken-lines)", function()
	for index, broken in ipairs(BROKEN) do
		helpers.it("lists the other hotstrings and saves nothing, broken line " .. index, function()
			with_opening_file(function(f)
				local content = source(broken)
				f.put(content)
				helpers.assert_eq(f.ready(), true, "the editor opens")
				local shown = f.seen.deliveries[1]
				helpers.assert_true(shown:find('"first"', 1, true) ~= nil, "the row before")
				helpers.assert_true(shown:find('"last"', 1, true) ~= nil, "the row after")
				helpers.assert_eq(f.save("new").saved, false)
				helpers.assert_eq(f.read(), content, "no line of the file is lost")
				helpers.assert_true(#f.seen.alerts > 0, "the refusal is shown")
			end)
		end)
	end

	helpers.it("lists a hotstring written over several lines beside the broken one", function()
		with_opening_file(function(f)
			f.put(source('"half = { output = 1 }\n"long" = { output = "x", alternatives = [\n"y",\n"z"\n] }'))
			helpers.assert_eq(f.ready(), true)
			helpers.assert_true(f.seen.deliveries[1]:find('"long"', 1, true) ~= nil)
		end)
	end)
end)
