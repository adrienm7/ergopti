--- tests/unit/ai/engine/prediction/test_parser_user_quotes.lua

--- ==============================================================================
--- MODULE: The Parser Keeps The User's Quotes
--- DESCRIPTION:
--- A reply holding only next words corrects nothing: the quotes of the typed
--- text must stay, though the same quotes around a model's answer are removed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("tests.support.ai.engine.parser_report")

local _, outcome = Report.new()

helpers.describe("parser and typed quotes", function()
	for _, typed in ipairs({ 'il dit "oui"', 'il dit "oui', '"oui" il', '"oui"' }) do
		helpers.it("only appends after " .. typed, function()
			helpers.assert_eq(outcome(typed, "NEXT_WORDS: puis"),
				"delete 0, type [ puis], new [ puis], corrected=false, regular=false, rewrite=false, chunks {}")
		end)
	end
end)
