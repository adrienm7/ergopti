; tests/unit/dictionary/test_dictionary_store_gaps.ahk

; ==============================================================================
; MODULE: Dictionary Files (dictionary-autocorrect)
; DESCRIPTION:
; What the Windows dictionary engine (dictionary/engine/dictionary.ahk) answers
; about the files it reads: the charset, the case shapes, the keyboard
; neighbors, a language's file and its indexes, the thresholds it requires and
; the excluded applications. Every fixture is written under TestLongTemp(), so each
; refusal and each boundary is named exactly.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/long_temp.ahk

; Writes Text as a fresh temporary file, hands its path to Body and removes it.
_DCS_WithFile(Text, Body) {
	static Serial := 0
	Path := TestLongTemp() . "\dct_store_" . A_TickCount . "_" . (++Serial) . ".txt"
	FileAppend(Text, Path, "UTF-8-RAW")
	try
		return Body.Call(Path)
	finally FileDelete(Path)
}

; The message Body raises, "" when it returns.
_DCS_Error(Body) {
	try
		Body.Call()
	catch as Err
		return Err.Message
	return ""
}

_DCS_Charset() {
	return _DCS_WithFile("# letters`n`na A a`nb B b`né É e`n", Dictionary_LoadCharset)
}

TestDictionaryStore_Characters() {
	Pair := Chr(0x1F600)
	Chars := _Dictionary_Chars("a" . Pair . "b")
	AssertEqual(3, Chars.Length, "a surrogate pair is one character")
	AssertTrue(Chars[1] == "a" && Chars[2] == Pair && Chars[3] == "b", "each character is whole")
	Lone := _Dictionary_Chars("a" . SubStr(Pair, 1, 1))
	AssertEqual(2, Lone.Length, "a lone high surrogate at the end is one character")
	AssertEqual(0, _Dictionary_Chars("").Length, "no text, no character")
	Sorted := _Dictionary_Sorted(["fr", "en", "es", "De"])
	AssertTrue(Sorted[1] == "De" && Sorted[2] == "en" && Sorted[3] == "es" && Sorted[4] == "fr",
		"code-point order, capitals first")
	AssertTrue(_Dictionary_Holds(["en", "fr"], "fr"))
	AssertFalse(_Dictionary_Holds(["en"], "fr"))
}
Test("dictionary files: characters, order and membership (dictionary-autocorrect)", TestDictionaryStore_Characters)

TestDictionaryStore_CharsetAndCase() {
	Set := _DCS_Charset()
	AssertEqual(3, Set.Order.Length, "comments and empty lines are skipped")
	AssertTrue(Set.ToLower["É"] == "é" && Set.ToLower["é"] == "é" && Set.ToUpper["é"] == "É")
	AssertEqual("e", Set.Folds["é"])
	Shape(Word) => Dictionary_CaseShape(Set, _Dictionary_Chars(Word))
	AssertEqual("", Shape(""), "no character has no shape")
	AssertEqual("lower", Shape("abé"))
	AssertEqual("title", Shape("É"), "a single capital is a title")
	AssertEqual("title", Shape("Abé"))
	AssertEqual("upper", Shape("ABÉ"))
	AssertEqual("", Shape("aBé"), "a single capital inside the word is mixed")
	AssertEqual("", Shape("ABé"), "two capitals of three are mixed")
	AssertEqual("", Shape("ab1"), "a character outside the charset")
	AssertTrue(Dictionary_ApplyCase(Set, "abé", "lower") == "abé")
	AssertTrue(Dictionary_ApplyCase(Set, "abé", "title") == "Abé")
	AssertTrue(Dictionary_ApplyCase(Set, "abé", "upper") == "ABÉ")
	AssertTrue(Dictionary_ApplyCase(Set, "a-b", "upper") == "A-B", "an unknown character stays")
	AssertEqual("abe", Dictionary_Fold(Set, ["a", "b", "é"]))
	AssertContains(_DCS_Error(() => _DCS_WithFile("a A`n", Dictionary_LoadCharset)), "malformed line « a A »")
	AssertContains(_DCS_Error(() => _DCS_WithFile("# only`n", Dictionary_LoadCharset)), "charset is empty")
	AssertContains(_DCS_Error(() => Dictionary_LoadCharset(TestLongTemp() . "\dct_absent.txt")), "charset missing: ")
}
Test("dictionary files: the charset gives case and fold (dictionary-autocorrect)", TestDictionaryStore_CharsetAndCase)

