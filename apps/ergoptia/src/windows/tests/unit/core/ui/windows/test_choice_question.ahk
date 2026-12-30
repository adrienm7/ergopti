; tests/unit/core/ui/windows/test_choice_question.ahk

; ==============================================================================
; MODULE: Choice Question Tests
; DESCRIPTION:
; The question with labelled buttons that does not wait: its caption, text and
; button row, the default button, its owner, and that one answer closes it and
; is told once. The window is laid out hidden and never activated.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\timers_due.ahk

; Runs Body while every Gui stays hidden and none is brought to the foreground.
_CHQ_Hidden(Body) {
	SavedShow := Gui.Prototype.GetOwnPropDesc("Show")
	SavedIsWindow := _WMForegroundNative.GetOwnPropDesc("IsWindow")
	Shown := []
	Gui.Prototype.DefineProp("Show", {Call: (This, Options := "") => (Shown.Push(This), (SavedShow.Call)(This, "Hide " . Options))})
	_WMForegroundNative.DefineProp("IsWindow", {Call: (*) => false})
	try Body(Shown)
	finally {
		Gui.Prototype.DefineProp("Show", SavedShow)
		_WMForegroundNative.DefineProp("IsWindow", SavedIsWindow)
		for Window in Shown
			try Window.Destroy()
	}
}

; The controls of a window in creation order: its text, then its buttons.
_CHQ_Controls(Window) {
	Controls := []
	for Control in Window {
		Control.GetPos(&X, &Y, &W, &H)
		ControlGetPos(&PhysicalX, , &PhysicalW, , Control.Hwnd)
		Controls.Push({ Type: Control.Type, Text: Control.Text, X: X, Y: Y, W: W, Hwnd: Control.Hwnd,
			PhysicalX: PhysicalX, PhysicalEnd: PhysicalX + PhysicalW,
			IsDefault: Control.Type == "Button" && (WinGetStyle(Control.Hwnd) & 0xF) == 1 })
	}
	return Controls
}

; The gap between two buttons on the screen. A position scaled back by GetPos is
; rounded, so a gap is compared in physical pixels, at any display scale.
_CHQ_Gap() => Round(20 * A_ScreenDPI / 96)

; Presses a button as its own window does, without any input.
_CHQ_Press(Window, Hwnd) {
	SendMessage(0x111, DllCall("GetDlgCtrlID", "Ptr", Hwnd, "Int"), Hwnd, , Window.Hwnd)
	TestTimersDue(30)
}

_CHQ_TwoButtons() {
	_CHQ_Hidden(_CHQ_TwoButtonsBody)
}
_CHQ_TwoButtonsBody(Shown) {
	Answers := []
	ChoiceQuestion_Ask("Field report", "Stop the report?", "Stop", "Continue", (Label) => Answers.Push(Label))
	AssertEqual(1, Shown.Length, "one window opens")
	AssertEqual(0, Answers.Length, "the caller goes on before any answer")
	Window := Shown[1]
	AssertEqual(WindowTitle("Field report"), Window.Title, "the caption carries the product name")
	AssertEqual(0, WinGetStyle(Window.Hwnd) & 0x20000, "a question has no minimize button")
	AssertEqual(0, WinGetExStyle(Window.Hwnd) & 0x8, "it is never kept on top")
	Controls := _CHQ_Controls(Window)
	AssertEqual(3, Controls.Length)
	AssertEqual("Stop the report?", Controls[1].Text)
	AssertEqual(440, Controls[1].W, "the text wraps at its width")
	AssertEqual("Stop", Controls[2].Text)
	AssertEqual("Continue", Controls[3].Text)
	AssertTrue(Controls[2].IsDefault, "Enter answers the first button")
	AssertFalse(Controls[3].IsDefault)
	AssertEqual(210, Controls[2].W)
	AssertEqual(210, Controls[3].W, "both buttons have the same width")
	AssertEqual(Controls[2].PhysicalEnd + _CHQ_Gap(), Controls[3].PhysicalX, "side by side")
	AssertEqual(Controls[2].Y, Controls[3].Y, "on one row")
	_CHQ_Press(Window, Controls[3].Hwnd)
	AssertEqual(1, Answers.Length, "the click answers")
	AssertEqual("Continue", Answers[1], "with its own label")
}
Test("choice question: two equal buttons, the first the default (choice-question)", _CHQ_TwoButtons)

