--- tests/unit/hotstrings/engine/template/parsing/test_amount_words.lua

--- ==============================================================================
--- MODULE: Template Amounts In Words
--- DESCRIPTION:
--- The euros and cents `amount_words` types: which of the two is said, their
--- singular and plural, and `d'euros` after a million.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.hotstrings.engine.template.parsing.parsing_world")

--- Asserts the words of each amount in a language.
local function spells(language, cases)
	for _, case in ipairs(cases) do
		helpers.assert_eq(World.typed("{clipboard|amount_words:" .. language .. "}", case[1]), case[2], case[1])
	end
end

helpers.describe("amount_words (hotstring-templates)", function()
	helpers.it("says the euros, the cents or both", function()
		spells("fr", {
			{ "0", "zéro euro" }, { "0,50", "cinquante centimes" }, { "0,01", "un centime" },
			{ "3", "trois euros" }, { "1,50", "un euro et cinquante centimes" }, { "-2 \226\130\172", "moins deux euros" },
		})
		spells("en", { { "0", "zero euros" }, { "1", "one euro" }, { "1.01", "one euro and one cent" } })
	end)

	helpers.it("puts d' before euros only right after a million or more", function()
		spells("fr", {
			{ "1000", "mille euros" }, { "1000000", "un million d'euros" },
			{ "2000000000", "deux milliards d'euros" }, { "1000001", "un million un euros" },
		})
	end)
end)
