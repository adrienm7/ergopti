; tests/unit/dictionary/test_dictionary_menu_rows.ahk

; ==============================================================================
; MODULE: Dictionary Menu Rows (dictionary-autocorrect)
; DESCRIPTION:
; The data of the hotstring_dictionary_languages list row
; (dictionary/menu_rows.ahk), the rows macOS and Linux draw from
; common/dictionary/engine/menu_rows.lua: « Langues du dictionnaire » with a
; check per shipped dictionary, « Modèle du mot suivant » grayed with why, then
; « Désactiver dans <application> », each action writing the toggled, sorted
; list through the write port.
; ==============================================================================

#Requires AutoHotkey v2.0

TestDictionaryMenu_Rows() {
	Writes := []
	Write(Path, Value) => (Writes.Push([Path, Value]), true)
	Rows := DictionaryMenuRows(["en", "fr"], ["fr"], "winword.exe", [], Write)
	AssertEqual(3, Rows.Length, "the languages, the next-word model, then the application")
	AssertEqual(LabelValue(t("menu.hotstrings.dictionary.languages"), HotstringsLanguageName("fr")), Rows[1]["label"],
		"the summary names the selected languages")
	Items := Rows[1]["items"]
	AssertEqual(2, Items.Length, "a check per shipped dictionary")
	AssertFalse(Items[1]["checked"], "English is not selected")
	AssertTrue(Items[2]["checked"], "French is")
	Items[1]["action"].Call()
	AssertEqual(ConfigKey.HOTSTRINGS_DICTIONARY_LANGUAGES, Writes[1][1], "a language writes the languages")
	AssertEqual("en,fr", _DT_Text(Writes[1][2]), "English is added, sorted")
	Items[2]["action"].Call()
	AssertEqual("", _DT_Text(Writes[2][2]), "French is removed")
	AssertEqual(t("menu.hotstrings.dictionary.next_word"), Rows[2]["label"], "the next-word model is named")
	AssertTrue(Rows[2]["disabled"], "it is grayed: Windows has none")
	AssertEqual("platform_reason.next_word_model_is_not_on_windows", Rows[2]["disabled_reason_key"],
		"and says why")
	AssertFalse(Rows[2].Has("action"), "it does nothing")
	AssertEqual(Format(t("menu.hotstrings.dictionary.app_disable"), "winword"), Rows[3]["label"],
		"the application is named without its extension")
	AssertFalse(Rows[3]["checked"], "the application is not disabled yet")
	Rows[3]["action"].Call()
	AssertEqual(ConfigKey.HOTSTRINGS_DICTIONARY_DISABLED_APPS, Writes[3][1], "the application row writes the list")
	AssertEqual("winword.exe", _DT_Text(Writes[3][2]), "the application is added")
	AssertEqual(2, DictionaryMenuRows(["en", "fr"], [], "", [], Write).Length, "no application row before a fire")
	AssertEqual(LabelValue(t("menu.hotstrings.dictionary.languages"), t("menu.hotstrings.typed_languages_none")),
		DictionaryMenuRows(["en", "fr"], [], "", [], Write)[1]["label"], "no language reads as none")
}
Test("dictionary menu: the language checks and the per-application row (dictionary-autocorrect)",
	TestDictionaryMenu_Rows)
