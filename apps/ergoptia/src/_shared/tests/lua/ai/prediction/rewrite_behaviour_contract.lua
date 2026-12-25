--- _shared/tests/lua/ai/prediction/rewrite_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Rewrite Helpers Behaviour Contract
--- DESCRIPTION:
--- What the shared rewrite helpers promise both Lua drivers: recognising a
--- rewrite prompt, finding the sentence being typed as an exact suffix of the
--- buffer, and budgeting enough tokens to retype it. The spans are written by
--- hand: what they leave out is what the user keeps on screen.
--- ==============================================================================

local M = {}
local MODULE = "ai.engine.prediction.rewrite"
local Rewrite = require(MODULE)
local Shim = require("core.lifecycle.engine.compat.utf8")

local NBSP, NNBSP, ELLIPSIS = "\194\160", "\226\128\175", "\226\128\166"

--- Registers one case per row, comparing a function's answer to the row's.
--- @param helpers table Driver assertions and case registration.
--- @param fn function Function under test, one argument.
--- @param rows table Rows { label, input, expected }.
local function run_rows(helpers, fn, rows)
	for _, row in ipairs(rows) do
		helpers.it(row[1], function()
			helpers.assert_eq(fn(row[2]), row[3], row[1])
		end)
	end
end





-- ===================================
-- ===================================
-- ======= 1/ Rewrite Profiles =======
-- ===================================
-- ===================================

--- Registers the prompt and profile recognition cases.
--- @param helpers table Driver assertions and case registration.
local function run_recognition(helpers)
	helpers.describe("Shared rewrite prompt recognition", function()
		run_rows(helpers, Rewrite.is_rewrite_prompt, {
			{ "a prompt asking for the tag is a rewrite", "Answer with REWRITE: <text>", true },
			{ "the tag may open the prompt", "REWRITE: <text>", true },
			{ "the tag is matched exactly", "rewrite: <text>", false },
			{ "a continuation prompt is not", "Continue the text.", false },
			{ "a missing prompt is not", nil, false },
			{ "a number is not a prompt", 42, false },
		})
		run_rows(helpers, Rewrite.is_rewrite_profile, {
			{ "a raw prompt makes a rewrite profile", { raw_prompt = "REWRITE:" }, true },
			{ "a system prompt makes a rewrite profile", { system_single = "REWRITE:" }, true },
			{ "a profile without the tag is not", { raw_prompt = "a", system_single = "b" }, false },
			{ "a missing profile is not", nil, false },
			{ "a number is not a profile", 42, false },
		})
	end)
end





-- =====================================
-- =====================================
-- ======= 2/ Current Sentence =========
-- =====================================
-- =====================================

--- Registers the sentence span cases.
--- @param helpers table Driver assertions and case registration.
local function run_span(helpers)
	local rows = {
		{ "an empty buffer has no sentence", "", "" },
		{ "spacing alone has no sentence", "  \n ", "" },
		{ "punctuation alone has no sentence", "...", "" },
		{ "one character is a sentence", "a", "a" },
		{ "leading spacing is left out", "   abc", "abc" },
		{ "a leading line break is left out", "\nabc", "abc" },
		{ "a period then a space starts a sentence", "Salut. Ca va", "Ca va" },
		{ "an exclamation mark ends a sentence", "Ok! Et toi", "Et toi" },
		{ "a question mark ends a sentence", "Qui? Moi", "Moi" },
		{ "an ellipsis ends a sentence", "Bon" .. ELLIPSIS .. " Suite", "Suite" },
		{ "a buffer may open on a terminator", ". abc", "abc" },
		{ "a just finished sentence is still current", "Oui. Il vient jeudi.", "Il vient jeudi." },
		{ "its final marks and spacing belong to it", "Oui. Jeudi?! ", "Jeudi?! " },
		{ "a terminator without spacing does not split", "3.14 vaut pi", "3.14 vaut pi" },
		{ "a line feed starts a sentence", "une\nligne", "ligne" },
		{ "a carriage return starts a sentence", "une\rligne", "ligne" },
		{ "only the last sentence is taken", "A. B. C", "C" },
		{ "a trailing space keeps the last word apart", "Un. a ", "a " },
		{ "a final period keeps the last word apart", "Un. a.", "a." },
	}
	local kinds = { { "a tab", "\t" }, { "a line feed", "\n" }, { "a carriage return", "\r" },
		{ "a no-break space", NBSP }, { "a narrow no-break space", NNBSP } }
	for _, kind in ipairs(kinds) do
		rows[#rows + 1] = { kind[1] .. " separates two sentences", "Un." .. kind[2] .. "Deux", "Deux" }
		rows[#rows + 1] = { kind[1] .. " may trail a finished sentence",
			"Un. " .. kind[2], "Un. " .. kind[2] }
	end
	rows[#rows + 1] = { "a space may trail a finished sentence", "Un.\t ", "Un.\t " }

	helpers.describe("Shared rewrite sentence span", function()
		run_rows(helpers, Rewrite.sentence_span, rows)

		helpers.it("refuses a buffer that is not a string", function()
			local ok, err = pcall(Rewrite.sentence_span, 42)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "string buffer, got number")
		end)

		-- The LuaJIT shim stops silently instead, so only a refusing library is held to it
		local native = rawget(_G, "utf8")
		if native and not pcall(function() for _ in native.codes("\255") do end end) then
			helpers.it("refuses malformed UTF-8 where the runtime library does", function()
				local ok, err = pcall(Rewrite.sentence_span, "abc\255def")
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), "UTF-8")
			end)
		end
	end)
