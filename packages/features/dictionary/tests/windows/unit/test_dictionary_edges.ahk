; tests/unit/dictionary/test_dictionary_edges.ahk

; ==============================================================================
; MODULE: Dictionary Decision Edge Tests
; DESCRIPTION:
; The decisions of dictionary/engine/dictionary.ahk where one frequency, one
; letter or one language more changes the answer: the unfinished word, the
; frequency floor at its lowest, the ties, and a prefix that is already a word.
; The engines are small in-memory ones (test_dictionary_decision_gaps.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Unfinished words =======
; ===================================
; ===================================

; The answer to « abcz » when « abcd » (60, one letter away) competes with the
; longer word « abczqq » of this frequency. The margin is 10, both costs are 7.
_DED_Unfinished() {
	Answer(Longer, Zipf) {
		Dict := _DCD_Dict(_DCD_Table("abcd", 60, Longer, Zipf), { Completions: Map("abc", Longer . "`t" . Longer) })
		Result := Dictionary_Correct(_DCD_Engine(Map("xx", Dict)), "abcz", _DCD_Active(["xx"]), &Reason)
		return IsObject(Result) ? Result.Output . Reason : Reason
	}
	AssertEqual("unfinished", Answer("abczqq", 51), "the user may have stopped before its end")
	AssertEqual("abcd", Answer("abczqq", 50), "ten less likely than the correction")
	AssertEqual("abcd", Answer("abcqqq", 90), "a word that starts otherwise")
	Dict := _DCD_Dict(_DCD_Table("abczd", 60), { Completions: Map("abc", "abczd`tabczd") })
	Result := Dictionary_Correct(_DCD_Engine(Map("xx", Dict)), "abcz", _DCD_Active(["xx"]), &Reason)
	AssertEqual("abczd", Result.Output, "the longer word is the correction itself")
	AssertEqual("", Reason)
}
Test("dictionary edges: a word cut short is left alone (dictionary-autocorrect)", _DED_Unfinished)

_DED_LongerWord() {
	Words(Pairs, Keys, Texts := "") => _DCD_Dict(_DCD_Table(Pairs*),
		{ Completions: Map("abc", Keys . "`t" . (Texts == "" ? Keys : Texts)) })
	Engine := _DCD_Engine(Map(
		"aa", Words(["abcd", 90, "abcde", 40, "abcdf", 80], "abcd abcde abcdf"),
		"bb", Words(["abcdg", 40], "abcdg"),
		"cc", Words(["abcdé", 41], "abcde", "abcdé"),
		"dd", _DCD_Dict(_DCD_Table())))
	Find(Languages*) {
		Word := _Dictionary_UnfinishedWord(Engine, "abcd", Languages, &Zipf)
		return Word . "|" . Zipf
	}
	AssertEqual("abcde|40", Find("aa"), "longer than what is typed, the first of the bucket")
	AssertEqual("abcde|40", Find("aa", "bb"), "the first language keeps a tie")
	AssertEqual("abcdé|41", Find("aa", "dd", "cc"), "the most frequent one, as it is written")
	AssertEqual("|", Find("dd"))
	AssertEqual("|", Find())
}
Test("dictionary edges: the longer word is the most frequent of the languages (dictionary-autocorrect)",
	_DED_LongerWord)





; =============================
; =============================
; ======= 2/ Candidates =======
; =============================
; =============================

; At the lowest floor a word that is in no table is still no candidate.
_DED_LowestFloor() {
	for Count in [1, 2, 3] {
		for Candidate in ["abc", "abdc", "abzd", "abcdz"] {
			Dicts := Map(), Languages := []
			loop Count {
				Dicts["l" . A_Index] := _DCD_Dict(A_Index == Count ? _DCD_Table(Candidate, 1) : _DCD_Table())
				Languages.Push("l" . A_Index)
			}
			Engine := _DCD_Engine(Dicts)
			Engine.Constants["correction"]["min_candidate_zipf10"] := 1
			Costs := _Dictionary_Edits(Engine, StrSplit("abcd"), StrSplit("abcdez"), Languages)
			AssertEqual(1, Costs.Count, Candidate . " alone in language " . Count)
			AssertTrue(Costs.Has(Candidate))
		}
	}
	AssertEqual(false, _Dictionary_AnyAbove([Map()], "x", 1))
	AssertEqual(true, _Dictionary_AnyAbove([Map(), Map("x", 1)], "x", 1))
	AssertEqual(0, _Dictionary_Edits(_DCD_Engine(Map()), ["a", "b"], ["a"], []).Count, "no language, no candidate")
	; A floor of zero lets every spelling through the search: only words are answers.
	Answer(Zipf) {
		Engine := _DCD_Engine(Map("xx", _DCD_Dict(_DCD_Table("abcd", Zipf)), "yy", _DCD_Dict(_DCD_Table())))
		Engine.Constants["correction"]["min_candidate_zipf10"] := 0
		Result := Dictionary_Correct(Engine, "abcz", _DCD_Active(["xx", "yy"]), &Reason)
		return IsObject(Result) ? Result.Output : Reason
	}
	AssertEqual("abcd", Answer(5))
	AssertEqual("abcd", Answer(0), "exactly at the floor")
	AssertEqual("no_candidate", Answer(-5), "a word rarer than the floor")
}
Test("dictionary edges: a spelling in no table is no word (dictionary-autocorrect)", _DED_LowestFloor)

_DED_Ties() {
	; Equal scores follow the order of the characters, capitals first.
	Table := _DCD_Table("abcB", 60, "abca", 60)
	Engine := _DCD_Engine(Map("xx", _DCD_Dict(Table, { Alphabet: "Ba" })))
	Engine.Constants["correction"]["edit_margin_zipf10"] := 0
	Result := Dictionary_Correct(Engine, "abcz", _DCD_Active(["xx"]))
	AssertEqual("abcB", Result.Output)
	; A restored word without a frequency loses to one that has the smallest.
	Accents := _DCD_Engine(Map(
		"aa", _DCD_Dict(_DCD_Table(), { Accents: "`nabe`tabé`n" }),
		"bb", _DCD_Dict(_DCD_Table("abè", 1), { Accents: "`nabe`tabè`n" })))
	AssertEqual("abè", Dictionary_Correct(Accents, "abe", _DCD_Active(["aa", "bb"])).Output)
	Zero := _DCD_Engine(Map("aa", _DCD_Dict(_DCD_Table("ab", 0)), "bb", _DCD_Dict(_DCD_Table("ab", -1))))
	AssertEqual(0, _Dictionary_Frequency(Zero, "ab", ["aa", "bb"], &Language), "zero is a frequency")
	AssertEqual("aa", Language)
	AssertEqual("", _Dictionary_Frequency(Zero, "zz", ["aa", "bb"], &Language))
	AssertEqual("", Language, "a word of no language names none")
}
Test("dictionary edges: ties and the smallest frequencies (dictionary-autocorrect)", _DED_Ties)

; A letter typed once instead of twice costs what a double costs, dear or cheap,
; at both ends of the word.
_DED_Doubles() {
	Engine := _DCD_Engine(Map("xx", _DCD_Dict(_DCD_Table("aabcd", 60, "abcdd", 60, "abbcd", 60, "zabcd", 60))))
	Engine.Constants["correction"]["cost_doubled_letter"] := 9
	Costs := _Dictionary_Edits(Engine, StrSplit("abcd"), StrSplit("abcdz"), ["xx"])
	for Candidate, Cost in Map("aabcd", 9, "abcdd", 9, "abbcd", 9, "zabcd", 7)
		AssertEqual(Cost, Costs[Candidate], Candidate)
}
Test("dictionary edges: a letter to double costs a double (dictionary-autocorrect)", _DED_Doubles)

_DED_Shards() {
	Engine := _DCD_Engine(Map("xx", _DCD_Dict(_DCD_Table(), { Lexicon: Map("ab", " ab abc ", "a", " a ") })))
	for Row in [["a", true], ["ab", true], ["abc", true], ["abd", false], ["b", false]]
		AssertEqual(Row[2], _Dictionary_Exists(Engine, { Lower: StrSplit(Row[1]), Word: Row[1] }, ["xx"]), Row[1])
}
Test("dictionary edges: a word is looked up under its first two letters (dictionary-autocorrect)", _DED_Shards)





; ==============================
; ==============================
; ======= 3/ Completions =======
; ==============================
; ==============================

; Constants that offer a word of the same length: the typed word is no offer.
_DED_SameWord() {
	Dict := _DCD_Dict(_DCD_Table("abcde", 90, "abcdé", 50), { Completions: Map("abc", "abcde abcde`tabcde abcdé") })
	Engine := _DCD_Engine(Map("xx", Dict))
	Engine.Constants["completion"]["min_extra_letters"] := 0
	Complete(Typed, Guards) {
		Result := Dictionary_Complete(Engine, Typed, _DCD_Active(["xx"], Guards), &Reason)
		return IsObject(Result) ? Result.Output . "|" . Result.Suffix : Reason
	}
	AssertEqual("abcdé|", Complete("abcde", []), "the next word of the bucket")
	AssertEqual("prefix_is_more_frequent", Complete("abcde", ["xx"]))
	AssertEqual("abcde|", Complete("abcdé", []))
	Dict.Frequent.Delete("abcdé")
	AssertEqual("Dictionary xx: completion « abcdé » is not a frequent word.", _DCS_Error(() => Complete("abcde", [])))
}
Test("dictionary edges: the word already typed is never offered (dictionary-autocorrect)", _DED_SameWord)

_DED_Policy() {
	Show(Selected, Typed, Available) {
		Result := Dictionary_ActiveLanguages(Selected, Typed, Available)
		return _DT_Text(Result.Candidates) . " / " . _DT_Text(Result.Guards) . " / " . Result.Autocorrect . " " . Result.Reason
	}
	AssertEqual("fr / fr / 1 ", Show(["fr"], ["fr"], ["en", "fr"]), "a language is guarded once")
	AssertEqual("fr / fr / 0 typed_language_without_dictionary", Show(["fr", "es"], [], ["fr"]))
	AssertEqual(" / en / 0 no_language", Show(["es"], ["en"], ["en"]))
	AssertEqual(" /  / 0 no_language", Show([], [], []))
}
Test("dictionary edges: the languages of a window (dictionary-autocorrect)", _DED_Policy)
