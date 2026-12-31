; tests/unit/dictionary/test_system_languages.ahk

; ==============================================================================
; MODULE: Languages Of The Computer
; DESCRIPTION:
; Replays common/tests/corpus/dictionary/system_languages_vectors.json through the
; AutoHotkey generated from system_languages.lua, as
; common/tests/lua/dictionary/system_languages_contract.lua does for macOS and
; Linux, and reads the languages of this Windows.
; ==============================================================================

#Requires AutoHotkey v2.0

TestSystemLanguages_Cases() {
	Document := JsonParse(FileRead(A_ScriptDir . "\..\..\common\tests\corpus\dictionary\system_languages_vectors.json", "UTF-8"))
	Assert(Document["cases"].Length > 0, "the shared cases are read")
	for Row in Document["cases"]
		AssertEqual(_DT_Text(Row["languages"]),
			_DT_Text(SystemLanguages_Resolved(Row["chosen"], Row["locales"], Document["with_words"])), Row["name"])
	AssertTrue(SystemLanguages_Follows(SystemLanguages_OfTheSystem()))
	AssertFalse(SystemLanguages_Follows(["fr"]))
	AssertFalse(SystemLanguages_Follows([]))
}
Test("system languages: a choice means the languages of the shared cases (correction-on)", TestSystemLanguages_Cases)

TestSystemLanguages_OfThisWindows() {
	Codes := NativeSystemLanguages()
	AssertEqual(NativeSystemUiLanguageCode(), Codes[1], "the language of Windows comes first")
	Assert(Codes.Length > 1, "then those of its keyboards")
	for Code in Codes
		AssertTrue(RegExMatch(Code, "^[a-z]{0,3}$") == 1, "a code, or nothing: " . Code)
}
Test("system languages: Windows names its own, then those of its keyboards (correction-on)", TestSystemLanguages_OfThisWindows)
