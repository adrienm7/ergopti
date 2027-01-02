; tests/unit/gestures/engine/test_picker_windows.ahk

; ==============================================================================
; MODULE: Picker List, Native Steps and Setup Tutorial
; DESCRIPTION:
; The list window a choice is picked in, the native dialogs of the path and
; vision pickers, and the manual setup tutorial naming the real shortcuts.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ The pick list =======
; ================================
; ================================

_GPW_Choices() => [Map("value", "one", "label", "First choice"), Map("value", "two", "label", "Second choice")]

; The window named Title once it is on screen, as a person sees it. One that is still being
; built can be found too where hidden windows are looked at: its buttons answer nothing yet,
; and closing it there breaks the rest of its construction.
; @returns {Gui|Integer} The window, or 0.
_GPW_Shown(Title) {
	for Hwnd in WinGetList("ahk_pid " . DllCall("GetCurrentProcessId", "UInt")) {
		Window := GuiFromHwnd(Hwnd)
		if IsObject(Window) && InStr(Window.Title, Title) && DllCall("IsWindowVisible", "Ptr", Hwnd, "Int")
			return Window
	}
	return 0
}

_GPW_OnlyShownWindows() {
	Title := "gpw-built", Built := Gui("+ToolWindow", Title)
	Previous := DetectHiddenWindows(true)
	try {
		AssertTrue(WinExist("ahk_id " . Built.Hwnd) != 0, "the window being built can be found")
		AssertEqual(0, _GPW_Shown(Title), "nobody can answer it yet")
		Built.Show("NoActivate")
		AssertEqual(Built.Hwnd, _GPW_Shown(Title).Hwnd)
	} finally {
		DetectHiddenWindows(Previous)
		Built.Destroy()
	}
}
Test("parameters: a pick list is answered only once it is on screen (gesture-pick-list-built)", _GPW_OnlyShownWindows)

; Waits for the window Title opens, hands its Gui to Act, and gives up loudly.
; @returns {Object} The timer, to stop once the dialog call has returned.
_GPW_OnWindow(Title, Act, State) {
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	Watch() {
		if Window := _GPW_Shown(Title) {
			SetTimer(Watch, 0)
			try Act.Call(Window)
			catch as Err
				State.Error := Err
			return
		}
		if A_TickCount > Deadline {
			SetTimer(Watch, 0)
			State.Error := Error("The window never opened: " . Title)
		}
	}
	SetTimer(Watch, 10)
	return Watch
}

; Opens the list and lets Act answer it. A window Act leaves open is closed after
; RescueMs, and the case fails unless it asked for that. That timer ends with the list: later, it would read a destroyed window
; in the middle of another test, and the error would end the whole run.
_GPW_Pick(Selected, Act, Choices := unset, RescueMs := TEST_NATIVE_SETTLE_TIMEOUT_MS, IsRescueAsked := false) {
	static Count := 0
	Count += 1
	Title := "gpw-pick-" . Count
	State := { Error: 0, Picked: "unanswered", Rescue: () => 0, IsRescued: false }
	Answer(Window) {
		State.Rescue := () => (State.IsRescued := true, Window.Destroy())
		SetTimer(State.Rescue, -RescueMs)
		Act.Call(Window)
	}
	Watch := _GPW_OnWindow(Title, Answer, State)
	try State.Picked := _GestureVisionPickBackend(Title, "Which one?", IsSet(Choices) ? Choices : _GPW_Choices(), Selected)
	finally {
		SetTimer(Watch, 0)
		SetTimer(State.Rescue, 0)
	}
	if State.Error
		throw State.Error
	AssertEqual(IsRescueAsked, State.IsRescued, "the list closes by its answer, not by the rescue")
	return State.Picked
}

; @returns {Object} The first control of Window of that class text, or with that caption.
_GPW_Control(Window, Type, Text := "") {
	for _, Control in Window {
		if Control.Type == Type && (Text == "" || Control.Text == Text)
			return Control
	}
	throw Error("No " . Type . " " . Text)
}

