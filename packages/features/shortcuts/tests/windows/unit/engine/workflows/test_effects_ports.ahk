; tests/unit/shortcuts/engine/workflows/test_effects_ports.ahk

; ==============================================================================
; MODULE: User Workflow Windows Ports
; DESCRIPTION:
; Drives the Windows ports of workflows/engine/effects.ahk: the timer, the
; keys and text behind the stubbed send primitives, the shell launch behind a
; recorder, the window, clipboard and pointer ports against windows the test
; owns, and the notice behind the notifier's display seam.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Harness =========================
; ============================================
; ============================================

; Runs a port and answers the arguments its Done received, one Array a call.
_A5P_Answers(Port, Args*) {
	Answers := []
	Args.Push((Values*) => Answers.Push(Values))
	Port.Call(Args*)
	return Answers
}

; The one boolean a port answered.
_A5P_Ok(Port, Args*) {
	Answers := _A5P_Answers(Port, Args*)
	AssertEqual(1, Answers.Length, "the port answers once")
	return Answers[1][1]
}

; Every log line Body writes, none folded into an earlier identical one.
_A5P_Log(Body) {
	global LOGGER_MIN_LEVEL, _LOGGER_TEST_SINK, _LOGGER_REPEAT_ENABLED, _LOGGER_DEDUP_KEY
	Lines := []
	Level := LOGGER_MIN_LEVEL, Sink := _LOGGER_TEST_SINK, Repeat := _LOGGER_REPEAT_ENABLED
	try {
		LOGGER_MIN_LEVEL := "DEBUG", _LOGGER_REPEAT_ENABLED := false, _LOGGER_DEDUP_KEY := ""
		_LoggerRefreshFastFlags()
		LoggerSetTestSink((Line) => Lines.Push(Line))
		Body.Call()
	} finally {
		LOGGER_MIN_LEVEL := Level, _LOGGER_TEST_SINK := Sink, _LOGGER_REPEAT_ENABLED := Repeat
		_LoggerRefreshFastFlags()
	}
	Text := ""
	for Line in Lines
		Text .= Line . "`n"
	return Text
}

; Waits until Ready answers true; the bound only ends a real hang.
_A5P_Wait(Ready) {
	global TEST_NATIVE_SETTLE_TIMEOUT_MS
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	while !Ready.Call() && A_TickCount < Deadline
		Sleep(10)
	return Ready.Call()
}




; ============================================
; ============================================
; ======= 2/ Timer, keys and text ============
; ============================================
; ============================================

_A5P_Timer() {
	Fired := []
	_WorkflowAfter(30, () => Fired.Push("a"))
	Cancel := _WorkflowAfter(30, () => Fired.Push("b"))
	_WorkflowAfter(0, () => Fired.Push("zero"))
	Cancel.Call()
	; A later timer marks the moment by which the canceled one would have fired.
	_WorkflowAfter(80, () => Fired.Push("later"))
	AssertTrue(_A5P_Wait(() => Fired.Length >= 3), "a timer fires, also one of no duration")
	Seen := ""
	for Name in Fired
		Seen .= Name . ","
	AssertEqual("zero,a,later,", Seen, "each fires once and a canceled one never")
}
Test("workflow ports: a wait fires once and can be canceled (a5-ports)", _A5P_Timer)

_A5P_Shortcut() {
	global _AHK_SendBatch, _AHK_SendEvent
	Saved := [_AHK_SendBatch, _AHK_SendEvent]
	Sent := []
	try {
		_AHK_SendBatch := (Keys) => (Sent.Push(Keys), 0)
		_AHK_SendEvent := (Keys) => (Sent.Push(Keys), 0)
		AssertEqual(1, _A5P_Ok(_WorkflowSendShortcut, "ctrl+a"), "a shortcut is pressed")
		All := ""
		for Keys in Sent
			All .= Keys
		AssertContains(All, "^", "with Control")
		AssertContains(All, "a")
		Count := Sent.Length
		AssertEqual(0, _A5P_Ok(_WorkflowSendShortcut, "no such key"), "an unreadable shortcut is refused")
		AssertEqual(Count, Sent.Length, "and presses nothing")
		_AHK_SendBatch := _A5P_Raise
		_AHK_SendEvent := _A5P_Raise
		AssertEqual(0, _A5P_Ok(_WorkflowSendShortcut, "ctrl+a"), "a refused injection is a failed step")
	} finally {
		_AHK_SendBatch := Saved[1], _AHK_SendEvent := Saved[2]
	}
}
_A5P_Raise(*) {
	throw Error("refused")
}
Test("workflow ports: a shortcut step presses its keys or fails (a5-ports)", _A5P_Shortcut)

