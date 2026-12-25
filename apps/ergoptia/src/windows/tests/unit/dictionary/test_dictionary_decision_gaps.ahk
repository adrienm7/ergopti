; tests/unit/dictionary/test_dictionary_decision_gaps.ahk

; ==============================================================================
; MODULE: Dictionary Decisions at Their Boundaries (dictionary-autocorrect)
; DESCRIPTION:
; The corrections and completions of dictionary/engine/dictionary.ahk over
; small in-memory dictionaries: the cost of each edit, the frequency floor in
; each language, the margin that calls a word ambiguous, the length limits and
; the reasons for answering nothing.
; ==============================================================================

#Requires AutoHotkey v2.0

_DCD_Charset() {
	Set := { ToLower: Map(), ToUpper: Map(), Folds: Map(), Order: [] }
	for Lower in StrSplit("abcdefghijklmnopqrstuvwxyzé") {
		Upper := Lower == "é" ? "É" : Format("{:U}", Lower)
		Set.ToLower[Lower] := Lower
		Set.ToLower[Upper] := Lower
		Set.ToUpper[Lower] := Upper
		Set.Folds[Lower] := Lower == "é" ? "e" : Lower
	}
	return Set
}

; A frequent table whose keys keep their case, as a loaded dictionary's do.
_DCD_Table(Pairs*) {
	Table := Map()
	Table.CaseSense := true
	if Pairs.Length
		Table.Set(Pairs*)
	return Table
}

_DCD_Dict(Frequent, Options := {}) {
	Has(Name, Default) => Options.HasOwnProp(Name) ? Options.%Name% : Default
	return { Language: Has("Language", "xx"), Frequent: Frequent, Lexicon: Has("Lexicon", Map()),
		Accents: Has("Accents", "`n"), Completions: Has("Completions", Map()),
		AlphabetChars: StrSplit(Has("Alphabet", "abcdefghijklmnopqrstuvwxyz")) }
}

_DCD_Engine(Dicts, Neighbours := Map()) {
	Near := Map()
	for Letter, Around in Neighbours {
		Set := Map()
		for Other in StrSplit(Around)
			Set[Other] := true
		Near[Letter] := Set
	}
	return { Constants: _DCS_Constants(), Charset: _DCD_Charset(), Neighbours: Near, Dicts: Dicts }
}

_DCD_Active(Candidates, Guards := unset) {
	return { Candidates: Candidates, Guards: IsSet(Guards) ? Guards : Candidates, Autocorrect: true, Reason: "" }
}

; The cost the edit search gives Candidate for Typed, "" when it is not found.
_DCD_Cost(Typed, Candidate, Neighbours := Map(), Zipf := 30, Tables := 1) {
	Dicts := Map(), Languages := []
	loop Tables {
		Name := "l" . A_Index
		Dicts[Name] := _DCD_Dict(A_Index == Tables ? _DCD_Table(Candidate, Zipf) : _DCD_Table())
		Languages.Push(Name)
	}
	Costs := _Dictionary_Edits(_DCD_Engine(Dicts, Neighbours), StrSplit(Typed), StrSplit("abcdez"), Languages)
	return Costs.Get(Candidate, "")
}

TestDictionaryDecision_EditCosts() {
	Cases := [
		; Deletion of an extra letter.
		["abbd", "abd", Map(), 5], ["aabc", "abc", Map(), 5], ["abcc", "abc", Map(), 5],
		["abz", "ab", Map("z", "b"), 3], ["zab", "ab", Map("z", "a"), 3], ["abz", "ab", Map("z", "q"), 7],
		["abz", "ab", Map(), 7], ["zab", "ab", Map(), 7],
		; Two letters swapped, at each place.
		["abcd", "bacd", Map(), 4], ["abcd", "acbd", Map(), 4], ["abcd", "abdc", Map(), 4],
		; One letter for another.
		["abcd", "abzd", Map("c", "z"), 3], ["abcd", "abzd", Map(), 7], ["abcé", "abce", Map(), 3],
		["abcd", "zbcd", Map(), 7], ["abcd", "abcz", Map(), 7],
		; A missing letter.
		["abcd", "abcdd", Map(), 5], ["abcd", "aabcd", Map(), 5], ["abcd", "abbcd", Map(), 5],
		["abcd", "zabcd", Map(), 7], ["abcd", "abzcd", Map(), 7], ["abcd", "abcdz", Map(), 7]]
	for Row in Cases
		AssertEqual(Row[4], _DCD_Cost(Row[1], Row[2], Row[3]), Row[1] . " to " . Row[2])
	AssertEqual("", _DCD_Cost("abcd", "abcd"), "the typed word is not its own candidate")
	AssertEqual("", _DCD_Cost("aabc", "aabc"), "swapping two equal letters is no edit")
}
Test("dictionary decision: each edit costs what its kind costs (dictionary-autocorrect)",
	TestDictionaryDecision_EditCosts)

