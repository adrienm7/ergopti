; tests/unit/dictionary/test_dictionary.ahk

; ==============================================================================
; MODULE: Dictionary Engine Port (dictionary-autocorrect)
; DESCRIPTION:
; Replays every section of
; _shared/tests/corpus/dictionary/dictionary_vectors.json against the
; AutoHotkey port (dictionary/engine/dictionary.ahk) over the shipped
; dictionaries, as _shared/tests/lua/hotstrings/dictionary_contract.lua does for
; the shared Lua engine on macOS and Linux, so the three drivers correct and
; complete identically. A malformed file is refused.
; ==============================================================================

#Requires AutoHotkey v2.0

_DT_DataDir() {
	return A_ScriptDir . "\..\..\_shared\dictionary\data"
}

_DT_Vectors() {
	static Cached := 0
	if !IsObject(Cached)
		Cached := JsonParse(FileRead(A_ScriptDir . "\..\..\_shared\tests\corpus\dictionary\dictionary_vectors.json", "UTF-8"))
	return Cached
}

; The engine over every shipped dictionary, loaded once for the whole run.
DictionaryTestEngine() {
	static Engine := 0
	if !IsObject(Engine)
		Engine := Dictionary_New(_DT_DataDir(), Dictionary_AvailableLanguages(_DT_DataDir()),
			ParseTomlFile(_DT_DataDir() . "\constants.toml"))
	return Engine
}

; A JSON value (null included) as the text an assertion compares.
_DT_Text(Value) {
	if Value == JSON_NULL
		return "nil"
	if Value is Array {
		Out := ""
		for Index, Item in Value
			Out .= (Index > 1 ? "," : "") . Item
		return Out
	}
	if Value is Integer
		return Value ? "true" : "false"
	return Value == "" ? "nil" : String(Value)
}

_DT_Active(Name) {
	Setup := _DT_Vectors()["setups"][Name]
	return Dictionary_ActiveLanguages(Setup["selected"], Setup["typed"],
		Dictionary_AvailableLanguages(_DT_DataDir()))
}

TestDictionary_ActiveLanguages() {
	Available := Dictionary_AvailableLanguages(_DT_DataDir())
	AssertEqual("en,fr", _DT_Text(Available), "the shipped dictionaries, sorted")
	for Index, Vec in _DT_Vectors()["active_languages"] {
		Result := Dictionary_ActiveLanguages(Vec["selected"], Vec["typed"], Available)
		AssertEqual(_DT_Text(Vec["candidates"]), _DT_Text(Result.Candidates), "candidates " . Index)
		AssertEqual(_DT_Text(Vec["guards"]), _DT_Text(Result.Guards), "guards " . Index)
		AssertEqual(_DT_Text(Vec["autocorrect"]), Result.Autocorrect ? "true" : "false", "autocorrect " . Index)
		AssertEqual(_DT_Text(Vec["reason"]), _DT_Text(Result.Reason), "reason " . Index)
	}
}
Test("dictionary: the language policy vectors (dictionary-autocorrect)", TestDictionary_ActiveLanguages)

TestDictionary_FoldAndCase() {
	Charset := DictionaryTestEngine().Charset
	for Vec in _DT_Vectors()["fold"]
		AssertEqual(Vec["key"], Dictionary_Fold(Charset, _Dictionary_Chars(Vec["word"])), "fold " . Vec["word"])
	for Vec in _DT_Vectors()["case_shape"]
		AssertEqual(_DT_Text(Vec["shape"]), _DT_Text(Dictionary_CaseShape(Charset, _Dictionary_Chars(Vec["word"]))),
			"case shape " . Vec["word"])
}
Test("dictionary: the fold and case shape vectors (dictionary-autocorrect)", TestDictionary_FoldAndCase)

TestDictionary_Corrections() {
	Engine := DictionaryTestEngine()
	for Vec in _DT_Vectors()["correct"] {
		Name := Vec["setup"] . " " . Vec["typed"]
		Result := Dictionary_Correct(Engine, Vec["typed"], _DT_Active(Vec["setup"]), &Reason)
		AssertEqual(_DT_Text(Vec["output"]), IsObject(Result) ? Result.Output : "nil", "output " . Name)
		AssertEqual(_DT_Text(Vec["kind"]), IsObject(Result) ? Result.Kind : "nil", "kind " . Name)
		AssertEqual(_DT_Text(Vec["reason"]), _DT_Text(Reason), "reason " . Name)
		if IsObject(Result)
			AssertEqual(StrLen(Vec["typed"]), Result.Erase, "erase " . Name)
	}
}
Test("dictionary: the correction vectors (dictionary-autocorrect)", TestDictionary_Corrections)

