; tests/unit/dictionary/test_dictionary_whole_answers.ahk

; ==============================================================================
; MODULE: Dictionary Whole Answers (dictionary-autocorrect)
; DESCRIPTION:
; What dictionary/engine/dictionary.ahk returns when there is nothing to
; return, next to the reason the sibling tests read, and the inputs that sit
; beside a rule: a word without a letter, a directive without a value, a
; comment inside a section, an extra letter between two others.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ No answer =======
; ============================
; ============================

; A caller tells an answer from none by its type, and shows whatever is not
; empty: a refusal is the empty string, never another text.
_DWA_Correct() {
	Engine := _DCD_Engine(Map("xx", _DCD_Dict(_DCD_Table("abcd", 60, "abce", 60, "zabczd", 60),
		{ Lexicon: Map("ba", " baba "), Completions: Map("qqq", "qqqxzz`tqqqxzz") })))
	Active := _DCD_Active(["xx"])
	Off := { Candidates: ["xx"], Guards: ["xx"], Autocorrect: false, Reason: "off" }
	for Row in [["", Active, "empty"], ["ab1", Active, "not_a_word"], ["ab", Active, "too_short"],
			["baba", Active, "known_word"], ["abz", Active, "no_candidate"], ["zzzz", Active, "no_candidate"],
			["abcz", Active, "ambiguous"], ["abcz", Off, "off"]] {
		AssertEqual("", Dictionary_Correct(Engine, Row[1], Row[2], &Reason), "the answer to « " . Row[1] . " »")
		AssertEqual(Row[3], Reason, "the reason for « " . Row[1] . " »")
	}
	Cut := _DCD_Engine(Map("xx", _DCD_Dict(_DCD_Table("abcd", 60, "abczqq", 90),
		{ Completions: Map("abc", "abczqq`tabczqq") })))
	AssertEqual("", Dictionary_Correct(Cut, "abcz", Active, &Reason))
	AssertEqual("unfinished", Reason)
}
Test("dictionary whole: a word left alone has no correction at all (dictionary-autocorrect)", _DWA_Correct)

_DWA_Complete() {
	Engine := _DCD_Engine(Map("xx", _DCD_Dict(_DCD_Table("abc", 60, "abcde", 50),
		{ Completions: Map("abc", "abcde`tabcde") })))
	Active := _DCD_Active(["xx"])
	for Row in [["", Active, "empty"], ["ab1", Active, "not_a_word"], ["ab", Active, "too_short"],
			["abc", _DCD_Active([]), "no_language"], ["zzz", Active, "no_candidate"],
			["abc", Active, "prefix_is_more_frequent"]] {
		AssertEqual("", Dictionary_Complete(Engine, Row[1], Row[2], &Reason), "the answer to « " . Row[1] . " »")
		AssertEqual(Row[3], Reason, "the reason for « " . Row[1] . " »")
	}
	for Typed in ["", 12, "a1"] {
		AssertEqual("", _Dictionary_Read(Engine, Typed, &Reason), "reading « " . Typed . " »")
		AssertEqual(A_Index == 3 ? "not_a_word" : "empty", Reason)
	}
}
Test("dictionary whole: a prefix without an offer has no completion at all (dictionary-autocorrect)", _DWA_Complete)

_DWA_NoLetter() {
	Set := _DCS_Charset()
	AssertEqual("", Dictionary_Fold(Set, []), "no letter folds to no key")
	for Shape in ["lower", "title", "upper"]
		AssertEqual("", Dictionary_ApplyCase(Set, "", Shape), "no letter written as " . Shape)
	; No identity is no application, whatever a list holds.
	for Platform in ["windows", "macos"]
		AssertEqual(false, _Dictionary_MatchesApp(Platform, Map("", true), [], ""), Platform)
	Document := Map("apps", [_DCS_App("a", ["5"], ["5"], ["5"])])
	for Platform in ["windows", "macos", "linux"] {
		AssertEqual(false, Dictionary_AppMatcher(Document, Platform).Call(5), "a number is no identity on " . Platform)
		AssertTrue(Dictionary_AppMatcher(Document, Platform).Call("5"), "its text is one on " . Platform)
	}
}
Test("dictionary whole: no letter and no identity answer nothing (dictionary-autocorrect)", _DWA_NoLetter)





; ========================
; ========================
; ======= 2/ Files =======
; ========================
; ========================

