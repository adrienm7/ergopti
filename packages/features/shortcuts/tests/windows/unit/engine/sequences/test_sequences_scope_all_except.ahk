; tests/unit/shortcuts/engine/sequences/test_sequences_scope_all_except.ahk

; ==============================================================================
; MODULE: A Shortcut Everywhere and One Everywhere But (Windows)
; DESCRIPTION:
; A binding for every application and one for all applications except some meet
; in all the others: the second one loaded is refused, whichever it is.
; ==============================================================================

#Requires AutoHotkey v2.0

_SQSA_Conflict() {
	Everywhere := Map("trigger", "double-primary_a", "action", "copy")
	Elsewhere := Map("trigger", "double-primary_a", "action", "cut", "scope", "except", "apps", ["code.exe"])
	for Order in [[Everywhere, Elsewhere], [Elsewhere, Everywhere]] {
		Checked := ShortcutSequenceCheck(Order, Map())
		AssertEqual(1, Checked["accepted"].Length, "only the first is bound: " . Order[1]["action"])
		AssertEqual(Order[1]["action"], Checked["accepted"][1]["action"])
		AssertEqual(1, Checked["problems"].Length)
		AssertEqual("duplicate", Checked["problems"][1]["kind"], Order[1]["action"] . " first")
	}
}
Test("shortcut sequences: everywhere conflicts with everywhere-except in either order (sequences-scope-all)",
	_SQSA_Conflict)
