; tests/unit/gestures/engine/test_gesture_hold_reentry.ahk

; ==============================================================================
; MODULE: Gesture Click Hold Re-entry
; DESCRIPTION:
; The log written before a hold is taken can let the same gesture run again. A
; press that then fails is taken back, and the button is no longer counted as
; held, so no owner is left without anything that would release it. The mouse
; stand-ins are those of test_gesture_click_hold.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs the gesture once more from inside its first log line, then refuses the
; next press.
_GHR_PressFailsAfterReentry(Side) {
	Nested := []
	Sink(Line) {
		if (Nested.Length || !InStr(Line, "Enabling " . Side.Name . "-click hold mode"))
			return
		Nested.Push(true)
		Nested.Push(Side.Toggle.Call("first"))
		_GCH_World.FailClick := Map("Down", true)
	}
	LoggerSetTestSink(Sink)
	try Result := Side.Toggle.Call("second")
	finally LoggerClearTestSink()
	AssertEqual(2, Nested.Length, "the gesture ran again from the log line")
	AssertTrue(Nested[2], "and held the button")
	AssertFalse(Result, "the refused press is reported")
	AssertEqual(Side.Button . " Down," . Side.Button . " Down," . Side.Button . " Up", _GCH_Clicks(),
		"the button is let go")
	AssertFalse(_GCH_Held(Side), "so nothing is counted as held")
	AssertEqual("", _GCH_Armed(Side.Release))
}
for _GHR_Side in _GCH_Sides()
	Test("gesture click hold: " . _GHR_Side.Name . " button, a press refused after a re-entry leaves nothing held",
		_GCH_With.Bind(_GHR_PressFailsAfterReentry.Bind(_GHR_Side)))