TestDictionaryStore_Neighbours() {
	Near := _DCS_WithFile("# near`n`na zq`nb v`n", Dictionary_LoadNeighbours)
	AssertEqual(2, Near.Count)
	AssertTrue(Near["a"].Has("z") && Near["a"].Has("q") && !Near["a"].Has("v"))
	AssertEqual(1, Near["b"].Count)
	AssertContains(_DCS_Error(() => _DCS_WithFile("a`n", Dictionary_LoadNeighbours)), "malformed line « a »")
}
Test("dictionary files: the keyboard neighbors (dictionary-autocorrect)", TestDictionaryStore_Neighbours)

_DCS_Head() => "@format 1`n@language fr`n@alphabet abé`n@count 4`n"

_DCS_Load(Text) => _DCS_WithFile(Text, Dictionary_LoadStore)

TestDictionaryStore_Indexes() {
	Dict := _DCS_Load("# comment`n# again`n" . _DCS_Head()
		. "@frequent`n# c`n50`tba ab`n30`tabé`n@lexicon`n# c`nab`tab abé`n@accents`n# c`nabe`tabé`nab`tàb`n"
		. "@completions`n# c`nab`tab abe`tab abé`n@extra`n# c`nx`ty`n@end`n")
	AssertEqual("fr", Dict.Language)
	AssertEqual("abé", Dict.Alphabet)
	AssertEqual(3, Dict.AlphabetChars.Length)
	AssertTrue(Dict.Count == 4)
	AssertEqual(3, Dict.Frequent.Count)
	AssertTrue(Dict.Frequent["ab"] == 50 && Dict.Frequent["ba"] == 50 && Dict.Frequent["abé"] == 30)
	AssertEqual("Integer", Type(Dict.Frequent["ab"]), "the frequencies compare as numbers")
	AssertTrue(Dictionary_Contains(Dict, "ab", "ab") && Dictionary_Contains(Dict, "abé", "ab"))
	AssertFalse(Dictionary_Contains(Dict, "a", "ab"), "a whole word only")
	AssertFalse(Dictionary_Contains(Dict, "AB", "ab"), "the case counts")
	AssertFalse(Dictionary_Contains(Dict, "ab", "ba"), "no shard, no word")
	AssertTrue(Dictionary_Accent(Dict, "abe") == "abé")
	AssertTrue(Dictionary_Accent(Dict, "ab") == "àb")
	AssertEqual("", Dictionary_Accent(Dict, "b"), "a key is not a suffix of another")
	AssertEqual("", Dictionary_Accent(Dict, "AB"), "the case counts")
	Bucket := Dictionary_Bucket(Dict, "ab")
	AssertTrue(Bucket.Keys.Length == 2 && Bucket.Keys[2] == "abe" && Bucket.Words[2] == "abé")
	AssertTrue(Dictionary_Bucket(Dict, "ab") == Bucket, "a bucket is split once")
	AssertEqual("", Dictionary_Bucket(Dict, "zz"))
}
Test("dictionary files: a language file answers its indexes (dictionary-autocorrect)", TestDictionaryStore_Indexes)

TestDictionaryStore_EmptyAndUnterminated() {
	Dict := _DCS_Load("@format 1`n@language fr`n@alphabet a`n@count 0`n@frequent`n# none`n@end")
	AssertEqual(0, Dict.Frequent.Count, "a section of comments holds no word")
	AssertTrue(Dict.Count == 0, "a zero count is a count")
}
Test("dictionary files: an empty dictionary loads (dictionary-autocorrect)", TestDictionaryStore_EmptyAndUnterminated)

