; tests/unit/core/ui/windows/editor_settings/test_setting_dialogs.ahk

; ==============================================================================
; MODULE: Editor Setting Dialog Tests
; DESCRIPTION:
; The dialogs that ask for a setting: how a typed value is read, refused or
; reset, the address dialog, the personal information failures and the capture
; of the magic key. Every window stays hidden.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\timers_due.ahk

#Include %A_LineFile%\..\editor_settings_fixture.ahk





; =================================
; =================================
; ======= 1/ Asking a value =======
; =================================
; =================================

_EDSC_Prompts() {
	_EDSC_Seed()
	for Row in [
		[PromptHotstringsIdleResetSeconds, "menu.hotstrings.idle_reset_prompt", "menu.hotstrings.idle_reset_title", "w380 h150",
			"11", "idle_reset_seconds", "HSE_IdleResetSeconds", 3],
		[PromptHotstringsBackspaceRestoreWindowMs, "menu.hotstrings.backspace_restore_window_prompt",
			"menu.hotstrings.backspace_restore_window_title", "w380 h170", "111", "backspace_restore_window_ms",
			"HSE_BackspaceRestoreWindowMs", 500]
	]
		_EDSC_OnePrompt(Row)
}

; Answers one setting's prompt in every way a person can.
_EDSC_OnePrompt(Row) {
	global _EDSC_Writes
	_EDSC_Writes := []
	Asked := []
	Answer := (Value, Result := "OK") => (Arguments*) => (Asked.Push(Arguments), { Result: Result, Value: Value })
	Told := []
	Run := (Prompt) => Row[1].Call(Prompt, _EDSC_Writer, (Message, Options) => Told.Push(Options), () => 1)
	AssertTrue(Run(Answer("9", "Cancel")) == false)
	AssertTrue(Run((*) => "no answer") == false)
	AssertEqual(t(Row[2]) . "|" . t(Row[3]) . "|" . Row[4] . "|" . Row[5], ArrayJoin(Asked[1], "|"),
		"the value in force is offered")
	AssertTrue(Run(Answer("abc")) == false)
	AssertEqual("Icon!", ArrayJoin(Told, ","), "an unreadable value is explained once")
	AssertEqual(0, _EDSC_Writes.Length, "nothing is written so far")
	AssertTrue(Run(Answer("77")) == true)
	AssertEqual("hotstrings." . Row[6] . "=77", _EDSC_Writes[1])
	AssertTrue(Run(Answer("")) == true)
	AssertEqual(Row[8], _EDSC_Global(Row[7]), "an emptied answer is the default")
	_EDSC_Writes := []
	Refused := []
	TestInputBoxResponder((Prompt, Title, Options, Default) => { Result: "OK", Value: "-4" })
	Previous := ValueCheckSetRefusalPresenter()
	ValueCheckSetRefusalPresenter((Key, Result) => Refused.Push(Key))
	try AssertTrue(Row[1].Call(0, _EDSC_Writer, 0, () => 1) == false)
	finally ValueCheckSetRefusalPresenter(Previous), TestInputBoxResponder("")
	AssertEqual("hotstrings." . Row[6], ArrayJoin(Refused, ","), "the driver's own dialog and refusal")
	AssertEqual(0, _EDSC_Writes.Length)
}
Test("editor settings: a typed value is read, refused or reset (editor-setting-commits)",
	(*) => _EDSC_With(false, _EDSC_Prompts))

; Runs Body while every Gui stays hidden and none is brought to the foreground.
_EDSC_HiddenWindows(Body) {
	SavedShow := Gui.Prototype.GetOwnPropDesc("Show")
	SavedIsWindow := _WMForegroundNative.GetOwnPropDesc("IsWindow")
	World := { Shown: [], Presented: [] }
	Gui.Prototype.DefineProp("Show", { Call: (This, Options := "") => (World.Shown.Push(This), (SavedShow.Call)(This, "Hide " . Options)) })
	_WMForegroundNative.DefineProp("IsWindow", { Call: (Native, Hwnd) => (World.Presented.Push(Hwnd), false) })
	try Body(World)
	finally {
		Gui.Prototype.DefineProp("Show", SavedShow)
		_WMForegroundNative.DefineProp("IsWindow", SavedIsWindow)
		for Window in World.Shown
			try Window.Destroy()
	}
}

