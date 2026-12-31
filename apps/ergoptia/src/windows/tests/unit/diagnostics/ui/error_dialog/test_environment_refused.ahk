; tests/unit/diagnostics/ui/error_dialog/test_environment_refused.ahk

; ==============================================================================
; MODULE: Error Window Without A Browser Environment Tests
; DESCRIPTION:
; The browser every window shares can refuse to start, or still be starting for
; another window: the error is then said in a message box.
; ==============================================================================

#Requires AutoHotkey v2.0

; Opens the error window while the shared browser refuses. Close is called first.
_EDER_Open(Close) {
	Steps := 0
	Refuse(Self, Args*) {
		global _ED_OpeningHost
		Steps := _ED_OpeningHost.Window.Trace
		Close.Call()
		throw Error("still starting")
	}
	Raised := ""
	try _EDST_Open(, Map("environment", Refuse))
	catch as Err
		Raised := Err.Message
	return { Raised: Raised, Steps: _CWL_Join(Steps) }
}

_EDER_Said() {
	Made := _EDER_Open(() => 0)
	AssertEqual("", Made.Raised, "a browser that does not start raises no second error")
	AssertContains(Made.Steps, "window.Hide()|announce still starting|", "the empty window gives way to the message box")
	AssertContains(Made.Steps, "window.Destroy()|", "and is let go")
	AssertContains(_EDX_Logged(), "WebView2 could not be created for the error window: still starting")
}
Test("error window: a shared browser that does not start leaves a message box (error-environment-refused)",
	_EDX_Isolated.Bind(_EDER_Said))

_EDER_Closed() {
	Made := _EDER_Open(_ErrorDialog_CloseWindow)
	AssertEqual("", Made.Raised)
	AssertFalse(InStr(Made.Steps, "announce"), "an error the user closed does not come back")
}
Test("error window: closed while the shared browser starts, it says nothing more (error-environment-closed)",
	_EDX_Isolated.Bind(_EDER_Closed))
