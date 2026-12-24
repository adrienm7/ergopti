; tests/meta/settings/persistence/test_is_category_all_enabled_loop.ahk

; ==============================================================================
; MODULE: IsCategoryAllEnabled Full-Loop Guard
; DESCRIPTION:
; Behaviour guard for the IsCategoryAllEnabled loop fix.
;
; ROOT CAUSE ENCODED:
; The original implementation only checked Categories[1], so when multiple
; categories were in the array, all subsequent categories were silently ignored.
; A group with categories ["A", "B"] would return true even when "B" was disabled,
; enabling hotstrings that should have been blocked.
;
; The fix iterates over ALL categories with "for Cat in Categories" and returns
; false as soon as any category is not gated (not enabled). This test asks it
; about groups whose disabled category is not the first one.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================================================
; =================================================================
; ======= 1/ IsCategoryAllEnabled iterates all categories ==========
; =================================================================
; =================================================================

_TICALE_LoopsAllCategories() {
	global CategoryEnabled
	Saved := CategoryEnabled
	CategoryEnabled := Map("Shortcuts", true, "Gestures", false, "Keystats", true)
	try {
		AssertTrue(IsCategoryAllEnabled(["Shortcuts", "Keystats"]), "a group of enabled categories is enabled")
		AssertFalse(IsCategoryAllEnabled(["Shortcuts", "Gestures"]),
			"a disabled second category must disable the group — checking only Categories[1] enabled hotstrings that should have been blocked")
		AssertFalse(IsCategoryAllEnabled(["Shortcuts", "Keystats", "Gestures"]), "and so must a disabled last one")
		AssertFalse(IsCategoryAllEnabled(["Gestures", "Shortcuts"]), "and a disabled first one")
	} finally
		CategoryEnabled := Saved
}
Test("ErgoptiPlus: IsCategoryAllEnabled loops over all categories (not just [1])", _TICALE_LoopsAllCategories)