_EDSC_LinkDialog(World) {
	global Features, ConfigurationFile, _Stub_SentText
	Features["shortcuts"]["chatgpt_url"] := "https://current.example/"
	GPTLinkEditor("menu", 1)
	Window := World.Shown[1]
	AssertEqual(WindowTitle(t("dialog.gpt_link.title")), Window.Title)
	Controls := []
	for Control in Window
		Controls.Push(Control)
	AssertEqual("Text,Edit,Button", Controls[1].Type . "," . Controls[2].Type . "," . Controls[3].Type,
		"the label comes just before the field it names")
	AssertEqual(t("dialog.gpt_link.label"), Controls[1].Text)
	AssertEqual("https://current.example/", Controls[2].Value, "the address in force")
	AssertEqual(t("button.ok"), Controls[3].Text)
	Controls[2].Value := "https://typed.example/chat"
	Reloads := _Stub_SentText.Length
	Hwnd := Window.Hwnd
	SendMessage(0x111, DllCall("GetDlgCtrlID", "Ptr", Controls[3].Hwnd, "Int"), Controls[3].Hwnd, , Hwnd)
	Started := A_TickCount
	while (DllCall("IsWindow", "Ptr", Hwnd, "Int") && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS)
		Sleep(10)
	AssertFalse(DllCall("IsWindow", "Ptr", Hwnd, "Int"), "OK closes the dialog once saved")
	AssertContains(FileRead(ConfigurationFile, "UTF-8"), 'chatgpt_url = "https://typed.example/chat"')
	AssertEqual("https://typed.example/chat", Features["shortcuts"]["chatgpt_url"])
	AssertEqual(Reloads + 1, _Stub_SentText.Length, "the driver reloads with it")
	_Stub_SentText.Pop()
	Features["shortcuts"].Delete("chatgpt_url")
	for Message in [[0x10, 0], [0x111, 2]] {
		GPTLinkEditor()
		Window := World.Shown[World.Shown.Length], Hwnd := Window.Hwnd
		for Control in Window
			if (Control.Type == "Edit")
				AssertEqual("", Control.Value, "no address yet")
		PostMessage(Message[1], Message[2], 0, , Hwnd)
		TestTimersDue(40)
		AssertFalse(DllCall("IsWindow", "Ptr", Hwnd, "Int"), "the close box and Escape destroy the dialog")
	}
}
Test("editor settings: the address dialog saves what is typed (editor-setting-commits)",
	(*) => _EDSC_With(false, () => _EDSC_HiddenWindows(_EDSC_LinkDialog)))

_EDSC_PersonalInfo() {
	Shown := []
	AssertTrue(_PersonalInfoReportSaveFailure((Text, Options) => Shown.Push(Text . "|" . Options)) == false)
	AssertEqual(t("dialog.personal_info.save_failed") . "|Iconx", Shown[1])
	Fail(*) {
		throw Error("no display")
	}
	Lines := _EDSC_Lines(() => AssertTrue(_PersonalInfoReportSaveFailure(Fail) == false))
	AssertContains(Lines, "Could not display the personal-information save failure: no display.")
	TestMsgBoxResponder((Text, Title, Options) => (Shown.Push(Text . "|" . Title . "|" . Options), ""))
	try {
		_PersonalInfoReportSaveFailure()
		AssertEqual(t("dialog.personal_info.save_failed") . "|" . WindowTitle(t("dialog.personal_info.save_failed_title"))
			. "|Iconx", Shown[2])
		Lines := _EDSC_Lines(() => AssertTrue(PersonalInformationEditor() == false))
	} finally TestMsgBoxResponder("")
	AssertEqual(3, Shown.Length, "a refused editor is told once")
	AssertContains(Lines, "The personal information editor cannot open: WebView2 is required (the WebView2 binding is not loaded).")
}
Test("editor settings: the personal information failures are told (editor-setting-commits)", _EDSC_PersonalInfo)





; ====================================
; ====================================
; ======= 2/ Magic key capture =======
; ====================================
; ====================================

; Runs Body with these capture owners, then restores the real ones.
_EDSC_Capture(Hook, Debt, Body) {
	global _MagicKeyEditorInputHook, _MagicKeyEditorStopDebt, _MagicKeyEditorGui
	Saved := [_MagicKeyEditorInputHook, _MagicKeyEditorStopDebt, _MagicKeyEditorGui]
	_MagicKeyEditorInputHook := Hook, _MagicKeyEditorStopDebt := Debt, _MagicKeyEditorGui := ""
	try Body()
	finally _MagicKeyEditorInputHook := Saved[1], _MagicKeyEditorStopDebt := Saved[2], _MagicKeyEditorGui := Saved[3]
}

