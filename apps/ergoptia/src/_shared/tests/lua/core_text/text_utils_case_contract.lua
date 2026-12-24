--- _shared/tests/lua/core_text/text_utils_case_contract.lua

--- ==============================================================================
--- MODULE: Text Utilities Case Contract
--- DESCRIPTION:
--- Pins the case tables and conversions of _shared/core/text/engine/utils_core.lua
--- on both Lua runners: which generated Unicode pairs a load admits, the French
--- shifted punctuation, word characters, memoised variants, and the case a fired
--- replacement takes. Private copies keep changed tables away from other suites.
--- ==============================================================================

local M = {}

local MODULE = "core.text.engine.utils_core"
local CASE_DATA = "core.text.engine.unicode_case.data"

local NNBSP = "\226\128\175"
local NBSP = "\194\160"

-- The French pairs the module owns, whatever the generated data holds.
local FRENCH_PAIRS = {
	["à"] = "À", ["â"] = "Â", ["ä"] = "Ä", ["é"] = "É", ["è"] = "È", ["ê"] = "Ê", ["ë"] = "Ë",
	["î"] = "Î", ["ï"] = "Ï", ["ô"] = "Ô", ["ö"] = "Ö", ["ù"] = "Ù", ["û"] = "Û", ["ü"] = "Ü",
	["ç"] = "Ç", ["œ"] = "Œ", ["æ"] = "Æ",
}

--- Loads a private copy of the module, optionally over other case data, and
--- leaves the package cache as it found it.
--- @param case_data table|nil Replacement for the generated case data.
--- @return table The private module copy.
local function private_copy(case_data)
	local saved_module, saved_data = package.loaded[MODULE], package.loaded[CASE_DATA]
	package.loaded[MODULE] = nil
	if case_data then package.loaded[CASE_DATA] = case_data end
	local ok, result = pcall(require, MODULE)
	package.loaded[MODULE], package.loaded[CASE_DATA] = saved_module, saved_data
	if not ok then error(result, 0) end
	return result
end

--- The French pairs completed by others, optionally from upper to lower.
local function french_with(extra, reversed)
	local pairs_table = {}
	for lower, upper in pairs(FRENCH_PAIRS) do
		if reversed then pairs_table[upper] = lower else pairs_table[lower] = upper end
	end
	for key, value in pairs(extra) do pairs_table[key] = value end
	return pairs_table
end

