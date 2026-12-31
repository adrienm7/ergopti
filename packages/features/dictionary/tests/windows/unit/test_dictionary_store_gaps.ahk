; tests/unit/dictionary/test_dictionary_store_gaps.ahk

; ==============================================================================
; MODULE: Dictionary Files (dictionary-autocorrect)
; DESCRIPTION:
; What dictionary/engine/dictionary.ahk answers about the files the layer reads:
; the letters, the languages a release publishes and the excluded applications.
; Every fixture is written under TestLongTemp(), so each refusal is named exactly.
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

TestDictionaryStore_Lists() {
	AssertEqual("De,en,es,fr", _DT_Text(_Dictionary_Sorted(["fr", "en", "es", "De"])), "code-point order, capitals first")
	AssertTrue(_Dictionary_Holds(["en", "fr"], "fr"))
	AssertFalse(_Dictionary_Holds(["en"], "fr"))
}
Test("dictionary files: order and membership (dictionary-autocorrect)", TestDictionaryStore_Lists)

TestDictionaryStore_Charset() {
	Set := _DCS_WithFile("# letters`n`na A a`nb B b`né É e`n", Dictionary_LoadCharset)
	AssertEqual(3, Set.Order.Length, "comments and empty lines are skipped")
	AssertTrue(Set.ToLower["É"] == "é" && Set.ToLower["é"] == "é" && Set.ToUpper["é"] == "É")
	AssertEqual("e", Set.Folds["é"])
	AssertContains(_DCS_Error(() => _DCS_WithFile("a A`n", Dictionary_LoadCharset)), "malformed line « a A »")
	AssertContains(_DCS_Error(() => _DCS_WithFile("# only`n", Dictionary_LoadCharset)), "charset is empty")
	AssertContains(_DCS_Error(() => Dictionary_LoadCharset(TestLongTemp() . "\dct_absent.txt")), "charset missing: ")
}
Test("dictionary files: the charset gives case and fold (dictionary-autocorrect)", TestDictionaryStore_Charset)

TestDictionaryStore_Languages() {
	AssertEqual("de,en,es,fr,it,nl,pt", _DT_Text(Dictionary_AvailableLanguages(_DT_DataDir())),
		"the languages a release publishes words for, sorted")
	AssertContains(_DCS_Error(() => Dictionary_AvailableLanguages(TestLongTemp() . "\dct_absent")), "word_downloads.json missing: ")
}
Test("dictionary files: the languages with words (dictionary-autocorrect)", TestDictionaryStore_Languages)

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
