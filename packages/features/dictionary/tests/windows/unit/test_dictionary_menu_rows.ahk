; tests/unit/dictionary/test_dictionary_menu_rows.ahk

; ==============================================================================
; MODULE: Dictionary Menu Rows (dictionary-autocorrect)
; DESCRIPTION:
; The data of the hotstring_dictionary_languages list row
; (dictionary/menu_rows.ahk), the rows macOS and Linux draw from
; common/dictionary/engine/menu_rows.lua: « Langues du dictionnaire » with a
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
	AssertEqual(3, Items.Length, "the languages of the computer, then a check per language with words")
	AssertFalse(Items[1]["checked"] || Items[2]["checked"], "neither the computer's nor English is selected")
	AssertTrue(Items[3]["checked"], "French is")
	Items[2]["action"].Call()
	AssertEqual(ConfigKey.HOTSTRINGS_DICTIONARY_LANGUAGES, Writes[1][1], "a language writes the languages")
	AssertEqual("en,fr", _DT_Text(Writes[1][2]), "English is added, sorted")
	Items[3]["action"].Call()
	AssertEqual("", _DT_Text(Writes[2][2]), "French is removed")
	AssertEqual(Format(t("menu.hotstrings.dictionary.app_disable"), "winword"), Rows[2]["label"],
		"the application is named without its extension")
	AssertFalse(Rows[2]["checked"], "the application is not disabled yet")
	Rows[2]["action"].Call()
	AssertEqual(ConfigKey.HOTSTRINGS_DICTIONARY_DISABLED_APPS, Writes[3][1], "the application row writes the list")
	AssertEqual("winword.exe", _DT_Text(Writes[3][2]), "the application is added")
	Rows := DictionaryMenuRows(["en", "fr"], ["fr"], "winword.exe", [], Write, { Coming: ["fr", "en"], Failed: ["de"],
		Missing: ["sv"] })
	AssertEqual(5, Rows.Length, "the languages that wait come before the application")
	AssertEqual(Format(t("menu.hotstrings.dictionary.words_coming"),
		HotstringsLanguageName("fr") . ", " . HotstringsLanguageName("en")), Rows[2]["label"])
	AssertEqual(Format(t("menu.hotstrings.dictionary.words_failed"), HotstringsLanguageName("de")), Rows[3]["label"])
	AssertEqual(Format(t("menu.hotstrings.dictionary.words_missing"), HotstringsLanguageName("sv")), Rows[4]["label"])
	AssertTrue(Rows[2]["disabled"] && Rows[3]["disabled"] && Rows[4]["disabled"], "they say something and do nothing")
	AssertEqual(1, DictionaryMenuRows(["en", "fr"], [], "", [], Write).Length, "no application row before a fire")
	AssertEqual(LabelValue(t("menu.hotstrings.dictionary.languages"), t("menu.hotstrings.dictionary.languages_none")),
		DictionaryMenuRows(["en", "fr"], [], "", [], Write)[1]["label"], "no language reads as none")
}
Test("dictionary menu: the language checks and the per-application row (dictionary-autocorrect)",
	TestDictionaryMenu_Rows)

TestDictionaryMenu_FollowsTheComputer() {
	Writes := []
	Write(Path, Value) => (Writes.Push(_DT_Text(Value)), true)
	RowsFor(Languages, Locales) => DictionaryMenuRows(["de", "en", "fr"], Languages, "", [], Write, , Locales)
	Rows := RowsFor(["system"], ["fr", "sv", "en"])
	Both := HotstringsLanguageName("en") . ", " . HotstringsLanguageName("fr")
	AssertEqual(LabelValue(t("menu.hotstrings.dictionary.languages"), Both), Rows[1]["label"], "the summary names the languages in force")
	Items := Rows[1]["items"]
	AssertEqual(Format(t("menu.hotstrings.dictionary.languages_system"), Both), Items[1]["label"])
	AssertTrue(Items[1]["checked"] && Items[3]["checked"] && Items[4]["checked"])
	AssertFalse(Items[2]["checked"], "German is not a language of this computer")
	Items[3]["action"].Call(), Items[2]["action"].Call(), Items[1]["action"].Call()
	RowsFor(["fr"], ["en"])[1]["items"][1]["action"].Call()
	AssertEqual("fr", Writes[1], "a language unchecked leaves the others in force")
	AssertEqual("de,en,fr", Writes[2], "one checked joins them")
	AssertEqual("en,fr", Writes[3], "the choice is kept as it is once it no longer follows")
	AssertEqual("system", Writes[4], "and is given up for the computer's")
	AssertEqual(Format(t("menu.hotstrings.dictionary.languages_system"), t("menu.hotstrings.dictionary.languages_none")),
		RowsFor(["system"], ["sv"])[1]["items"][1]["label"], "a computer in a language without words has none")
}
Test("dictionary menu: the languages of the computer, until the user chooses (correction-on)",
	TestDictionaryMenu_FollowsTheComputer)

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
