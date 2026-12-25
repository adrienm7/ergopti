; tests/unit/menu/builder/test_menu_engine_behaviour.ahk

; ==============================================================================
; MODULE: Tray Menu Generic Engine Behaviour Tests
; DESCRIPTION:
; The pure decisions of menu/ui/builder/engine.ahk: which gate a feature obeys,
; which switches apply without a reload, category titles and the label
; substitutions.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMEB_Master() {
	for Path, Gate in Map("Autocorrection.x", "Hotstrings", "DistancesReduction", "Hotstrings",
			"SFBsReduction.y", "Hotstrings", "Rolls.z", "Hotstrings", "MagicKey", "Hotstrings",
			"DynamicHotstrings.a", "Hotstrings", "Personal.b", "Hotstrings", "Shortcuts.Personal", "Shortcuts",
			"Layout.base_row", "Layout", "TapHolds", "TapHolds")
		AssertEqual(Gate, _MasterCategoryFor(Path), Path)
}
Test("menu engine: every hotstring category obeys the Hotstrings gate", _TMEB_Master)

_TMEB_Gates() {
	global _MM_MANIFEST_ROOT_CACHE
	Saved := _MM_MANIFEST_ROOT_CACHE
	Default := "Autocorrection,DistancesReduction,SFBsReduction,Rolls,MagicKey,DynamicHotstrings,Personal"
	try {
		_MM_MANIFEST_ROOT_CACHE := Map("master_gates", Map("hotstring_sub_categories", ["Only"]))
		AssertEqual("Only", _TMEB_Join(_MG_LoadHotstringSubCategories()), "the manifest names the categories")
		AssertEqual("Hotstrings", _MasterCategoryFor("Only.x"))
		AssertEqual("Autocorrection", _MasterCategoryFor("Autocorrection.x"), "and replaces the built-in list")
		for Root in [Map(), Map("master_gates", "x"), Map("master_gates", Map()),
				Map("master_gates", Map("hotstring_sub_categories", [])),
				Map("master_gates", Map("hotstring_sub_categories", "Only"))] {
			_MM_MANIFEST_ROOT_CACHE := Root
			AssertEqual(Default, _TMEB_Join(_MG_LoadHotstringSubCategories()))
		}
	} finally _MM_MANIFEST_ROOT_CACHE := Saved
}

_TMEB_Join(List) {
	Text := ""
	for Item in List
		Text .= (A_Index > 1 ? "," : "") . Item
	return Text
}
Test("menu engine: the gated categories come from the manifest, else the built-in list", _TMEB_Gates)

_TMEB_Live() {
	for Path in ["layout." . ConfigLeaf.ERGOPTI_ALT_GR, ConfigKey.LAYOUT_EMULATE_NUMBER_ROW, ConfigKey.LAYOUT_EMULATE_TOP_ROW,
			ConfigKey.LAYOUT_EMULATE_HOME_ROW, ConfigKey.LAYOUT_EMULATE_BOTTOM_ROW,
			ConfigKey.SHORTCUTS_WRAP_TEXT_IF_SELECTED]
		AssertTrue(FeatureSwitchIsReadAtPress(Path), Path . " applies without a reload")
	for Path in [ConfigKey.LAYOUT_ERGOPTI_BASE, "shortcuts.personal.x", ""]
		AssertFalse(FeatureSwitchIsReadAtPress(Path), Path . " is not read at each press")
}
Test("menu engine: only switches read at the press apply without a reload", _TMEB_Live)

_TMEB_Titles() {
	global _I18nCache, _I18nCacheLoaded
	SavedCache := _I18nCache, SavedLoaded := _I18nCacheLoaded
	try {
		_I18nCache := Map()
		_I18nCacheLoaded := true
		for Key in ["category.distances_reduction", "category.sfbs_reduction", "category.rolls",
				"category.autocorrection", "category.magic_key", "category.dynamic_hotstrings", "category.personal",
				"menu.shortcuts.title", "menu.tapholds.title", "menu.gestures.title"]
			_I18nCache[Key] := "T:" . Key
		for Category, Key in Map("DistancesReduction", "category.distances_reduction", "SFBsReduction",
				"category.sfbs_reduction", "Rolls", "category.rolls", "Autocorrection", "category.autocorrection",
				"MagicKey", "category.magic_key", "DynamicHotstrings", "category.dynamic_hotstrings",
				"Personal", "category.personal", "Shortcuts", "menu.shortcuts.title",
				"TapHolds", "menu.tapholds.title", "Gestures", "menu.gestures.title")
			AssertEqual("T:" . Key, GetCategoryTitle(Category), Category)
		_I18nCache["menu.hotstrings.unnamed_entry"] := "Unnamed"
		AssertEqual("Unnamed", GetCategoryTitle("no_such_category"), "never an empty row or the id")
	} finally {
		_I18nCache := SavedCache
		_I18nCacheLoaded := SavedLoaded
	}
}
Test("menu engine: each category has its translated title", _TMEB_Titles)

; The dynamic count reads the personal values: none, with a fresh cache.
_TMEB_Substitutions() {
	global _TomlCountCache, PersonalInformation
	SavedCache := _TomlCountCache
	Saved := IsSet(PersonalInformation) ? PersonalInformation : unset
	try {
		_TomlCountCache := Map()
		PersonalInformation := Map("phone_number", "", "phone_number_clean", "",
			"social_security_number", "", "iban", "")
		_TMEB_AssertSubstitutions()
	} finally {
		_TomlCountCache := SavedCache
		PersonalInformation := IsSet(Saved) ? Saved : unset
	}
}

_TMEB_AssertSubstitutions() {
	Label := "Date {date}"
	Today := FormatTime(, "dd/MM/yyyy")
	Stamp := FormatTime(, "yyyy_MM_dd")
	AssertEqual("Date " . Today . " (1)", _ApplyMenuLabelDynamicSubstitutions(Label,
		ConfigKey.HOTSTRINGS_DYNAMIC_DATE_FR), "the French date, and one dynamic entry")
	AssertEqual("Date " . Stamp . " (1)", _ApplyMenuLabelDynamicSubstitutions(Label,
		ConfigKey.HOTSTRINGS_DYNAMIC_DATE))
	AssertEqual("Date {date}", _ApplyMenuLabelDynamicSubstitutions(Label, "layout.base_row"),
		"a row without a dynamic path keeps its text")
	AssertEqual("Plain", _ApplyMenuLabelDynamicSubstitutions("Plain", "shortcuts.a.b"),
		"a count belongs to hotstring rows only")
	AssertEqual("Plain", _ApplyMenuLabelDynamicSubstitutions("Plain", "hotstrings.personal.b"))
}
Test("menu engine: dynamic labels get today's date and the entry count", _TMEB_Substitutions)

_TMEB_Letter() {
	AssertTrue(_ManifestEntryHasLetter(Map("default", Map("letter", ""))))
	AssertFalse(_ManifestEntryHasLetter(Map("default", Map("enabled", true))))
	AssertFalse(_ManifestEntryHasLetter(Map("default", true)))
	AssertFalse(_ManifestEntryHasLetter(Map("letter", "")), "without a default there is no letter")
	AssertFalse(_ManifestEntryHasLetter("x"))
}
Test("menu engine: a letter-remap entry is recognised", _TMEB_Letter)
