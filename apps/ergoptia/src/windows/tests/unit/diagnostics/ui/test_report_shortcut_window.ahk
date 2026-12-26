; tests/unit/diagnostics/ui/test_report_shortcut_window.ahk

; ==============================================================================
; MODULE: Bug Report Shortcut Window Tests (Windows)
; DESCRIPTION:
; Whose window the chord belongs to, and a press that repeats the previous one.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Window And Repeat =======
; ====================================
; ====================================

_RSW_OwnWindow() {
	Window := Gui("+ToolWindow", "report shortcut probe")
	try {
		Window.Show("x10 y10 w120 h60")
		WinActivate("ahk_id " . Window.Hwnd)
		AssertTrue(WinWaitActive("ahk_id " . Window.Hwnd, , TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000) != 0)
		AssertEqual(true, _ReportShortcut_OwnWindowActive())
		Runs := []
		AssertTrue(ReportShortcut_Claims("^+r", , () => Runs.Push(1)), "our own window keeps the chord")
		AssertEqual(1, Runs.Length)
	} finally Window.Destroy()
}
Test("report shortcut: an active window of this process claims the chord (report-shortcut-window)", _RSW_OwnWindow)

_RSW_Repeat() {
	; A report just started: the next press, as a held key sends it, is dropped.
	_ReportShortcut_Start(A_TickCount, TimingsGet("ui", "bug_report_shortcut_repeat_ms"), () => 0)
	AssertEqual(false, ReportShortcut_Press(), "a repetition starts no second report")
}
Test("report shortcut: a held chord starts one report (report-shortcut-repeat)", _RSW_Repeat)
