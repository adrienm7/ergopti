--- tests/unit/hotstrings/engine/template/rendering/test_line_functions.lua

--- ==============================================================================
--- MODULE: Hotstring Template Line Functions
--- DESCRIPTION:
--- What the line by line filters type: blank lines, the final line break, the
--- sort order and the marks each function adds.
--- ==============================================================================

local helpers = require("tests.helpers")
local Probe = require("tests.unit.hotstrings.engine.template.rendering.render_probe")

local function lines(filter, value)
	return Probe.of_clipboard("{clipboard|" .. filter .. "}", value)
end

helpers.describe("template line functions (hotstring-templates)", function()
	helpers.it("numbers and bullets the lines that hold text, the final break kept", function()
		helpers.assert_eq(lines("number_lines", "a\n \nb\n"), "1. a\n \n2. b\n")
		helpers.assert_eq(lines("number_lines:5", "a\nb"), "5. a\n6. b")
		helpers.assert_eq(lines("bullet_lines", "a\n\nb\n"), "- a\n\n- b\n")
		helpers.assert_eq(lines("bullet_lines:*", "a"), "* a")
	end)

	helpers.it("quotes every line, a blank one with the mark alone", function()
		helpers.assert_eq(lines("quote_lines", "a\n\nb\n"), "> a\n>\n> b\n")
	end)

	helpers.it("joins the lines that hold text", function()
		helpers.assert_eq(lines("join_lines:\\, ", "a\n \nb\n"), "a, b")
	end)

	helpers.it("sorts both ways, without accents and case first", function()
		helpers.assert_eq(lines("sort_lines", "c\nà\nb\n"), "à\nb\nc\n")
		helpers.assert_eq(lines("sort_lines:desc", "b\nc\na"), "c\nb\na")
		helpers.assert_eq(lines("sort_lines", "a\nA"), "A\na")
		helpers.assert_eq(lines("sort_lines", "é\ne"), "e\né")
	end)

	helpers.it("keeps the first of repeated lines", function()
		helpers.assert_eq(lines("unique_lines", "b\na\nb\na\n"), "b\na\n")
	end)
end)
