--- _shared/tests/lua/core_text/text_modules/unicode_case_rules_contract.lua

--- ==============================================================================
--- MODULE: Unicode Case Rules Contract
--- DESCRIPTION:
--- Pins the rules of core/text/engine/unicode_case/init.lua at their edges:
--- what one character is, where the Greek final sigma applies, where a title
--- word starts, both toggles and the answer to a value that is not text.
--- ==============================================================================

local M = {}

local CASE = "core.text.engine.unicode_case"

--- Asserts fn over input/expected pairs.
--- @param helpers table Driver test API.
--- @param fn function
--- @param rows table Array of { input, expected }.
local function each(helpers, fn, rows)
	for _, row in ipairs(rows) do
		helpers.assert_eq(fn(row[1]), row[2], string.format("input %q", row[1]))
	end
end

--- Registers what one character and one word boundary are.
--- @param helpers table Driver test API.
local function register_characters(helpers)
	local Case = require(CASE)

	helpers.describe("Unicode case rules: characters", function()
		helpers.it("(unicode-case-rules) names the Unicode version of its mappings", function()
			helpers.assert_eq(Case.UNICODE_VERSION, "17.0")
		end)

		helpers.it("(unicode-case-rules) one character is one UTF-8 sequence of any width", function()
			-- The bounds of each byte range of the sequence pattern.
			for _, one in ipairs({
				"\0", "\1", "a", "\127", "\194\181", "\195\128", "\195\191", "\226\128\148",
				"\244\128\128\128",
			}) do
				helpers.assert_eq(Case.is_single_character(one), true, string.format("%q", one))
			end
			for _, other in ipairs({ "", "ab", "éa", "aé", "\128", "\191", "\193", "\245", "a\128\128b" }) do
				helpers.assert_eq(Case.is_single_character(other), false, string.format("%q", other))
			end
			helpers.assert_eq(Case.is_single_character(nil), false)
			helpers.assert_eq(Case.is_single_character(5), false)
		end)

		helpers.it("(unicode-case-malformed) a truncated or over-long sequence is not one character", function()
			for _, broken in ipairs({
				"\194", "\195", "\226\128", "\244\128\128", "a\128", "\195\169\128", "\224\128\128",
				"\237\160\128", "\244\144\128\128",
			}) do
				helpers.assert_eq(Case.is_single_character(broken), false, string.format("%q", broken))
				helpers.assert_eq(Case.is_word_boundary(broken), false, string.format("%q", broken))
			end
		end)

		helpers.it("(unicode-case-rules) a word boundary is one space or punctuation character", function()
			for _, boundary in ipairs({ " ", "\t", "\n", ".", "'", "-", "«" }) do
				helpers.assert_eq(Case.is_word_boundary(boundary), true, string.format("%q", boundary))
			end
			for _, other in ipairs({ "a", "3", "", "  ", ".." }) do
				helpers.assert_eq(Case.is_word_boundary(other), false, string.format("%q", other))
			end
			helpers.assert_eq(Case.is_word_boundary(nil), false)
		end)
	end)
end

