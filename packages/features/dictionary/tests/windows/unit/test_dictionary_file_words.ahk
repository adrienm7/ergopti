; tests/unit/dictionary/test_dictionary_file_words.ahk

; ==============================================================================
; MODULE: Dictionary File Refusal Words Tests
; DESCRIPTION:
; The whole message of every refusal of a dictionary data file, which names the
; file and what is wrong with it, and the reading rules at their edges: what a
; character is, that a directive's case counts, which table may hold what.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/long_temp.ahk





; ===========================
; ===========================
; ======= 1/ Refusals =======
; ===========================
; ===========================

; The message of loading Text with Load, its random path spelled « PATH ».
_DFW_Refusal(Text, Load) {
	Given := ""
	Message := _DCS_Error(() => _DCS_WithFile(Text, (Path) => (Given := Path, Load.Call(Path))))
	return StrReplace(Message, Given, "PATH")
}

_DFW_Store() {
	Head := "@format 1`n@language fr`n@alphabet abé`n@count 4`n"
	for Row in [
		["@format 2`n@end`n", "Dictionary PATH: format 2 is not 1."],
		[Head . "@`n@end`n", "Dictionary PATH: malformed directive line."],
		["@count x`n@end`n", "Dictionary PATH: @count is not a number."],
		[Head, "Dictionary PATH is truncated (no @end)."],
		[Head . "@lexicon`nab`tab`n", "Dictionary PATH is truncated (no @end)."],
		["@format 1`n@end`n", "Dictionary PATH has no @language, @alphabet or @count."],
		[Head . "@frequent`nx`tab`n@end`n", "Dictionary PATH: malformed frequent line."],
		[Head . "@frequent`nab`n@end`n", "Dictionary PATH: malformed frequent line."],
		[Head . "@lexicon`nab`n@end`n", "Dictionary PATH: malformed lexicon line."],
		[Head . "@completions`nab`n@end`n", "Dictionary PATH: malformed completions line."],
		[Head . "@accents`nab`n@end`n", "Dictionary PATH: malformed accents line."],
		["@format 1`nab`n@end`n", "Dictionary PATH: malformed unsectioned line."],
		["ab`n" . Head . "@end`n", "Dictionary PATH: malformed header line."]
	]
		AssertEqual(Row[2], _DFW_Refusal(Row[1], Dictionary_LoadStore))
	; A directive is its exact spelling: another case is the name of a section.
	AssertEqual("Dictionary PATH has no @language, @alphabet or @count.",
		_DFW_Refusal(StrReplace(Head, "@language", "@LANGUAGE", true) . "@end`n", Dictionary_LoadStore))
	Dict := _DCS_Load(Head . "@Frequent`n50`tab`n@LEXICON`nab`tab`n@Completions`nab`tab`tab`n@end`n")
	AssertEqual(0, Dict.Frequent.Count)
	AssertEqual(0, Dict.Lexicon.Count)
	AssertEqual(0, Dict.Completions.Count)
	Dict := _DCS_Load(Head . "@lexicon`na`ta ab`n@completions`na`ta`tà`n@end`n")
	AssertEqual(" a ab ", Dict.Lexicon["a"], "a key of one letter is a key")
	AssertEqual("à", Dictionary_Bucket(Dict, "a").Words[1])
	Dict := _DCS_Load(Head . "@frequent`n0xa`tab`n0xB`tab`n@end`n")
	AssertEqual(10, Dict.Frequent["ab"], "a word listed twice keeps the last of its frequencies in byte order")
}
Test("dictionary words: each refusal of a language file is whole (dictionary-autocorrect)", _DFW_Store)

_DFW_OtherFiles() {
	AssertEqual("Dictionary charset: malformed line « a A ».", _DFW_Refusal("a A`n", Dictionary_LoadCharset))
	AssertEqual("Dictionary charset is empty: PATH", _DFW_Refusal("# none`n", Dictionary_LoadCharset))
	Assert(RegExMatch(_DFW_Refusal("a b c`n", Dictionary_LoadNeighbours), "^keyboard_\w+\.txt: malformed line « a b c »\.$"))
	Folder := TestLongTemp() . "\dfw_absent_" . A_TickCount
	for Row in [
		[() => Dictionary_LoadCharset(Folder), "Dictionary charset missing: " . Folder],
		[() => Dictionary_LoadStore(Folder), "Dictionary file missing: " . Folder],
		[() => Dictionary_LoadNeighbours(Folder), "Dictionary keyboard neighbors missing: " . Folder],
		[() => Dictionary_AvailableLanguages(Folder),
			"Dictionary sources.json missing: " . Folder . "\dictionaries\sources.json"],
		[() => Dictionary_ExcludedAppMatcher(Folder, "windows"),
			"Dictionary excluded_apps.json missing: " . Folder . "\excluded_apps.json"],
		[() => Dictionary_ExcludedAppMatcher(Folder, "beos"), "Dictionary excluded apps: unknown platform beos."],
		[() => Dictionary_New(Folder, "fr", _DCS_Constants()), "Dictionary_New needs a list of languages."],
		[() => _Dictionary_Dict({ Dicts: Map() }, "de"), "The dictionary of « de » is not loaded."]
	]
		AssertEqual(Row[2], _DCS_Error(Row[1]))
	Make(Text) => { Language: "fr", Completions: Map("ab", Text) }
	AssertEqual("Dictionary fr: malformed completion bucket « ab ».",
		_DCS_Error(() => Dictionary_Bucket(Make("ab"), "ab")))
	AssertEqual("Dictionary fr: completion bucket « ab » is not paired.",
		_DCS_Error(() => Dictionary_Bucket(Make("ab abe`tab"), "ab")))
}
Test("dictionary words: a missing or malformed file is named (dictionary-autocorrect)", _DFW_OtherFiles)