_EDSC_CaptureStop() {
	global _MagicKeyEditorInputHook, _MagicKeyEditorStopDebt
	Stops := 0
	Hook := { Stop: (*) => Stops += 1 }, Other := { Stop: (*) => Stops += 100 }
	AssertTrue(_MagicKeyEditorStopOwned(Hook) == true, "nothing captures: the close goes on")
	AssertTrue(_MagicKeyEditorStopOwned(Hook, true) == false, "but no key was captured for this editor")
	AssertFalse(_MagicKeyEditorStopDebt, "an old debt ends with its owner")
	_MagicKeyEditorInputHook := Other
	AssertTrue(_MagicKeyEditorStopOwned(Hook) == true)
	AssertTrue(_MagicKeyEditorStopOwned(Hook, true) == false)
	AssertEqual(0, Stops, "another editor's capture is left alone")
	AssertTrue(_MagicKeyEditorInputHook == Other)
	_MagicKeyEditorInputHook := Hook, _MagicKeyEditorStopDebt := true
	AssertTrue(_MagicKeyEditorStopOwned(Hook, true) == true, "this editor's own capture is settled")
	AssertEqual(1, Stops)
	AssertEqual("", _MagicKeyEditorInputHook)
	AssertFalse(_MagicKeyEditorStopDebt)
	Broken := { Stop: (*) => Map()["hook"] }
	_MagicKeyEditorInputHook := Broken
	Lines := _EDSC_Lines(() => AssertTrue(_MagicKeyEditorStopOwned(Broken) == false))
	AssertContains(Lines, "Could not stop the Magic Key capture; cleanup ownership was retained")
	AssertTrue(_MagicKeyEditorStopDebt && _MagicKeyEditorInputHook == Broken, "a capture that will not stop stays owned")
	AssertTrue(_MagicKeyEditorClose(Broken, 0) == true, "and its window stays open")
	; The capture is settled by another path while it stops.
	Settled(Result) {
		global _MagicKeyEditorInputHook := ""
		return Result ? 1 : Map()["hook"]
	}
	for Stopper in [(*) => Settled(true), (*) => Settled(false)] {
		Racing := { Stop: Stopper }
		_MagicKeyEditorInputHook := Racing
		AssertTrue(_MagicKeyEditorStopOwned(Racing, true) == false, "its key belongs to the other path")
		_MagicKeyEditorInputHook := Racing
		AssertTrue(_MagicKeyEditorStopOwned(Racing) == true)
	}
	_MagicKeyEditorInputHook := Hook
	AssertTrue(_MagicKeyEditorClose(Hook, 0, "event") == false, "a stopped capture lets its window close")
}
Test("magic key editor: only its own capture is stopped (editor-setting-commits)",
	(*) => _EDSC_Capture("", true, _EDSC_CaptureStop))

_EDSC_CaptureReopened(World) {
	global _MagicKeyEditorInputHook, _MagicKeyEditorStopDebt, _MagicKeyEditorGui
	Stops := 0
	Hook := { Stop: (*) => (Stops += 1, Map()["hook"]) }
	_EDSC_Capture(Hook, false, () => (
		MagicKeyEditor(),
		AssertEqual(0, World.Presented.Length, "an editor without its window yet has nothing to present"),
		_MagicKeyEditorGui := { Hwnd: 777 },
		MagicKeyEditor("menu"),
		AssertEqual("777", ArrayJoin(World.Presented, ","), "the open editor comes back in front"),
		AssertEqual(0, Stops, "and keeps its capture")))
	_EDSC_Capture(Hook, true, () => (
		MagicKeyEditor(),
		AssertEqual(1, Stops, "a capture left from a failed stop is stopped first"),
		AssertTrue(_MagicKeyEditorInputHook == Hook && _MagicKeyEditorStopDebt)))
	AssertEqual(0, World.Shown.Length, "no second editor opens")
}
Test("magic key editor: asked again, the open one comes back (editor-setting-commits)",
	(*) => _EDSC_HiddenWindows(_EDSC_CaptureReopened))