; Presses a button as it reports a press to its window. A click of the mouse posted to
; it is canceled when the pointer or another window moves before the release.
_GPW_Press(Button) {
	; WM_COMMAND, BN_CLICKED
	PostMessage(0x111, DllCall("GetDlgCtrlID", "Ptr", Button.Hwnd, "Int"), Button.Hwnd, , "ahk_id " . Button.Gui.Hwnd)
}

_GPW_Click(Window, Caption) {
	_GPW_Press(_GPW_Control(Window, "Button", Caption))
}

_GPW_ListShowsChoices() {
	Seen := {}
	Look(Window) {
		List := _GPW_Control(Window, "ListBox")
		Seen.Rows := ControlGetItems(List.Hwnd)
		Seen.Selected := List.Value
		Seen.Label := _GPW_Control(Window, "Text").Text
		List.GetPos(, , &Width)
		ControlGetPos(, , , &Height, List.Hwnd)
		Seen.Width := Width
		Seen.RowsShown := Height // SendMessage(0x1A1, 0, 0, , "ahk_id " . List.Hwnd)
		_GPW_Click(Window, t("button.ok"))
	}
	AssertEqual("two", _GPW_Pick("two", Look), "OK returns the highlighted row")
	AssertEqual(2, Seen.Rows.Length)
	AssertEqual("First choice", Seen.Rows[1])
	AssertEqual("Second choice", Seen.Rows[2])
	AssertEqual(2, Seen.Selected, "the stored choice is highlighted")
	AssertEqual("Which one?", Seen.Label)
	Assert(Seen.Width >= 500, "a wide list: long labels stay readable")
	Assert(Seen.RowsShown >= 15, "a tall list: many choices show at once, got " . Seen.RowsShown)
	AssertEqual("one", _GPW_Pick("", (Window) => _GPW_Click(Window, t("button.ok"))),
		"nothing stored highlights the first row")
}
Test("parameters: the pick list shows every choice with the stored one highlighted (gesture-pick-list)",
	_GPW_ListShowsChoices)

_GPW_ListCancels() {
	AssertEqual("", _GPW_Pick("two", (Window) => _GPW_Click(Window, t("button.cancel"))), "Cancel")
	AssertEqual("", _GPW_Pick("two", (Window) => WinClose("ahk_id " . Window.Hwnd)), "the close box")
	AssertEqual("", _GPW_Pick("two", (Window) => PostMessage(0x111, 2, 0, , "ahk_id " . Window.Hwnd)), "Escape")
	NoRow(Window) {
		_GPW_Control(Window, "ListBox").Value := 0
		_GPW_Click(Window, t("button.ok"))
	}
	AssertEqual("", _GPW_Pick("two", NoRow), "OK without a highlighted row picks nothing")
}
Test("parameters: closing the pick list any way picks nothing (gesture-pick-list)", _GPW_ListCancels)

_GPW_ListDoubleClick() {
	Twice(Window) {
		List := _GPW_Control(Window, "ListBox")
		List.Value := 2
		; LBN_DBLCLK, as the list reports a double click to its window.
		PostMessage(0x111, (2 << 16) | DllCall("GetDlgCtrlID", "Ptr", List.Hwnd, "Int"), List.Hwnd, , "ahk_id " . Window.Hwnd)
	}
	AssertEqual("two", _GPW_Pick("one", Twice))
}
Test("parameters: a double click on a row picks it (gesture-pick-list)", _GPW_ListDoubleClick)

_GPW_ListRescue() {
	RescueMs := 1000
	AssertEqual("", _GPW_Pick("two", (*) => 0, , RescueMs, true), "a list nobody answers is closed")
	Leave(Window) {
		_GPW_Click(Window, t("button.ok"))
	}
	AssertEqual("two", _GPW_Pick("two", Leave, , RescueMs))
	Sleep(2 * RescueMs) ; host-bound: a timer left behind only shows once its delay is over
}
Test("parameters: the rescue of a pick list ends with it (gesture-pick-list-rescue)", _GPW_ListRescue)





