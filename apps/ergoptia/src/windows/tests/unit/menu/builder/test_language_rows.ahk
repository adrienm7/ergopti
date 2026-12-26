; tests/unit/menu/builder/test_language_rows.ahk

; ==============================================================================
; MODULE: « Je tape aussi en » and « Ne plus jamais corriger » menu rows
; DESCRIPTION:
; Builds menu/ui/builder/language_rows.ahk's two list providers from given
; settings with a recording write port, and checks the rows, their ticks and
; the value each click writes. Each language row must write its own language: a
; fat arrow made inside the loop would make every row write the last one.
; ==============================================================================

#Requires AutoHotkey v2.0

_LRT_Settings(Languages, Apps := 0, Disabled := 0) {
	Section := Map(ConfigLeaf.TYPED_LANGUAGES, Languages)
	if Apps is Map
		Section[ConfigLeaf.TYPED_LANGUAGES_APPS] := Apps
	if Disabled is Array
		Section[ConfigLeaf.DISABLED_ENTRIES] := Disabled
	return LanguageConflicts_Resolve(Section)
}

_LRT_Recorder(Writes) {
	return (Path, Value) => (Writes.Push(Map("path", Path, "value", Value)), true)
}

_LRT_Find(Rows, Label) {
	for Row in Rows
		if Row["label"] == Label
			return Row
	throw Error("No row labelled " . Label)
}

TestLanguageRows_Global() {
	Writes := []
	Rows := _HS_TypedLanguageRows(_LRT_Settings(["en"]), "", _LRT_Recorder(Writes))
	AssertEqual(1, Rows.Length, "one submenu row")
	AssertEqual(LabelValue(t("menu.hotstrings.typed_languages"), HotstringsLanguageName("en")), Rows[1]["label"])
	Items := Rows[1]["items"]
	Codes := LanguageConflicts_Languages()
	AssertEqual(Codes.Length, Items.Length, "a row per language, and no application part before one is known")
	AssertTrue(_LRT_Find(Items, HotstringsLanguageName("en"))["checked"], "English is ticked")
	AssertFalse(_LRT_Find(Items, HotstringsLanguageName("de"))["checked"], "German is not")
	_LRT_Find(Items, HotstringsLanguageName("de"))["action"].Call()
	_LRT_Find(Items, HotstringsLanguageName("it"))["action"].Call()
	_LRT_Find(Items, HotstringsLanguageName("en"))["action"].Call()
	AssertEqual(3, Writes.Length)
	AssertEqual(ConfigKey.HOTSTRINGS_TYPED_LANGUAGES, Writes[1]["path"])
	AssertEqual("de,en", LanguageConflicts_Join(Writes[1]["value"], ","), "each row writes its own language")
	AssertEqual("en,it", LanguageConflicts_Join(Writes[2]["value"], ","))
	AssertEqual("", LanguageConflicts_Join(Writes[3]["value"], ","), "a ticked language is switched off")
	None := _HS_TypedLanguageRows(_LRT_Settings([]), "", _LRT_Recorder([]))
	AssertEqual(LabelValue(t("menu.hotstrings.typed_languages"), t("menu.hotstrings.typed_languages_none")),
		None[1]["label"], "no language: « aucune autre langue »")
}
Test("language rows: the global languages tick and write their own code (language-rows-global)",
	TestLanguageRows_Global)

TestLanguageRows_Application() {
	Writes := []
	Settings := _LRT_Settings(["en"], Map("code.exe", ["de"]))
	Items := _HS_TypedLanguageRows(Settings, "Code.exe", _LRT_Recorder(Writes))[1]["items"]
	AppRow := Items[Items.Length]
	AssertEqual(LabelValue(Format(t("menu.hotstrings.typed_languages_app"), "Code"), HotstringsLanguageName("de")),
		AppRow["label"], "the application's own list, named without .exe")
	AppItems := AppRow["items"]
	AssertFalse(AppItems[1]["checked"], "« like the other applications » is not ticked")
	AssertTrue(_LRT_Find(AppItems, HotstringsLanguageName("de"))["checked"])
	AssertFalse(_LRT_Find(AppItems, HotstringsLanguageName("en"))["checked"], "the global list does not tick here")
	_LRT_Find(AppItems, HotstringsLanguageName("es"))["action"].Call()
	AppItems[1]["action"].Call()
	AssertEqual(ConfigKey.HOTSTRINGS_TYPED_LANGUAGES_APPS, Writes[1]["path"])
	AssertEqual("de,es", LanguageConflicts_Join(Writes[1]["value"]["code.exe"], ","))
	AssertEqual(0, Writes[2]["value"].Count, "following the global list again drops the application")
	Follow := _HS_TypedLanguageRows(_LRT_Settings(["en"]), "notepad.exe", _LRT_Recorder(Writes))[1]["items"]
	FollowItems := Follow[Follow.Length]["items"]
	AssertTrue(FollowItems[1]["checked"], "an application without a list follows the others")
	_LRT_Find(FollowItems, HotstringsLanguageName("de"))["action"].Call()
	AssertEqual("de,en", LanguageConflicts_Join(Writes[3]["value"]["notepad.exe"], ","),
		"its first list starts from the global one")
}
Test("language rows: the application's own languages (language-rows-application)",
	TestLanguageRows_Application)

