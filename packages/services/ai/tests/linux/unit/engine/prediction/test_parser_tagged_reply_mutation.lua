--- tests/unit/ai/engine/prediction/test_parser_tagged_reply_mutation.lua

--- ==============================================================================
--- MODULE: Predictions Read From A Tagged Model Reply
--- DESCRIPTION:
--- A tagged reply corrects the end of the text and continues it. The parser aligns
--- the correction with the text, erases from the first change and types the rest.
--- Each case pins every field of the answer: the characters erased, the text typed,
--- the new words, the preview chunks and the flags, or the refusal and its reason.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("tests.support.ai.engine.parser_report")

local NBSP, NNBSP, reply = Report.NBSP, Report.NNBSP, Report.reply
local Parser, outcome = Report.new()





-- =======================
-- =======================
-- ======= 1/ Tags =======
-- =======================
-- =======================

helpers.describe("parser tagged reply: tags", function()
	Report.each_outcome(outcome, {
		{ "reads bracketed tags", "je vais", "[TAIL_CORRECTED] je vais\n[NEXT_WORDS] au", "delete 0, type [ au], new [ au], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "reads lowercase bracketed tags", "je vai", "[tail_corrected] je vais\n[next_words] au", "delete 0, type [s au], new [ au], corrected=true, regular=true, rewrite=false, chunks {equal:vai|insert:s}" },
		{ "reads lowercase tags with a space before the colon", "je vai",
			"tail_corrected : je vais\nnext_words : au", "delete 0, type [s au], new [ au], corrected=true, regular=true, rewrite=false, chunks {equal:vai|insert:s}" },
		{ "reads NEXT at a line start as NEXT_WORDS", "je vai", "TAIL_CORRECTED: je vais\nNEXT : au", "delete 0, type [s au], new [ au], corrected=true, regular=true, rewrite=false, chunks {equal:vai|insert:s}" },
		{ "reads next at a line start as NEXT_WORDS", "je vai", "TAIL_CORRECTED: je vais\nnext: au", "delete 0, type [s au], new [ au], corrected=true, regular=true, rewrite=false, chunks {equal:vai|insert:s}" },
		{ "does not read NEXT inside a line as a tag", "je vai", "TAIL_CORRECTED: je vais NEXT: au", "refused" },
		{ "stops each value at the end of its line", "je vai",
			"TAIL_CORRECTED: je vais\r\nNEXT_WORDS: au\r\nparc", "delete 0, type [s au], new [ au], corrected=true, regular=true, rewrite=false, chunks {equal:vai|insert:s}" },
		{ "reads the tags in the other order", "je vai", "NEXT_WORDS: au\nTAIL_CORRECTED: je vais", "delete 0, type [s au], new [ au], corrected=true, regular=true, rewrite=false, chunks {equal:vai|insert:s}" },
		{ "removes the closing bracket of each value", "je vai", "TAIL_CORRECTED: je vais ]\nNEXT_WORDS: au ]", "delete 0, type [s au], new [ au], corrected=true, regular=true, rewrite=false, chunks {equal:vai|insert:s}" },
		{ "takes the tail when the correction is missing", "on y va je vais", "NEXT_WORDS: au", "delete 0, type [ au], new [ au], corrected=false, regular=false, rewrite=false, chunks {}", nil, "je vais" },
		{ "takes the tail when the correction is empty", "je vais", "NEXT_WORDS: au\nTAIL_CORRECTED:", "delete 0, type [ au], new [ au], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "removes the tail's words from the next words", "on y va je vais", "NEXT_WORDS: vais au", "delete 0, type [ au], new [ au], corrected=false, regular=false, rewrite=false, chunks {}", nil,
			"je vais" },
		{ "types nothing but the next words when the tail is missing", "a", "NEXT_WORDS: b", "delete 0, type [ b], new [ b], corrected=false, regular=false, rewrite=false, chunks {}", nil, "" },
		{ "keeps the quotes typed around the tail", "\"je vais\"", "NEXT_WORDS: au", "delete 0, type [ au], new [ au], corrected=false, regular=false, rewrite=false, chunks {}", nil, "\"je vais\"" },
		{ "continues an empty text", "", "NEXT_WORDS: au", "delete 0, type [ au], new [ au], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "refuses a correction without next words", "je vai", "TAIL_CORRECTED: je vais", "refused" },
		{ "refuses empty next words", "je vai", "TAIL_CORRECTED: je vais\nNEXT_WORDS:", "refused" },
		{ "refuses next words made of dots", "je vai", reply("je vais", "… ..."), "refused" },
		{ "refuses a tag without its colon", "je vai", "TAIL_CORRECTED je vais", "refused" },
		{ "refuses a next words tag without its colon", "je vai", "NEXT_WORDS au", "refused" },
	})
end)

helpers.describe("parser tagged reply: next words", function()
	Report.each_outcome(outcome, {
		{ "removes dots and ellipses at both ends", "je vais", reply("je vais", "… au. parc ..."), "delete 0, type [ au. parc], new [ au. parc], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "cuts after the maximum", "je vais", reply("je vais", "au parc demain"), "delete 0, type [ au parc], new [ au parc], corrected=false, regular=false, rewrite=false, chunks {}", { max_words = 2 } },
		{ "raises a maximum below the minimum", "je vais", reply("je vais", "a b c d"), "delete 0, type [ a b c], new [ a b c], corrected=false, regular=false, rewrite=false, chunks {}",
			{ min_words = 3, max_words = 2 } },
		{ "does not raise a maximum equal to the minimum", "je vais", reply("je vais", "a b c d"), "delete 0, type [ a b], new [ a b], corrected=false, regular=false, rewrite=false, chunks {}",
			{ min_words = 2, max_words = 2 } },
		{ "removes one repeated word", "je vais", reply("je vais", "vais au"), "delete 0, type [ au], new [ au], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "removes every repeated word", "je vais", reply("je vais", "je vais au"), "delete 0, type [ au], new [ au], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "removes repeated words without looking at case", "je vais", reply("je vais", "JE VAIS au"), "delete 0, type [ au], new [ au], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "removes repeated words of a correction in capitals", "JE VAIS", reply("JE VAIS", "je vais au"), "delete 0, type [ au], new [ au], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "removes repeated words after a space typed by the user", "je vais ", reply("je vais", "vais au"), "delete 0, type [au], new [au], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "removes repeated words joined by a no-break space", "je" .. NBSP .. "vais",
			reply("je" .. NBSP .. "vais", "je vais au"), "delete 0, type [ au], new [ au], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "removes the longest repetition", "a b a b", reply("a b a b", "a b a b c"), "delete 0, type [ c], new [ c], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "removes a repetition across punctuation", "oui, non", reply("oui, non", "oui non bon"), "delete 0, type [ bon], new [ bon], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "removes a repetition written with punctuation", "oui non", reply("oui non", "oui, non bon"), "delete 0, type [ bon], new [ bon], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "keeps the punctuation after a repeated word", "je vais", reply("je vais", "vais, au"), "delete 0, type [, au], new [, au], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "keeps a repeated first word when the next one differs", "x a b", reply("x a b", "a c"), "delete 0, type [ a c], new [ a c], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "keeps a word that only starts like the last one", "je va", reply("je va", "vais au"), "delete 0, type [ vais au], new [ vais au], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "corrects the word when the next words only repeat it", "je vai ", reply("je vais", "vais"), "delete 1, type [s ], new [], corrected=true, regular=false, rewrite=false, chunks {equal:vai|insert:s|equal: }" },
		{ "refuses an erasure that types nothing", "je vaiss", reply("je vais", "vais"), "refused" },
		{ "has nothing to type when every word is repeated", "je vais", reply("je vais", "je vais"), "delete 0, type [], new [], corrected=false, regular=false, rewrite=nil, chunks {}" },
	})
end)

helpers.describe("parser tagged reply: space before the next words", function()
	Report.each_outcome(outcome, {
		{ "adds one after a word", "je vais", reply("je vais", "au"), "delete 0, type [ au], new [ au], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "keeps the space typed by the user", "je vais ", reply("je vais", "au"), "delete 0, type [au], new [au], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "keeps two spaces typed by the user", "je vais  ", reply("je vais", "au"), "delete 0, type [au], new [au], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "does not double a no-break space of the correction", "je vais", reply("je vais" .. NNBSP, "au"), "delete 0, type [<nnbsp>au], new [<nnbsp>au], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "replaces a typed space by the no-break space of the correction", "je vais ",
			reply("je vais" .. NBSP, "au"), "delete 1, type [<nbsp>au], new [<nbsp>au], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "starts an empty text without a leading no-break space", "", reply(NBSP .. "(a)", "b"), "delete 0, type [(a) b], new [(a) b], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "drops a correction made of a no-break space in an empty text", "", reply(NBSP, "(b)"), "delete 0, type [(b)], new [(b)], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "adds none after a dash", "vingt-", reply("vingt-", "deux"), "delete 0, type [deux], new [deux], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "adds none after an apostrophe", "l'", reply("l'", "eau"), "delete 0, type [eau], new [eau], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "adds one after a closing parenthesis", "(a)", reply("(a)", "b"), "delete 0, type [ b], new [ b], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "adds none before a comma", "je vais", reply("je vais", ", au"), "delete 0, type [, au], new [, au], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "adds none before a semicolon", "je vais", reply("je vais", "; au"), "delete 0, type [; au], new [; au], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "adds none before a closing parenthesis", "(je vais", reply("(je vais", ") au"), "delete 0, type [) au], new [) au], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "adds none before a closing brace", "{je vais", reply("{je vais", "} au"), "delete 0, type [} au], new [} au], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "adds none before a closing square bracket", "[je vais", reply("[je vais", "] au"), "delete 0, type [] au], new [] au], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "adds none before a percent sign", "dix", reply("dix", "% au"), "delete 0, type [% au], new [% au], corrected=false, regular=false, rewrite=false, chunks {}" },
		{ "adds one before an opening parenthesis", "je vais", reply("je vais", "(au)"), "delete 0, type [ (au)], new [ (au)], corrected=false, regular=false, rewrite=false, chunks {}" },
	})
end)





-- ==============================
-- ==============================
-- ======= 2/ Corrections =======
-- ==============================
-- ==============================

helpers.describe("parser tagged reply: correction of the last word", function()
	Report.each_outcome(outcome, {
		{ "replaces its last letter", "je envoit", reply("je envoie", "ce mail"), "delete 1, type [e ce mail], new [ ce mail], corrected=true, regular=true, rewrite=false, chunks {equal:envoi|insert:e}" },
		{ "extends it", "je mange", reply("je mangeais", "du pain"), "delete 0, type [ais du pain], new [ du pain], corrected=true, regular=true, rewrite=false, chunks {equal:mange|insert:ais}" },
		{ "shortens it", "je manges", reply("je mange", "du pain"), "delete 1, type [ du pain], new [ du pain], corrected=true, regular=false, rewrite=false, chunks {}" },
		{ "replaces letters in its middle", "bonjuor", reply("bonjour", "toi"), "delete 3, type [our toi], new [ toi], corrected=true, regular=false, rewrite=false, chunks {equal:bonj|insert:ou|equal:r}" },
		{ "replaces its first letter after another word", "le xhat", reply("le chat", "dort"), "delete 4, type [chat dort], new [ dort], corrected=true, regular=false, rewrite=false, chunks {equal:le |insert:c|equal:hat}" },
		{ "replaces the first letter of a single word", "ab", reply("xb", "fin"), "delete 2, type [xb fin], new [ fin], corrected=true, regular=false, rewrite=false, chunks {insert:x|equal:b}" },
		{ "inserts a letter in it", "le chaon", reply("le chaton", "dort"), "delete 2, type [ton dort], new [ dort], corrected=true, regular=false, rewrite=false, chunks {equal:cha|insert:t|equal:on}" },
		{ "adds an accent", "au marche", reply("au marché", "demain"), "delete 1, type [é demain], new [ demain], corrected=true, regular=true, rewrite=false, chunks {equal:march|insert:é}" },
		{ "removes a letter that repeats", "je mangge", reply("je mange", "du"), "delete 2, type [e du], new [ du], corrected=true, regular=false, rewrite=false, chunks {}" },
		{ "doubles a letter", "je done", reply("je donne", "du"), "delete 1, type [ne du], new [ du], corrected=true, regular=false, rewrite=false, chunks {equal:don|insert:n|equal:e}" },
		{ "corrects a single accented letter", "é", reply("è", "fin"), "delete 1, type [è fin], new [ fin], corrected=true, regular=true, rewrite=false, chunks {insert:è}" },
		{ "corrects a word without any ASCII letter", "éà", reply("éù", "fin"), "delete 1, type [ù fin], new [ fin], corrected=true, regular=true, rewrite=false, chunks {equal:é|insert:ù}" },
		{ "corrects a word when the reply leaves out the ones before", "le gros xhat", reply("chat", "dort"), "delete 4, type [chat dort], new [ dort], corrected=true, regular=false, rewrite=false, chunks {equal:gros |insert:c|equal:hat}" },
		{ "shows an accented word as the anchor", "va à xhat", reply("chat", "dort"), "delete 4, type [chat dort], new [ dort], corrected=true, regular=false, rewrite=false, chunks {equal:à |insert:c|equal:hat}" },
		{ "shows the punctuation of the anchor", "le gros, xhat", reply("chat", "dort"), "delete 4, type [chat dort], new [ dort], corrected=true, regular=false, rewrite=false, chunks {equal:gros, |insert:c|equal:hat}" },
		{ "corrects a word followed by a percent sign", "dixx", reply("dix", "%"), "delete 1, type [%], new [%], corrected=true, regular=false, rewrite=false, chunks {}" },
		{ "accepts four changes in ten letters", "un mot abcdefghij", reply("un mot abcdefwxyz", "fin"), "delete 4, type [wxyz fin], new [ fin], corrected=true, regular=true, rewrite=false, chunks {equal:abcdef|insert:wxyz}" },
		{ "accepts one change in a word of two letters", "un mot ab", reply("un mot ax", "fin"), "delete 1, type [x fin], new [ fin], corrected=true, regular=true, rewrite=false, chunks {equal:a|insert:x}" },
	})
end)

-- A word too far from its correction is replaced whole; a nearer one keeps the
-- letters both share. Only the keystrokes are pinned here.
helpers.describe("parser tagged reply: distance between a word and its correction", function()
	local START = "un tres grand mot "
	local ROWS = {
		{ "keeps the shared letters at four changes in ten", "abcdefghij", "abcdwxyzij", 6, "wxyzij fin" },
		{ "replaces the word at five changes in ten", "abcdefghij", "abcvwxyzij", 10, "abcvwxyzij fin" },
		{ "counts letters kept inside the changed part once", "monxabcy", "monzabcw", 5, "zabcw fin" },
		{ "counts one removed letter as one change", "moxaby", "moabw", 4, "abw fin" },
		{ "counts one added letter as one change", "moabw", "moxaby", 3, "xaby fin" },
		{ "counts a letter removed between two kept ones", "monpaxbq", "monrabs", 5, "rabs fin" },
		{ "counts a letter added between two kept ones", "monrabs", "monpaxbq", 4, "paxbq fin" },
		{ "does not take two removed letters for another text", "pbqqq", "rbs", 5, "rbs fin" },
		{ "does not take two added letters for another text", "rbs", "pbqqq", 3, "pbqqq fin" },
		{ "counts every removed letter", "moxxxy", "mow", 6, "mow fin" },
		{ "does not count a repeated letter twice when it grows", "aa", "aaaa", 2, "aaaa fin" },
		{ "does not count a repeated letter twice when it shrinks", "aaaa", "aa", 4, "aa fin" },
		{ "accepts a short word that shares its first letter", "abcd", "ax", 4, "ax fin" },
		{ "looks past the space after the last word", "ab ", "xb", 3, "xb fin" },
	}
	for _, row in ipairs(ROWS) do
		helpers.it(row[1], function()
			local text = START .. row[2]
			local result = Parser.process_prediction(text, text, reply(START .. row[3], "fin"))
			helpers.assert_eq({ result.deletes, result.to_type }, { row[4], row[5] })
		end)
	end

	-- Replacing a token too different costs 1000: cheaper than erasing one and
	-- typing the other from a total of 1000 characters.
	for _, row in ipairs({
		{ "é", "ééééé", "a" }, { "z", "zz", "b" },
	}) do
		helpers.it("keeps the first " .. row[1] .. " of a word replaced by a very long one", function()
			local text, typed_length = START .. row[2] .. " fin", #row[2]:gsub("[\128-\191]", "")
			for _, case in ipairs({ { 999, 0 }, { 1000, 1 } }) do
				local filler = row[3]:rep(case[1] - typed_length - 1)
				local result = Parser.process_prediction(text, text, reply(START .. row[1] .. filler .. " fin", "ok"))
				helpers.assert_eq(result.deletes, typed_length + #" fin" - case[2])
				helpers.assert_eq(result.to_type, (case[2] == 0 and row[1] or "") .. filler .. " fin ok")
			end
		end)
	end
end)

helpers.describe("parser tagged reply: correction before the last word", function()
	Report.each_outcome(outcome, {
		{ "retypes from the change", "je sui la", reply("je suis là", "demain"), "delete 3, type [s là demain], new [ demain], corrected=true, regular=true, rewrite=false, chunks {equal:sui|insert:s|equal: l|insert:à}" },
		{ "retypes the words that follow it", "tres bien", reply("très bien", "merci"), "delete 7, type [ès bien merci], new [ merci], corrected=true, regular=false, rewrite=false, chunks {equal:tr|insert:è|equal:s bien}" },
		{ "inserts a word", "a c", reply("a b c", "d"), "delete 2, type [ b c d], new [ d], corrected=true, regular=false, rewrite=false, chunks {insert: b|equal: c}" },
		{ "adds a word before a corrected letter", "é", reply("a è", "fin"), "delete 1, type [a è fin], new [ fin], corrected=true, regular=true, rewrite=false, chunks {insert:a è}" },
		{ "removes a repeated letter before another correction", "je mangge la", reply("je mange là", "fin"), "delete 5, type [e là fin], new [ fin], corrected=true, regular=true, rewrite=false, chunks {equal:mange l|insert:à}" },
		{ "replaces a space by a punctuation mark", "un mot a b", reply("un mot a!b", "fin"), "delete 2, type [!b fin], new [ fin], corrected=true, regular=false, rewrite=false, chunks {insert:!|equal:b}" },
		{ "inserts an apostrophe", "jai faim", reply("j’ai faim", "ce soir"), "delete 7, type [’ai faim ce soir], new [ ce soir], corrected=true, regular=false, rewrite=false, chunks {equal:j|insert:’|equal:ai faim}" },
		{ "inserts a comma", "a b", reply("a, b", "d"), "delete 2, type [, b d], new [ d], corrected=true, regular=false, rewrite=false, chunks {insert:,|equal: b}" },
		{ "removes a comma", "a, b", reply("a b", "d"), "delete 3, type [ b d], new [ d], corrected=true, regular=false, rewrite=false, chunks {}" },
		{ "replaces a punctuation mark after a word", "a! b", reply("a? b", "c"), "delete 3, type [? b c], new [ c], corrected=true, regular=false, rewrite=false, chunks {equal:a|insert:?|equal: b}" },
		{ "replaces a letter between parentheses", "(a) b", reply("(c) b", "d"), "delete 4, type [c) b d], new [ d], corrected=true, regular=false, rewrite=false, chunks {equal:(|insert:c|equal:) b}" },
		{ "replaces a symbol", "ab€ c", reply("ab¥ c", "d"), "delete 3, type [¥ c d], new [ d], corrected=true, regular=false, rewrite=false, chunks {equal:ab|insert:¥|equal: c}" },
		{ "removes a doubled space", "un tres grand mot  a", reply("un tres grand mot a", "fin"), "delete 2, type [a fin], new [ fin], corrected=true, regular=false, rewrite=false, chunks {insert: |equal:a}" },
		{ "doubles a space", "un tres grand mot", reply("un tres grand  mot", "fin"), "delete 3, type [ mot fin], new [ fin], corrected=true, regular=false, rewrite=false, chunks {insert:  |equal:mot}" },
	})
end)

helpers.describe("parser tagged reply: words left out of the correction", function()
	Report.each_outcome(outcome, {
		{ "shows the first next word as the replacement", "je vais au", reply("je vais", "manger bien vite"), "delete 3, type [ manger bien vite], new [ bien vite], corrected=true, regular=true, rewrite=false, chunks {equal:vais|insert: manger}" },
		{ "shows a single next word as the replacement", "je vais au", reply("je vais", "manger"), "delete 3, type [ manger], new [], corrected=true, regular=false, rewrite=false, chunks {equal:vais|insert: manger}" },
		{ "shows a replacement glued to its dash", "vingt-un", reply("vingt-", "deux trois"), "delete 2, type [deux trois], new [ trois], corrected=true, regular=true, rewrite=false, chunks {equal:vingt-|insert:deux}" },
		{ "keeps the punctuation before the replacement with it", "je vais au", reply("je vais", ", manger bien"), "delete 3, type [, manger bien], new [ bien], corrected=true, regular=true, rewrite=false, chunks {equal:vais|insert:, manger}" },
		{ "reports no new word when none is a word", "je vais au", reply("je vais", "§ §"), "delete 3, type [ § §], new [], corrected=true, regular=false, rewrite=false, chunks {equal:vais|insert: § §}" },
		{ "erases ten characters without a visible correction", "la maison, rouge ab", reply("la maison rouge ab", "fin"), "delete 10, type [ rouge ab fin], new [ fin], corrected=true, regular=false, rewrite=false, chunks {}" },
		{ "refuses eleven characters without a visible correction", "la maison, rouge abc",
			reply("la maison rouge abc", "fin"), "refused | warning: Safety trip: Blocked silent deletion of 11 chars due to orphaned gray chunks." },
		{ "refuses an unseen erasure over the correction's length plus ten",
			"alpha beta gamma delta zzzzzzzzzz omega", reply("blpha beta gamma delta omega", "fin"), "refused | warning: Safety trip: Blocked deletion of 39 chars." },
		{ "accepts an erasure of the correction's length plus ten",
			"alpha beta gamma delta zzzzzzzzz omega", reply("blpha beta gamma delta omega", "fin"), "delete 38, type [blpha beta gamma delta omega fin], new [ fin], corrected=true, regular=false, rewrite=false, chunks {insert:b|equal:lpha beta gamma delta omega}" },
	})
end)

helpers.describe("parser tagged reply: correction of another text", function()
	Report.each_outcome(outcome, {
		{ "refuses a last word that shares no letter", "il fait beau", reply("il fait froid", "ce matin"), "refused | warning: Stale buffer: corrected tail is fully disjoint from the buffer tail — discarding." },
		{ "refuses a single different letter", "a", reply("b", "fin"), "refused | warning: Stale buffer: corrected tail is fully disjoint from the buffer tail — discarding." },
		{ "refuses crossed letters", "ab", reply("ba", "fin"), "refused | warning: Stale buffer: corrected tail is fully disjoint from the buffer tail — discarding." },
		{ "refuses a longer unrelated word", "ab", reply("xyzt", "fin"), "refused | warning: Stale buffer: corrected tail is fully disjoint from the buffer tail — discarding." },
		{ "refuses a shorter unrelated word", "abcd", reply("xy", "fin"), "refused | warning: Stale buffer: corrected tail is fully disjoint from the buffer tail — discarding." },
		{ "looks at the last word before a space", "il fait beau ", reply("il fait froid", "ce"), "refused | warning: Stale buffer: corrected tail is fully disjoint from the buffer tail — discarding." },
		{ "accepts a last word that differs by its case", "un B", reply("un b", "fin"), "delete 1, type [b fin], new [ fin], corrected=true, regular=true, rewrite=false, chunks {equal:un |insert:b}" },
		{ "accepts another punctuation mark at the end", "ab!", reply("ab?", "c"), "delete 1, type [? c], new [ c], corrected=true, regular=true, rewrite=false, chunks {equal:ab|insert:?}" },
		{ "accepts a word before another punctuation mark", "ab", reply("ab!", "c"), "delete 0, type [! c], new [! c], corrected=false, regular=false, rewrite=false, chunks {}" },
	})
end)





-- ===========================
-- ===========================
-- ======= 3/ Rewrites =======
-- ===========================
-- ===========================

helpers.describe("parser tagged reply: rewrites", function()
	Report.each_outcome(outcome, {
		{ "replaces the whole span", "ok pr jd", "REWRITE: Ok pour jeudi", "delete 8, type [Ok pour jeudi], new [], corrected=true, regular=false, rewrite=true, chunks {insert:Ok pour jeudi}" },
		{ "replaces the span at the end of the text", "Salut. ok pr", "REWRITE: ok pour", "delete 2, type [pour], new [], corrected=true, regular=false, rewrite=true, chunks {equal:ok |insert:pour}", nil, "ok pr" },
		{ "reads a bracketed tag and ignores next words", "ok pr", "[Rewrite] ok pour\nNEXT_WORDS: toi", "delete 2, type [pour], new [], corrected=true, regular=false, rewrite=true, chunks {equal:ok |insert:pour}" },
		{ "reads a lowercase tag with a space", "ok pr", "rewrite : ok pour ]", "delete 2, type [pour], new [], corrected=true, regular=false, rewrite=true, chunks {equal:ok |insert:pour}" },
		{ "takes one line", "ok pr", "REWRITE: ok pour\r\ntoi", "delete 2, type [pour], new [], corrected=true, regular=false, rewrite=true, chunks {equal:ok |insert:pour}" },
		{ "leaves out the no-break spaces around the answer", "ok", "REWRITE:" .. NBSP .. "«a" .. NBSP, "delete 2, type [«a], new [], corrected=true, regular=false, rewrite=true, chunks {insert:«a}" },
		{ "erases a first word left out", "oui non", "REWRITE: non", "delete 7, type [non], new [], corrected=true, regular=false, rewrite=true, chunks {equal:non}" },
		{ "erases the last words left out", "a b c", "REWRITE: a", "delete 5, type [a], new [], corrected=true, regular=false, rewrite=true, chunks {insert:a}" },
		{ "adds a word", "a b", "REWRITE: a b c", "delete 0, type [ c], new [], corrected=true, regular=false, rewrite=true, chunks {insert: c}" },
		{ "removes a comma", "a, b", "REWRITE: a b", "delete 3, type [ b], new [], corrected=true, regular=false, rewrite=true, chunks {equal:a b}" },
		{ "keeps the space after the span", "a b ", "REWRITE: c d", "delete 4, type [c d ], new [], corrected=true, regular=false, rewrite=true, chunks {insert:c|equal: |insert:d|equal: }" },
		{ "replaces a single letter", "a", "REWRITE: b", "delete 1, type [b], new [], corrected=true, regular=false, rewrite=true, chunks {insert:b}" },
		{ "ignores the word limits", "a b", "REWRITE: c d e", "delete 3, type [c d e], new [], corrected=true, regular=false, rewrite=true, chunks {insert:c d|equal: |insert:e}", { min_words = 1, max_words = 1 } },
		{ "refuses an unchanged span", "a b", "REWRITE: a b", "refused" },
		{ "refuses an empty rewrite", "a b", "REWRITE:", "refused" },
		{ "refuses an empty rewrite of an indented text, whose spaces stay", "  a b", "REWRITE:", "refused" },
		{ "refuses an empty rewrite of an empty span without a warning", "a", "REWRITE:", "refused", nil, "" },
		{ "refuses to rewrite an empty text", "", "REWRITE: x", "refused | warning: Rewrite refused: the rewritten span is not the end of the context." },
		{ "refuses an empty span", "a", "REWRITE: x", "refused | warning: Rewrite refused: the rewritten span is not the end of the context.", nil, "" },
		{ "refuses a span longer than the text", "a", "REWRITE: x", "refused | warning: Rewrite refused: the rewritten span is not the end of the context.", nil, "b a" },
		{ "refuses a span that is not the end of the text", "a b c", "REWRITE: x", "refused | warning: Rewrite refused: the rewritten span is not the end of the context.", nil, "a b" },
		{ "replaces a span longer than the alignment window", ("abcd "):rep(20) .. "fin", "REWRITE: ok", "delete 103, type [ok], new [], corrected=true, regular=false, rewrite=true, chunks {insert:ok}" },
	})
end)
