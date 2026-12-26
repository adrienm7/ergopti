; tests/unit/hotstrings/ui/test_editor_shortcut_desktop.ahk

; ==============================================================================
; MODULE: Desktop Side Of The Hotstring Editor Shortcut Tests
; DESCRIPTION:
; What the shortcut asks of the real desktop: which window is in front, whether
; Ctrl+C takes a text there, and what the focused field holds. A copy marked as
; one of no selection is refused, an answer about another field is dropped, and
; each wait has its limit.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ The ports =======
; ============================
; ============================

_HESD_DefaultPorts() {
	Ports := HotstringEditorShortcut.DefaultPorts()
	for Name, Fn in Map("in_editor", _HSES_InEditor, "may_copy", _HSES_MayCopy, "field", _HSES_AskField, "capture", GetSelectionAsync,
			"arm", _HsTplArmOnce, "typed", TypedWord_Find, "is_open", _HSES_IsOpen, "open", HsEdWeb_OpenWithIntent)
		AssertTrue(Ports[Name] == Fn, Name)
	_HUI_With([[SFD_IsSecureField, () => "asked"]], () => AssertEqual("asked", Ports["secure"].Call()))
	; Without ports, the shortcut asks the real ones.
	Toggles := []
	_HUI_With([[_HSES_InEditor, () => true]], () => HotstringEditorShortcut_Run(() => Toggles.Push(1)))
	AssertEqual(1, Toggles.Length, "from the editor itself it closes the editor")
}
Test("editor shortcut desktop: it asks the driver's own readers (editor-shortcut-desktop)", _HESD_DefaultPorts)

_HESD_Window() {
	global _HsEdWeb_Gui
	Saved := IsSet(_HsEdWeb_Gui) ? _HsEdWeb_Gui : 0
	Window := Gui()
	Front := 0
	try _HUI_With([[WIGetForegroundHwnd, () => Front]], Body)
	finally {
		_HsEdWeb_Gui := Saved
		Window.Destroy()
	}
	Body() {
		global _HsEdWeb_Gui
		_HsEdWeb_Gui := 0
		AssertTrue(_HSES_IsOpen() == false, "no editor")
		AssertTrue(_HSES_InEditor() == false)
		_HsEdWeb_Gui := Window
		AssertTrue(_HSES_IsOpen() == true, "an editor behind another window is open")
		AssertTrue(_HSES_InEditor() == false)
		Front := Window.Hwnd
		AssertTrue(_HSES_InEditor() == true, "the editor in front")
	}
}
Test("editor shortcut desktop: the editor in front is told from one behind (editor-shortcut-desktop)", _HESD_Window)

_HESD_MayCopy() {
	global _Stub_OutputHostTitle
	Saved := _Stub_OutputHostTitle
	InBox := [[ControlGetFocus, (*) => 5], [ControlGetClassNN, (*) => "Edit1"]]
	InList := [[ControlGetFocus, (*) => 5], [ControlGetClassNN, (*) => "DirectUIHWND2"]]
	Ask(Exe, Desktop) => _HUI_With(Desktop, () => _Stub_WithOutputHost(Exe, _HSES_MayCopy))
	Terminal := ""
	for Name, Known in HSE_TERMINAL_INPUT_EXES
		Terminal := Name
	try {
		AssertTrue(Terminal != "" && Ask("notepad.exe", InList) == true, "an ordinary window")
		AssertTrue(Ask("", InBox) == false, "a window nobody can name")
		AssertTrue(Ask(Terminal, InBox) == false, "Ctrl+C stops a program there")
		AssertTrue(Ask("Explorer.EXE", InList) == false, "Ctrl+C takes the files there")
		AssertTrue(Ask("Explorer.EXE", InBox) == true, "the address bar holds a text")
		_Stub_OutputHostTitle := "Codebuff"
		AssertTrue(Ask("code.exe", InBox) == false, "a terminal inside an editor")
	} finally _Stub_OutputHostTitle := Saved
}
Test("editor shortcut desktop: a terminal and a file list are never copied from (editor-shortcut-desktop)", _HESD_MayCopy)

_HESD_TextBox() {
	Asked := []
	Ask(ClassName) => _HUI_With([[ControlGetFocus, (Window) => (Asked.Push(Window), 9)],
		[ControlGetClassNN, (Control) => (Asked.Push(Control), ClassName)]], _HSES_InTextBox)
	for ClassName, Expected in Map("Edit1", true, "RichEdit20W1", true, "edit3", true, "Button1", false, "MyEdit1", false, "", false)
		AssertTrue(Ask(ClassName) == Expected, "the focus is in " . ClassName)
	AssertEqual("A", Asked[1], "the window in front")
	AssertEqual(9, Asked[2])
	Fails(*) {
		throw TargetError("no focus")
	}
	AssertTrue(_HUI_With([[ControlGetFocus, Fails]], _HSES_InTextBox) == false, "no focused control")
}
Test("editor shortcut desktop: a text box is known by its class (editor-shortcut-desktop)", _HESD_TextBox)

_HESD_Selection() {
	for Marked in [1, 0] {
		Asked := [], Answer := Marked
		Result := _HUI_With([[CB_FormatContains, (Name, Needle) => (Asked.Push(Name, Needle), Answer)]], _HSES_IsSelectionCopy)
		AssertTrue(Result == !Marked, "a whole line copied without a selection is refused")
		AssertEqual('Chromium Web Custom MIME Data Format|"isFromEmptySelection":true', _HUI_Join(Asked))
	}
}
Test("editor shortcut desktop: a line copied without a selection is told apart (editor-shortcut-desktop)", _HESD_Selection)