TestDictionaryDecision_FrequencyFloor() {
	Edits := Map("abc", "deletion", "abdc", "transposition", "abzd", "substitution", "abcdz", "insertion")
	for Candidate, Kind in Edits {
		loop 3 {
			Name := Kind . " in language " . A_Index
			Assert(_DCD_Cost("abcd", Candidate, Map(), 30, A_Index) !== "", "at the floor: " . Name)
			AssertEqual("", _DCD_Cost("abcd", Candidate, Map(), 29, A_Index), "below the floor: " . Name)
		}
	}
	Costs := Map()
	_Dictionary_Record(Costs, "x", 7)
	_Dictionary_Record(Costs, "x", 3)
	_Dictionary_Record(Costs, "x", 5)
	AssertEqual(3, Costs["x"], "the cheapest way to a candidate is kept")
}
Test("dictionary decision: a candidate is kept from the frequency floor, in any language (dictionary-autocorrect)",
	TestDictionaryDecision_FrequencyFloor)

; The corrected word of Typed over one dictionary of these frequencies, or the reason.
_DCD_Correct(Typed, Frequent, Margin := 10) {
	Engine := _DCD_Engine(Map("xx", _DCD_Dict(Frequent)))
	Engine.Constants["correction"]["edit_margin_zipf10"] := Margin
	Result := Dictionary_Correct(Engine, Typed, _DCD_Active(["xx"]), &Reason)
	return IsObject(Result) ? Result.Output : Reason
}

TestDictionaryDecision_Margin() {
	AssertEqual("abcd", _DCD_Correct("abcz", _DCD_Table("abcd", 60, "abce", 50)), "exactly the margin decides")
	AssertEqual("ambiguous", _DCD_Correct("abcz", _DCD_Table("abcd", 59, "abce", 50)), "one below does not")
	AssertEqual("abce", _DCD_Correct("abcz", _DCD_Table("abcd", 50, "abce", 60)), "the later best wins")
	AssertEqual("ambiguous", _DCD_Correct("abcz", _DCD_Table("abcd", 60, "abce", 65)),
		"the word it overtook is still the second")
	AssertEqual("ambiguous", _DCD_Correct("abcz", _DCD_Table("abcd", 70, "abce", 50, "abcf", 65)),
		"a later candidate can become the second")
	AssertEqual("abcd", _DCD_Correct("abcz", _DCD_Table("abcd", 70, "abce", 50, "abcf", 40)),
		"a weaker third does not replace the second")
	AssertEqual("abcd", _DCD_Correct("abcz", _DCD_Table("abce", 50, "abcd", 50), 0), "a tie takes the first word")
	; abdc is a swap (4), abce another letter (7): the cost is subtracted from the frequency.
	AssertEqual("abdc", _DCD_Correct("abcd", _DCD_Table("abdc", 67, "abcz", 60)))
	AssertEqual("ambiguous", _DCD_Correct("abcd", _DCD_Table("abdc", 60, "abcz", 67)))
}
Test("dictionary decision: the best candidate needs its margin (dictionary-autocorrect)", TestDictionaryDecision_Margin)

TestDictionaryDecision_Lengths() {
	Table := _DCD_Table("abc", 60, "abcd", 60)
	AssertEqual("too_short", _DCD_Correct("ab", Table))
	AssertEqual("no_candidate", _DCD_Correct("abz", Table), "three letters are never edited")
	AssertEqual("abcd", _DCD_Correct("abcz", _DCD_Table("abcd", 60)), "four letters are")
	AssertEqual("no_candidate", _DCD_Correct("qqqq", Table))
	AssertEqual("empty", _DCD_Correct("", Table))
	AssertEqual("empty", _DCD_Correct(12, Table))
	AssertEqual("not_a_word", _DCD_Correct("ab1d", Table))
	Engine := _DCD_Engine(Map("xx", _DCD_Dict(Table)))
	Off := { Candidates: ["xx"], Guards: ["xx"], Autocorrect: false, Reason: "typed_language_without_dictionary" }
	AssertEqual("", Dictionary_Correct(Engine, "abcz", Off, &Reason))
	AssertEqual("typed_language_without_dictionary", Reason)
}
Test("dictionary decision: the lengths that are corrected (dictionary-autocorrect)", TestDictionaryDecision_Lengths)

