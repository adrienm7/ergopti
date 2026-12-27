; tests/unit/layouts/test_layout_install_views_behaviour.ahk

; ==============================================================================
; MODULE: Layout Install Views And Defaults Behavior
; DESCRIPTION:
; The uninstall entries are read in the 64-bit registry view whatever view the
; caller uses, the switch request follows the active window, and a few details
; of the check window and the composer reports.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/fixtures/core/native_owned_button.ahk





; ==================================
; ==================================
; ======= 1/ Install adapter =======
; ==================================
; ==================================

_LIVB_View() {
	Name := "LayoutInstallViewTest_" . A_TickCount . "_" . Random(1000, 9999)
	Key := "HKLM\SOFTWARE\" . Name
	Previous := A_RegView
	try {
		SetRegView(64)
		RegWrite("present", "REG_SZ", Key, "value")
		RegWrite("1", "REG_SZ", Key . "\child", "x")
		SetRegView(32)
		AssertEqual("present", LayoutInstallRegRead64(Key, "value"), "the 64-bit view is read")
		AssertEqual("child", LayoutInstallRegSubkeys64(Key)[1])
		AssertEqual(32, A_RegView, "and the caller's view comes back")
	} finally {
		SetRegView(64)
		try RegDeleteKey(Key)
		SetRegView(Previous)
	}
}
Test("layout install views: an entry is read in the 64-bit view", _LIVB_View)

_LIVB_Record(Seen, WParam, LParam, Msg, Hwnd) {
	Seen.Push(Hwnd)
	return 0
}

_LIVB_Active() {
	static WM_INPUTLANGCHANGEREQUEST := 0x50
	Seen := []
	Record := _LIVB_Record.Bind(Seen)
	Front := Gui(), Other := Gui()
	OnMessage(WM_INPUTLANGCHANGEREQUEST, Record)
	try {
		Other.Show("w100 h50 NA")
		Front.Show("w120 h60")
		WinActivate("ahk_id " . Front.Hwnd)
		AssertTrue(WinWaitActive("ahk_id " . Front.Hwnd, , TEST_NATIVE_SETTLE_TIMEOUT_MS // 1000) != 0,
			"the test window takes the foreground")
		AssertTrue(WinExist("ahk_id " . Other.Hwnd) != 0, "the last found window is another one")
		AssertEqual(true, LayoutInstallActivate("00000409"))
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while !Seen.Length && A_TickCount < Deadline
			Sleep(10)
		AssertEqual(1, Seen.Length)
		AssertEqual(Front.Hwnd, Seen[1], "the active window is asked")
	} finally {
		OnMessage(WM_INPUTLANGCHANGEREQUEST, Record, 0)
		Front.Destroy()
		Other.Destroy()
	}
}
Test("layout install views: the switch request follows the active window", _LIVB_Active)





; =====================================
; =====================================
; ======= 2/ Check and composer =======
; =====================================
; =====================================

_LIVB_UnknownState() {
	Report := ComposerCheck_NewReport()
	Raised := 0
	try ComposerCheck_Step(Report, "a", "done")
	catch as Err
		Raised := Err
	AssertContains(Raised.What, "ComposerCheck_Step", "the refusal is attributed to the recording step")
}
Test("layout install views: an unknown step state is attributed to the step", _LIVB_UnknownState)

_LIVB_DefaultTitle() {
	global _NotifierDisplaySink
	SavedSink := _NotifierDisplaySink, SavedClip := A_Clipboard
	Titles := []
	_NotifierDisplaySink := (Message, Title, Flag) => (Titles.Push(Title), 1)
	Hwnd := 0
	try {
		_ComposerCheck_ShowWindow("default titled report", "body")
		Hwnd := WinWait(WindowTitle("default titled report") . " ahk_class AutoHotkeyGUI", ,
			TEST_NATIVE_SETTLE_TIMEOUT_MS // 1000)
		ControlGetPos(, , &Width, , "Static1", "ahk_id " . Hwnd)
		AssertTrue(Abs(Width - 560 * A_ScreenDPI // 96) <= 2, "the caption is as wide as the box")
		_TestClickOwnedNativeButton(GuiFromHwnd(Hwnd), ControlGetHwnd("Button1", "ahk_id " . Hwnd))
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while !Titles.Length && A_TickCount < Deadline
			Sleep(10)
		AssertEqual(1, Titles.Length)
		AssertEqual(t("menu.debug.composer_check"), Titles[1], "the check's own title is the default")
	} finally {
		if Hwnd && WinExist("ahk_id " . Hwnd)
			WinKill("ahk_id " . Hwnd)
		_NotifierDisplaySink := SavedSink
		A_Clipboard := SavedClip
	}
}
Test("layout install views: the report window defaults to the check's title", _LIVB_DefaultTitle)

_LIVB_SourceDefaults() {
	Pushed := Map()
	Deps := Map("push", (Name, Payload) => (Pushed[Name] := Payload), "local_dir", _LAB_TempDir(),
		"registry", Map("layouts", []))
	try {
		_LayoutComposer_ReportSource(Deps, "composer_source", true)
		AssertEqual("", Pushed["composerResult"]["code"], "no code unless one is given")
		AssertEqual("", Pushed["composerResult"]["detail"], "nor a detail")
	} finally DirDelete(Deps["local_dir"], true)
}
Test("layout install views: a source report defaults to no code and no detail", _LIVB_SourceDefaults)
