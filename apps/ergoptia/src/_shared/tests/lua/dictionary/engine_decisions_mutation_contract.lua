--- _shared/tests/lua/dictionary/engine_decisions_mutation_contract.lua

--- ==============================================================================
--- MODULE: Dictionary Engine Decisions Contract (Shared)
--- DESCRIPTION:
--- The correction and completion decisions over small synthetic dictionaries:
--- every threshold on both sides, the margin, the ties and the typed case.
--- ==============================================================================

local helpers, engine_with, active, EN, BOTH, assert_nothing, correction, completion





-- =============================
-- =============================
-- ======= 4/ Correction =======
-- =============================
-- =============================

local function correction_guard_cases()
	helpers.it("gives the reason corrections are off", function()
		local engine = engine_with({ en = { accents = { "abe\tabé" } } })
		assert_nothing("why", engine:correct("abe", { candidates = { "en" }, guards = {}, autocorrect = false, reason = "why" }))
	end)

	helpers.it("leaves alone what is not a word", function()
		local engine = engine_with({ en = {} })
		for _, typed in ipairs({ "ab1", "abC", "ab c" }) do assert_nothing("not_a_word", engine:correct(typed, EN)) end
		assert_nothing("empty", engine:correct("", EN))
		assert_nothing("empty", engine:correct(nil, EN))
		assert_nothing("empty", engine:correct(123, EN))
		assert_nothing("empty", engine:correct({}, EN))
	end)

	helpers.it("corrects from the shortest allowed word, counted in letters", function()
		local engine = engine_with({ en = { accents = { "ee\téé", "eea\tééa" } } })
		assert_nothing("too_short", engine:correct("éé", EN))
		helpers.assert_eq(engine:correct("eea", EN), correction("ééa", 3, "accent", "en"))
	end)

	helpers.it("never touches a word of a typed language", function()
		local engine = engine_with({ en = { accents = { "abe\tabé" } }, fr = { lexicon = { "ab\tabc abe" } } })
		assert_nothing("known_word", engine:correct("abe", active({ "en" }, { "en", "fr" })))
		assert_nothing("known_word", engine:correct("ABE", active({ "en" }, { "en", "fr" })))
		helpers.assert_eq(engine:correct("abe", EN), correction("abé", 3, "accent", "en"))
	end)

	helpers.it("answers for a word of no language", function()
		local engine = engine_with({ en = { frequent = { "50\tabc" }, lexicon = { "ab\tabc" } } })
		helpers.assert_eq(engine:_exists({ lower = { "a", "b", "d" }, word = "abd" }, { "en" }), false)
		helpers.assert_eq(engine:_exists({ lower = { "a", "b", "c" }, word = "abc" }, { "en" }), true)
		helpers.assert_eq({ engine:_frequency("abd", { "en" }) }, {})
		helpers.assert_eq({ engine:_frequency("abc", { "en" }) }, { 50, "en" })
	end)

	helpers.it("looks up a one-letter word in the shard of that letter", function()
		local engine = engine_with({ en = { lexicon = { "a\ta" }, accents = { "a\tb", "c\tb" } } },
			{ correction = { min_word_length = 1 } })
		assert_nothing("known_word", engine:correct("a", EN))
		helpers.assert_eq(engine:correct("c", EN), correction("b", 1, "accent", "en"))
	end)

	helpers.it("restores accents in the typed case, before any other edit", function()
		local engine = engine_with({ en = { frequent = { "30\tébée", "60\tebeed" }, accents = { "ebee\tébée", "coeb\tcœb" } } })
		helpers.assert_eq(engine:correct("ebee", EN), correction("ébée", 4, "accent", "en"))
		helpers.assert_eq(engine:correct("Ebee", EN), correction("Ébée", 4, "accent", "en"))
		helpers.assert_eq(engine:correct("EBÉE", EN), correction("ÉBÉE", 4, "accent", "en"))
		helpers.assert_eq(engine:correct("coeb", EN), correction("cœb", 4, "accent", "en"))
	end)

	helpers.it("restores the accents of the language where the word is most frequent", function()
		local function restored(en, fr)
			return engine_with({ en = { frequent = en, accents = { "abe\tabé" } }, fr = { frequent = fr, accents = { "abe\tàbe" } } })
				:correct("abe", BOTH)
		end
		helpers.assert_eq(restored({ "40\tabé" }, { "41\tàbe" }), correction("àbe", 3, "accent", "fr"))
		helpers.assert_eq(restored({ "41\tabé" }, { "40\tàbe" }), correction("abé", 3, "accent", "en"))
		helpers.assert_eq(restored({ "40\tabé" }, { "40\tàbe" }), correction("abé", 3, "accent", "en"), "first on a tie")
		helpers.assert_eq(restored({}, { "1\tàbe" }), correction("àbe", 3, "accent", "fr"), "a rare word counts as zero")
		helpers.assert_eq(restored({}, { "0\tàbe" }), correction("abé", 3, "accent", "en"), "zero ties with a rare word")
		local engine = engine_with({ en = {}, fr = { accents = { "abe\tàbe" } } })
		helpers.assert_eq(engine:correct("abe", BOTH), correction("àbe", 3, "accent", "fr"),
			"a language without this accent does not count")
	end)