TestDictionaryDecision_AccentAndGuards() {
	Engine := _DCD_Engine(Map(
		"aa", _DCD_Dict(_DCD_Table("abé", 40), { Accents: "`nabe`tabé`n" }),
		"bb", _DCD_Dict(_DCD_Table("abè", 50), { Accents: "`nabe`tabè`n" }),
		"cc", _DCD_Dict(_DCD_Table("abê", 50), { Accents: "`nabe`tabê`n" }),
		"gg", _DCD_Dict(_DCD_Table(), { Lexicon: Map("zz", " zzzz ", "ab", " abe "), Accents: "`n" })))
	Result := Dictionary_Correct(Engine, "Abe", _DCD_Active(["aa", "bb", "cc"]), &Reason)
	AssertTrue(Result.Output == "Abè", "the most frequent restoration, in the typed case")
	AssertEqual("bb", Result.Language, "the first language keeps a tie")
	AssertTrue(Result.Kind == "accent" && Result.Erase == 3 && Result.Category == "cat" && Result.Section == "cs")
	AssertEqual("", Reason)
	AssertTrue(Dictionary_Correct(Engine, "ABE", _DCD_Active(["aa"])).Output == "ABÉ")
	AssertEqual("", Dictionary_Correct(Engine, "Abe", _DCD_Active(["aa"], ["aa", "gg"]), &Reason))
	AssertEqual("known_word", Reason, "a rare word of a guard language stays")
	Rare := _DCD_Engine(Map("xx", _DCD_Dict(_DCD_Table(), { Accents: "`nabe`tabé`n" })))
	AssertTrue(Dictionary_Correct(Rare, "abe", _DCD_Active(["xx"])).Output == "abé", "a restoration without a frequency")
}
Test("dictionary decision: accents are restored and known words kept (dictionary-autocorrect)",
	TestDictionaryDecision_AccentAndGuards)

TestDictionaryDecision_AlphabetsAndFields() {
	Engine := _DCD_Engine(Map(
		"aa", _DCD_Dict(_DCD_Table(), { Alphabet: "abc" }),
		"bb", _DCD_Dict(_DCD_Table("abcq", 60), { Alphabet: "q" })))
	Result := Dictionary_Correct(Engine, "Abcz", _DCD_Active(["aa", "bb"]), &Reason)
	AssertTrue(Result.Output == "Abcq", "a letter of the second language's alphabet is tried")
	AssertTrue(Result.Kind == "edit" && Result.Language == "bb" && Result.Erase == 4)
	AssertTrue(Result.Category == "cat" && Result.Section == "cs")
	Words := _DCD_Engine(Map("aa", _DCD_Dict(_DCD_Table("ab", 40)), "bb", _DCD_Dict(_DCD_Table("ab", 40)),
		"cc", _DCD_Dict(_DCD_Table("ab", 41))))
	AssertEqual(40, _Dictionary_Frequency(Words, "ab", ["aa", "bb"], &Language))
	AssertEqual("aa", Language, "the first language keeps a tie")
	AssertEqual(41, _Dictionary_Frequency(Words, "ab", ["aa", "cc"], &Language))
	AssertEqual("cc", Language)
	AssertEqual("", _Dictionary_Frequency(Words, "zz", ["aa"], &Language))
	Lexicon := _DCD_Engine(Map("xx", _DCD_Dict(_DCD_Table(), { Lexicon: Map("a", " a ") })))
	AssertTrue(_Dictionary_Exists(Lexicon, { Lower: ["a"], Word: "a" }, ["xx"]), "a one-letter word has a shard")
}
Test("dictionary decision: the alphabets join and the frequency picks its language (dictionary-autocorrect)",
	TestDictionaryDecision_AlphabetsAndFields)

TestDictionaryDecision_Languages() {
	Result := Dictionary_ActiveLanguages(["fr", "en", "fr"], [], ["en", "fr"])
	AssertTrue(Result.Candidates.Length == 2 && Result.Candidates[1] == "en" && Result.Candidates[2] == "fr")
	AssertTrue(Result.Guards.Length == 2 && Result.Autocorrect && Result.Reason == "")
	Result := Dictionary_ActiveLanguages(["fr"], ["es", "en"], ["en", "fr"])
	AssertTrue(Result.Guards.Length == 2 && Result.Guards[1] == "en" && !Result.Autocorrect)
	AssertEqual("typed_language_without_dictionary", Result.Reason)
	Result := Dictionary_ActiveLanguages([], ["en"], ["en", "fr"])
	AssertTrue(!Result.Autocorrect && Result.Reason == "no_language" && Result.Guards.Length == 1)
}
Test("dictionary decision: candidates and guards of a window (dictionary-autocorrect)",
	TestDictionaryDecision_Languages)

