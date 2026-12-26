--- tests/unit/ai/engine/prediction/test_parser_correction_start.lua

--- ==============================================================================
--- MODULE: Where A Correction Starts In The Text
--- DESCRIPTION:
--- A tagged reply may repeat only the end of the text. The parser used to drop
--- every leading erasure of the alignment as text the model had left out, even
--- when it was the word being replaced: "le chta" corrected to "le chat" was typed
--- as "le chtale chat". It also read the typed token of an inserted space, which
--- has none, and stopped on an error. Each case compares the text on screen once
--- the prediction is accepted, or the refusal.
--- ==============================================================================

local helpers = require("tests.helpers")
local TextUtils = require("core.text.engine.utils_core")
local Report = require("tests.support.ai.engine.parser_report")

local NBSP, reply = Report.NBSP, Report.reply
local Parser, outcome = Report.new()

local AMBIGUOUS = "refused | warning: Prediction refused: nothing tells which typed words the correction replaces."

--- Applies a prediction to the text it was made for.
--- @param text string
--- @param block string Reply of the model.
--- @param tail string|nil End of the text the model was asked to correct; all of it by default.
--- @return string|nil screen Text once the prediction is accepted, or nil when refused.
local function accepted(text, block, tail)
	local result = Parser.process_prediction(text, tail or text, block)
	if result == nil then return nil end
	local kept = TextUtils.utf8_len(text) - result.deletes
	return (kept > 0 and TextUtils.utf8_sub(text, 1, kept) or "") .. result.to_type
end

--- Declares one test per { name, text, corrected, next_words, screen, tail } row.
--- @param rows table
local function each_screen(rows)
	for _, row in ipairs(rows) do
		helpers.it(row[1], function()
			helpers.assert_eq(accepted(row[2], reply(row[3], row[4]), row[6]), row[5])
		end)
	end
end





-- =================================
-- =================================
-- ======= 1/ Replaced Words =======
-- =================================
-- =================================

helpers.describe("parser correction start: a replaced word is erased", function()
	each_screen({
		{ "replaces the last word by one too different to share letters", "le chta", "le chat", "dort", "le chat dort" },
		{ "replaces a word before the last one", "le chat noir", "le chien noir", "fin", "le chien noir fin" },
		{ "removes a word the correction leaves out", "a b c", "a c", "d", "a c d" },
		{ "removes a word that resembles the first one", "le la chat", "le chat", "dort", "le chat dort" },
		{ "replaces the first word", "mon vlo ruge", "un velo rouge", "fin", "un velo rouge fin" },
		{ "replaces the last word before a typed space", "le chta ", "le chat", "dort", "le chat dort" },
		{ "replaces the first word of the tail", "je vois le chta", "chat", "dort", "je vois le chat dort", "chta" },
		{ "finds the tail through another spacing", "je vois  le  chta", "un chat", "dort", "je vois  un chat dort", "le chta" },
	})

	helpers.it("never glues the correction to the word it leaves out", function()
		helpers.assert_eq(outcome("un deux trois", reply("un trois", "fin")),
			"refused | warning: Safety trip: Blocked silent deletion of 11 chars due to orphaned gray chunks.")
	end)

	helpers.it("shows the replacement as corrected and the rest as new", function()
		helpers.assert_eq(outcome("le chta", reply("le chat", "dort")),
			"delete 4, type [chat dort], new [ dort], corrected=true, regular=true, rewrite=false, chunks {equal:le |insert:chat}")
		helpers.assert_eq(outcome("le chta ", reply("le chat", "dort")),
			"delete 5, type [chat dort], new [dort], corrected=true, regular=false, rewrite=false, chunks {equal:le |insert:chat|equal: }")
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Words Left Out =======
-- =================================
-- =================================

helpers.describe("parser correction start: text left out is kept", function()
	each_screen({
		{ "keeps the words before a repeated end", "je vois le chat", "le chat", "dort", "je vois le chat dort" },
		{ "starts on the last of two repeated words", "le chat, le chien", "le chien", "dort", "le chat, le chien dort" },
		{ "starts on a word that resembles the first corrected one", "je vois le xhat", "chat", "dort", "je vois le chat dort" },
		{ "keeps the text before the tail when a word is added", "je vais au parc et vais manger", "je vais manger", "fin",
			"je vais au parc et je vais manger fin", "vais manger" },
		{ "keeps the space before an added word", "Bonjour. suis content", "Je suis content", "fin", "Bonjour. Je suis content fin", "suis content" },
		{ "adds a word before the whole text", "suis content", "je suis content", "fin", "je suis content fin" },
	})

	for _, row in ipairs({
		{ "an unrelated word", "je vois le chta", "chat" },
		{ "a word that may be added or replace another", "je vais maison", "à maison" },
		{ "the end of a compound word", "arc-en-ceil", "ciel" },
	}) do
		helpers.it("refuses when the reply starts in the tail with " .. row[1], function()
			helpers.assert_eq(outcome(row[2], reply(row[3], "fin")), AMBIGUOUS)
		end)
	end
end)





-- ==================================
-- ==================================
-- ======= 3/ No-Break Spaces =======
-- ==================================
-- ==================================

helpers.describe("parser correction start: spaces without a typed or corrected token", function()
	each_screen({
		{ "starts an empty text without the space before the correction", "", NBSP .. "a", "b", "a b" },
		{ "adds a word written after a space", "b", NBSP .. "c b", "d", "c b d" },
		{ "ignores a space before an unchanged correction", "a b", NBSP .. "b", "c", "a b c" },
		{ "replaces two typed spaces by a no-break space", "je vais  ", "je vais" .. NBSP, "au", "je vais" .. NBSP .. "au" },
	})

	helpers.it("rewrites a span into a text that starts with a no-break space", function()
		helpers.assert_eq(accepted("b", "REWRITE: " .. NBSP .. "c b"), "c b")
	end)
end)
