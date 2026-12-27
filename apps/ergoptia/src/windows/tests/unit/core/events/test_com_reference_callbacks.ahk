; tests/unit/core/events/test_com_reference_callbacks.ahk

; ==============================================================================
; MODULE: COM Reference Callbacks Tests
; DESCRIPTION:
; An update of the published v1.1.5 stopped on « Invalid memory read/write » after an
; object had lost a property it always has (2026-12-26). AutoHotkey drops a callback
; that needs a thread once too many run, the driver's ceiling had stayed at 10, and
; the libraries counted COM's references through such callbacks.
; ==============================================================================

#Requires AutoHotkey v2.0

_CRC_CountedAtTheCeiling() {
	AssertChildReport([
		"UIA alone", "1 taken, 0 kept",
		"WebView2 alone", "1 taken, 0 kept",
		"UIA at the ceiling", "1 taken, 0 kept",
		"WebView2 at the ceiling", "1 taken, 0 kept",
		"threads", "at the default ceiling"
	], TestReportOfChild("fixtures\core\com_reference_callbacks_body.ahk"))
}
Test("COM references: none is lost when no thread is left (com-reference-ceiling)", _CRC_CountedAtTheCeiling)
