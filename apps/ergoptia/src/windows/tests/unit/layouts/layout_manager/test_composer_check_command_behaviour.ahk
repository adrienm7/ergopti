; tests/unit/layouts/layout_manager/test_composer_check_command_behaviour.ahk

; ==============================================================================
; MODULE: Composer Check Menu Command Behaviour
; DESCRIPTION:
; The debug menu entry that runs the composed-layout check: it opens the report
; window for a run it started, and says so in a dialog when one is still running.
; The shipped files are pointed at a missing folder, so the run settles at its
; first step without installing anything.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Runs the menu command and records the dialog it raises, if any.
_LCCC_Command() {
	Seen := Map()
	Saved := TestMsgBoxResponder()
	TestMsgBoxResponder((Text, Title, Options) => (Seen.Set("text", Text, "title", Title,
		"options", Options), "OK"))
	try ComposerCheck_Command()
	finally TestMsgBoxResponder(Saved)
	return Seen
}





; =================================
; =================================
; ======= 2/ The menu entry =======
; =================================
; =================================

_LCCC_Busy() {
	global _ComposerCheckBusy
	Saved := _ComposerCheckBusy
	_ComposerCheckBusy := true
	try {
		Seen := _LCCC_Command()
		AssertTrue(Seen.Has("text"), "a second run is refused in a dialog")
		AssertEqual(t("field_check.busy"), Seen["text"])
		AssertEqual(WindowTitle(t("menu.debug.composer_check")), Seen["title"])
		AssertEqual("Icon!", Seen["options"], "the dialog carries the warning icon")
		AssertTrue(_ComposerCheckBusy, "the running check keeps its claim")
	} finally {
		_ComposerCheckBusy := Saved
	}
}
Test("composer check command: a running check is reported, not restarted", _LCCC_Busy)

_LCCC_Idle() {
	global _ComposerCheckBusy, _SharedDir
	SavedBusy := _ComposerCheckBusy
	SavedShared := _SharedDir
	Title := WindowTitle(t("menu.debug.composer_check")) . " ahk_class AutoHotkeyGUI"
	_ComposerCheckBusy := false
	_SharedDir := A_Temp . "\composer_check_missing_" . A_TickCount
	Hwnd := 0
	try {
		Seen := _LCCC_Command()
		AssertFalse(Seen.Has("text"), "a started run shows no busy dialog")
		Hwnd := WinWait(Title, , TEST_NATIVE_SETTLE_TIMEOUT_MS // 1000)
		AssertTrue(Hwnd != 0, "the report window opens")
		Report := ControlGetText("Edit1", "ahk_id " . Hwnd)
		AssertContains(Report, t("field_check.verdict_fail"))
		AssertContains(Report, t("field_check.step.composer_fixture"))
		AssertFalse(_ComposerCheckBusy, "the settled run releases its claim")
	} finally {
		if Hwnd && WinExist("ahk_id " . Hwnd)
			WinKill("ahk_id " . Hwnd)
		_ComposerCheckBusy := SavedBusy
		_SharedDir := SavedShared
	}
}
Test("composer check command: a started check shows its report", _LCCC_Idle)