end

local function edit_correction_cases()
	helpers.it("searches edits only from the length allowed", function()
		local engine = engine_with({ en = { frequent = { "50\tabd abcd" } } })
		assert_nothing("no_candidate", engine:correct("abt", EN))
		helpers.assert_eq(engine:correct("abct", EN), correction("abcd", 4, "edit", "en"))
	end)

	helpers.it("writes an edit in the typed case and erases the typed letters", function()
		local engine = engine_with({ en = { alphabet = "abcdeét", frequent = { "50\tébcd" } } })
		helpers.assert_eq(engine:correct("Ébct", EN), correction("Ébcd", 4, "edit", "en"))
		helpers.assert_eq(engine:correct("ÉBCDT", EN), correction("ÉBCD", 5, "edit", "en"))
	end)

	helpers.it("never proposes a word rarer than the floor", function()
		helpers.assert_eq(engine_with({ en = { frequent = { "30\tabcd" } } }):correct("abct", EN),
			correction("abcd", 4, "edit", "en"))
		assert_nothing("no_candidate", engine_with({ en = { frequent = { "29\tabcd" } } }):correct("abct", EN))
	end)

	helpers.it("needs the margin after costs over the second candidate", function()
		-- « abtc » is a transposition (5), « abcd » another edit (11).
		local function corrected(second)
			return engine_with({ en = { frequent = { "50\tabtc", second .. "\tabcd" } } }):correct("abct", EN)
		end
		helpers.assert_eq(corrected("46"), correction("abtc", 4, "edit", "en"))
		assert_nothing("ambiguous", corrected("47"))
	end)

	helpers.it("compares the two best candidates, whatever the others are", function()
		local engine = engine_with({ en = { frequent = { "60\tabcd", "55\tabcc", "31\tabce", "30\tabca" } } })
		assert_nothing("ambiguous", engine:correct("abct", EN))
		engine = engine_with({ en = { frequent = { "60\tabcd", "50\tabcc", "49\tabce", "30\tabca" } } })
		helpers.assert_eq(engine:correct("abct", EN), correction("abcd", 4, "edit", "en"))
	end)

	helpers.it("orders candidates by score, then alphabetically", function()
		local no_margin = { correction = { edit_margin_zipf10 = 0 } }
		-- Several ties, so an arbitrary order cannot be right each time.
		for _, stem in ipairs({ "abc", "dbc", "ebd", "dcb", "cec", "bdc" }) do
			local tied = engine_with({ en = { frequent = { "50\t" .. stem .. "e " .. stem .. "b " .. stem .. "d " .. stem .. "a" } } },
				no_margin)
			helpers.assert_eq(tied:correct(stem .. "t", EN), correction(stem .. "a", 4, "edit", "en"))
		end
		local engine = engine_with({ en = { frequent = { "50\tabcb abce abcc", "51\tabcd" } } }, no_margin)
		helpers.assert_eq(engine:correct("abct", EN), correction("abcd", 4, "edit", "en"))
	end)

	helpers.it("takes an edit from the language where it is most frequent", function()
		local function corrected(en, fr)
			return engine_with({ en = { frequent = { en .. "\tabcd" } }, fr = { frequent = { fr .. "\tabcd" } } })
				:correct("abct", BOTH)
		end
		helpers.assert_eq(corrected("40", "41"), correction("abcd", 4, "edit", "fr"))
		helpers.assert_eq(corrected("41", "40"), correction("abcd", 4, "edit", "en"))
		helpers.assert_eq(corrected("40", "40"), correction("abcd", 4, "edit", "en"), "first on a tie")
		helpers.assert_eq(corrected("29", "30"), correction("abcd", 4, "edit", "fr"), "the floor applies to the best")
	end)

	helpers.it("tries each letter of the candidates' alphabets once", function()
		local engine = engine_with({ en = { alphabet = "abc", frequent = { "50\tabcé" } }, fr = { alphabet = "caéc" } })
		assert_nothing("no_candidate", engine:correct("abct", EN))
		local alphabets, edits = {}, engine._edits
		engine._edits = function(self, lower, alphabet)
			alphabets[#alphabets + 1] = alphabet
			return edits(self, lower, alphabet)
		end
		helpers.assert_eq(engine:correct("abct", BOTH), correction("abcé", 4, "edit", "en"))
		helpers.assert_eq(alphabets, { { "a", "b", "c", "é" } })
	end)
end





-- =============================
-- =============================
-- ======= 5/ Completion =======
-- =============================
-- =============================

local function unfinished_word_cases()
	helpers.it("leaves alone the start of a longer word at least as likely as the correction", function()
		-- « abcd » is another edit (11); the longer word competes at 20.
		local function corrected(longer_z, completions, french)
			local dictionaries = { en = { frequent = { "50\tabcd", longer_z .. "\tabctde" }, completions = completions } }
			if french then
				dictionaries.fr = { frequent = { french .. "\tabctee" }, completions = { "abc\tabctee\tabctee" } }
			end
			return engine_with(dictionaries):correct("abct", french and BOTH or EN)
		end
		local fixed = correction("abcd", 4, "edit", "en")
		local listed = { "abc\tabcdd abctde\tabcdd abctde" }
		helpers.assert_eq(corrected("49", listed), fixed, "the longer word is too rare")
		assert_nothing("unfinished", corrected("50", listed))
		helpers.assert_eq(corrected("51", { "abc\tabcddd\tabcddd" }), fixed, "no word starts so")
		helpers.assert_eq(corrected("51", {}), fixed, "no word shares the first letters")
		assert_nothing("unfinished", corrected("49", listed, "51"))
		assert_nothing("unfinished", corrected("51", listed, "49"))
		helpers.assert_eq(corrected("48", listed, "49"), fixed, "too rare in both languages")
	end)

	helpers.it("takes no word of the same length for a longer one", function()
		local engine = engine_with({ en = { frequent = { "50\tabced", "60\tabcét" }, completions = { "abc\tabcet\tabcét" } } })
		helpers.assert_eq(engine:correct("abcet", EN), correction("abced", 5, "edit", "en"))
	end)

	helpers.it("weighs the longer word of the first language when two are as frequent", function()
		local engine = engine_with({ en = { frequent = { "60\tabcte" }, completions = { "abc\tabcte\tabcte" } },
			fr = { frequent = { "60\tabctdd" }, completions = { "abc\tabctdd\tabctdd" } } })
		helpers.assert_eq(engine:correct("abct", BOTH), correction("abcte", 4, "edit", "en"))
	end)

	helpers.it("ends an unfinished word by the letter it lacks", function()
		local engine = engine_with({ en = { frequent = { "60\tabcte" }, completions = { "abc\tabcte\tabcte" } } })
		helpers.assert_eq(engine:correct("abct", EN), correction("abcte", 4, "edit", "en"))
	end)
end

local function completion_form_cases()
	helpers.it("completes nothing for what is not a word or without a language", function()
		local engine = engine_with({ en = { completions = { "abc\tabcde\tabcde" }, frequent = { "50\tabcde" } } })
		assert_nothing("not_a_word", engine:complete("abC", EN))
		assert_nothing("empty", engine:complete("", EN))
		assert_nothing("too_short", engine:complete("ab", active({})))
		assert_nothing("no_language", engine:complete("abc", active({}, { "en" })))
		assert_nothing("no_candidate", engine:complete("abd", EN))
	end)

	helpers.it("completes from the shortest allowed prefix, counted in letters", function()
		local engine = engine_with({ en = { frequent = { "50\tééabc" }, completions = { "ee\teeabc\tééabc", "eea\teeabc\tééabc" } } },
			{ build = { completion_bucket_length = 2 } })
		assert_nothing("too_short", engine:complete("éé", EN))
		helpers.assert_eq(engine:complete("ééa", EN), completion("ééabc", 3, "bc", "en"))
	end)

	helpers.it("keeps the typed case and gives the letters left to type", function()
		local engine = engine_with({ en = { frequent = { "50\tabcde" }, completions = { "abc\tabcde\tabcde" } } })
		helpers.assert_eq(engine:complete("abc", EN), completion("abcde", 3, "de", "en"))
		helpers.assert_eq(engine:complete("Abc", EN), completion("Abcde", 3, "de", "en"))
		helpers.assert_eq(engine:complete("ABC", EN), completion("ABCDE", 3, "DE", "en"))
	end)

	helpers.it("matches without accents and then has no suffix", function()
		local engine = engine_with({ en = { frequent = { "50\tébœdé" }, completions = { "ebo\teboede\tébœdé" } } })
		helpers.assert_eq(engine:complete("ebo", EN), completion("ébœdé", 3, nil, "en"))
		helpers.assert_eq(engine:complete("ebœ", EN), completion("ébœdé", 3, nil, "en"))
		helpers.assert_eq(engine:complete("ébœ", EN), completion("ébœdé", 3, "dé", "en"))
	end)

	helpers.it("offers a word without the accents typed, and no suffix", function()
		local engine = engine_with({ en = { frequent = { "50\teabcd" }, completions = { "eab\teabcd\teabcd" } } })
		helpers.assert_eq(engine:complete("éab", EN), completion("eabcd", 3, nil, "en"))
	end)

	helpers.it("adds at least the required letters", function()
		local engine = engine_with({ en = { frequent = { "60\tabcd", "50\tabcde", "40\tabcdet" },
			completions = { "abc\tabcd abcde abcdet\tabcd abcde abcdet" } } })
		helpers.assert_eq(engine:complete("abc", EN), completion("abcde", 3, "de", "en"))
		helpers.assert_eq(engine:complete("abcd", active({ "en" }, {})), completion("abcdet", 4, "et", "en"))
	end)

	helpers.it("takes the first word of the bucket starting with the whole prefix", function()
		local engine = engine_with({ en = { frequent = { "60\tabceee abcaee", "50\tabcdee", "55\tabcdet" },
			completions = { "abc\tabceee abcaee abcdee abcdet\tabceee abcaee abcdee abcdet" } } })
		helpers.assert_eq(engine:complete("abcd", EN), completion("abcdee", 4, "ee", "en"))
	end)
end

local function completion_choice_cases()
	helpers.it("never offers the typed word itself, but offers its accented form", function()
		local overrides = { completion = { min_extra_letters = 0 } }
		local engine = engine_with({ en = { frequent = { "50\tabe abé", "40\tabed" },
			completions = { "abe\tabe abed\tabe abed" } } }, overrides)
		helpers.assert_eq(engine:complete("abe", active({ "en" }, {})), completion("abed", 3, "d", "en"))
		engine = engine_with({ en = { frequent = { "50\tabé" }, completions = { "abe\tabe\tabé" } } }, overrides)
		helpers.assert_eq(engine:complete("abe", EN), completion("abé", 3, nil, "en"))
	end)

	helpers.it("completes in the language where the word is most frequent", function()
		local function completed(en, fr)
			return engine_with({ en = { frequent = { en .. "\tabcde" }, completions = { "abc\tabcde\tabcde" } },
				fr = { frequent = { fr .. "\tabcda" }, completions = { "abc\tabcda\tabcda" } } }):complete("abc", BOTH)
		end
		helpers.assert_eq(completed("40", "41"), completion("abcda", 3, "da", "fr"))
		helpers.assert_eq(completed("41", "40"), completion("abcde", 3, "de", "en"))
		helpers.assert_eq(completed("40", "40"), completion("abcde", 3, "de", "en"), "first on a tie")
		helpers.assert_eq(engine_with({ en = {}, fr = { frequent = { "40\tabcda" }, completions = { "abc\tabcda\tabcda" } } })
			:complete("abc", BOTH), completion("abcda", 3, "da", "fr"), "a language without this bucket is skipped")
	end)

	helpers.it("never completes with a word rarer than the floor", function()
		local function completed(zipf10, floor)
			return engine_with({ en = { frequent = { zipf10 .. "\tabcde" }, completions = { "abc\tabcde\tabcde" } } },
				{ completion = { min_zipf10 = floor } }):complete("abc", EN)
		end
		helpers.assert_eq(completed("0", 0), completion("abcde", 3, "de", "en"), "a floor of zero keeps every word")
		helpers.assert_eq(completed("30", 30), completion("abcde", 3, "de", "en"))
		assert_nothing("no_candidate", completed("29", 30))
	end)

	helpers.it("completes only when the prefix is a rarer word of the typed languages", function()
		local function completed(own, guards)
			return engine_with({ en = { frequent = { "40\tabcde" }, completions = { "abc\tabcde\tabcde" } },
				fr = { frequent = { own .. "\tabc" } } }):complete("abc", active({ "en" }, guards))
		end
		assert_nothing("prefix_is_more_frequent", completed("40", { "en", "fr" }))
		assert_nothing("prefix_is_more_frequent", completed("41", { "en", "fr" }))
		helpers.assert_eq(completed("39", { "en", "fr" }), completion("abcde", 3, "de", "en"))
		helpers.assert_eq(completed("41", { "en" }), completion("abcde", 3, "de", "en"))
	end)
end

return function(shared_helpers)
	helpers = shared_helpers
	local F = require("tests.lua.dictionary.engine_mutation_fixture")(helpers)
	engine_with = F.engine_with
	active = F.active
	EN = F.EN
	BOTH = F.BOTH
	assert_nothing = F.assert_nothing
	correction = F.correction
	completion = F.completion
	correction_guard_cases()
	edit_correction_cases()
	unfinished_word_cases()
	completion_form_cases()
	completion_choice_cases()
end
