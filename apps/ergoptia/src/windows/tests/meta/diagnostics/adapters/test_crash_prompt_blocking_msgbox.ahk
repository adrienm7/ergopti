; tests/meta/diagnostics/adapters/test_crash_prompt_blocking_msgbox.ahk

; ==============================================================================
; MODULE: Crash Notice Blocking MsgBox Meta Test
; DESCRIPTION:
; Regression guard for HIGH-02: telling the user where a crash report was saved
; blocked the keyboard.
;
; A modal MsgBox spins its own message loop and holds the calling thread until
; the user dismisses it. On the input thread it starves the low-level keyboard
; hook for the entire duration — the keyboard appears frozen right after a crash.
;
; The completion of the crash worker runs on that thread, so it must announce the
; path with a non-blocking NotifierSend toast and open no modal dialog.
;
; SCOPE: source introspection of diagnostics/engine/reports/error_net.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0




; ==================================================
; ==================================================
; ======= 1/ Guard assertion =======================
; ==================================================
; ==================================================

_CPMB_NoBlockingMsgBox() {
	Body := _DriverFuncBody("_CrashReport_WorkerDone")
	Assert(Body != "", "_CrashReport_WorkerDone must exist in diagnostics/engine/reports/error_net.ahk")
	Assert(InStr(Body, "MsgBox(") = 0,
		"_CrashReport_WorkerDone must NOT call a modal MsgBox — it runs on the input thread and starves the keyboard hook (HIGH-02)")
	Assert(InStr(Body, "NotifierSend(") > 0,
		"_CrashReport_WorkerDone must surface the crash path via the non-blocking NotifierSend toast (HIGH-02)")
}
Test("meta crash-prompt-blocking: the crash worker's end uses NotifierSend, not modal MsgBox", _CPMB_NoBlockingMsgBox)