--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
function M.register(helpers)
	local TextUtils = require(MODULE)

	helpers.describe("text_utils: case tables", function()
		helpers.it("completes the French pairs with single-scalar non-ASCII pairs only", function()
			local text = private_copy({
				-- "\127" is the last ASCII byte and "\128" the first byte above it.
				upper = { ["á"] = "Á", ["é"] = "X", ["ß"] = "SS", ["a"] = "A", ["\127"] = "B", ["\128"] = "C" },
				lower = { ["Á"] = "á", ["É"] = "x", ["İ"] = "i\204\135", ["A"] = "a", ["\127"] = "b", ["\128"] = "c" },
				simple_fold = {},
			})
			helpers.assert_eq(text.UPPER_LETTERS, french_with({ ["á"] = "Á", ["\128"] = "C" }),
				"a French pair wins, and ASCII and multi-scalar pairs are refused")
			helpers.assert_eq(text.LOWER_LETTERS, french_with({ ["Á"] = "á", ["\128"] = "c" }, true),
				"a French pair wins, and ASCII and multi-scalar pairs are refused")
		end)

		helpers.it("pairs the shifted French punctuation with both no-break spaces", function()
			local text = private_copy({ upper = {}, lower = {}, simple_fold = {} })
			helpers.assert_eq(text.UPPER_TRIGGERS, french_with({
				["'"] = { NNBSP .. "?", NBSP .. "?" },
				[","] = { NNBSP .. ":", NNBSP .. ";", NBSP .. ":", NBSP .. ";" },
				["."] = { NNBSP .. ":", NBSP .. ":" },
			}), "triggers take the letters and the shifted punctuation")
			helpers.assert_eq(text.UPPER_LETTERS, french_with({}), "replacement letters take no punctuation")
		end)
	end)

	helpers.describe("text_utils: letters and word characters", function()
		helpers.it("is_letter_char accepts letters of either case and digits", function()
			for _, row in ipairs({
				{ "a", true }, { "Z", true }, { "5", true }, { "é", true }, { "É", true }, { "я", true }, { "Я", true },
				{ " ", false }, { "-", false }, { "★", false }, { "’", false }, { "", false },
			}) do
				helpers.assert_eq(TextUtils.is_letter_char(row[1]), row[2], "letter " .. row[1])
			end
			helpers.assert_eq(TextUtils.is_letter_char(5), false, "a number is no letter")
			helpers.assert_eq(TextUtils.is_letter_char(nil), false, "nil is no letter")
		end)

		helpers.it("is_hotstring_word_char lets a quotation or a no-break space open a word", function()
			local boundaries = {
				"“", "”", "«", "»", NBSP, NNBSP, "‘", "’", "‚", "„", "‹", "›", "「", "『",
			}
			local expected = {}
			for _, character in ipairs(boundaries) do
				expected[character] = true
				helpers.assert_eq(TextUtils.is_hotstring_word_char(character), false, "word opener " .. character)
			end
			helpers.assert_eq(TextUtils.HOTSTRING_QUOTE_WORD_BOUNDARIES, expected, "no other character opens a word")
		end)

		helpers.it("is_hotstring_word_char claims ASCII words, the at sign and all other non-ASCII", function()
			for _, row in ipairs({
				{ "a", true }, { "Z", true }, { "5", true }, { "_", true }, { "@", true }, { "é", true }, { "★", true },
				-- The last ASCII byte is punctuation; the first byte above it is not ASCII.
				{ "\127", false }, { "\128", true },
				{ " ", false }, { "-", false }, { "'", false }, { ".", false }, { "", false },
				{ "ab", false }, { " a", false }, { "a ", false },
			}) do
				helpers.assert_eq(TextUtils.is_hotstring_word_char(row[1]), row[2], string.format("character %q", row[1]))
			end
			helpers.assert_eq(TextUtils.is_hotstring_word_char(5), false, "a number is no character")
			helpers.assert_eq(TextUtils.is_hotstring_word_char(nil), false, "nil is no character")
		end)
	end)

	helpers.describe("text_utils: trigger and replacement case", function()
		helpers.it("trig_lower, trig_fold and repl_upper convert each scalar", function()
			for _, row in ipairs({
				{ "", "", "", "" }, { "Ab_1", "ab_1", "ab_1", "AB_1" }, { "ÉCOLe", "école", "école", "ÉCOLE" },
				-- Only the fold equates the final sigma with the inner one.
				{ "Σς", "σς", "σσ", "ΣΣ" }, { "★A\0é", "★a\0é", "★a\0é", "★A\0É" }, { "ß", "ß", "ß", "ß" },
			}) do
				helpers.assert_eq(TextUtils.trig_lower(row[1]), row[2], "lowercase of " .. row[1])
				helpers.assert_eq(TextUtils.trig_fold(row[1]), row[3], "fold of " .. row[1])
				helpers.assert_eq(TextUtils.repl_upper(row[1]), row[4], "uppercase of " .. row[1])
			end
			for _, value in ipairs({ 42, false, {} }) do
				helpers.assert_eq(TextUtils.trig_lower(value), "", "no text to lowercase")
				helpers.assert_eq(TextUtils.trig_fold(value), "", "no text to fold")
				helpers.assert_eq(TextUtils.repl_upper(value), "", "no text to uppercase")
				helpers.assert_eq(TextUtils.repl_title(value), "", "no text to title")
			end
		end)

		helpers.it("trig_fold needs no fold table for ASCII text", function()
			local text = private_copy({ upper = {}, lower = {}, simple_fold = {} })
			helpers.assert_eq(text.trig_fold("ABC"), "abc", "ASCII folds to its lowercase")
			helpers.assert_eq(text.trig_fold("É"), "É", "a character without a fold stays as it is")
		end)

		helpers.it("trig_upper gives every punctuation variant in table order", function()
			helpers.assert_eq(TextUtils.trig_upper("aé★1"), { "AÉ★1" })
			helpers.assert_eq(TextUtils.trig_upper(""), { "" })
			helpers.assert_eq(TextUtils.trig_upper(42), { "" }, "no text has one empty variant")
			helpers.assert_eq(TextUtils.trig_upper(".a'"), {
				NNBSP .. ":A" .. NNBSP .. "?", NNBSP .. ":A" .. NBSP .. "?",
				NBSP .. ":A" .. NNBSP .. "?", NBSP .. ":A" .. NBSP .. "?",
			})
		end)

		helpers.it("trig_title raises the first scalar and lowers the rest", function()
			helpers.assert_eq(TextUtils.trig_title("éCOLE"), { "École" })
			helpers.assert_eq(TextUtils.trig_title("a"), { "A" })
			helpers.assert_eq(TextUtils.trig_title(".AB"), { NNBSP .. ":ab", NBSP .. ":ab" })
			helpers.assert_eq(TextUtils.trig_title(""), { "" })
			helpers.assert_eq(TextUtils.trig_title("\128A"), { "\128A" }, "a malformed head stays as it is")
			helpers.assert_eq(TextUtils.trig_title(42), { "" }, "no text has one empty variant")
		end)

		helpers.it("the variants are remembered until the caches are cleared", function()
			local text = private_copy()
			local upper, title, malformed = text.trig_upper("é"), text.trig_title("éa"), text.trig_title("\128")
			text.UPPER_TRIGGERS["é"] = "E"
			helpers.assert_true(rawequal(text.trig_upper("é"), upper), "the uppercase array is shared, not rebuilt")
			helpers.assert_true(rawequal(text.trig_title("éa"), title), "the title array is shared, not rebuilt")
			helpers.assert_true(rawequal(text.trig_title("\128"), malformed), "a malformed trigger is remembered too")
			helpers.assert_nil(text.clear_trig_case_caches())
			helpers.assert_eq(text.trig_upper("é"), { "E" }, "a cleared uppercase cache reads the new mapping")
			helpers.assert_eq(text.trig_title("éa"), { "Ea" }, "a cleared title cache reads the new mapping")
		end)

		helpers.it("repl_title raises the first scalar and keeps the rest", function()
			for _, row in ipairs({ { "éCole", "ÉCole" }, { "aBC", "ABC" }, { "a", "A" }, { "", "" }, { "\128a", "\128a" } }) do
				helpers.assert_eq(TextUtils.repl_title(row[1]), row[2], string.format("title of %q", row[1]))
			end
		end)

		helpers.it("conform_replacement follows a clean typed case and refuses a mixed one", function()
			for _, row in ipairs({
				{ "été bon", "eb", "eb", "été bon" }, { "été bon", "Eb", "eb", "Été bon" },
				{ "été bon", "EB", "eb", "ÉTÉ BON" }, { "été bon", "eB", "eb", nil }, { "été bon", "autre", "eb", nil },
				-- One letter is both a title and an uppercase form: title wins.
				{ "été bon", "E", "e", "Été bon" }, { "Été Bon", "★", "★", "Été Bon" },
			}) do
				helpers.assert_eq(TextUtils.conform_replacement(row[1], row[2], row[3]), row[4],
					"typed " .. row[2] .. " for " .. row[3])
			end
		end)
	end)
end

return M
