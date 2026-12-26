; tests/unit/layouts/test_keyboard_layout_switch_reports_behaviour.ahk

; ==============================================================================
; MODULE: Keyboard Layout Switch Reports Behaviour
; DESCRIPTION:
; What the layout switch says when it cannot do what was asked, and the native
; calls behind it: the installed layouts, loading one, and the change request
; the foreground window receives.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; The layout switch's own log lines written while Fn runs.
_KLSR_Lines(Fn) {
	Lines := []
	LoggerSetTestSink((Line) => InStr(Line, "[KeyboardLayoutSwitch]") ? Lines.Push(Line) : 0)
	try Fn()
	finally LoggerClearTestSink()
	return Lines
}

_KLSR_Raise(Message) {
	throw Error(Message)
}

_KLSR_Error(Fn) {
	try Fn()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return ""
}

_KLSR_Says(Lines, Part) {
	AssertEqual(1, Lines.Length, "one report about: " . Part)
	AssertContains(Lines[1], Part)
}





; ==========================
; ==========================
; ======= 2/ Reports =======
; ==========================
; ==========================

_KLSR_Reports() {
	global KLS_LAYOUTS_KEY
	Saved := KLS_LAYOUTS_KEY
	try {
		KLS_LAYOUTS_KEY := "HKCU\Software\LayoutSwitchReportsNone"
		Label := ""
		_KLSR_Says(_KLSR_Lines(() => Label := _KLS_RegistryLabel("0000040C")), "0000040C has no readable name")
		AssertEqual("0000040C", _KLS_RegistryLabel("0000040C"), "shown by its id instead")
	} finally KLS_LAYOUTS_KEY := Saved
	Unknown := (Id) => ""
	_KLSR_Says(_KLSR_Lines(() => KLS_Choices(() => [0xF0C0040C], Unknown, (Id) => Id)),
		"0xF0C0040C has no registry entry")
	_KLSR_Says(_KLSR_Lines(() => KLS_ActiveId(() => 0)), "could not be resolved")
	_KLSR_Says(_KLSR_Lines(() => KLS_OpenSettings((Uri) => _KLSR_Raise("refused " . Uri))),
		"could not be opened: refused ms-settings:regionlanguage")
	Installed := () => [0x040C040C]
	_KLSR_Says(_KLSR_Lines(() => KLS_Select("0000040C", Installed, (Hkl) => _KLSR_Raise("no window"))),
		"0000040C could not be requested: no window")
	_KLSR_Says(_KLSR_Lines(() => KLS_Select("00000407", Installed, (Hkl) => 0)), "00000407 is not installed")
}
Test("layout switch reports: each thing that cannot be done is logged once with its cause", _KLSR_Reports)

_KLSR_Arguments() {
	AssertEqual("TypeError: a keyboard layout handle is required", _KLSR_Error(() => KLS_LayoutId("040C040C")))
	AssertEqual("ValueError: a layout id is required", _KLSR_Error(() => KLS_Select("", () => [], (Hkl) => 0)))
	AssertEqual("ValueError: a layout id is required", _KLSR_Error(() => KLS_Load("")))
	AssertEqual("ValueError: a layout id is required", _KLSR_Error(() => KLS_Load(0x0409)))
}
Test("layout switch reports: a missing handle or id is refused by name", _KLSR_Arguments)





; =========================
; =========================
; ======= 3/ Native =======
; =========================
; =========================

_KLSR_Record(Seen, WParam, LParam, Msg, Hwnd) {
	Seen.Push(Map("layout", LParam, "hwnd", Hwnd))
	return 0
}

_KLSR_Native() {
	static KLID := "00000409", WM_INPUTLANGCHANGEREQUEST := 0x50
	Hkl := KLS_Load(KLID)
	AssertEqual(0x0409, Hkl & 0xFFFF, "the handle of the layout that was asked for")
	Choices := KLS_Choices()
	AssertTrue(Choices.Length > 0, "Windows lists the installed layouts")
	for Choice in Choices
		AssertTrue(RegExMatch(Choice["id"], "D)^[0-9A-F]{8}$") && Choice["label"] != "")
	Active := KLS_ActiveId()
	AssertTrue(RegExMatch(Active, "D)^[0-9A-F]{8}$") != 0)

	Seen := []
	Record := _KLSR_Record.Bind(Seen)
	Window := Gui()
	OnMessage(WM_INPUTLANGCHANGEREQUEST, Record)
	try {
		Window.Show("w120 h60")
		WinActivate("ahk_id " . Window.Hwnd)
		AssertTrue(WinWaitActive("ahk_id " . Window.Hwnd, , TEST_NATIVE_SETTLE_TIMEOUT_MS // 1000) != 0)
		AssertEqual(1, KLS_Select(KLS_ActiveId()), "an installed layout is requested")
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while !Seen.Length && A_TickCount < Deadline
			Sleep(10)
		AssertEqual(1, Seen.Length, "the foreground window receives the request")
		AssertEqual(Window.Hwnd, Seen[1]["hwnd"])
	} finally {
		OnMessage(WM_INPUTLANGCHANGEREQUEST, Record, 0)
		Window.Destroy()
	}
}
Test("layout switch reports: an installed layout is loaded, listed and requested natively", _KLSR_Native)
