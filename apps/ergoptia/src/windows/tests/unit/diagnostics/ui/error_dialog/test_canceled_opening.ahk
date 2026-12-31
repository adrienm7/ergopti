; tests/unit/diagnostics/ui/error_dialog/test_canceled_opening.ahk

; ==============================================================================
; MODULE: Error Window Canceled Opening Tests
; DESCRIPTION:
; An error window the user closes while its page is being made: in which order the
; browser, the page and the window go.
; ==============================================================================

#Requires AutoHotkey v2.0

_EDCO_Canceled() {
	Trace := 0
	Page(Self) {
		global _ED_OpeningHost
		Trace := _ED_OpeningHost.Window.Trace
		_ErrorDialog_CloseWindow()
		Trace.Push("closed by the user")
		return _EDLO_Part((*) => Trace.Push("page gone"))
	}
	Browser := { Close: (*) => Trace.Push("browser closed") }
	Browser.DefineProp("CoreWebView2", { get: Page })
	Made := _EDST_Open(, Map("create", () => Browser))
	AssertEqual(false, !!Made.Opened)
	AssertContains(_CWL_Join(Made.Steps),
		"closed by the user|?|?|window.Hide()|window.WVC=0|browser closed|page gone|window.Destroy()|",
		"the page outlives its browser, and never its window")
}
Test("error window: closed while its page is made, the page goes between the browser and the window (error-canceled-order)",
	_EDX_Isolated.Bind(_EDCO_Canceled))