_A5P_TypeText() {
	global _SendHook
	Saved := _SendHook
	Sent := []
	Accept := [true]
	try {
		_SendHook := (Args*) => (Sent.Push(Args), Accept[1])
		Answer := []
		Log := _A5P_Log(() => Answer.Push(_A5P_Ok(_WorkflowTypeText, "{Enter} a")))
		AssertEqual(1, Answer[1])
		AssertEqual(1, Sent.Length, "the text is sent once")
		AssertEqual("SendFinalResult", Sent[1][1])
		AssertEqual("{Enter} a", Sent[1][2], "the text as written")
		AssertTrue(Sent[1][3], "as text, never as key names")
		AssertContains(Log, "moved the caret", "the typed buffers learn of the edit")
		Accept[1] := false
		AssertEqual(0, _A5P_Ok(_WorkflowTypeText, "x"), "a refused send is a failed step")
	} finally _SendHook := Saved
}
Test("workflow ports: a text step types its text literally (a5-ports)", _A5P_TypeText)




; ============================================
; ============================================
; ======= 3/ Open, focus, front ==============
; ============================================
; ============================================

; Runs Body with the shell launch recorded instead of done.
_A5P_WithLaunch(Refuse, Body) {
	Launched := []
	Proto := SystemControl.Prototype
	Saved := Proto.GetOwnPropDesc("Launch")
	Proto.DefineProp("Launch", { Call: (This, Target, *) => (Launched.Push(Target), Refuse ? _A5P_Raise() : 0) })
	try Body.Call(Launched)
	finally Proto.DefineProp("Launch", Saved)
}

_A5P_Open() {
	_A5P_WithLaunch(false, _A5P_OpenBody)
	_A5P_WithLaunch(true, _A5P_OpenRefused)
}
_A5P_OpenBody(Launched) {
	AssertEqual(1, _A5P_Ok(_WorkflowOpen, "url", "https://x.invalid"))
	AssertEqual("https://x.invalid", Launched[1], "the target is opened as written")
	AssertEqual(1, _A5P_Ok(_WorkflowOpen, "app", "notepad"), "an app need not be a file")
	AssertEqual(1, _A5P_Ok(_WorkflowOpen, "file", A_ScriptFullPath), "an existing file opens")
	AssertEqual(3, Launched.Length)
	Answer := []
	Log := _A5P_Log(() => Answer.Push(_A5P_Ok(_WorkflowOpen, "file", A_Temp . "\a5_no_such_file.txt")))
	AssertEqual(0, Answer[1], "a missing file is a failed step")
	AssertEqual(3, Launched.Length, "and nothing is launched")
	AssertContains(Log, "does not exist")
}
_A5P_OpenRefused(Launched) {
	Answer := []
	Log := _A5P_Log(() => Answer.Push(_A5P_Ok(_WorkflowOpen, "url", "https://x.invalid")))
	AssertEqual(0, Answer[1], "a refusal of the shell is a failed step")
	AssertContains(Log, "refused by the shell (Error)")
}
Test("workflow ports: an open step launches its target or fails (a5-ports)", _A5P_Open)

