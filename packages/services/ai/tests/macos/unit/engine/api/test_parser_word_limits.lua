--- tests/unit/ai/engine/api/test_parser_word_limits.lua

--- ==============================================================================
--- MODULE: Parser Shim Word Limits
--- DESCRIPTION:
--- The macOS parser shim resolves the word limits from the settings store, falls
--- back to the AI defaults per limit, and delegates everything else to the shared
--- parser. The real shared parser runs, so a limit is judged by the words it keeps.
--- ==============================================================================

local helpers = require("tests.helpers")
local Shared = require("ai.engine.api.parser_core")

local eq = helpers.assert_eq
local BLOCK = "TAIL_CORRECTED: typed tail\nNEXT_WORDS: one two three four five six seven"

--- Parses BLOCK under stored settings.
--- @param stored table Settings by logical key.
--- @return table prediction, table parser
local function parse(stored)
	return helpers.with_fresh_modules({
		"ai.engine", "ai.engine.api.parser", "core.fs.adapters.storage",
	}, function()
		package.loaded["ai.engine"] = { DEFAULT_STATE = { llm_min_words = 3, llm_max_words = 5 } }
		package.loaded["core.fs.adapters.storage"] = { get = function(key) return stored[key] end }
		local parser = require("ai.engine.api.parser")
		return parser.process_prediction("the typed tail", "typed tail", BLOCK), parser
	end)
end

helpers.describe("parser shim: word limits", function()
	for _, case in ipairs({
		{ name = "the default maximum", stored = {}, words = "one two three four five" },
		{ name = "the stored maximum", stored = { llm_max_words = 4 }, words = "one two three four" },
		{ name = "a stored maximum kept as text", stored = { llm_max_words = "6" }, words = "one two three four five six" },
		{ name = "the default for an unreadable maximum", stored = { llm_max_words = "many" }, words = "one two three four five" },
		{ name = "the default minimum above a smaller maximum", stored = { llm_max_words = 1 }, words = "one two three" },
		{ name = "the stored minimum above a smaller maximum", stored = { llm_min_words = "2", llm_max_words = 1 }, words = "one two" },
		{ name = "the default for an unreadable minimum", stored = { llm_min_words = "few", llm_max_words = 1 }, words = "one two three" },
		{ name = "no limit for a stored zero", stored = { llm_min_words = 0, llm_max_words = 0 }, words = "one two three four five six seven" },
	}) do
		helpers.it("keeps " .. case.name, function()
			local prediction = parse(case.stored)
			helpers.assert_not_nil(prediction)
			eq(prediction.nw:match("^%s*(.-)%s*$"), case.words)
		end)
	end

	helpers.it("parses the typed text and its tail like the shared parser", function()
		local prediction = parse({})
		local expected = Shared.process_prediction("the typed tail", "typed tail", BLOCK, { min_words = 3, max_words = 5 })
		eq(helpers.deep_equal(prediction, expected), true)
	end)

	helpers.it("delegates every other function to the shared parser", function()
		local _, parser = parse({})
		for _, name in ipairs({ "strip_thinking", "split_blocks", "new_thinking_filter" }) do
			eq(type(parser[name]), "function")
			eq(parser[name], Shared[name])
		end
		eq(rawequal(parser.process_prediction, Shared.process_prediction), false)
	end)
end)