; ================================
; ================================
; ======= 2/ Native steps ========
; ================================
; ================================

; Without test ports the path picker must use the real dialogs: they are doubled
; at their own names.
_GPW_PathWithRealPorts(Kind, Picked) {
	global _GesturePathPromptPorts
	Run := { Picks: [], File: [], Folder: [], Boxes: [], Result: 0 }
	Pick(Title, Label, Choices, Selected) {
		Run.Picks.Push([Title, Label, Choices, Selected])
		return Kind
	}
	File(Options, RootDir, Title, Filter := "") {
		Run.File.Push([Options, RootDir, Title])
		return Picked
	}
	Folder(RootDir, Options, Prompt, Title, Owner) {
		Run.Folder.Push([RootDir, Options, Prompt, Title, Owner])
		return Picked
	}
	Box(Text, Title, Options) => Run.Boxes.Push([Text, Title, Options])
	Ask() {
		Run.Result := _GesturePickPath("gesture__tap_3", "open_path", "the title", "the prompt", "")
	}
	Saved := _GesturePathPromptPorts
	_GesturePathPromptPorts := 0
	try UpdaterDoubles_With([[_GestureVisionPickBackend, Pick], [Ui_FileSelect, File], [Ui_DirSelect, Folder],
		[Ui_MsgBox, Box]], Ask)
	finally _GesturePathPromptPorts := Saved
	return Run
}

_GPW_PathSteps() {
	Run := _GPW_PathWithRealPorts("file", "C:\Folder\a.txt")
	AssertEqual("C:\Folder\a.txt", Run.Result["value"])
	AssertEqual(true, Run.Result["has_value"])
	AssertEqual("gesture__tap_3__open_path", Run.Result["key"])
	AssertEqual(1, Run.Picks.Length)
	AssertEqual("the title", Run.Picks[1][1])
	AssertEqual("the prompt", Run.Picks[1][2])
	AssertEqual("", Run.Picks[1][4])
	for Index, Kind in ["file", "folder"] {
		AssertEqual(Kind, Run.Picks[1][3][Index]["value"])
		AssertEqual(t("dialog.gestures.param_path_kind_" . Kind), Run.Picks[1][3][Index]["label"])
	}
	AssertEqual(1 + 2, Run.File[1][1], "an existing file")
	AssertEqual("the prompt", Run.File[1][3])
	Run := _GPW_PathWithRealPorts("folder", "C:\Folder")
	AssertEqual("C:\Folder", Run.Result["value"])
	AssertEqual(1, Run.Folder[1][2], "an existing folder")
	AssertEqual("the prompt", Run.Folder[1][3])
	AssertEqual("the title", Run.Folder[1][4])
	AssertEqual(0, Run.Folder[1][5])
	AssertEqual(0, Run.File.Length)
}
Test("parameters: a path is picked as a file or a folder (gesture-parameter-path)", _GPW_PathSteps)

_GPW_PathRefusals() {
	Run := _GPW_PathWithRealPorts("", "C:\Folder")
	AssertTrue(Run.Result == false, "canceling the kind")
	AssertEqual(0, Run.File.Length + Run.Folder.Length)
	Run := _GPW_PathWithRealPorts("file", "")
	AssertTrue(Run.Result == false, "canceling the picker")
	AssertEqual(0, Run.Boxes.Length)
	Run := _GPW_PathWithRealPorts("file", "relative\path")
	AssertTrue(Run.Result == false, "a refused path is not stored")
	AssertEqual(1, Run.Boxes.Length)
	AssertEqual(t("dialog.gestures.param_err_path"), Run.Boxes[1][1])
	AssertEqual(t("dialog.gestures.param_error_title"), Run.Boxes[1][2])
	AssertEqual("Icon!", Run.Boxes[1][3])
}
Test("parameters: a canceled or refused path stores nothing (gesture-parameter-path)", _GPW_PathRefusals)