_DWA_Files() {
	Head := "@format 1`n@language fr`n@alphabet ab`n@count 0`n"
	; Before the first directive only comments are allowed, even a line shaped as data.
	AssertEqual("Dictionary PATH: malformed header line.", _DFW_Refusal("ab`tab`n" . Head . "@end`n", Dictionary_LoadStore))
	for Name in ["language fr", "alphabet ab"]
		AssertEqual("Dictionary PATH has no @language, @alphabet or @count.",
			_DFW_Refusal(StrReplace(Head, "@" . Name, "@" . StrSplit(Name, " ")[1]) . "@end`n", Dictionary_LoadStore),
			"a directive without its value: " . Name)
	Dict := _DCS_Load(Head . "@lexicon`n# a comment`nab`tab`n@completions`n# another`nab`tab`tab`n@end`n")
	AssertEqual(1, Dict.Lexicon.Count, "a comment is no shard")
	AssertEqual(1, Dict.Completions.Count, "a comment is no bucket")
	AssertEqual(0, _Dictionary_LineTab("# a`tcomment", "PATH", "lexicon"), "a comment has no tab to cut at")
	AssertEqual(3, _Dictionary_LineTab("ab`tc", "PATH", "lexicon"))
}
Test("dictionary whole: a comment is never read as data (dictionary-autocorrect)", _DWA_Files)

_DWA_Folder() {
	Check(Dir) {
		Constants := ParseTomlFile(Dir . "\constants.toml")
		Engine := Dictionary_New(Dir, ["fr"], Constants)
		AssertTrue(Engine.Neighbours["a"].Has("z"), "the engine knows which letters touch")
		AssertEqual(1, Engine.Neighbours.Count)
		Path := Dir . "\dictionaries\sources.json"
		FileDelete(Path)
		FileAppend('"language":"fr", "language":"en"', Path, "UTF-8-RAW")
		AssertEqual("en,fr", _DT_Text(Dictionary_AvailableLanguages(Dir)), "a code at the very start of the file counts")
	}
	_DCL_With(Check)
}
Test("dictionary whole: an engine takes everything its folder says (dictionary-autocorrect)", _DWA_Folder)





; ========================
; ========================
; ======= 3/ Edits =======
; ========================
; ========================

; An extra letter is cheap when it touches the one before or after it.
_DWA_ExtraLetter() {
	for Row in [["azb", "a", 3], ["azb", "b", 3], ["azb", "q", 7], ["zab", "q", 7], ["abz", "q", 7]]
		AssertEqual(Row[3], _DCD_Cost(Row[1], "ab", Map("z", Row[2])), Row[1] . " with z beside " . Row[2])
	; At either end of the word there is no letter to touch.
	for Typed in ["zab", "abz"] {
		Engine := _DCD_Engine(Map("xx", _DCD_Dict(_DCD_Table("ab", 60))))
		Engine.Neighbours["z"] := Map("", true)
		Costs := _Dictionary_Edits(Engine, StrSplit(Typed), ["a"], ["xx"])
		AssertEqual(7, Costs["ab"], Typed . ": the end of the word is no neighbor")
	}
}
Test("dictionary whole: an extra letter is judged by both its sides (dictionary-autocorrect)", _DWA_ExtraLetter)

_DWA_Choices() {
	AssertEqual("ambiguous", _DCD_Correct("abcz", _DCD_Table("abcd", 60, "abce", 55, "abcf", 30)),
		"a weak third candidate does not hide the second")
	; The first language restores nothing: it takes no part in the choice.
	Engine := _DCD_Engine(Map("aa", _DCD_Dict(_DCD_Table()),
		"bb", _DCD_Dict(_DCD_Table(), { Accents: "`nabe`tabé`n" })))
	Result := Dictionary_Correct(Engine, "abe", _DCD_Active(["aa", "bb"]), &Reason)
	AssertTrue(IsObject(Result), "a word without a frequency is still restored: " . Reason)
	AssertEqual("abé", Result.Output)
	AssertEqual("bb", Result.Language)
}
Test("dictionary whole: the second candidate and the silent language (dictionary-autocorrect)", _DWA_Choices)

; z is a letter of the language and not of the charset: it has no base, so it is
; as far from d as any other letter, whatever base the charset gives d.
_DWA_LetterWithoutBase() {
	Check(Dir) {
		Write(Name, Text) {
			FileDelete(Dir . "\" . Name)
			FileAppend(Text, Dir . "\" . Name, "UTF-8-RAW")
		}
		Write("charset.txt", "a A a`nb B b`nc C c`nd D mutated`ne E e`n")
		Write("dictionaries\fr.txt", "@format 1`n@language fr`n@alphabet abcdez`n@count 2`n@frequent`n50`tabcz`n48`tabce`n@end`n")
		Constants := _DCS_Constants()
		for Name, Value in Map("cost_adjacent_substitution", 5, "cost_other_edit", 10, "edit_margin_zipf10", 5)
			Constants["correction"][Name] := Value
		Engine := Dictionary_New(Dir, ["fr"], Constants)
		AssertEqual("", Dictionary_Correct(Engine, "abcd", _DCD_Active(["fr"]), &Reason))
		AssertEqual("ambiguous", Reason, "two words as far from what was typed, and nearly as frequent")
	}
	_DCL_With(Check)
}
Test("dictionary whole: a letter the charset does not know is near no other (dictionary-autocorrect)",
	_DWA_LetterWithoutBase)
