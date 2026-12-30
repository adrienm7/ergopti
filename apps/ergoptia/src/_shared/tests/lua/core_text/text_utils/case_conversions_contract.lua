--- _shared/tests/lua/core_text/text_utils/case_conversions_contract.lua

--- ==============================================================================
--- MODULE: Text Utilities Case Conversions Contract
--- DESCRIPTION:
--- Pins the case conversions of utils_core.lua: each scalar converted, the
--- remembered trigger variants and the case a fired replacement takes.
--- ==============================================================================

local M = {}

local Copies = require("tests.lua.core_text.text_utils.module_copies")
local Instructions = require("tests.lua.core.instruction_count")
local private_copy = Copies.over_case_data

local MODULE = "core.text.engine.utils_core"
-- Letters of the text whose conversion must cost less than one instruction each.
local LONG_RUN = 3000
local NNBSP = "\226\128\175"
local NBSP = "\194\160"

--- Lowercase, fold, uppercase and title of a text.
--- @param helpers table Driver test API.
local function register_scalars(helpers)
	local TextUtils = require(MODULE)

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

		helpers.it("an ASCII text converts in one step, not one call a character", function()
			-- Every registered hotstring and every typed tail goes through these.
			for name, row in pairs({
				trig_lower = { "Ab", "ab" }, trig_fold = { "Ab", "ab" }, repl_upper = { "aB", "AB" },
			}) do
				local text, converted = row[1]:rep(LONG_RUN / 2), nil
				local cost = Instructions.of(function() converted = TextUtils[name](text) end)
				helpers.assert_eq(converted, row[2]:rep(LONG_RUN / 2), name)
				helpers.assert_true(cost < LONG_RUN, name .. " costs less than one instruction a character: " .. cost)
			end
		end)

		helpers.it("trig_fold needs no fold table for ASCII text", function()
			local text = private_copy({ upper = {}, lower = {}, simple_fold = {} })
			helpers.assert_eq(text.trig_fold("ABC"), "abc", "ASCII folds to its lowercase")
			helpers.assert_eq(text.trig_fold("É"), "É", "a character without a fold stays as it is")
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

--- Every typed form of a trigger.
--- @param helpers table Driver test API.
local function register_variants(helpers)
	local TextUtils = require(MODULE)

	helpers.describe("text_utils: trigger variants", function()
		helpers.it("trig_upper gives every punctuation variant in table order", function()
			helpers.assert_eq(TextUtils.trig_upper("aé★1"), { "AÉ★1" })
			helpers.assert_eq(TextUtils.trig_upper(""), { "" })
			helpers.assert_eq(TextUtils.trig_upper(42), { "" }, "no text has one empty variant")
			helpers.assert_eq(TextUtils.trig_upper(".a'"), {
				NNBSP .. ":A" .. NNBSP .. "?", NNBSP .. ":A" .. NBSP .. "?", NNBSP .. ":A'",
				NBSP .. ":A" .. NNBSP .. "?", NBSP .. ":A" .. NBSP .. "?", NBSP .. ":A'",
				".A" .. NNBSP .. "?", ".A" .. NBSP .. "?", ".A'",
			}, "each sign shifted or as it is, every sign shifted first")
			helpers.assert_eq(#TextUtils.trig_upper(("'"):rep(4)), 81, "four signs take every form")
			helpers.assert_eq(TextUtils.trig_upper(("a'"):rep(5)), { ("A'"):rep(5) },
				"beyond four signs only the trigger as it is, or its forms would freeze the start")
		end)

		helpers.it("(trigger-malformed-bytes) trig_upper keeps the bytes that form no character", function()
			for _, case in ipairs({
				{ "\128a", "\128A" }, { "a\255b", "A\255B" }, { "\192é\245", "\192É\245" }, { "a\195", "A\195" }, { "\128\129", "\128\129" },
				{ "\0a", "\0A" },
			}) do helpers.assert_eq(TextUtils.trig_upper(case[1]), { case[2] }, ("%q"):format(case[1])) end
		end)

		helpers.it("trig_title raises the first scalar and lowers the rest", function()
			helpers.assert_eq(TextUtils.trig_title("éCOLE"), { "École" })
			helpers.assert_eq(TextUtils.trig_title("a"), { "A" })
			helpers.assert_eq(TextUtils.trig_title(".AB"), { NNBSP .. ":ab", NBSP .. ":ab", ".ab" })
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
	end)
end

--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
function M.register(helpers)
	register_scalars(helpers)
	register_variants(helpers)
end

return M