; The vision picker's two steps over the real dialogs, doubled at their names.
_GPW_Vision(Backends, Answers, Refuse := false) {
	global _GestureVisionPromptPorts
	Run := { Picks: [], Asks: [], Boxes: [], Result: 0 }
	Pick(Title, Label, Choices, Selected) {
		Run.Picks.Push(Selected)
		return Backends.RemoveAt(1)
	}
	Input(Prompt, Title, Options, Default) {
		Run.Asks.Push([Prompt, Title, Options, Default])
		return Answers.RemoveAt(1)
	}
	Box(Text, Title, Options) => Run.Boxes.Push([Text, Title, Options])
	Refused := [Refuse]
	Validate(Action, Value, &ErrorText := "") {
		if Refused.RemoveAt(1) {
			ErrorText := "not that model"
			return false
		}
		return true
	}
	Ask() {
		Run.Result := _GesturePickVision("gesture__tap_3", "llm_screen_full", "the title", "")
	}
	Saved := _GestureVisionPromptPorts
	_GestureVisionPromptPorts := 0
	Doubles := [[_GestureVisionPickBackend, Pick], [Ui_InputBox, Input], [Ui_MsgBox, Box]]
	try {
		if Refuse {
			Refused.Push(false)
			GestureValidateActionParameter.DefineProp("Call", { Call: (This, Action, Value, &ErrorText := "") =>
				Validate(Action, Value, &ErrorText) })
		}
		UpdaterDoubles_With(Doubles, Ask)
	} finally {
		if Refuse
			GestureValidateActionParameter.DeleteProp("Call")
		_GestureVisionPromptPorts := Saved
	}
	return Run
}

_GPW_VisionRefused() {
	Run := _GPW_Vision(["local", "local"], [{ Result: "OK", Value: "" }, { Result: "OK", Value: "" }], true)
	AssertEqual(1, Run.Boxes.Length)
	AssertEqual("not that model", Run.Boxes[1][1])
	AssertEqual(t("dialog.gestures.param_error_title"), Run.Boxes[1][2])
	AssertEqual("Icon!", Run.Boxes[1][3])
	AssertEqual("local", Run.Picks[2], "the backend just picked stays highlighted")
	AssertEqual("local", Run.Result["value"])
	AssertEqual(true, Run.Result["has_value"])
	AssertEqual("gesture__tap_3__llm_screen_full", Run.Result["key"])
	AssertContains(Run.Asks[1][1], t("dialog.action_picker.vision_model_label") . "`n")
	AssertEqual("the title", Run.Asks[1][2])
	AssertEqual("w680 h160", Run.Asks[1][3])
	AssertEqual("", Run.Asks[1][4])
}
Test("parameters: a refused screen model says why and is asked again (gesture-parameter-vision)",
	_GPW_VisionRefused)





; ===================================
; ===================================
; ======= 3/ Setup tutorial =========
; ===================================
; ===================================

_GPW_ShortcutTexts() {
	AssertEqual(KeyNameLabel("ctrl") . " + " . KeyNameLabel("win") . " + " . KeyNameLabel("shift") . " + F1",
		GestureShortcutText("ctrl+win+shift+F1"))
	AssertEqual(KeyNameLabel("ctrl") . " + F2", GestureShortcutText("ctrl+F2"))
	AssertThrows(GestureShortcutText.Bind("F1"), "a shortcut names its modifiers")
}
Test("gestures: a shortcut reads with the modifiers' names (gesture-setup-instructions)", _GPW_ShortcutTexts)