_DFW_Tables() {
	Refusal(Change) {
		Constants := _DCS_Constants()
		Change.Call(Constants)
		return _DCS_Error(() => _Dictionary_CheckedConstants(Constants))
	}
	AssertEqual("Dictionary constants are not a table.", _DCS_Error(() => _Dictionary_CheckedConstants("x")))
	AssertEqual("Dictionary constants: [build] missing.", Refusal((All) => All.Delete("build")))
	AssertEqual("Dictionary constants: [ledger] missing.", Refusal((All) => All["ledger"] := "x"))
	AssertEqual("Dictionary constants: [completion] min_zipf10 missing.",
		Refusal((All) => All["completion"].Delete("min_zipf10")))
	AssertEqual("Dictionary constants: [ledger] category missing.", Refusal((All) => All["ledger"].Delete("category")))
	List(Apps*) => _DCS_Error(() => Dictionary_AppMatcher(Map("apps", Apps), "linux"))
	AssertEqual("Dictionary excluded apps: the list declares no application.", List())
	AssertEqual("Dictionary excluded apps: an application lacks a unique id.", List("x"))
	Short := _DCS_App("a")
	Short.Delete("macos")
	AssertEqual("Dictionary excluded apps: a lacks its macos list.", List(Short))
	AssertEqual("Dictionary excluded apps: a holds an empty identity.", List(_DCS_App("a", , , [""])))
	AssertEqual("Dictionary excluded apps: Linux fragment Term is not lowercase.", List(_DCS_App("a", , , ["Term"])))
}
Test("dictionary words: a missing threshold or a wrong application is named (dictionary-autocorrect)", _DFW_Tables)





; ==========================
; ==========================
; ======= 2/ Reading =======
; ==========================
; ==========================

; The surrogate halves are the code units D800 to DBFF, then DC00 to DFFF.
_DFW_Characters() {
	Unit(Code) {
		Cell := Buffer(4, 0)
		NumPut("UShort", Code, Cell)
		return StrGet(Cell, 1, "UTF-16")
	}
	for Row in [[Unit(0xD7FF) . "a", 2], [Unit(0xD800) . Unit(0xDC00), 1], [Unit(0xDBFF) . Unit(0xDFFF), 1],
			[Unit(0xDC00) . "a", 2], ["é" . "a", 2], [Unit(0xE000) . "a", 2]]
		AssertEqual(Row[2], _Dictionary_Chars(Row[1]).Length, "text " . A_Index)
}
Test("dictionary words: only a whole pair is one character (dictionary-autocorrect)", _DFW_Characters)

_DFW_Shapes() {
	Sorted := _Dictionary_Sorted(["b", "c", "a", "B"])
	AssertEqual("B,a,b,c", _DT_Text(Sorted), "neighboring letters are ordered too")
	Near := _DCS_WithFile("a zq`n", Dictionary_LoadNeighbours)
	AssertEqual(true, Near["a"]["z"], "a letter nearby is a yes")
	Frequent := Map()
	_Dictionary_HashFrequent(Frequent, "50`tb a`n30`tB`n-5`tc", "PATH")
	AssertTrue(Frequent.Count == 4 && Frequent["b"] == 50 && Frequent["B"] == 30 && Frequent["c"] == -5,
		"words that differ in case are two words")
	for Word, Zipf in Frequent
		AssertEqual("Integer", Type(Zipf), "the frequency of " . Word)
	_Dictionary_HashFrequent(Frequent, "# only a comment", "PATH")
	AssertEqual(4, Frequent.Count)
	AssertEqual(false, Dictionary_Contains({ Lexicon: Map() }, "ab", "ab"))
	AssertEqual("", Dictionary_Bucket({ Completions: Map() }, "ab"))
}
Test("dictionary words: the tables keep what the lines say (dictionary-autocorrect)", _DFW_Shapes)