TestDictionaryStore_Refusals() {
	Head := _DCS_Head()
	Refused := [
		["words`n@end`n", "malformed header line"],
		["@format`n@end`n", "is not 1"],
		[Head . "@`n@end`n", "malformed directive line"],
		["@format 1`nloose`n@end`n", "malformed unsectioned line"],
		["@format 1`n@language fr`n@alphabet a`n@count x`n@end`n", "@count is not a number"],
		["@format 1`n@alphabet a`n@count 1`n@end`n", "has no @language"],
		["@format 1`n@language fr`n@count 1`n@end`n", "has no @language"],
		["@format 1`n@language fr`n@alphabet a`n@end`n", "has no @language"],
		[Head, "truncated"],
		[Head . "@frequent`nx`tab`n@end`n", "malformed frequent line"],
		[Head . "@frequent`n50`t ab`n@end`n", "malformed frequent line"],
		[Head . "@frequent`n50`tab `n@end`n", "malformed frequent line"],
		[Head . "@frequent`n50`tab  ba`n@end`n", "malformed frequent line"],
		[Head . "@lexicon`n`tab`n@end`n", "malformed lexicon line"],
		[Head . "@lexicon`nab`t`n@end`n", "malformed lexicon line"],
		[Head . "@completions`nabc`n@end`n", "malformed completions line"],
		[Head . "@accents`nok`tok`nbad`t`n@end`n", "malformed accents line"],
		[Head . "@extra`nbad`n@end`n", "malformed extra line"]]
	for Row in Refused {
		Text := Row[1]
		AssertContains(_DCS_Error(() => _DCS_Load(Text)), Row[2], "refused: " . Text)
	}
	AssertContains(_DCS_Error(() => Dictionary_LoadStore(TestLongTemp() . "\dct_absent.txt")), "Dictionary file missing: ")
}
Test("dictionary files: each malformed line is refused by name (dictionary-autocorrect)", TestDictionaryStore_Refusals)

TestDictionaryStore_MalformedBuckets() {
	Make(Text) => { Language: "fr", Completions: Map("ab", Text) }
	for Value in ["nothing", "`tab", "ab`t"] {
		Text := Value
		AssertContains(_DCS_Error(() => Dictionary_Bucket(Make(Text), "ab")), "malformed completion bucket", Text)
	}
	AssertContains(_DCS_Error(() => Dictionary_Bucket(Make("ab abe`tab"), "ab")), "is not paired")
}
Test("dictionary files: a malformed completion bucket is refused (dictionary-autocorrect)",
	TestDictionaryStore_MalformedBuckets)

_DCS_Constants() {
	return Map(
		"correction", Map("min_word_length", 3, "min_edit_word_length", 4, "min_candidate_zipf10", 30,
			"edit_margin_zipf10", 10, "cost_adjacent_substitution", 3, "cost_transposition", 4,
			"cost_doubled_letter", 5, "cost_other_edit", 7, "cost_unfinished", 7),
		"completion", Map("min_prefix_length", 3, "min_extra_letters", 2, "min_zipf10", 30),
		"build", Map("completion_bucket_length", 3),
		"personal", Map("min_times", 3, "prior_words", 2000, "candidates", 5, "days", 180, "most_words", 20000,
			"longest", 40, "quiet_ms", 1500, "rows_a_turn", 200, "turn_s", 0.05, "refresh_s", 600),
		"ledger", Map("category", "cat", "correction_section", "cs", "completion_section", "xs",
			"accept_label_key", "k"))
}

TestDictionaryStore_Constants() {
	Good := _DCS_Constants()
	AssertTrue(_Dictionary_CheckedConstants(Good) == Good)
	AssertContains(_DCS_Error(() => _Dictionary_CheckedConstants("x")), "not a table")
	for Section in ["correction", "completion", "build", "personal"] {
		Missing := _DCS_Constants()
		Missing.Delete(Section)
		AssertContains(_DCS_Error(() => _Dictionary_CheckedConstants(Missing)), "[" . Section . "] missing")
		Missing[Section] := 1
		AssertContains(_DCS_Error(() => _Dictionary_CheckedConstants(Missing)), "[" . Section . "] missing")
		for Key in _DCS_Constants()[Section] {
			Bad := _DCS_Constants()
			Bad[Section][Key] := "3"
			AssertContains(_DCS_Error(() => _Dictionary_CheckedConstants(Bad)), "[" . Section . "] " . Key . " missing")
			Bad[Section].Delete(Key)
			AssertContains(_DCS_Error(() => _Dictionary_CheckedConstants(Bad)), "[" . Section . "] " . Key . " missing")
		}
	}
	NoLedger := _DCS_Constants()
	NoLedger.Delete("ledger")
	AssertContains(_DCS_Error(() => _Dictionary_CheckedConstants(NoLedger)), "[ledger] missing")
	for Key in _DCS_Constants()["ledger"] {
		for Value in ["", 1] {
			Bad := _DCS_Constants()
			Bad["ledger"][Key] := Value
			AssertContains(_DCS_Error(() => _Dictionary_CheckedConstants(Bad)), "[ledger] " . Key . " missing")
		}
	}
}
Test("dictionary files: every threshold and ledger name is required (dictionary-autocorrect)",
	TestDictionaryStore_Constants)

