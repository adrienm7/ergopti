--- tests/unit/hotstrings/engine/template/parsing/test_filter_tags.lua

--- ==============================================================================
--- MODULE: Template Filter Tags
--- DESCRIPTION:
--- What a `|filter:argument` segment loads as and which ones are refused when the
--- entry loads, so the user is told instead of getting a half-done text.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.hotstrings.engine.template.parsing.parsing_world")

local typed, refuses = World.typed, World.refuses

helpers.describe("template filter tags: names and arguments (hotstring-templates)", function()
	helpers.it("names a filter that does not exist", function()
		refuses("{clipboard|nope}", "unknown_filter", "nope", 1)
		refuses("ab{clipboard|upper|uper}", "unknown_filter", "uper", 3)
	end)

	helpers.it("refuses an argument a filter does not take", function()
		refuses("{clipboard|upper:x}", "unexpected_argument", "upper")
	end)

	helpers.it("replaces one non-empty text by another, which may be empty", function()
		helpers.assert_eq(typed("{clipboard|replace:a,o}", "banana"), "bonono")
		helpers.assert_eq(typed("{clipboard|replace:a,}", "banana"), "bnn")
		refuses("{clipboard|replace:a}", "bad_argument", "replace")
		refuses("{clipboard|replace:,x}", "bad_argument", "replace")
		refuses("{clipboard|replace:a,b,c}", "bad_argument", "replace")
	end)

	helpers.it("lets `between` start at the beginning of the text", function()
		helpers.assert_eq(typed("{clipboard|between:,/}", "ab/cd"), "ab")
		refuses("{clipboard|between:a}", "bad_argument", "between")
	end)

	helpers.it("refuses a regex that is empty or cannot be read", function()
		refuses("{clipboard|regex:}", "bad_regex", "regex")
		refuses("{clipboard|regex:(}", "bad_regex", "regex")
		helpers.assert_eq(typed("{clipboard|regex:b+}", "abbc"), "bb")
	end)

	helpers.it("takes only the listed values of a choice", function()
		helpers.assert_eq(typed("{clipboard|quote:curly}", "a"), "\226\128\156a\226\128\157")
		helpers.assert_eq(typed("{clipboard|quote:german}", "a"), "\226\128\158a\226\128\156")
		helpers.assert_eq(typed("{clipboard|quote}", "a"), "\"a\"")
		refuses("{clipboard|quote:round}", "bad_argument", "quote")
		refuses("{clipboard|sort_lines:up}", "bad_argument", "sort_lines")
	end)

	helpers.it("accepts a sending filter only at the end", function()
		refuses("{clipboard|paste|upper}", "bad_argument", "paste")
		refuses("{clipboard|open|upper}", "bad_argument", "open")
		helpers.assert_eq(typed("{clipboard|upper|paste}", "a"), "A")
	end)
end)

helpers.describe("template filter tags: which values take filters (hotstring-templates)", function()
	helpers.it("filters a text, a time, a generated value and a stored one", function()
		helpers.assert_eq(typed("{clipboard|upper}", "a"), "A")
		helpers.assert_eq(typed("{weekday|upper}"), "WEDNESDAY")
		helpers.assert_eq(typed("{lorem:2|upper}"), "LOREM IPSUM.")
		helpers.assert_eq(typed("{set:x=a}{get:x|upper}"), "A")
	end)

	helpers.it("refuses a filter on a key press", function()
		refuses("{enter|upper}", "unexpected_argument", "enter")
		refuses("{beep|upper}", "unexpected_argument", "beep")
	end)
end)