TestDictionary_Completions() {
	Engine := DictionaryTestEngine()
	for Vec in _DT_Vectors()["complete"] {
		Name := Vec["setup"] . " " . Vec["typed"]
		Result := Dictionary_Complete(Engine, Vec["typed"], _DT_Active(Vec["setup"]), &Reason)
		AssertEqual(_DT_Text(Vec["output"]), IsObject(Result) ? Result.Output : "nil", "output " . Name)
		AssertEqual(_DT_Text(Vec["suffix"]), IsObject(Result) ? _DT_Text(Result.Suffix) : "nil", "suffix " . Name)
		AssertEqual(_DT_Text(Vec["reason"]), _DT_Text(Reason), "reason " . Name)
	}
}
Test("dictionary: the completion vectors (dictionary-autocorrect)", TestDictionary_Completions)

; What the statistics counted, as the layer gathers it.
_DT_Memory(Engine, Counted) {
	Memory := Learned_Create()
	for Pair in Counted
		DictionaryPersonal_Gather(Memory, DictionaryPersonal_Limits(Engine), Engine.Charset, Pair[1], Pair[2], 1)
	return Memory
}

TestDictionary_PersonalCompletions() {
	Engine := DictionaryTestEngine()
	for Vec in _DT_Vectors()["complete_personal"] {
		Memory := _DT_Memory(Engine, Vec["counted"])
		Result := Dictionary_Complete(Engine, Vec["typed"], _DT_Active(Vec["setup"]), &Reason, Memory)
		AssertEqual(_DT_Text(Vec["output"]), IsObject(Result) ? Result.Output : "nil", "output " . Vec["name"])
		AssertEqual(_DT_Text(Vec["reason"]), _DT_Text(Reason), "reason " . Vec["name"])
	}
}
Test("dictionary: the user's own words in completions", TestDictionary_PersonalCompletions)

TestDictionary_ExcludedApps() {
	for Index, Vec in _DT_Vectors()["excluded_apps"] {
		Matches := Dictionary_ExcludedAppMatcher(_DT_DataDir(), Vec["platform"])
		AssertEqual(_DT_Text(Vec["excluded"]), Matches.Call(Vec["app"]) ? "true" : "false",
			Vec["platform"] . " " . Vec["app"])
	}
	AssertThrows(() => Dictionary_ExcludedAppMatcher(_DT_DataDir(), "beos"), "an unknown platform is refused")
}
Test("dictionary: the excluded application vectors (dictionary-autocorrect)", TestDictionary_ExcludedApps)

; Writes Text as a dictionary file and returns the error message its load raises.
_DT_LoadError(Text) {
	Path := A_Temp . "\ergopti_dictionary_probe_" . A_TickCount . ".txt"
	FileAppend(Text, Path, "UTF-8-RAW")
	try {
		Dictionary_LoadStore(Path)
		return ""
	} catch as Err {
		return Err.Message
	} finally FileDelete(Path)
}

TestDictionary_RefusesMalformedFiles() {
	Assert(InStr(_DT_LoadError("@format 2`n@language fr`n@alphabet a`n@count 0`n@end`n"), "format"),
		"another format version is refused")
	Assert(InStr(_DT_LoadError("@format 1`n@language fr`n@alphabet a`n@count 0`n"), "truncated"),
		"a file with no @end is refused")
	Assert(InStr(_DT_LoadError("@format 1`n@language fr`n@alphabet a`n@count 1`n@accents`nsans tab`n@end`n"),
		"malformed"), "an accents line with no tab is refused")
	Assert(InStr(_DT_LoadError("@format 1`n@language fr`n@alphabet a`n@count 1`n@frequent`nxx`ta`n@end`n"),
		"malformed"), "a frequent line with no zipf10 is refused")
	AssertEqual("", _DT_LoadError("# header`n@format 1`n@language fr`n@alphabet a`n@count 1`n@frequent`n40`ta`n"
		. "@lexicon`na`ta`n@accents`n@completions`n@end`n"), "a well-formed file loads")
}
Test("dictionary: a malformed dictionary file is refused (dictionary-autocorrect)",
	TestDictionary_RefusesMalformedFiles)
