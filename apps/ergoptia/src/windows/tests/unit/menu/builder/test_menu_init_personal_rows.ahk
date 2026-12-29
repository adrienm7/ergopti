; tests/unit/menu/builder/test_menu_init_personal_rows.ahk

; ==============================================================================
; MODULE: Personal Shortcut Rows of the Shortcuts Submenu
; DESCRIPTION:
; One switch per part the personal file registers, labeled by its description
; or its name and ticked from [shortcuts.personal]; a single grayed hint when
; it registers none; a refusal when the registry the entry script creates is
; missing. A part whose switch is not in the feature tree draws no row, and
; the log names it.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMIPR_With(Registry, Personal, Body) {
	global _PersonalShortcutsRegistry, Features
	SavedRegistry := IsSet(_PersonalShortcutsRegistry) ? _PersonalShortcutsRegistry : unset
	SavedFeatures := Features
	try {
		_PersonalShortcutsRegistry := Registry
		Features := Map("shortcuts", Map("personal", Personal))
		Body.Call()
	} finally {
		_PersonalShortcutsRegistry := IsSet(SavedRegistry) ? SavedRegistry : unset
		Features := SavedFeatures
	}
}

_TMIPR_Rows() {
	Rows := []
	Seen := _TMCR_Observe(() => Rows := _PersonalShortcutRows())
	AssertEqual(2, Rows.Length, "one switch per registered part the feature tree holds")
	AssertEqual("Lock the screen", Rows[1]["label"], "a described part shows its description")
	AssertEqual(true, Rows[1]["checked"], "and its stored switch")
	AssertEqual("probe", Rows[2]["label"], "a part without a description shows its name")
	AssertEqual(false, Rows[2]["checked"], "a stored off is unchecked")
	AssertContains(Seen.log, "MenuRowWithLabel: 'shortcuts.personal.ghost' does not resolve in Features",
		"a part missing from the feature tree is named in the log")
}
Test("personal rows: each registered part is a switch with its own label and state",
	_TMIPR_With.Bind(Map("__Order", ["lock", "probe", "ghost"], "lock", "Lock the screen", "probe", "", "ghost", "Ghost"),
		Map("lock", Map("enabled", true), "probe", Map("enabled", false)), _TMIPR_Rows))

_TMIPR_None() {
	Rows := _PersonalShortcutRows()
	AssertEqual(1, Rows.Length, "a file that registers nothing shows one hint")
	AssertEqual(t("menu.shortcuts.personal_empty"), Rows[1]["label"])
	AssertFalse(Rows[1].Has("action"), "the hint is no switch")
}
Test("personal rows: a file that registers nothing shows its grayed hint",
	_TMIPR_With.Bind(Map("__Order", ["ghost"], "ghost", ""), Map(), _TMIPR_None))

_TMIPR_Unavailable() {
	Why := "Personal shortcut inventory is unavailable."
	for Registry in [Map(), Map("__Order", "lock"), "registry"] {
		Refusal := ""
		try _TMIPR_With(Registry, Map(), _PersonalShortcutRows)
		catch Error as Err
			Refusal := Err.Message
		AssertEqual(Why, Refusal, "registry " . A_Index . " is refused")
	}
}
Test("personal rows: a missing or malformed inventory is refused by name", _TMIPR_Unavailable)
