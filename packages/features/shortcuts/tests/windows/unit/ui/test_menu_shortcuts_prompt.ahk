; tests/unit/shortcuts/ui/test_menu_shortcuts_prompt.ahk

; ==============================================================================
; MODULE: Surrounding-Symbol Question (Windows)
; DESCRIPTION:
; The dialog that asks for one symbol: what it accepts, refuses and cancels.
; A timer plays the user on the real dialog while it waits, and destroys it
; after a few seconds so no failure can leave the suite waiting.
; ==============================================================================

#Requires AutoHotkey v2.0

; Opens the dialog and runs Act(State) once it shows; returns its answer.
_SMP_Ask(AllowEmpty, Act, Title := "SMP title") {
	State := { Problem: "", Ticks: 0, Seen: 0, Acted: false }
	Caption := WindowTitle(Title)
	Drive() {
		State.Ticks += 1
		Hwnd := WinExist(Caption . " ahk_pid " . DllCall("GetCurrentProcessId"))
		if !Hwnd
			return
		if State.Ticks > 200 {
			GuiFromHwnd(Hwnd).Destroy()
			State.Problem := "the dialog stayed open"
			return
		}
		; One tick of grace: the dialog is then inside its wait, past its opening.
		if State.Acted || ++State.Seen < 3
			return
		State.Acted := true
		try Act.Call(_SMP_Parts(Hwnd))
		catch as Err {
			State.Problem := Err.Message . " (line " . Err.Line . ")"
			GuiFromHwnd(Hwnd).Destroy()
		}
	}
	SetTimer(Drive, 25)
	try Answer := _WS_SymbolPrompt("SMP question?", Title, AllowEmpty)
	finally SetTimer(Drive, 0)
	AssertEqual("", State.Problem)
	AssertTrue(State.Acted, "the dialog was shown")
	return Answer
}

_SMP_Parts(Hwnd) {
	Parts := { Gui: GuiFromHwnd(Hwnd), Hwnd: Hwnd, Buttons: [], Texts: [] }
	for _, Control in Parts.Gui {
		if Control.Type == "Edit"
			Parts.Field := Control
		else if Control.Type == "Button"
			Parts.Buttons.Push(Control)
		else
			Parts.Texts.Push(Control.Text)
	}
	Parts.Ok := Parts.Buttons[1], Parts.Cancel := Parts.Buttons[2]
	return Parts
}

; Types as the user does: the field reports each change.
_SMP_Type(Parts, Text) {
	ControlSetText(Text, Parts.Field.Hwnd)
	Sleep(40) ; host-bound: the dialog handles the edit notification on its own thread
}

_SMP_Click(Button) {
	PostMessage(0x00F5, 0, 0, Button.Hwnd)
}

_SMP_Accepts() {
	Answer := _SMP_Ask(false, Act)
	Act(Parts) {
		AssertEqual(t("button.ok"), Parts.Ok.Text)
		AssertEqual(t("button.cancel"), Parts.Cancel.Text)
		AssertEqual("SMP question?", Parts.Texts[1])
		AssertFalse(Parts.Ok.Enabled, "an empty required field cannot be confirmed")
		AssertEqual(Parts.Field.Hwnd, ControlGetFocus(Parts.Hwnd), "the field is ready for typing")
		_SMP_Type(Parts, "ab")
		AssertFalse(Parts.Ok.Enabled, "two characters are refused")
		_SMP_Type(Parts, "(")
		AssertTrue(Parts.Ok.Enabled, "one character is accepted")
		_SMP_Click(Parts.Ok)
	}
	AssertEqual("OK", Answer.Result)
	AssertEqual("(", Answer.Value)
}
Test("wrap symbol question: OK is offered for one character only and returns it", _SMP_Accepts)

