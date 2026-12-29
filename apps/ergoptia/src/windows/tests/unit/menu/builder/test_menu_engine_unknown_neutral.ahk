; tests/unit/menu/builder/test_menu_engine_unknown_neutral.ahk

; ==============================================================================
; MODULE: A Language Category Whose Neutral Category Is Unknown
; DESCRIPTION:
; A language category is named after its neutral category only while the tray
; tables know that neutral category: without it the row is told as unnamed,
; never given an invented title.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMEUN_Unnamed() {
	global _V1CatToV2CatMap
	Saved := _V1CatToV2CatMap
	try {
		_V1CatToV2CatMap := Map("Rolls", "rolls")
		Title := ""
		Seen := _TMCR_Observe(() => Title := GetCategoryTitle("FrenchAutocorrection"))
		AssertEqual(t("menu.hotstrings.unnamed_entry"), Title, "no neutral category, no borrowed title")
		AssertContains(Seen.log, "Hotstring category 'FrenchAutocorrection' has no title")
	} finally _V1CatToV2CatMap := Saved
}
Test("menu engine: a language category with no known neutral category is unnamed", _TMEUN_Unnamed)
