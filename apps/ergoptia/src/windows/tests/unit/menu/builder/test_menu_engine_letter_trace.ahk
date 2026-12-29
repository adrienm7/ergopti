; tests/unit/menu/builder/test_menu_engine_letter_trace.ahk

; ==============================================================================
; MODULE: What a Letter Pick Leaves Behind
; DESCRIPTION:
; A letter picked for an accented shortcut, or its reset to the layout, is
; logged with the shortcut and the letter; the reset stores no letter at all;
; a refused write answers false and the log says which choice failed; a tray
; that refuses to follow is logged by the menu. A « Personal » path obeys the
; Hotstrings gate even when the manifest names other hotstring categories.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMELT2_Letters(Fixture) {
	global ConfigurationFile, Features
	Path := "shortcuts.e_grave"
	Answer := ""
	Seen := _TMCR_Observe(() => Answer := SetFeatureLetter(Path, "q", () => 0))
	AssertEqual(true, Answer, "the pick is committed")
	AssertContains(Seen.log, "[INFO] [Menu] Shortcut 'shortcuts.e_grave' sends 'q' from now on, without a reload.")
	AssertContains(Seen.log, "[ERROR] [Menu] The setting changed live, but the tray rebuild was refused",
		"a tray that cannot follow is logged by the menu")
	Seen := _TMCR_Observe(() => Answer := SetFeatureLetterDefault(Path, () => 1))
	AssertEqual(true, Answer, "the reset is committed")
	AssertContains(Seen.log, "[INFO] [Menu] Shortcut 'shortcuts.e_grave' follows the layout again, without a reload.")
	AssertEqual("", Features["shortcuts"]["e_grave"].Get("letter", "absent"), "the reset stores no letter")
	Good := ConfigurationFile
	ConfigurationFile := Fixture.directory
	try {
		Seen := _TMCR_Observe(() => Answer := SetFeatureLetter(Path, "w", () => 1))
		AssertEqual(false, Answer, "a refused pick answers false")
		AssertContains(Seen.log, "Could not persist the feature-letter selection")
		Seen := _TMCR_Observe(() => Answer := SetFeatureLetterDefault(Path, () => 1))
		AssertEqual(false, Answer, "a refused reset answers false")
		AssertContains(Seen.log, "Could not persist the feature-letter reset")
	} finally ConfigurationFile := Good
}
Test("menu engine: a letter pick is logged, and a refused one says which choice failed",
	_TMER_Live.Bind(_TMELT2_Letters))

_TMELT2_PersonalGate() {
	global _MM_MANIFEST_ROOT_CACHE
	Saved := _MM_MANIFEST_ROOT_CACHE
	try {
		_MM_MANIFEST_ROOT_CACHE := Map("master_gates", Map("hotstring_sub_categories", ["Only"]))
		AssertEqual("Hotstrings", _MasterCategoryFor("Personal.x"), "the personal hotstrings keep their gate")
		AssertEqual("Shortcuts", _MasterCategoryFor("Shortcuts.Personal"), "the personal shortcuts keep theirs")
	} finally _MM_MANIFEST_ROOT_CACHE := Saved
}
Test("menu engine: a personal path obeys the Hotstrings gate whatever the manifest lists", _TMELT2_PersonalGate)
