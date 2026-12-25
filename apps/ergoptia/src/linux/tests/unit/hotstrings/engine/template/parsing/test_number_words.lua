--- tests/unit/hotstrings/engine/template/parsing/test_number_words.lua

--- ==============================================================================
--- MODULE: Template Numbers In Words
--- DESCRIPTION:
--- The words `number_words` types in French and English: the agreements of
--- `cent` and `quatre-vingt`, `et un`, and the scales from a thousand up.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.hotstrings.engine.template.parsing.parsing_world")

--- Asserts the words of each number in a language.
local function spells(language, cases)
	for _, case in ipairs(cases) do
		helpers.assert_eq(World.typed("{clipboard|number_words:" .. language .. "}", case[1]), case[2], case[1])
	end
end

helpers.describe("number_words: French (hotstring-templates)", function()
	helpers.it("writes the numbers below one hundred", function()
		spells("fr", {
			{ "0", "zéro" }, { "17", "dix-sept" }, { "21", "vingt et un" }, { "22", "vingt-deux" },
			{ "70", "soixante-dix" }, { "71", "soixante et onze" }, { "80", "quatre-vingts" },
			{ "81", "quatre-vingt-un" },
		})
		spells("fr-BE", { { "70", "septante" }, { "91", "nonante et un" } })
	end)

	helpers.it("agrees cent only when a noun or nothing follows", function()
		spells("fr", {
			{ "100", "cent" }, { "101", "cent un" }, { "200", "deux cents" }, { "201", "deux cent un" },
			{ "200000", "deux cent mille" }, { "200000000", "deux cents millions" },
		})
	end)

	helpers.it("writes a thousand without `un` and pluralises only the nouns", function()
		spells("fr", {
			{ "1000", "mille" }, { "2000", "deux mille" }, { "80000", "quatre-vingt mille" },
			{ "1000000", "un million" }, { "2000000", "deux millions" }, { "1000001", "un million un" },
		})
	end)

	helpers.it("reads short decimals as a number and long ones digit by digit", function()
		spells("fr", {
			{ "3,14", "trois virgule quatorze" }, { "0,05", "zéro virgule zéro cinq" },
			{ "1,2345", "un virgule deux trois quatre cinq" }, { "-2", "moins deux" },
		})
	end)
end)

helpers.describe("number_words: English and refusals (hotstring-templates)", function()
	helpers.it("writes English decimals digit by digit", function()
		spells("en", { { "0", "zero" }, { "3.14", "three point one four" }, { "101", "one hundred one" } })
		spells("en-GB", { { "101", "one hundred and one" }, { "1005", "one thousand and five" } })
	end)

	helpers.it("refuses a language it cannot write", function()
		World.cancels("{clipboard|number_words}", "unsupported_language", "5", "de")
		World.cancels("{clipboard|amount_words}", "unsupported_language", "5", "de")
	end)

	helpers.it("says why a text cannot be written in words", function()
		World.cancels("{clipboard|number_words}", "bad_number", "abc")
		World.cancels("{clipboard|amount_words}", "bad_number", "$5")
		World.cancels("{clipboard|number_words}", "ambiguous_number", "1,234")
	end)
end)