_A5P_FocusAndFront() {
	Window := Gui("+AlwaysOnTop", "a5 workflow focus")
	Window.Show("w120 h60")
	try {
		AssertTrue(_A5P_Wait(() => WMExists("ahk_id " . Window.Hwnd)))
		WinActivate(Window.Hwnd)
		AssertTrue(_A5P_Wait(() => WinActive("ahk_id " . Window.Hwnd) != 0), "the test window is in front")
		Process := WinGetProcessName(Window.Hwnd)
		Bare := SubStr(Process, 1, -4)
		AssertEqual(1, _A5P_Ok(_WorkflowFocusApp, Bare), "an application with a window is brought forward")
		AssertEqual(1, _A5P_Ok(_WorkflowFocusApp, Process), "with or without .exe")
		Answer := []
		Log := _A5P_Log(() => Answer.Push(_A5P_Ok(_WorkflowFocusApp, "a5_no_such_app")))
		AssertEqual(0, Answer[1], "an application with no window is a failed step")
		AssertContains(Log, "no open window")
		Rows := [[Process, true], [Bare, true], [StrUpper(Process), true], [SubStr(Bare, 2, 4), true],
			["a5_no_such_app", false], [Bare . "x", false]]
		for Row in Rows {
			Front := _A5P_Answers(_WorkflowAppFront, Row[1])
			AssertEqual(1, Front.Length)
			AssertTrue(Front[1][1], "the front window could be read")
			AssertEqual(Row[2] ? 1 : 0, Front[1][2] ? 1 : 0, "in front: " . Row[1])
		}
	} finally Window.Destroy()
	AssertEqual("Code.exe", _WorkflowProcessName("Code"))
	AssertEqual("code.EXE", _WorkflowProcessName("code.EXE"))
	AssertEqual("my.exe.bak.exe", _WorkflowProcessName("my.exe.bak"))
}
Test("workflow ports: a focus step and the front condition read real windows (a5-ports)", _A5P_FocusAndFront)




; ============================================
; ============================================
; ======= 4/ Clipboard and pointer ===========
; ============================================
; ============================================

_A5P_Clipboard() {
	Saved := A_Clipboard
	try {
		AssertEqual(1, _A5P_Ok(_WorkflowClipboardSet, "a5 copied"))
		AssertEqual("a5 copied", A_Clipboard)
		Read := _A5P_Answers(_WorkflowClipboardGet)
		AssertEqual(1, Read[1][1])
		AssertEqual("a5 copied", Read[1][2])
	} finally A_Clipboard := Saved
}
Test("workflow ports: the clipboard steps write and read the clipboard (a5-ports)", _A5P_Clipboard)

; The buttons of the recorded down and double-click messages.
_A5P_Clicks(Messages) {
	Buttons := []
	for Msg in Messages
		Buttons.Push((Msg == 0x201 || Msg == 0x203) ? "left" : "right")
	return Buttons
}

_A5P_Pointer() {
	Saved := MCGetPos()
	Window := Gui("+AlwaysOnTop -Caption -DPIScale", "a5 workflow pointer")
	Seen := []
	Note := (wParam, lParam, Msg, Hwnd) => (Hwnd == Window.Hwnd ? Seen.Push(Msg) : 0)
	try {
		Window.Show("x40 y40 w200 h200")
		WinActivate(Window.Hwnd)
		for Msg in [0x201, 0x203, 0x204, 0x206]
			OnMessage(Msg, Note)
		AssertTrue(_A5P_Wait(() => WinActive("ahk_id " . Window.Hwnd) != 0), "the test window is in front")
		WinGetClientPos(&X, &Y, , , Window.Hwnd)
		AssertEqual(1, _A5P_Ok(_WorkflowMouseMove, X + 11, Y + 22))
		AssertEqual(X + 11, MCGetPos()["x"], "the pointer goes where the step says")
		AssertEqual(Y + 22, MCGetPos()["y"])
		AssertEqual(1, _A5P_Ok(_WorkflowMouseClick, X + 50, Y + 60, "left", 1))
		AssertEqual(X + 50, MCGetPos()["x"], "a click moves there first")
		AssertEqual(Y + 60, MCGetPos()["y"])
		AssertEqual(1, _A5P_Ok(_WorkflowMouseClick, X + 90, Y + 90, "right", 2))
		; Input arrives in order: once this last click is seen, the others all are.
		AssertEqual(1, _A5P_Ok(_WorkflowMouseClick, X + 140, Y + 140, "left", 1))
		AssertTrue(_A5P_Wait(() => _A5P_Clicks(Seen).Length >= 2 && _A5P_Clicks(Seen)[-1] == "left"),
			"the window got the clicks")
		All := ""
		for Button in _A5P_Clicks(Seen)
			All .= Button . ","
		AssertEqual("left,right,right,left,", All, "each click once, or twice, of the asked button")
		Answer := []
		Log := _A5P_Log(() => Answer.Push(_A5P_Ok(_WorkflowMouseClick, X + 1, Y + 1, {}, 1)))
		AssertEqual(0, Answer[1], "a click that cannot be made is a failed step")
		AssertContains(Log, "click was refused (")
	} finally {
		for Msg in [0x201, 0x203, 0x204, 0x206]
			OnMessage(Msg, Note, 0)
		Window.Destroy()
		MCSetPos(Saved["x"], Saved["y"])
	}
}
Test("workflow ports: the pointer steps move and click where they say (a5-ports)", _A5P_Pointer)