_DCD_Complete(Typed, Engine, Active := unset) {
	Result := Dictionary_Complete(Engine, Typed, IsSet(Active) ? Active : _DCD_Active(["xx"]), &Reason)
	return IsObject(Result) ? Result.Output . "|" . Result.Suffix . "|" . Result.Erase . "|" . Result.Language : Reason
}

_DCD_Words(Frequent, Bucket, Key := "abc") {
	return _DCD_Dict(Frequent, { Completions: Map(Key, Bucket) })
}

TestDictionaryDecision_Completion() {
	Frequent := _DCD_Table("abcd", 70, "abzde", 95, "abcde", 50, "abcdef", 80)
	Engine := _DCD_Engine(Map("xx", _DCD_Words(Frequent,
		"abcd abzde abcde abcdef`tabcd abzde abcde abcdef")))
	AssertEqual("abcde|de|3|xx", _DCD_Complete("abc", Engine),
		"the first word two letters longer that starts with the prefix")
	AssertEqual("Abcde|de|3|xx", _DCD_Complete("Abc", Engine))
	AssertEqual("ABCDE|DE|3|xx", _DCD_Complete("ABC", Engine))
	AssertEqual("abcdef|ef|4|xx", _DCD_Complete("abcd", Engine))
	AssertEqual("too_short", _DCD_Complete("ab", Engine))
	AssertEqual("no_candidate", _DCD_Complete("zzz", Engine), "no bucket")
	AssertEqual("not_a_word", _DCD_Complete("ab1", Engine))
	AssertEqual("no_language", _DCD_Complete("abc", Engine, _DCD_Active([])))
	Result := Dictionary_Complete(Engine, "abc", _DCD_Active(["xx"]), &Reason)
	AssertTrue(Result.Category == "cat" && Result.Section == "xs" && Reason == "")
}
Test("dictionary decision: a completion is two letters longer, in the typed case (dictionary-autocorrect)",
	TestDictionaryDecision_Completion)

TestDictionaryDecision_CompletionChoice() {
	One := _DCD_Words(_DCD_Table("abcde", 40), "abcde`tabcde")
	Two := _DCD_Words(_DCD_Table("abcdz", 40), "abcdz`tabcdz")
	Three := _DCD_Words(_DCD_Table("abcdq", 41), "abcdq`tabcdq")
	Engine := _DCD_Engine(Map("xx", One, "yy", Two, "zz", Three))
	AssertEqual("abcde|de|3|xx", _DCD_Complete("abc", Engine, _DCD_Active(["xx", "yy"])), "the first keeps a tie")
	AssertEqual("abcdq|dq|3|zz", _DCD_Complete("abc", Engine, _DCD_Active(["xx", "zz"])), "the most frequent wins")
	Floor := _DCD_Engine(Map("xx", _DCD_Words(_DCD_Table("abcde", 30), "abcde`tabcde")))
	AssertEqual("abcde|de|3|xx", _DCD_Complete("abc", Floor), "at the floor")
	Floor.Dicts["xx"].Frequent["abcde"] := 29
	AssertEqual("no_candidate", _DCD_Complete("abc", Floor), "below the floor")
	Accent := _DCD_Engine(Map("xx", _DCD_Words(_DCD_Table("ébcde", 40), "ebcde`tébcde", "ebc")))
	AssertEqual("ébcde||3|xx", _DCD_Complete("ebc", Accent), "other accents leave no suffix")
}
Test("dictionary decision: the completion chosen and its floor (dictionary-autocorrect)",
	TestDictionaryDecision_CompletionChoice)

TestDictionaryDecision_CompletionRefusals() {
	Words := _DCD_Words(_DCD_Table("abcde", 50), "abcde`tabcde")
	Own := _DCD_Dict(_DCD_Table("abc", 50))
	Engine := _DCD_Engine(Map("xx", Words, "gg", Own))
	Active := _DCD_Active(["xx"], ["xx", "gg"])
	AssertEqual("prefix_is_more_frequent", _DCD_Complete("abc", Engine, Active), "as frequent is enough")
	Own.Frequent["abc"] := 49
	AssertEqual("abcde|de|3|xx", _DCD_Complete("abc", Engine, Active))
	Words.Frequent.Delete("abcde")
	AssertContains(_DCS_Error(() => _DCD_Complete("abc", Engine, Active)), "« abcde » is not a frequent word")
}
Test("dictionary decision: a more frequent prefix is left as typed (dictionary-autocorrect)",
	TestDictionaryDecision_CompletionRefusals)
