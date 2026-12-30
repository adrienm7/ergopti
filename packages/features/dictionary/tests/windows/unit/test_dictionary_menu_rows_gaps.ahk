; tests/unit/dictionary/test_dictionary_menu_rows_gaps.ahk

; ==============================================================================
; MODULE: Dictionary Menu Rows Gaps (dictionary-autocorrect)
; DESCRIPTION:
; What the dictionary rows show and write when the menu builds them from the
; settings in force rather than from handed-in lists: the names of the rows, the
; summary of several languages, the check of a disabled application and the real
; write behind a click.
; ==============================================================================

#Requires AutoHotkey v2.0

_DMRG_NamesAndSummary() {
	Write(Path, Value) => true
	Rows := DictionaryMenuRows(["fr"], ["fr"], "", [], Write)
	AssertEqual(2, Rows[1]["items"].Length, "only the languages handed in are listed, after those of the computer")
	Rows := DictionaryMenuRows(["en", "fr"], ["en", "fr"], "", [], Write)
	Items := Rows[1]["items"]
	AssertEqual(HotstringsLanguageName("en"), Items[2]["label"], "each check is named after its language")
	AssertEqual(HotstringsLanguageName("fr"), Items[3]["label"])
	Both := HotstringsLanguageName("en") . ", " . HotstringsLanguageName("fr")
	AssertEqual(LabelValue(t("menu.hotstrings.dictionary.languages"), Both), Rows[1]["label"],
		"the summary separates the selected languages with a comma")
}
Test("dictionary menu: the checks are named and the summary lists them (dictionary-autocorrect)",
	_DMRG_NamesAndSummary)

_DMRG_SettingsInForce() {
	Check(Dir) {
		Click() {
			global Features
			Features := _DCL_Features("auto", true, ["fr"], ["a.exe", "winword.exe"])
			Rows := DictionaryMenuRows(["en", "fr"], , "winword.exe")
			AssertTrue(Rows[2]["checked"], "the saved disabled application is shown checked")
			Rows[2]["action"].Call()
			AssertEqual("a.exe", _DictionaryLayer_Join(Features["hotstrings"]["dictionary"]["disabled_apps"]),
				"a click writes the setting")
			AssertContains(FileRead(Dir . "\config.toml", "UTF-8"), "a.exe")
		}
		_DCL_WithWrites(Dir, Click)
	}
	_DCL_With(Check)
}
Test("dictionary menu: rows built from the settings show and write them (dictionary-autocorrect)",
	_DMRG_SettingsInForce)