end





-- ===================================
-- ===================================
-- ======= 3/ UTF-8 Library ==========
-- ===================================
-- ===================================

--- Loads a private copy of the module while the global utf8 is replaced.
--- @param library any Value standing in for the runtime's utf8.
--- @return table module
local function load_with(library)
	local saved_library, saved_module = rawget(_G, "utf8"), package.loaded[MODULE]
	rawset(_G, "utf8", library)
	package.loaded[MODULE] = nil
	local ok, loaded = pcall(require, MODULE)
	rawset(_G, "utf8", saved_library)
	package.loaded[MODULE] = saved_module
	assert(ok, tostring(loaded))
	return loaded
end

--- Registers the choice between the runtime library and the shim.
--- @param helpers table Driver assertions and case registration.
local function run_library(helpers)
	helpers.describe("Shared rewrite UTF-8 library", function()
		helpers.it("uses the runtime library when it is complete", function()
			local used = { codes = 0, char = 0 }
			local library = {
				codes = function(value) used.codes = used.codes + 1; return Shim.codes(value) end,
				char = function(code) used.char = used.char + 1; return Shim.char(code) end,
			}
			helpers.assert_eq(load_with(library).sentence_span("Oui. Été"), "Été")
			helpers.assert_eq(used, { codes = 1, char = 8 })
		end)

		local incomplete = {
			{ "no library", nil },
			{ "a library without char", { codes = Shim.codes } },
			{ "a library without codes", { char = Shim.char } },
		}
		for _, row in ipairs(incomplete) do
			helpers.it("falls back to the shim with " .. row[1], function()
				helpers.assert_eq(load_with(row[2]).sentence_span("Oui. Été"), "Été")
			end)
		end
	end)
end





-- ================================
-- ================================
-- ======= 4/ Token Budget ========
-- ================================
-- ================================

--- Registers the budget and constant cases.
--- @param helpers table Driver assertions and case registration.
local function run_budget(helpers)
	helpers.describe("Shared rewrite token budget", function()
		run_rows(helpers, Rewrite.max_tokens, {
			{ "an empty span gets the floor", "", 64 },
			{ "a missing span gets the floor", nil, 64 },
			{ "a number is measured as empty", 123456789012345678, 64 },
			{ "24 characters still fit the floor", ("a"):rep(24), 64 },
			{ "25 characters take two tokens each plus 16", ("a"):rep(25), 66 },
			{ "characters count, not bytes", ("é"):rep(30), 76 },
		})

		helpers.it("publishes the tag, the terminators and the budget constants", function()
			helpers.assert_eq({ Rewrite.OUTPUT_TAG, Rewrite.SENTENCE_TERMINATORS, Rewrite.MIN_MAX_TOKENS,
				Rewrite.TOKENS_PER_CHAR, Rewrite.TOKEN_BUDGET_OVERHEAD },
				{ "REWRITE:", { ".", "!", "?", ELLIPSIS }, 64, 2, 16 })
		end)
	end)
end





-- ==============================
-- ==============================
-- ======= 5/ Entry Point =======
-- ==============================
-- ==============================

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	run_recognition(helpers)
	run_span(helpers)
	run_library(helpers)
	run_budget(helpers)
end

return M
