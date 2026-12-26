--- tests/unit/hotstrings/engine/template/parsing/test_french_marks.lua

--- ==============================================================================
--- MODULE: Template French Marks
--- DESCRIPTION:
--- Where `french_typography` puts its no-break spaces, guillemets and curly
--- apostrophes, and where it leaves a mark as written.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.hotstrings.engine.template.parsing.parsing_world")

local NARROW, FULL = "\226\128\175", "\194\160"

--- Asserts what each clipboard text becomes.
local function becomes(cases)
	for _, case in ipairs(cases) do
		helpers.assert_eq(World.typed("{clipboard|french_typography}", case[1]), case[2], case[1])
	end
end

helpers.describe("french_typography: spaces (hotstring-templates)", function()
	helpers.it("puts a space before a mark that ends a word", function()
		becomes({
			{ "a;", "a" .. NARROW .. ";" }, { "a ; b", "a" .. NARROW .. "; b" }, { "a!", "a" .. NARROW .. "!" },
			{ "a?!", "a" .. NARROW .. "?!" }, { "a : b", "a" .. FULL .. ": b" }, { "a:\nb", "a" .. FULL .. ":\nb" },
		})
	end)

	helpers.it("adds none at the start of a line, after a tab or an opening bracket", function()
		becomes({ { "; a", "; a" }, { "a\t;", "a\t;" }, { "(?)", "(?)" }, { "a\n!", "a\n!" } })
		becomes({ { "\226\128\166 !", "\226\128\166" .. NARROW .. "!" } })
	end)

	helpers.it("spaces a unit after a number only", function()
		becomes({ { "5 %", "5" .. FULL .. "%" }, { "a %", "a %" }, { "5%", "5%" }, { " %", " %" }, { "%", "%" } })
	end)
end)

helpers.describe("french_typography: quotes and apostrophes (hotstring-templates)", function()
	helpers.it("turns a pair of straight quotes into guillemets with their spaces", function()
		becomes({
			{ "\"oui\"", "«" .. FULL .. "oui" .. FULL .. "»" },
			{ "« oui »", "«" .. FULL .. "oui" .. FULL .. "»" },
			{ "\"a\" \"b", "\"a\" \"b" },
			{ "\"ab\"", "«" .. FULL .. "ab" .. FULL .. "»" },
		})
	end)

	helpers.it("types three dots as one ellipsis", function()
		becomes({ { "a...", "a\226\128\166" } })
	end)

	helpers.it("curls an apostrophe before a letter or a guillemet", function()
		becomes({ { "l'été", "l\226\128\153été" }, { "l'\"x\"", "l\226\128\153«" .. FULL .. "x" .. FULL .. "»" } })
		becomes({ { "5'a", "5'a" }, { "a' b", "a' b" } })
	end)
end)

helpers.describe("quote styles (hotstring-templates)", function()
	helpers.it("wraps the text in the two marks of the style", function()
		helpers.assert_eq(World.typed("{clipboard|quote:single}", "a"), "'a'")
		helpers.assert_eq(World.typed("{clipboard|quote:french}", "a"), "«" .. FULL .. "a" .. FULL .. "»")
	end)
end)
