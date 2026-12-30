--- _shared/tests/lua/core_text/text_utils/case_tables_contract.lua

--- ==============================================================================
--- MODULE: Text Utilities Case Tables Contract
--- DESCRIPTION:
--- Pins the case tables of utils_core.lua: which generated Unicode pairs a load
--- admits, the French shifted punctuation and the characters that make a word.
--- ==============================================================================

local M = {}

local Copies = require("tests.lua.core_text.text_utils.module_copies")
local private_copy = Copies.over_case_data

local MODULE = "core.text.engine.utils_core"
local NNBSP = "\226\128\175"
local NBSP = "\194\160"

-- The French letters the module owns whatever the generated data holds: each
-- lowercase letter stands above its uppercase one, two bytes apiece.
local FRENCH_LOWER = "àâäéèêëîïôöùûüçœæ"
local FRENCH_UPPER = "ÀÂÄÉÈÊËÎÏÔÖÙÛÜÇŒÆ"

--- The French pairs completed by others, optionally from upper to lower.
--- @param extra table Pairs the French ones are completed with.
--- @param reversed boolean|nil True for uppercase keys.
--- @return table pairs
local function french_with(extra, reversed)
	local completed = {}
	for at = 1, #FRENCH_LOWER, 2 do
		local lower, upper = FRENCH_LOWER:sub(at, at + 1), FRENCH_UPPER:sub(at, at + 1)
		if reversed then completed[upper] = lower else completed[lower] = upper end
	end
	for key, value in pairs(extra) do completed[key] = value end
	return completed
end

--- The admitted pairs.
--- @param helpers table Driver test API.
local function register_tables(helpers)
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
end

--- Letters and word characters.
--- @param helpers table Driver test API.
local function register_words(helpers)
	local TextUtils = require(MODULE)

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
end

--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
function M.register(helpers)
	register_tables(helpers)
	register_words(helpers)
end

return M
