; tests/unit/shortcuts/engine/workflows/test_effects_empty_app.ahk

; ==============================================================================
; MODULE: Workflow front-application condition naming no application (Windows)
; DESCRIPTION:
; The « app is in front » condition of a workflow, asked about an empty name.
;
; ROOT CAUSE ENCODED:
; A name read from an empty variable names no application, yet every process
; name contains the empty string, so the condition held in front of any window.
; macOS and Linux answer false.
; ==============================================================================

#Requires AutoHotkey v2.0

_WEEA_Answer(App) {
	Answers := []
	_WorkflowAppFront(App, (Values*) => Answers.Push(Values))
	AssertEqual(1, Answers.Length, "the port answers once")
	AssertTrue(Answers[1][1], "the front window could be read")
	return Answers[1][2] ? 1 : 0
}

_WEEA_EmptyNameIsNeverInFront() {
	Window := Gui("+AlwaysOnTop", "workflow empty application")
	Window.Show("w120 h60")
	try {
		WinActivate(Window.Hwnd)
		AssertTrue(WinWaitActive("ahk_id " . Window.Hwnd, , TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000) != 0,
			"the test window is in front")
		AssertEqual(1, _WEEA_Answer(WinGetProcessName(Window.Hwnd)), "its own application is in front")
		AssertEqual(0, _WEEA_Answer(""), "no application is named")
	} finally Window.Destroy()
}
Test("workflow ports: an empty application name is never in front", _WEEA_EmptyNameIsNeverInFront)