; The click checks the field again, whatever the button's state says.
_SMP_ClickRechecks() {
	Answer := _SMP_Ask(false, Act)
	Act(Parts) {
		_SMP_Type(Parts, "(")
		Parts.Field.Value := "ab"
		AssertTrue(Parts.Ok.Enabled)
		SendMessage(0x00F5, 0, 0, Parts.Ok.Hwnd)
		Sleep(40) ; host-bound: the dialog handles the posted click on its own thread
		AssertTrue(WinExist("ahk_id " . Parts.Hwnd) != 0, "a refused field does not close the dialog")
		_SMP_Click(Parts.Cancel)
	}
	AssertEqual("Cancel", Answer.Result)
	AssertEqual("", Answer.Value)
}
Test("wrap symbol question: a click on a refused value keeps the dialog open", _SMP_ClickRechecks)

_SMP_Empty() {
	Answer := _SMP_Ask(true, Act)
	Act(Parts) {
		AssertTrue(Parts.Ok.Enabled, "an optional symbol may stay empty")
		_SMP_Click(Parts.Ok)
	}
	AssertEqual("OK", Answer.Result)
	AssertEqual("", Answer.Value)
}
Test("wrap symbol question: an optional symbol may be confirmed empty", _SMP_Empty)

_SMP_Dismissals() {
	for Way in ["cancel", "close", "escape"] {
		Answer := _SMP_Ask(false, Act.Bind(Way))
		AssertEqual("Cancel", Answer.Result, Way)
		AssertEqual("", Answer.Value, Way . " keeps nothing of the field")
	}
	Act(Way, Parts) {
		_SMP_Type(Parts, "(")
		if Way == "cancel"
			_SMP_Click(Parts.Cancel)
		else if Way == "close"
			PostMessage(0x0010, 0, 0, Parts.Hwnd)
		else
			PostMessage(0x0111, 2, 0, Parts.Hwnd)
	}
}
Test("wrap symbol question: Cancel, the close box and Escape all cancel", _SMP_Dismissals)

_SMP_OneAtATime() {
	Answer := _SMP_Ask(false, Act)
	Act(Parts) {
		Second := _WS_SymbolPrompt("another", "SMP other", true)
		AssertEqual("Cancel", Second.Result, "a second request gets no dialog of its own")
		AssertEqual("", Second.Value)
		AssertFalse(WinExist(WindowTitle("SMP other")), "no second window")
		_SMP_Type(Parts, "x")
		_SMP_Click(Parts.Ok)
	}
	AssertEqual("x", Answer.Value, "the open dialog still answers its own caller")
	Later := _SMP_Ask(true, (Parts) => _SMP_Click(Parts.Ok))
	AssertEqual("OK", Later.Result, "once closed, a new dialog can open")
}
Test("wrap symbol question: a second request while one is open is canceled", _SMP_OneAtATime)

; Windows can deliver a Close or Escape while the dialog is still being shown,
; and its handler destroys the window before the opening code goes on.
_SMP_ClosedWhileOpening() {
	Caption := WindowTitle("SMP early")
	Seen := { Destroyed: 0 }
	OnShow(wParam, lParam, Message, Hwnd) {
		Box := GuiFromHwnd(Hwnd)
		if wParam && Box && Box.Title == Caption && !Seen.Destroyed {
			Seen.Destroyed += 1
			Box.Destroy()
		}
	}
	OnMessage(0x0018, OnShow)
	try Answer := _WS_SymbolPrompt("early?", "SMP early", false)
	finally OnMessage(0x0018, OnShow, 0)
	AssertEqual(1, Seen.Destroyed, "the dialog was closed during its own opening")
	AssertEqual("Cancel", Answer.Result, "it reads as canceled, without an error")
	Later := _SMP_Ask(true, (Parts) => _SMP_Click(Parts.Ok))
	AssertEqual("OK", Later.Result, "and the next request opens a dialog again")
}
Test("wrap symbol question: a dialog closed while opening is a cancel, not an error", _SMP_ClosedWhileOpening)