_GPW_Instructions() {
	Body := GestureBuildSetupInstructions()
	Head := t("gesture.setup.header") . t("gesture.setup.open_path") . t("gesture.setup.for_each")
	AssertEqual(1, InStr(Body, Head), "the steps come first")
	Labels := GestureShortcutLabels()
	Rows := Head
	for Slot in GestureSlotIds()
		Rows .= "  " . t("gesture.slots." . Slot) . " :  " . GestureShortcutText(Labels[Slot]) . "`n"
	AssertEqual(Rows, Body, "one line per gesture with its own shortcut, and nothing else")
}
Test("gestures: the manual setup lists every gesture with its shortcut (gesture-setup-instructions)",
	_GPW_Instructions)

_GPW_Tutorial() {
	Title := WindowTitle(t("onboarding.gestures.register_manual"))
	Seen := { Texts: [], Edit: "", Opened: 0, Focus: "", ReadOnly: false }
	Inspect() {
		GestureShowManualTutorialDialog()
		Window := GuiFromHwnd(WinExist(Title . " ahk_pid " . DllCall("GetCurrentProcessId", "UInt")))
		Hwnd := Window.Hwnd
		try {
			for _, Control in Window {
				if Control.Type == "Edit" {
					Seen.Edit := Control.Value
					Seen.ReadOnly := !!(ControlGetStyle(Control.Hwnd) & 0x800)
					; EM_GETSEL
					Start := Buffer(4, 0), End := Buffer(4, 0)
					SendMessage(0xB0, Start.Ptr, End.Ptr, , "ahk_id " . Control.Hwnd)
					Seen.Selected := NumGet(End, "UInt") - NumGet(Start, "UInt")
				} else
					Seen.Texts.Push(Control.Text)
			}
			Focus := Window.FocusedCtrl
			Seen.Focus := IsObject(Focus) ? Focus.Text : ""
			Button := _GPW_Control(Window, "Button", t("onboarding.gestures.open_settings"))
			; BM_CLICK
			SendMessage(0xF5, 0, 0, , "ahk_id " . Button.Hwnd)
			WinClose("ahk_id " . Hwnd)
			Seen.Closed := !WinExist("ahk_id " . Hwnd)
		} finally {
			if WinExist("ahk_id " . Hwnd)
				Window.Destroy()
		}
	}
	UpdaterDoubles_With([[GestureOpenTouchpadSettings, (*) => Seen.Opened += 1]], Inspect)
	AssertEqual(1, Seen.Opened, "the button opens the settings")
	Assert(Seen.Closed, "the tutorial closes")
	AssertEqual(GestureBuildSetupInstructions(), StrReplace(Seen.Edit, "`r`n", "`n"))
	Assert(Seen.ReadOnly, "the instructions cannot be edited")
	AssertEqual(0, Seen.Selected, "no text is selected")
	for Key in ["onboarding.gestures.register_manual", "gesture.setup.auto_configure",
			"onboarding.gestures.open_settings_hint", "onboarding.gestures.open_settings"] {
		Found := false
		for Text in Seen.Texts
			Found := Found || Text == t(Key)
		Assert(Found, "the tutorial shows " . Key)
	}
	AssertEqual(t("onboarding.gestures.open_settings"), Seen.Focus, "Enter opens the settings")
}
Test("gestures: the tutorial shows the instructions and opens the settings (gesture-setup-tutorial)",
	_GPW_Tutorial)

_GPW_OpenSettings() {
	Targets := []
	Run.DefineProp("Call", { Call: (This, Target, *) => Targets.Push(Target) })
	try AssertTrue(GestureOpenTouchpadSettings())
	finally Run.DeleteProp("Call")
	AssertEqual("ms-settings:devices-touchpad", Targets[1])
	Run.DefineProp("Call", { Call: (*) => _GPW_Fail() })
	Log := ""
	try Log := UpdaterLog_Of(() => AssertFalse(GestureOpenTouchpadSettings()))
	finally Run.DeleteProp("Call")
	AssertContains(Log, "no settings here")
}
_GPW_Fail() {
	throw Error("no settings here")
}
Test("gestures: the touchpad settings open, or the failure is logged (gesture-setup-tutorial)", _GPW_OpenSettings)