--- Registers the conversions of well formed and broken text.
--- @param helpers table Driver test API.
local function register_conversions(helpers)
	local Case = require(CASE)

	helpers.describe("Unicode case rules: conversions", function()
		helpers.it("(unicode-case-malformed) the character before a stray byte is still converted", function()
			-- One lead byte of each sequence length, each followed by a stray byte.
			each(helpers, Case.upper, {
				{ "a\128", "A\128" }, { "\194\181\128", "Μ\128" }, { "é\128\191b", "É\128\191B" },
				{ "ａ\128", "Ａ\128" }, { "\240\144\144\168\128", "\240\144\144\128\128" }, { "\195", "\195" },
			})
			each(helpers, Case.lower, { { "A\128", "a\128" }, { "É\128", "é\128" }, { "ΟΣ\128", "ος\128" } })
			each(helpers, Case.title, {
				{ "ab\128 cd\128", "Ab\128 Cd\128" }, { "a\128b", "A\128b" }, { " \128ab", " \128Ab" },
				{ "-\128ab", "-\128Ab" }, { "«\128ab", "«\128Ab" }, { "\224\160\176\128ab", "\224\160\176\128Ab" },
			})
			helpers.assert_eq(Case.has_lowercase("A a\128"), true)
			helpers.assert_eq(Case.has_lowercase("é\128"), true)
			helpers.assert_eq(Case.toggle_upper("ab\128"), "AB\128")
		end)

		helpers.it("(unicode-case-rules) conversions keep bytes they cannot map", function()
			helpers.assert_eq(Case.upper("a1\128é\255z"), "A1\128É\255Z")
			helpers.assert_eq(Case.lower("A1\128É\255Z"), "a1\128é\255z")
			helpers.assert_eq(Case.upper("µ\127"), "Μ\127")
		end)

		helpers.it("(unicode-case-rules) a conversion returns one string, empty for a non-text", function()
			for _, name in ipairs({ "upper", "lower", "title", "toggle_upper", "toggle_title" }) do
				for _, value in ipairs({ 5, true, {} }) do
					helpers.assert_eq(Case[name](value), "", name .. " of " .. type(value))
				end
				helpers.assert_eq(Case[name](nil), "", name .. " of nil")
				helpers.assert_eq(Case[name](""), "", name .. " of the empty text")
				helpers.assert_eq(select("#", Case[name]("ab")), 1, name .. " returns the text alone")
			end
			helpers.assert_eq(Case.has_lowercase(nil), false)
			helpers.assert_eq(Case.has_lowercase(5), false)
		end)

		helpers.it("(unicode-case-rules) a lowercase letter is one that still has an uppercase", function()
			for _, text in ipairs({ "a", "ABCd", "éA", "ǅ" }) do
				helpers.assert_eq(Case.has_lowercase(text), true, text)
			end
			for _, text in ipairs({ "", "ABC", "123 !", "É" }) do
				helpers.assert_eq(Case.has_lowercase(text), false, text)
			end
		end)
	end)
end

--- Registers the final sigma, the title words and the toggles.
--- @param helpers table Driver test API.
local function register_words(helpers)
	local Case = require(CASE)

	helpers.describe("Unicode case rules: words", function()
		helpers.it("(unicode-case-rules) sigma is final only after a cased letter and before none", function()
			each(helpers, Case.lower, {
				{ "Σ", "σ" }, { "ΟΣ", "ος" }, { "ΣΑ", "σα" }, { "ΟΣΑ", "οσα" },
				{ "ΟΣ Α", "ος α" }, { "Α Σ", "α σ" }, { "1Σ", "1σ" }, { "ΑΣ1", "ας1" },
				{ "ΣΟΦΟΣ ΟΔΟΣ", "σοφος οδος" },
				-- Apostrophes and marks are looked through on both sides.
				{ "Α'Σ", "α'ς" }, { "ΑΣ'Α", "ασ'α" }, { "ΑΣ'", "ας'" }, { "'Σ", "'σ" },
			})
		end)

		helpers.it("(unicode-case-rules) a title word starts at the start, a space or a dash", function()
			each(helpers, Case.title, {
				{ "ab cd", "Ab Cd" }, { "AB CD", "Ab Cd" }, { "a\tb\nc", "A\tB\nC" }, { "  ab", "  Ab" },
				{ "a-b—c", "A-B—C" }, { "ab.cd", "Ab.cd" }, { "l'été", "L'été" },
				{ "(ab) «cd»", "(Ab) «Cd»" }, { "'ab", "'Ab" },
				{ "3e a", "3e A" }, { "€ab cd", "€ab Cd" }, { "ǆa ǆ", "ǅa ǅ" }, { "ΟΔΟΣ", "Οδος" },
			})
		end)

		helpers.it("(unicode-case-rules) each toggle applied twice goes back", function()
			each(helpers, Case.toggle_upper, { { "abc", "ABC" }, { "AbC", "ABC" }, { "ABC", "abc" }, { "12", "12" } })
			each(helpers, Case.toggle_title, {
				{ "abc de", "Abc De" }, { "ABC DE", "Abc De" }, { "Abc De", "abc de" }, { "Abc de", "Abc De" },
			})
		end)
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
function M.register(helpers)
	register_characters(helpers)
	register_conversions(helpers)
	register_words(helpers)
end

return M
