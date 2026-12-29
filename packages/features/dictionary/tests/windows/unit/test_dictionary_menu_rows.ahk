; tests/unit/dictionary/test_dictionary_menu_rows.ahk

; ==============================================================================
; MODULE: Dictionary Menu Rows (dictionary-autocorrect)
; DESCRIPTION:
; The data of the hotstring_dictionary_languages list row
; (dictionary/menu_rows.ahk), the rows macOS and Linux draw from
; _shared/dictionary/engine/menu_rows.lua: « Langues du dictionnaire » with a
; check per language with words, then « Désactiver dans <application> », each
; action writing the toggled, sorted list through the write port.
; ==============================================================================

#Requires AutoHotkey v2.0

TestDictionaryMenu_Rows() {
	Writes := []
	Write(Path, Value) => (Writes.Push([Path, Value]), true)
	Rows := DictionaryMenuRows(["en", "fr"], ["fr"], "winword.exe", [], Write)
	AssertEqual(2, Rows.Length, "the languages, then the application")
	AssertEqual(LabelValue(t("menu.hotstrings.dictionary.languages"), HotstringsLanguageName("fr")), Rows[1]["label"],
		"the summary names the selected languages")
	Items := Rows[1]["items"]
	AssertEqual(2, Items.Length, "a check per language with words")
	AssertFalse(Items[1]["checked"], "English is not selected")
	AssertTrue(Items[2]["checked"], "French is")
	Items[1]["action"].Call()
	AssertEqual(ConfigKey.HOTSTRINGS_DICTIONARY_LANGUAGES, Writes[1][1], "a language writes the languages")
	AssertEqual("en,fr", _DT_Text(Writes[1][2]), "English is added, sorted")
	Items[2]["action"].Call()
	AssertEqual("", _DT_Text(Writes[2][2]), "French is removed")
	AssertEqual(Format(t("menu.hotstrings.dictionary.app_disable"), "winword"), Rows[2]["label"],
		"the application is named without its extension")
	AssertFalse(Rows[2]["checked"], "the application is not disabled yet")
	Rows[2]["action"].Call()
	AssertEqual(ConfigKey.HOTSTRINGS_DICTIONARY_DISABLED_APPS, Writes[3][1], "the application row writes the list")
	AssertEqual("winword.exe", _DT_Text(Writes[3][2]), "the application is added")
	Rows := DictionaryMenuRows(["en", "fr"], ["fr"], "winword.exe", [], Write, { Coming: ["fr", "en"], Missing: ["sv"] })
	AssertEqual(4, Rows.Length, "the languages that wait come before the application")
	AssertEqual(Format(t("menu.hotstrings.dictionary.words_coming"),
		HotstringsLanguageName("fr") . ", " . HotstringsLanguageName("en")), Rows[2]["label"])
	AssertEqual(Format(t("menu.hotstrings.dictionary.words_missing"), HotstringsLanguageName("sv")), Rows[3]["label"])
	AssertTrue(Rows[2]["disabled"] && Rows[3]["disabled"], "they say something and do nothing")
	AssertEqual(1, DictionaryMenuRows(["en", "fr"], [], "", [], Write).Length, "no application row before a fire")
	AssertEqual(LabelValue(t("menu.hotstrings.dictionary.languages"), t("menu.hotstrings.typed_languages_none")),
		DictionaryMenuRows(["en", "fr"], [], "", [], Write)[1]["label"], "no language reads as none")
}
Test("dictionary menu: the language checks and the per-application row (dictionary-autocorrect)",
	TestDictionaryMenu_Rows)

TestDictionaryMenu_Choices() {
	Writes := []
	Commands := DictionaryMenuCommands((Path, Value) => (Writes.Push(Path . "=" . Value), true))
	AssertEqual(3, Commands.Count, "a command per choice row")
	Commands[MenuCommand.DICTIONARY_CORRECT].Call("offer")
	Commands[MenuCommand.DICTIONARY_LEARN_TIMES].Call(3)
	Commands[MenuCommand.DICTIONARY_WORDS_BOLD].Call("quiet")
	AssertEqual(ConfigKey.HOTSTRINGS_DICTIONARY_CORRECT . "=offer," . ConfigKey.HOTSTRINGS_DICTIONARY_LEARN_TIMES . "=3,"
		. ConfigKey.HOTSTRINGS_DICTIONARY_WORDS_BOLD . "=quiet", _DT_Text(Writes), "each writes its own setting")
	Check(Dir) {
		global Features
		Features := _DCL_Features("offer")
		Getters := DictionaryMenuGetters()
		AssertEqual(3, Getters.Count)
		AssertEqual("offer", Getters[ConfigKey.HOTSTRINGS_DICTIONARY_CORRECT].Call(), "a row shows the setting in force")
		AssertEqual(2, Getters[ConfigKey.HOTSTRINGS_DICTIONARY_LEARN_TIMES].Call())
		AssertEqual("normal", Getters[ConfigKey.HOTSTRINGS_DICTIONARY_WORDS_BOLD].Call())
	}
	_DCL_With(Check)
}
Test("dictionary menu: the choice rows read and write their own setting (words-computers-menus)",
	TestDictionaryMenu_Choices)
