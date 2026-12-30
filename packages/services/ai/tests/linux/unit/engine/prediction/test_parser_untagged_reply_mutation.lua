--- tests/unit/ai/engine/prediction/test_parser_untagged_reply_mutation.lua

--- ==============================================================================
--- MODULE: Predictions Read From An Untagged Model Reply
--- DESCRIPTION:
--- A small model answers without the TAIL_CORRECTED and NEXT_WORDS tags. The parser
--- then takes the first line, removes the words the user already typed, applies the
--- word limits and joins the rest to the caret. Each case pins every field of the
--- answer, or the refusal, on both sides of a boundary.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("tests.support.ai.engine.parser_report")

local NBSP, NNBSP = Report.NBSP, Report.NNBSP
local _, outcome = Report.new()





-- =============================
-- =============================
-- ======= 1/ Reply Text =======
-- =============================
-- =============================

helpers.describe("parser untagged reply: text kept", function()
	Report.each_outcome(outcome, {
		{ "keeps the first line", "", "a b\nc", "delete 0, type [a b], new [a b], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "keeps the first line that has text", "", "\n \n a b\rc", "delete 0, type [a b], new [a b], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "removes a bullet and its spaces", "", "-  a", "delete 0, type [a], new [a], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "removes a run of bullets", "", "•*- a", "delete 0, type [a], new [a], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "removes a bullet glued to its word", "", "-a", "delete 0, type [a], new [a], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "keeps a dash inside the text", "", "a - b", "delete 0, type [a - b], new [a - b], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "refuses a lone bullet", "", "-", "refused" },
		{ "removes only the first run of bullets", "", "- * -", "delete 0, type [* -], new [* -], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "removes dots, ellipses and spaces at both ends", "", "… . a.b . …", "delete 0, type [a.b], new [a.b], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "removes no-break spaces at both ends", "", NBSP .. "a" .. NNBSP, "delete 0, type [a], new [a], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "refuses a reply made of dots", "", " ... … ", "refused" },
		{ "removes a closing square bracket", "", "a b ]", "delete 0, type [a b], new [a b], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "removes a glued closing square bracket", "", "a b]", "delete 0, type [a b], new [a b], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "keeps a square bracket inside the text", "", "a ] b", "delete 0, type [a ] b], new [a ] b], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "refuses a web address", "", "voir www.x", "refused" },
		{ "keeps www without its dot", "", "voir wwwx", "delete 0, type [voir wwwx], new [voir wwwx], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "refuses an http address", "", "voir http", "refused" },
		{ "refuses a truncated closing tag", "", "fin</b", "refused" },
		{ "refuses an empty reply", "a", "", "refused" },
		{ "refuses a missing reply", "a", nil, "refused" },
		{ "refuses a reply that is not a text", "a", 12, "refused" },
		{ "takes a missing text as empty", nil, "a", "delete 0, type [a], new [a], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "takes a text that is not a string as empty", 12, "a", "delete 0, type [a], new [a], corrected=false, regular=false, rewrite=nil, chunks {}" },
	})

	helpers.it("names the input that is not valid UTF-8", function()
		helpers.assert_eq(outcome("\255", "a", nil, "b"), "refused | error: Prediction parser refused invalid UTF-8 in full text.")
		helpers.assert_eq(outcome("a", "a", nil, "\255"), "refused | error: Prediction parser refused invalid UTF-8 in tail text.")
		helpers.assert_eq(outcome("a", "\255", nil, "b"), "refused | error: Prediction parser refused invalid UTF-8 in model output.")
	end)
end)

helpers.describe("parser untagged reply: word limits", function()
	Report.each_outcome(outcome, {
		{ "cuts after the maximum", "", "a b c", "delete 0, type [a b], new [a b], corrected=false, regular=false, rewrite=nil, chunks {}", { max_words = 2 } },
		{ "cuts after one word", "", "a b c", "delete 0, type [a], new [a], corrected=false, regular=false, rewrite=nil, chunks {}", { max_words = 1 } },
		{ "keeps the spacing between the kept words", "", "a  b  c", "delete 0, type [a  b], new [a  b], corrected=false, regular=false, rewrite=nil, chunks {}", { max_words = 2 } },
		{ "keeps exactly the maximum", "", "a b", "delete 0, type [a b], new [a b], corrected=false, regular=false, rewrite=nil, chunks {}", { max_words = 2 } },
		{ "keeps everything at zero", "", "a b c", "delete 0, type [a b c], new [a b c], corrected=false, regular=false, rewrite=nil, chunks {}", { max_words = 0 } },
		{ "keeps everything at zero even with a minimum", "", "a b c", "delete 0, type [a b c], new [a b c], corrected=false, regular=false, rewrite=nil, chunks {}", { min_words = 2, max_words = 0 } },
		{ "accepts exactly the minimum", "", "a b", "delete 0, type [a b], new [a b], corrected=false, regular=false, rewrite=nil, chunks {}", { min_words = 2 } },
		{ "refuses one word fewer than the minimum", "", "a b", "refused", { min_words = 3 } },
		{ "raises a maximum below the minimum", "", "a b c d", "delete 0, type [a b c], new [a b c], corrected=false, regular=false, rewrite=nil, chunks {}", { min_words = 3, max_words = 2 } },
		{ "raises a maximum of one below the minimum", "", "a b c d", "delete 0, type [a b c], new [a b c], corrected=false, regular=false, rewrite=nil, chunks {}", { min_words = 3, max_words = 1 } },
		{ "reads limits given as text", "", "a b c d", "delete 0, type [a b c], new [a b c], corrected=false, regular=false, rewrite=nil, chunks {}", { min_words = "2", max_words = "3" } },
		{ "refuses under a minimum given as text", "", "a", "refused", { min_words = "2" } },
		{ "takes unreadable limits as none", "", "a b", "delete 0, type [a b], new [a b], corrected=false, regular=false, rewrite=nil, chunks {}", { min_words = "x", max_words = "y" } },
	})
end)





-- =====================================
-- =====================================
-- ======= 2/ Join With The Text =======
-- =====================================
-- =====================================

helpers.describe("parser untagged reply: words already typed", function()
	local WORDS = {}
	for index = 1, 22 do WORDS[index] = "mot" .. string.char(96 + index) end

	Report.each_outcome(outcome, {
		{ "removes one repeated word", "je vais", "vais au parc", "delete 0, type [ au parc], new [ au parc], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "removes every repeated word", "je vais", "je vais au", "delete 0, type [ au], new [ au], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "removes the longest of two repetitions", "a a", "a a b", "delete 0, type [ b], new [ b], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "compares without case nor punctuation", "je VAIS,", "Vais au", "delete 0, type [ au], new [ au], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "compares without the reply's punctuation", "je vais", "vais, AU", "delete 0, type [ AU], new [ AU], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "refuses a reply with nothing new", "je vais", "je vais", "refused" },
		{ "refuses a reply whose rest is dots", "je vais", "vais … ]", "refused" },
		{ "keeps a word that only starts like the last one", "je va", "vais au", "delete 0, type [ vais au], new [ vais au], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "keeps a repeated first word when the next one differs", "x a b", "a c d", "delete 0, type [ a c d], new [ a c d], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "keeps words repeated from the middle of the text", "a b x", "a b c", "delete 0, type [ a b c], new [ a b c], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "does not match two punctuation words", "oh !", "! b", "delete 0, type [! b], new [! b], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "removes a repetition of twenty-one words", table.concat(WORDS, " "),
			table.concat(WORDS, " ", 2) .. " fin", "delete 0, type [ fin], new [ fin], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "removes a repetition of a whole text of twenty-one words", table.concat(WORDS, " ", 2),
			table.concat(WORDS, " ", 2) .. " fin", "delete 0, type [ fin], new [ fin], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "looks no further than twenty-one words", table.concat(WORDS, " "),
			table.concat(WORDS, " ") .. " fin", "delete 0, type [ mota motb motc motd mote motf motg moth moti motj motk motl motm motn moto motp motq motr mots mott motu motv fin], new [ mota motb motc motd mote motf motg moth moti motj motk motl motm motn moto motp motq motr mots mott motu motv fin], corrected=false, regular=false, rewrite=nil, chunks {}" },
	})
end)

helpers.describe("parser untagged reply: space before the text", function()
	Report.each_outcome(outcome, {
		{ "adds a space after a word", "a", "b", "delete 0, type [ b], new [ b], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "adds one before a letter that a comma follows", "oui", "a, b", "delete 0, type [ a, b], new [ a, b], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "adds none after a space", "a ", "b", "delete 0, type [b], new [b], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "adds none after a line feed", "a\n", "b", "delete 0, type [b], new [b], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "adds none after a no-break space", "a" .. NBSP, "b", "delete 0, type [b], new [b], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "adds none after a narrow no-break space", "a" .. NNBSP, "b", "delete 0, type [b], new [b], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "adds none after a straight apostrophe", "l'", "eau", "delete 0, type [eau], new [eau], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "adds none after a curly apostrophe", "l’", "eau", "delete 0, type [eau], new [eau], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "adds one after a closing curly quote", "a”", "b", "delete 0, type [ b], new [ b], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "adds none before a comma", "a", ", b", "delete 0, type [, b], new [, b], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "adds none before a semicolon", "a", "; b", "delete 0, type [; b], new [; b], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "adds none before a question mark", "a", "? b", "delete 0, type [? b], new [? b], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "adds none before an exclamation mark", "a", "! b", "delete 0, type [! b], new [! b], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "adds none before a dot left by a repeated word", "je vais", "vais .b", "delete 0, type [.b], new [.b], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "adds none without a text", "", "b", "delete 0, type [b], new [b], corrected=false, regular=false, rewrite=nil, chunks {}" },
		{ "reads the tail when the text is empty", "", "b", "delete 0, type [ b], new [ b], corrected=false, regular=false, rewrite=nil, chunks {}", nil, "a" },
		{ "reads the text rather than the tail", "a ", "b", "delete 0, type [b], new [b], corrected=false, regular=false, rewrite=nil, chunks {}", nil, "a" },
	})
end)