; ============================================
; ============================================
; ======= 5/ Actions, menu, notice ===========
; ============================================
; ============================================

_A5P_Action() {
	AssertEqual(1, _A5P_Ok(_WorkflowRunAction, "none", ""), "the no-op action runs")
	Answer := []
	Log := _A5P_Log(() => Answer.Push(_A5P_Ok(_WorkflowRunAction, "a5_no_such_action", "")))
	AssertEqual(0, Answer[1], "an unknown action is a failed step")
	AssertContains(Log, "names 'a5_no_such_action', which this system cannot run")
	Log := _A5P_Log(() => Answer.Push(_A5P_Ok(_WorkflowRunAction, "send_shortcut", "")))
	AssertEqual(0, Answer[2])
	AssertContains(Log, "runs 'send_shortcut' without a valid value")
	Log := _A5P_Log(() => Answer.Push(_A5P_Ok(_WorkflowRunAction, "select_all", "x")))
	AssertEqual(0, Answer[3])
	AssertContains(Log, "gives a value to 'select_all', which takes none here")
}
Test("workflow ports: an action step that cannot run says why (a5-ports)", _A5P_Action)

_A5P_MenuUnknown() {
	Saved := _A5P_Silence()
	try AssertEqual(0, _A5P_Ok(_WorkflowMenuCommand, "a5_menu/no_such_row"), "an unknown row is a failed step")
	finally NotifierSetDisplaySink(Saved)
}
_A5P_Silence() {
	global _NotifierDisplaySink
	Saved := IsSet(_NotifierDisplaySink) ? _NotifierDisplaySink : 0
	NotifierSetDisplaySink((*) => 1)
	return Saved
}
Test("workflow ports: a menu step of an unknown row fails (a5-ports)", _A5P_MenuUnknown)

_A5P_Notice() {
	Saved := _A5P_Silence()
	Shown := []
	Accept := [1]
	try {
		NotifierSetDisplaySink((Message, Title, Flag) => (Shown.Push([Message, Flag]), Accept[1]))
		AssertEqual(1, _A5P_Ok(_WorkflowNotify, "a5 done"))
		AssertEqual("a5 done", Shown[1][1])
		AssertEqual(0x11, Shown[1][2], "an information balloon, silent")
		_WorkflowNotice("a5 broken")
		AssertEqual("a5 broken", Shown[2][1])
		AssertEqual(0x13, Shown[2][2], "an error balloon for a failure")
		Accept[1] := 0
		AssertEqual(0, _A5P_Ok(_WorkflowNotify, "a5"), "a refused notice is a failed step")
		Log := _A5P_Log(() => _WorkflowNotice("a5"))
		AssertContains(Log, "A workflow notice could not be shown.")
		Accept[1] := 1
		Log := _A5P_Log(() => _WorkflowNotice("a5"))
		AssertFalse(InStr(Log, "workflow notice could not"), "a shown notice warns of nothing")
	} finally NotifierSetDisplaySink(Saved)
}
Test("workflow ports: notices are shown at their level and a refusal is told (a5-ports)", _A5P_Notice)