_CHQ_ManyButtons() {
	_CHQ_Hidden(_CHQ_ManyButtonsBody)
}
_CHQ_ManyButtonsBody(Shown) {
	Answers := []
	Owner := Gui()
	Shown.Push(Owner)
	Window := ChoiceQuestion_AskAmong("Gestures", "What next?", ["OK", "A much longer label for this button", "Third"],
		(Label) => Answers.Push(Label), Owner)
	AssertTrue(Window == Shown[2], "the open question is returned")
	AssertEqual(Owner.Hwnd, DllCall("GetWindow", "Ptr", Window.Hwnd, "UInt", 4, "Ptr"), "it stays above its owner alone")
	Controls := _CHQ_Controls(Window)
	AssertEqual(4, Controls.Length)
	AssertEqual(560, Controls[1].W)
	AssertTrue(Controls[3].W > Controls[2].W + 50, "each button is as wide as its label")
	AssertEqual(Controls[2].PhysicalEnd + _CHQ_Gap(), Controls[3].PhysicalX, "the gap between two buttons")
	AssertEqual(Controls[3].PhysicalEnd + _CHQ_Gap(), Controls[4].PhysicalX)
	AssertTrue(Controls[2].IsDefault)
	AssertFalse(Controls[3].IsDefault || Controls[4].IsDefault, "one default button")
	Handle := Window.Hwnd
	PostMessage(0x10, 0, 0, , Handle)
	TestTimersDue(30)
	AssertEqual(1, Answers.Length, "the close box answers")
	AssertEqual("", Answers[1], "with no label")
	AssertFalse(DllCall("IsWindow", "Ptr", Handle, "Int"), "the question closes")
}
Test("choice question: several buttons fit their labels under an owner (choice-question)", _CHQ_ManyButtons)

_CHQ_OwnerGone() {
	_CHQ_Hidden(_CHQ_OwnerGoneBody)
}
_CHQ_OwnerGoneBody(Shown) {
	Owner := Gui()
	Owner.Destroy()
	Answers := []
	Window := ChoiceQuestion_AskAmong("Title", "Text", ["A", "B"], (Label) => Answers.Push(Label), Owner)
	AssertEqual(0, DllCall("GetWindow", "Ptr", Window.Hwnd, "UInt", 4, "Ptr"), "a destroyed owner leaves the question alone")
	; IDCANCEL is what Escape sends to a dialog's window.
	SendMessage(0x111, 2, 0, , Window.Hwnd)
	TestTimersDue(30)
	AssertEqual(1, Answers.Length, "Escape answers")
	AssertEqual("", Answers[1])
}
Test("choice question: a destroyed owner is ignored and Escape answers nothing (choice-question)", _CHQ_OwnerGone)

_CHQ_NeedsTwoLabels() {
	_CHQ_Hidden(_CHQ_NeedsTwoLabelsBody)
}
_CHQ_NeedsTwoLabelsBody(Shown) {
	for Labels in [["Only one"], [], "text"] {
		Refused := false
		try ChoiceQuestion_AskAmong("Title", "Text", Labels, (*) => 0)
		catch ValueError
			Refused := true
		AssertTrue(Refused, "fewer than two labels is no choice")
	}
	AssertEqual(0, Shown.Length, "nothing opens")
}
Test("choice question: one label is no choice (choice-question)", _CHQ_NeedsTwoLabels)

_CHQ_OneAnswer() {
	Events := []
	State := {Answered: false}
	Window := {Destroy: (*) => Events.Push("closed")}
	Done := (Label) => Events.Push("told " . Label)
	_ChoiceQuestion_Answer(State, Window, Done, "Yes", "event", "arguments")
	_ChoiceQuestion_Answer(State, Window, Done, "No")
	AssertEqual(2, Events.Length, "a second answer is ignored")
	AssertEqual("closed", Events[1], "the window closes before the caller is told")
	AssertEqual("told Yes", Events[2])
}
Test("choice question: the first answer is the only one (choice-question)", _CHQ_OneAnswer)
