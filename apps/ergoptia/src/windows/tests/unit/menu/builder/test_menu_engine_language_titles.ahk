; tests/unit/menu/builder/test_menu_engine_language_titles.ahk

; ==============================================================================
; MODULE: Titles of the Language Hotstring Categories
; DESCRIPTION:
; A language category carries the title of the neutral category it is named
; after, inside its language's submenu: French « autocorrection » is still
; « Autocorrection ». One an extension supplies (French distances reduction)
; is named from its manifest group. A category with no title is told as
; unnamed and the log names it.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMELT_PackCategories() {
	for Category, Neutral in Map("FrenchAutocorrection", "category.autocorrection",
			"EnglishAutocorrection", "category.autocorrection", "FrenchMagicKey", "category.magic_key",
			"EnglishMagicKey", "category.magic_key")
		AssertEqual(t(Neutral), GetCategoryTitle(Category), Category . " is named after its neutral category")
}
Test("menu engine: a language category is named after its neutral category", _TMELT_PackCategories)

_TMELT_ExtensionCategory() {
	AssertEqual(t("category.distances_reduction"), GetCategoryTitle("FrenchDistancesReduction"),
		"a category an extension supplies is named from its manifest group")
}
Test("menu engine: a language category an extension supplies is named from its group", _TMELT_ExtensionCategory)

_TMELT_UnnamedIsLogged() {
	Title := ""
	Seen := _TMCR_Observe(() => Title := GetCategoryTitle("no_such_category"))
	AssertEqual(t("menu.hotstrings.unnamed_entry"), Title, "the row is told as unnamed")
	AssertContains(Seen.log, "Hotstring category 'no_such_category' has no title; the tray names it as unnamed.",
		"the log names the category that has no title")
}
Test("menu engine: a category with no title is logged by name", _TMELT_UnnamedIsLogged)
