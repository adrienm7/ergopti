; tests/unit/diagnostics/ui/error_dialog/test_page_edges.ahk

; ==============================================================================
; MODULE: Error Window Page Edge Tests
; DESCRIPTION:
; The error window before anything started it, the words of its message box, and
; the messages of a page whose window is closed or replaced.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ At The Start =======
; ===============================
; ===============================

Test("error window: nothing is open, pending or enabled before it starts (error-page-state)",
	() => PlatformChildExpect("error_dialog.ahk", "state", "560x460 ergopti.errordialog 500",
		"enabled 0, policy 0, decisions 0", "busy 0, pending 0, folded 0, closed 1",
		"session 0, opening 0, retired 0, epoch 0"))

_EDPE_Box() {
	Boxes := []
	_LXO_With(Ui_MsgBox, (Self, Args*) => Boxes.Push(Args), () => _ErrorDialog_AnnounceWithoutWindow(
		Map("message", "broken"), Map("log_path", "D:\e.log"), "why"))
	AssertEqual(t("error_dialog.heading") . "`n`nbroken`n`n" . StrReplace(t("error_dialog.logged_in"), "%s", "D:\e.log"),
		Boxes[1][1])
}
Test("error window: the message box names the file in a paragraph of its own (error-page-box)", _EDX_Isolated.Bind(_EDPE_Box))

_EDPE_Counts() {
	Composed := []
	Build := () => _ErrorDialog_BuildReport(Map("kind", "error", "module", "m", "message", "x", "time", "t"),
		(*) => _EDLGM_Snapshot(), (*) => 0)
	_LXO_With(ErrorReport_Compose, (Self, Error, Identity) => (Composed.Push(Identity), "report"), Build)
	AssertEqual("4|5", Composed[1]["warn_count"] . "|" . Composed[1]["err_count"])
}
Test("error window: the report counts the session's warnings and errors (error-page-counts)", _EDPE_Counts)





; ================================
; ================================
; ======= 2/ Late Messages =======
; ================================
; ================================

_EDPE_Stale() {
	global _ED_WindowEpoch, _ED_Session
	Page := _EDLGM_Session(), Performed := []
	Before := _EDX_Logged()
	_ErrorDialog_HandleMessage(_ED_WindowEpoch - 1, '{"action":"copy"}', (*) => (Performed.Push(1), Map("ok", true)))
	_ED_Session := 0
	_ErrorDialog_HandleMessage(_ED_WindowEpoch, "ready")
	AssertEqual(0, Performed.Length + Page.Scripts.Length)
	AssertEqual(Before, _EDX_Logged(), "a page that is gone is not even told of")
}
Test("error window: a message of another window is ignored (error-page-stale)", _EDX_Isolated.Bind(_EDPE_Stale))

_EDPE_ClosedWhileRead() {
	global _ED_WindowEpoch, _ED_ResetDone
	_EDLGM_Session()
	Told := [], Args := {}
	Args.DefineProp("TryGetWebMessageAsString", { Call: (Self) => (_ED_ResetDone := true, "ready") })
	WasSuspended := A_IsSuspended
	Suspend(true)
	try _LXO_With(LoggerDebug, (Self, Given*) => Told.Push(1), () => _ErrorDialog_OnWebMessage(_ED_WindowEpoch, 0, Args))
	finally Suspend(WasSuspended)
	AssertEqual(0, Told.Length, "nothing is said of a window closed meanwhile")
}
Test("error window: closed while a paused driver reads its message (error-page-closed)",
	_EDX_Isolated.Bind(_EDPE_ClosedWhileRead))

_EDPE_ClosedWhileLogged() {
	global _ED_WindowEpoch
	_EDLGM_Session()
	Handled := [], Epoch := _ED_WindowEpoch
	Close(*) {
		global _ED_WindowEpoch += 1
	}
	Receive() {
		_ErrorDialog_OnWebMessage(Epoch, 0, _EDLGM_Args("ready", []))
		SetTimer(() => Handled.Push("later"), -1)
		_CRWT_WaitUntil(() => Handled.Length)
	}
	WasSuspended := A_IsSuspended
	Suspend(true)
	try _LXO_With(LoggerDebug, Close, () => _LXO_With(_ErrorDialog_HandleMessage, (*) => Handled.Push("handled"), Receive))
	finally Suspend(WasSuspended)
	AssertEqual("later", _HC_Join(Handled, ","), "the message of a window closed meanwhile is dropped")
}
Test("error window: closed while a paused driver notes its message (error-page-closed)",
	_EDX_Isolated.Bind(_EDPE_ClosedWhileLogged))

_EDPE_OpenLog() {
	global _ED_WindowEpoch
	Page := _EDLGM_Session()
	_LXO_With(HealthCheck_ShareDocument, _CWRU_Throw.Bind("no document"), () => _ErrorDialog_HandleMessage(_ED_WindowEpoch,
		'{"action":"open_log"}', (*) => Map("ok", true)))
	AssertEqual(_EDLGM_Sent('{"type":"action","action":"open_log","ok":true}'), Page.Scripts[1])
}
Test("error window: the log opens without the report (error-page-open-log)", _EDX_Isolated.Bind(_EDPE_OpenLog))
