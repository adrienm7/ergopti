; tests/unit/gestures/engine/test_picker_waits.ahk

; ==============================================================================
; MODULE: Pick List Waits for the Answer
; DESCRIPTION:
; The list window a choice is picked in hands its choice back only once the user
; has answered it, however long the answer takes.
; ==============================================================================

#Requires AutoHotkey v2.0

; How long the double lets the list stand before it answers: longer than the
; time Show takes, so a list that does not wait has returned by then.
global _GPWT_ANSWER_AFTER_MS := 500

_GPWT_AnswersLate() {
	global _GPWT_ANSWER_AFTER_MS
	Title := "gpwt-late-answer"
	Run := { Seen: 0, Answered: false, Error: 0 }
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	Answer() {
		try {
			Hwnd := WinExist(Title . " ahk_pid " . DllCall("GetCurrentProcessId", "UInt"))
			if Hwnd {
				if !Run.Seen
					Run.Seen := A_TickCount
				if A_TickCount - Run.Seen < _GPWT_ANSWER_AFTER_MS
					return
				for _, Control in GuiFromHwnd(Hwnd) {
					if Control.Type == "ListBox"
						Control.Value := 2
					else if Control.Type == "Button" && Control.Text == t("button.ok")
						Button := Control
				}
				Run.Answered := true
				SetTimer(Answer, 0)
				ControlClick(Button.Hwnd, , , , , "NA")
			} else if A_TickCount > Deadline
				throw Error("The list never opened.")
		} catch as Err {
			SetTimer(Answer, 0)
			Run.Error := Err
		}
	}
	SetTimer(Answer, 10)
	try Picked := _GestureVisionPickBackend(Title, "Which one?",
		[Map("value", "one", "label", "First choice"), Map("value", "two", "label", "Second choice")], "")
	finally {
		SetTimer(Answer, 0)
		Left := WinExist(Title . " ahk_pid " . DllCall("GetCurrentProcessId", "UInt"))
		if Left
			GuiFromHwnd(Left).Destroy()
	}
	if Run.Error
		throw Run.Error
	AssertTrue(Run.Answered, "the list stays open until the user answers")
	AssertEqual("two", Picked, "the row the user picked comes back")
}
Test("parameters: the pick list waits for the user's answer (gesture-pick-list)", _GPWT_AnswersLate)
