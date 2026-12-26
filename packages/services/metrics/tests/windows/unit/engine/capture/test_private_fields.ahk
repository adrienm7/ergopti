; tests/unit/metrics/engine/capture/test_private_fields.ahk

; ==============================================================================
; MODULE: Private Field Tests
; DESCRIPTION:
; What the metrics take for a password, leave out and count of the clipboard: real
; hidden fields and memory here, and in processes of their own the parts that ask
; the system for an event, a key or the clipboard (fixtures/metrics/*_body.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

; Answers "secure conclusive" for the field, asked as a keystroke asks it.
_KLPX_Ask(Hwnd) {
	Conclusive := "?"
	Secure := KL_DetectPasswordCheap(Hwnd, &Conclusive)
	return Secure . " " . Conclusive
}

_KLPX_RealFields() {
	Window := Gui()
	try {
		Plain := Window.AddEdit("w100"), Secret := Window.AddEdit("w100 Password"), Label := Window.AddText("w100", "Password")
		AssertEqual("0 1", _KLPX_Ask(Plain.Hwnd), "an ordinary field")
		AssertEqual("1 1", _KLPX_Ask(Secret.Hwnd), "a field that hides its text")
		AssertEqual("0 0", _KLPX_Ask(Label.Hwnd), "a control only the worker can describe")
		Closed := Secret.Hwnd
	} finally {
		Window.Destroy()
	}
	AssertEqual("0 0", _KLPX_Ask(Closed), "a closed field decides nothing")
}
Test("Private fields: a real field that hides its text is a password (private-fields)", _KLPX_RealFields)

_KLPX_TextLength() {
	Text := Buffer(20, 0xFF)
	StrPut("sélec", Text, "UTF-16")
	AssertEqual(5, _KL_Clip_CharCountFromBuffer(Text.Ptr, 20))
	AssertEqual(5, _KL_Clip_CharCountFromBuffer(Text.Ptr, 11))
	AssertEqual(3, _KL_Clip_CharCountFromBuffer(Text.Ptr, 7), "a text without an end is counted to the end of its memory")
	Long := Buffer(200100, 1)
	AssertEqual(100000, _KL_Clip_CharCountFromBuffer(Long.Ptr, Long.Size), "a long text does not tell its length")
}
Test("Private fields: a copied text is counted, never read past its memory (private-clipboard)", _KLPX_TextLength)

; A listing of the tests must ask the system for no event.
_KLPX_DryRun() {
	global _AHK_DRY_RUN
	if !IsSet(_AHK_DRY_RUN)
		TestNotExecuted("This run does not tell the driver that it is a test.")
	AssertFalse(KL_PasswordFocusTrackingStart())
	AssertFalse(_MF_StartFocusWinEvents())
	AssertEqual("0 0 0 0", KLPasswordCache.focus_hook . " " . KLPasswordCache.focus_tracking_active . " "
		. MetricsFocusCache.hooks.Length . " " . MetricsFocusCache.event_mode)
}
Test("Private fields: a test run watches no focus of the computer (private-dry-run)", _KLPX_DryRun)

Test("Password field: known only while it is the same field (private-password)", ChildCases_Run.Bind("private\password_field_body.ahk", 16))
Test("Password field: the focus event is taken and given back whole (private-focus-event)",
	ChildCases_Run.Bind("private\password_tracking_body.ahk", 7))
Test("Privacy filters: choices, applications and windows left out (private-filters)", ChildCases_Run.Bind("private\filters_rules_body.ahk", 12))
Test("Privacy filters: the front window that is judged (private-front-window)", ChildCases_Run.Bind("private\filters_focus_body.ahk", 11))
Test("Privacy filters: the watch of the front window (private-window-events)", ChildCases_Run.Bind("private\filters_events_body.ahk", 13))
Test("Clipboard: a copy and a paste without their text (private-clipboard)", ChildCases_Run.Bind("private\clipboard_capture_body.ahk", 16))
