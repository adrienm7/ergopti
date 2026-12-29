; tests/unit/core/events/test_browser_refused_while_created.ahk

; ==============================================================================
; MODULE: Browser Refused While It Is Created Tests
; DESCRIPTION:
; Install was clicked in the instant the update window opened, during a slow start
; (hosted Windows, 29 December 2026). Edge refused the page of a window that was
; gone, before anyone listened to its answer: the refusal was thrown in the start-up
; itself, which ended the driver. Whoever asked for the page receives it.
; ==============================================================================

#Requires AutoHotkey v2.0

_BRW_CallerIsTold() {
	AssertChildReport([
		"caller 3", "refused 80004004",
		"caller 21", "refused 80004004"
	], TestReportOfChild("fixtures\core\webview_refused_while_created_body.ahk"))
}
Test("browser: a refusal during its creation goes to whoever asked for it (webview-refused-while-created)", _BRW_CallerIsTold)