TestDictionaryStore_EngineAndLanguages() {
	Dir := TestLongTemp() . "\dct_engine_" . A_TickCount
	DirCreate(Dir . "\dictionaries")
	try {
		FileAppend("a A a`n", Dir . "\charset.txt", "UTF-8-RAW")
		FileAppend("a a`n", Dir . "\keyboard_neighbours.txt", "UTF-8-RAW")
		Head := "@format 1`n@language fr`n@alphabet a`n@count 0`n@end`n"
		FileAppend(Head, Dir . "\dictionaries\fr.txt", "UTF-8-RAW")
		FileAppend(Head, Dir . "\dictionaries\en.txt", "UTF-8-RAW")
		FileAppend('{"dictionaries":[{"language":"fr"},{"language" : "en"}]}',
			Dir . "\dictionaries\sources.json", "UTF-8-RAW")
		Available := Dictionary_AvailableLanguages(Dir)
		AssertTrue(Available.Length == 2 && Available[1] == "en" && Available[2] == "fr", "sorted codes")
		Engine := Dictionary_New(Dir, ["fr"], _DCS_Constants())
		AssertTrue(Engine.Dicts.Count == 1 && Engine.Dicts["fr"].Language == "fr")
		AssertEqual("en.txt declares fr.", SubStr(_DCS_Error(() => Dictionary_AddLanguage(Engine, "en")), 12))
		AssertFalse(Engine.Dicts.Has("en"), "a refused file is not kept")
		AssertContains(_DCS_Error(() => Dictionary_New(Dir, "fr", _DCS_Constants())), "needs a list of languages")
		AssertContains(_DCS_Error(() => _Dictionary_Dict(Engine, "de")), "« de » is not loaded")
	} finally DirDelete(Dir, true)
}
Test("dictionary files: an engine loads the languages it is given (dictionary-autocorrect)",
	TestDictionaryStore_EngineAndLanguages)

_DCS_App(Id, Windows := [], Macos := [], Linux := []) {
	return Map("id", Id, "windows", Windows, "macos", Macos, "linux", Linux)
}

TestDictionaryStore_AppMatcher() {
	Document := Map("apps", [_DCS_App("one", ["Cmd.exe"], ["Terminal"], ["term"]), _DCS_App("two")])
	Windows := Dictionary_AppMatcher(Document, "windows")
	AssertTrue(Windows.Call("CMD.EXE") && Windows.Call("cmd.exe"), "a Windows name ignores case")
	AssertFalse(Windows.Call("cmd"), "a Windows name is whole")
	AssertFalse(Windows.Call(""))
	AssertFalse(Windows.Call(5))
	Mac := Dictionary_AppMatcher(Document, "macos")
	AssertTrue(Mac.Call("Terminal") ? true : false)
	AssertFalse(Mac.Call("Terminal2"))
	Linux := Dictionary_AppMatcher(Document, "linux")
	AssertTrue(Linux.Call("org.gnome.TERMINAL"), "a Linux fragment matches inside, whatever the case")
	AssertFalse(Linux.Call("editor"))
}
Test("dictionary files: the application matcher per platform (dictionary-autocorrect)", TestDictionaryStore_AppMatcher)

TestDictionaryStore_AppListRefusals() {
	Match(Document, Platform := "windows") => _DCS_Error(() => Dictionary_AppMatcher(Document, Platform))
	for Document in ["x", Map(), Map("apps", "x"), Map("apps", [])]
		AssertContains(Match(Document), "declares no application")
	for App in ["x", Map(), _DCS_App(""), Map("id", 4)]
		AssertContains(Match(Map("apps", [App])), "lacks a unique id")
	AssertContains(Match(Map("apps", [_DCS_App("a"), _DCS_App("a")])), "lacks a unique id")
	Short := _DCS_App("a")
	Short.Delete("linux")
	AssertContains(Match(Map("apps", [Short])), "a lacks its linux list")
	Short["linux"] := "x"
	AssertContains(Match(Map("apps", [Short])), "a lacks its linux list")
	AssertContains(Match(Map("apps", [_DCS_App("a", [""])])), "holds an empty identity")
	AssertContains(Match(Map("apps", [_DCS_App("a", [7])])), "holds an empty identity")
	AssertContains(Match(Map("apps", [_DCS_App("a", , , ["Term"])]), "linux"), "Term is not lowercase")
}
Test("dictionary files: a malformed application list is refused (dictionary-autocorrect)",
	TestDictionaryStore_AppListRefusals)
