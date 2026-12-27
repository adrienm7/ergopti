; tests/unit/shortcuts/ui/test_menu_shortcuts_dialog.ahk

; ==============================================================================
; MODULE: Surrounding-Symbol Dialog Window (Windows)
; DESCRIPTION:
; What the symbol dialog looks like, how it comes forward and closes, and that
; the add path asks it and warns about a refused symbol without any test seam.
; ==============================================================================

#Requires AutoHotkey v2.0

; The height in pixels of the font a control draws with.
_SMD_FontHeight(Hwnd) {
	Font := SendMessage(0x0031, 0, 0, , "ahk_id " . Hwnd)
	LogFont := Buffer(92, 0)
	DllCall("GetObjectW", "ptr", Font, "int", LogFont.Size, "ptr", LogFont)
	return NumGet(LogFont, 0, "int")
}

_SMD_Control(Parts, Type) {
	for _, Control in Parts.Gui
		if Control.Type == Type
			return Control
	return 0
}

_SMD_Layout() {
	Act(Parts) {
		AssertEqual(0, WinGetStyle("ahk_id " . Parts.Hwnd) & 0x20000, "the question has no minimize button")
		TenPoints := -DllCall("MulDiv", "int", 10, "int", A_ScreenDPI, "int", 72)
		Label := _SMD_Control(Parts, "Text")
		AssertEqual(TenPoints, _SMD_FontHeight(Label.Hwnd), "the question is written at 10 points")
		AssertEqual(TenPoints, _SMD_FontHeight(Parts.Field.Hwnd), "and so is the field")
		Label.GetPos(, , &LabelWidth)
		Parts.Field.GetPos(, , &FieldWidth)
		AssertEqual(320, LabelWidth, "the question wraps at the dialog width")
		AssertEqual(320, FieldWidth, "the field spans it")
		Parts.Ok.GetPos(&OkX, &OkY, &OkWidth)
		Parts.Cancel.GetPos(&CancelX, &CancelY, &CancelWidth)
		AssertEqual(100, OkWidth)
		AssertEqual(100, CancelWidth)
		AssertEqual(OkY, CancelY, "the two buttons share a row")
		AssertEqual(OkX + OkWidth + 10, CancelX, "Cancel follows OK, ten units apart")
		AssertEqual(1, WinGetStyle("ahk_id " . Parts.Ok.Hwnd) & 0xF, "Enter goes to OK")
		_SMP_Click(Parts.Cancel)
	}
	_SMP_Ask(false, Act)
}
Test("symbol dialog window: font, widths, button row and no minimize button", _SMD_Layout)

_SMD_BroughtForward() {
	Act(Parts) {
		Parts.Gui.Hide()
		_WS_SymbolPrompt("again", "SMD again", true)
		AssertTrue((WinGetStyle("ahk_id " . Parts.Hwnd) & 0x10000000) != 0,
			"a second request shows the open dialog again")
		_SMP_Click(Parts.Cancel)
	}
	_SMP_Ask(false, Act)
}
Test("symbol dialog window: a second request brings the open dialog forward", _SMD_BroughtForward)

_SMD_DestroyedOnDismiss() {
	for Way in ["cancel", "close", "escape"] {
		Seen := { Hwnd: 0 }
		_SMP_Ask(false, Act.Bind(Way, Seen))
		AssertFalse(DllCall("IsWindow", "ptr", Seen.Hwnd), Way . ": no hidden window is left behind")
	}
	Act(Way, Seen, Parts) {
		Seen.Hwnd := Parts.Hwnd
		if Way == "cancel"
			_SMP_Click(Parts.Cancel)
		else if Way == "close"
			PostMessage(0x0010, 0, 0, Parts.Hwnd)
		else
			PostMessage(0x0111, 2, 0, Parts.Hwnd)
	}
}
Test("symbol dialog window: a dismissed dialog is destroyed", _SMD_DestroyedOnDismiss)

; Whatever took the focus while the window was opening, typing goes to the field.
_SMD_FieldFocused() {
	Caption := WindowTitle("SMD focus")
	Seen := { Moved: 0 }
	OnShow(wParam, lParam, Message, Hwnd) {
		Box := GuiFromHwnd(Hwnd)
		if !wParam || !Box || Box.Title != Caption || Seen.Moved
			return
		for _, Control in Box
			if Control.Type == "Button" && Control.Text == t("button.cancel") {
				Seen.Moved += 1
				DllCall("SetFocus", "ptr", Control.Hwnd)
			}
	}
	Act(Parts) {
		AssertEqual(Parts.Field.Hwnd, ControlGetFocus(Parts.Hwnd))
		_SMP_Click(Parts.Cancel)
	}
	OnMessage(0x0018, OnShow)
	try _SMP_Ask(false, Act, "SMD focus")
	finally OnMessage(0x0018, OnShow, 0)
	AssertEqual(1, Seen.Moved, "the focus was moved during the opening")
}
Test("symbol dialog window: the field takes the focus once shown", _SMD_FieldFocused)

; Without any seam the add path opens the real question; canceling it adds nothing.
_SMD_AddAsksTheDialog() {
	global _WS_Custom
	Before := _WS_Custom.Length
	State := { Asked: 0, Ticks: 0 }
	Caption := WindowTitle(t("dialog.shortcuts.wrap_symbol_title"))
	Drive() {
		State.Ticks += 1
		Hwnd := WinExist(Caption . " ahk_pid " . DllCall("GetCurrentProcessId"))
		if !Hwnd
			return
		; A few ticks of grace, so the dialog is inside its wait.
		if State.Ticks < 4
			return
		State.Asked += 1
		GuiFromHwnd(Hwnd).Destroy()
	}
	SetTimer(Drive, 25)
	try _WS_MenuAddCustom()
	finally SetTimer(Drive, 0)
	AssertEqual(1, State.Asked, "one question was asked")
	AssertEqual(Before, _WS_Custom.Length)
}
Test("symbol dialog window: adding a symbol asks its own dialog", _SMD_AddAsksTheDialog)

_SMD_RefusalWarns() {
	Seen := []
	TestMsgBoxResponder((Text, Title, Options) => (Seen.Push(Options), "OK"))
	try _WS_MenuAddCustom((*) => { Result: "OK", Value: "ab" })
	finally TestMsgBoxResponder("")
	AssertEqual(1, Seen.Length)
	AssertEqual("Icon!", Seen[1], "a refused symbol is a warning")
}
Test("symbol dialog window: a refused symbol is shown as a warning", _SMD_RefusalWarns)
