; tests/unit/layouts/engine/test_accented_shortcuts_criterion.ahk

; ==============================================================================
; MODULE: Accented Shortcut Criterion Behaviour
; DESCRIPTION:
; The criterion claims a chord only for a key with a picked letter, and a fresh
; process registers once without anyone resetting the registration flag.
; ==============================================================================

#Requires AutoHotkey v2.0





_ASCR_Criterion() {
	global _AccentedShortcutLayoutCache
	Saved := _AccentedShortcutLayoutCache
	try {
		_AccentedShortcutLayoutCache := Map(_AccentedShortcutForegroundLayout() . "|native", Map(0x03, "e_acute"))
		AssertTrue(_AccentedShortcutIsActive("^SC003"), "a picked letter claims its chord")
		AssertFalse(_AccentedShortcutIsActive("^SC004"), "another key keeps the OS chord")
		Features["shortcuts"]["e_acute"]["letter"] := ""
		AssertFalse(_AccentedShortcutIsActive("^SC003"), "an unset letter keeps the OS chord")
	} finally _AccentedShortcutLayoutCache := Saved
}
Test("accented shortcut criterion: only a key with a picked letter is claimed", () =>
	_ACS_WithShortcuts(_ACS_DefaultConfig(), _ASCR_Criterion))

_ASCR_ChildSource() {
	Owner := _DriverProductionFileForSymbol("AccentedShortcuts_Register")
	AssertTrue(Owner != "", "one production owner is expected for the accented registration")
	Code := "#Requires AutoHotkey v2.0`n#SingleInstance Off`n#NoTrayIcon`n#Warn All, Off`n"
	Code .= "#Include " . Owner . "`n"
	Code .= "try {`nif AccentedShortcuts_Register([], (*) => 0, (*) => 0, (*) => Map()) != 0`nExitApp(2)`n"
	Code .= 'FileAppend("PASS accented-registration", "*")`nExitApp(0)`n'
	return Code . '} catch as Failure {`nFileAppend(Failure.Message, "**")`nExitApp(1)`n}`n'
}
Test("accented shortcut criterion: a fresh process registers its chords", _LRPS_LevelCustody.Bind(0, false,
	_ASCR_ChildSource, [], "PASS accented-registration"))
