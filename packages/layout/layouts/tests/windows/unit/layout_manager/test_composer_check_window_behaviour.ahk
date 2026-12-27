; tests/unit/layouts/layout_manager/test_composer_check_window_behaviour.ahk

; ==============================================================================
; MODULE: Composer Check Report Window Behavior
; DESCRIPTION:
; The window that shows a one-click check's report: its title, the report it
; holds, its « Copy report » button and the two ways of closing it.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/fixtures/core/native_owned_button.ahk





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Opens the report window and returns its handle.
_LCCW_Open(Text) {
	Title := WindowTitle(t("menu.debug.composer_check"))
	ComposerCheck_ShowText(Text)
	Hwnd := WinWait(Title . " ahk_class AutoHotkeyGUI", , TEST_NATIVE_SETTLE_TIMEOUT_MS // 1000)
	AssertTrue(Hwnd != 0, "the report window opens")
	return Hwnd
}

; Presses a button through its own window procedure: a click at a place of the
; screen was only queued, and a hosted desktop lost it.
_LCCW_Press(Button, Hwnd) {
	_TestClickOwnedNativeButton(GuiFromHwnd(Hwnd), ControlGetHwnd(Button, "ahk_id " . Hwnd))
}

_LCCW_Gone(Hwnd) {
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	while WinExist("ahk_id " . Hwnd) && A_TickCount < Deadline
		Sleep(10)
	return !WinExist("ahk_id " . Hwnd)
}





; =============================
; =============================
; ======= 2/ The window =======
; =============================
; =============================

_LCCW_Window() {
	Saved := A_Clipboard
	Hwnd := 0
	try {
		Hwnd := _LCCW_Open("first line`nsecond line")
		Window := "ahk_id " . Hwnd
		AssertContains(ControlGetText("Edit1", Window), "first line")
		AssertContains(ControlGetText("Edit1", Window), "second line")
		AssertEqual(t("field_check.copy"), ControlGetText("Button1", Window))
		AssertEqual(t("field_check.close"), ControlGetText("Button2", Window))
		A_Clipboard := ""
		_LCCW_Press("Button1", Hwnd)
		AssertTrue(ClipWait(TEST_NATIVE_SETTLE_TIMEOUT_MS // 1000), "the report reaches the clipboard")
		AssertEqual("first line`r`nsecond line", A_Clipboard)
		AssertTrue(WinExist(Window) != 0, "copying keeps the window")
		_LCCW_Press("Button2", Hwnd)
		AssertTrue(_LCCW_Gone(Hwnd), "the close button destroys the window")

		Hwnd := _LCCW_Open("body")
		WinClose("ahk_id " . Hwnd)
		AssertTrue(_LCCW_Gone(Hwnd), "so does closing it")
	} finally {
		if Hwnd && WinExist("ahk_id " . Hwnd)
			WinKill("ahk_id " . Hwnd)
		A_Clipboard := Saved
	}
}
Test("composer check window: the report is shown, copied and closed", _LCCW_Window)