; The copy is asked whether it is one of a selection before its text is taken.
_HESD_WholeLine() {
	for Marked in [1, 0] {
		Opened := [], Answer := Marked
		Capture(OnReady, Options) => (Options["is_selection"].Call() ? OnReady.Call("a line") : Options["on_empty"].Call(), true)
		_HUI_With([[CB_FormatContains, (Name, Needle) => Answer]], () => HotstringEditorShortcut_Run(0, Map("in_editor", () => false,
			"may_copy", () => true, "secure", () => false, "field", (*) => false, "typed", () => "", "is_open", () => false,
			"arm", (*) => 0, "capture", Capture, "open", (IntentJs) => Opened.Push(JsonParse(IntentJs)))))
		AssertEqual(Marked ? "none|" : "selection|a line", Opened[1]["source"] . "|" . Opened[1]["output"])
	}
}
Test("editor shortcut desktop: the line of an editor without a selection is not proposed (editor-shortcut-desktop)", _HESD_WholeLine)





; ============================
; ============================
; ======= 2/ The field =======
; ============================
; ============================

_HESD_Field() {
	Focus := { Window: 11, Control: 22, Input: 33 }
	Request := 0, Heard := []
	Ask(Context, OnTerminal, Limit, DeadlineMs) {
		Request := { Context: Context, OnTerminal: OnTerminal, Limit: Limit, DeadlineMs: DeadlineMs }
		return "asked"
	}
	Reply(Status, Text := "caret`n0`n0`n3`nabcd", Control := 22) {
		Request.OnTerminal.Call(Status, Request.Context, Map("Hwnd", 11, "Control", Control, "Text", Text))
		return Heard.Pop()
	}
	Body() {
		AssertEqual("asked", _HSES_AskField((Field) => Heard.Push(Field), 150), "the worker says whether it was asked")
		Context := Request.Context
		AssertEqual(4, Context.Count)
		AssertEqual("11|22|33|", _HUI_Join([Context["Hwnd"], Context["Control"], Context["InputEpoch"], Context["ProcName"]]))
		AssertEqual(TimingsGet("hotstrings", "editor_caret_context_chars"), Request.Limit)
		AssertEqual(150, Request.DeadlineMs)
		Field := Reply("ok")
		AssertTrue(Field["selected"] == false)
		AssertEqual("abc|d", Field["before"] . "|" . Field["after"])
		AssertTrue(Reply("ok", "selected")["selected"] == true)
		AssertEqual(0, Reply("timeout"), "no answer in time")
		AssertEqual(0, Reply("ok", , 23), "the answer of another field")
		for Name in ["Window", "Control", "Input"] {
			Focus.%Name% += 1
			AssertEqual(0, Reply("ok"), "the user moved on: " . Name)
			Focus.%Name% -= 1
		}
		AssertTrue(Reply("ok") is Map)
	}
	_HUI_With([[WIGetForegroundHwnd, () => Focus.Window], [WIGetFocusedControlToken, () => Focus.Control],
		[KS_GetPhysicalInputGeneration, () => Focus.Input], [UIASW_RequestCaretText, Ask]], Body)
}
Test("editor shortcut desktop: only the field that was asked answers (editor-shortcut-desktop)", _HESD_Field)





; ============================
; ============================
; ======= 3/ The waits =======
; ============================
; ============================

_HESD_Waits() {
	Poll := TimingsGet("hotstrings", "template_prefetch_poll_ms"), Limit := TimingsGet("hotstrings", "editor_selection_timeout_ms")
	Waits := _HSEST_Press({ Text: "x", Secure: 1000 }).Waits
	AssertEqual(Ceil(Limit / Poll), Waits.Length, "a password field is waited for up to the limit")
	for Ms in Waits
		AssertEqual(Poll, Ms)
	AssertEqual(_HUI_Join([Poll, Poll, 2 * Limit]), _HUI_Join(_HSEST_Press({ Text: 0, Secure: 2 }).Waits),
		"then the copy, given twice its own time")
	AssertEqual(0, _HSEST_Press({ Text: "x", Started: false }).Waits.Length, "a copy that did not start is not waited for")
}
Test("editor shortcut desktop: each wait has its limit (editor-shortcut-desktop)", _HESD_Waits)

; The log says where the text came from, never the text.
_HESD_Log() {
	Around := Map("selected", false, "before", "fo", "after", "x", "cut_before", false, "cut_after", false)
	Long := Format("{:0" . (TimingsGet("hotstrings", "editor_selection_max_chars") + 1) . "}", 1)
	for Row in [[{ Text: "secret" }, "selection|copied"], [{ Text: "" }, "none|nothing copied"], [{ Text: 0 }, "none|no answer"],
			[{ Text: "secret", Started: false }, "none|unavailable"], [{ Text: "secret", MayCopy: false }, "none|not read"],
			[{ Text: "secret", Secure: 1000 }, "none|withheld"], [{ Text: "secret", Field: Around }, "word|caret"],
			[{ Text: "", Typed: "secret" }, "typed|nothing copied"], [{ Text: Long }, "too_long|copied"]] {
		Logged := []
		_HUI_With([[LoggerDebug, (Tag, Message, Args*) => Logged.Push(_HUI_Join(Args))]], _HSEST_Press.Bind(Row[1]))
		AssertEqual(1, Logged.Length, Row[2])
		AssertEqual(Row[2], Logged[1])
	}
}
Test("editor shortcut desktop: the log names the source, not the text (editor-shortcut-desktop)", _HESD_Log)