TestLanguageRows_Disabled() {
	Writes := []
	Settings := _LRT_Settings([], 0, ["french_autocorrection/accents/diner", "french_magickey/rolls/diner",
		"french_autocorrection/accents/cote"])
	Rows := _HS_DisabledEntryRows(Settings, Map("key", "french_autocorrection/accents/bete", "trigger", "bete"),
		_LRT_Recorder(Writes))
	AssertEqual(2, Rows.Length)
	AssertEqual(Format(t("menu.hotstrings.disable_last_entry"), "bete"), Rows[1]["label"])
	Rows[1]["action"].Call()
	AssertEqual(ConfigKey.HOTSTRINGS_DISABLED_ENTRIES, Writes[1]["path"])
	AssertEqual(4, Writes[1]["value"].Length, "the last correction joins the list")
	AssertEqual(t("menu.hotstrings.disabled_entries") . " (3)", Rows[2]["label"])
	Items := Rows[2]["items"]
	AssertEqual(Format(t("menu.hotstrings.disabled_entry_enable"), "cote"), Items[1]["label"])
	AssertEqual(Format(t("menu.hotstrings.disabled_entry_enable"), "diner (french_autocorrection/accents)"),
		Items[2]["label"], "two entries with one trigger are told apart")
	Items[3]["action"].Call()
	AssertEqual("french_autocorrection/accents/cote,french_autocorrection/accents/diner",
		LanguageConflicts_Join(Writes[2]["value"], ","), "each row turns its own entry back on")
	Again := _HS_DisabledEntryRows(Settings, Map("key", "french_autocorrection/accents/cote", "trigger", "cote"),
		_LRT_Recorder([]))
	AssertEqual(1, Again.Length, "an entry already off is not offered again")
	AssertTrue(Again[1].Has("items"), "only the list remains")
	Empty := _HS_DisabledEntryRows(_LRT_Settings([]), 0, _LRT_Recorder([]))
	AssertEqual(0, Empty.Length, "nothing fired and nothing off: no row at all")
}
Test("language rows: the last correction and the entries to turn back on (language-rows-disabled)",
	TestLanguageRows_Disabled)

TestLanguageRows_WritePath() {
	; The features map the boot builds from the manifest holds the three leaves, so
	; WriteFeatureV2 finds them; a leaf it lacked would refuse every click.
	Built := ManifestBuildFeaturesMap()
	for Path in [ConfigKey.HOTSTRINGS_TYPED_LANGUAGES, ConfigKey.HOTSTRINGS_TYPED_LANGUAGES_APPS,
			ConfigKey.HOTSTRINGS_DISABLED_ENTRIES] {
		Location := FeatureLocateV2(Built, Path, "")
		AssertTrue(Location is Map, Path . " resolves to a writable leaf")
		AssertEqual("hotstrings", Location["section"], Path . " is written under [hotstrings]")
	}
	AssertThrows(() => _HS_LanguageWrite("hotstrings.enabled", true), "another setting is refused")
}
Test("language rows: the three leaves are writable feature paths (language-rows-write-path)",
	TestLanguageRows_WritePath)

TestLanguageRows_SettingsWindow() {
	global _LC_Settings
	Saved := _LC_Settings
	try {
		_LC_Settings := _LRT_Settings([], 0, ["french_autocorrection/accents/diner", "french_magickey/rolls/diner"])
		State := JsonParse(_HCWWeb_DisabledEntriesJson(_LC_Settings))
		AssertEqual(t("menu.hotstrings.disabled_entries"), State["title"])
		AssertEqual(t("menu.hotstrings.disabled_entries_none"), State["none"])
		AssertEqual(2, State["entries"].Length)
		AssertEqual("french_autocorrection/accents/diner", State["entries"][1]["key"])
		AssertEqual(Format(t("menu.hotstrings.disabled_entry_enable"), "diner (french_autocorrection/accents)"),
			State["entries"][1]["label"], "the page shows the menu's label")
		Writes := []
		AssertTrue(_HCWWeb_EnableEntry("french_magickey/rolls/diner", _LRT_Recorder(Writes)))
		AssertEqual(ConfigKey.HOTSTRINGS_DISABLED_ENTRIES, Writes[1]["path"])
		AssertEqual("french_autocorrection/accents/diner", LanguageConflicts_Join(Writes[1]["value"], ","),
			"the page's key is turned back on")
		AssertFalse(_HCWWeb_EnableEntry("french_autocorrection/accents/cote", _LRT_Recorder(Writes)),
			"a key outside the list changes nothing")
		AssertFalse(_HCWWeb_EnableEntry(42, _LRT_Recorder(Writes)))
		AssertEqual(1, Writes.Length)
		_LC_Settings := _LRT_Settings([])
		AssertEqual(0, JsonParse(_HCWWeb_DisabledEntriesJson(_LC_Settings))["entries"].Length)
	} finally {
		_LC_Settings := Saved
	}
}
Test("language rows: the settings window lists the disabled entries and turns one back on (language-rows-window)",
	TestLanguageRows_SettingsWindow)
TestLanguageRows_Captions() {
	Items := _HS_TypedLanguageRows(_LRT_Settings(["de", "en"]), "notepad.exe", _LRT_Recorder([]))[1]
	AssertEqual(LabelValue(t("menu.hotstrings.typed_languages"),
		HotstringsLanguageName("de") . ", " . HotstringsLanguageName("en")), Items["label"],
		"two languages are listed with a comma")
	AppRow := Items["items"][Items["items"].Length]
	AssertEqual(t("menu.hotstrings.typed_languages_app_default"), AppRow["items"][1]["label"],
		"the first choice of an application is to follow the others")
}
Test("language rows: the captions name the languages and the default choice (language-rows-captions)",
	TestLanguageRows_Captions)
