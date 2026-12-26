; tests/unit/layouts/test_keyboard_layout_load_behaviour.ahk

; ==============================================================================
; MODULE: Keyboard Layout Request Behavior
; DESCRIPTION:
; The layout change request goes to the active window with no flag, and the
; system layout status reads System32
; and the registry when no port replaces them.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Change request =======
; =================================
; =================================

_KLLB_Record(Seen, WParam, LParam, Msg, Hwnd) {
	Seen.Push(Map("w", WParam, "l", LParam, "hwnd", Hwnd))
	return 0
}

_KLLB_Request() {
	static WM_INPUTLANGCHANGEREQUEST := 0x50
	Seen := []
	Record := _KLLB_Record.Bind(Seen)
	Front := Gui(), Other := Gui()
	OnMessage(WM_INPUTLANGCHANGEREQUEST, Record)
	try {
		Other.Show("w100 h50 NA")
		Front.Show("w120 h60")
		WinActivate("ahk_id " . Front.Hwnd)
		AssertTrue(WinWaitActive("ahk_id " . Front.Hwnd, , TEST_NATIVE_SETTLE_TIMEOUT_MS // 1000) != 0,
			"the test window takes the foreground")
		; The last found window is another one: the request must name the active one.
		AssertTrue(WinExist("ahk_id " . Other.Hwnd) != 0)
		_KLS_PostRequest(0x040C040C)
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while !Seen.Length && A_TickCount < Deadline
			Sleep(10)
		AssertEqual(1, Seen.Length, "one request")
		AssertEqual(Front.Hwnd, Seen[1]["hwnd"], "to the active window")
		AssertEqual(0, Seen[1]["w"], "with no flag")
		AssertEqual(0x040C040C, Seen[1]["l"])
	} finally {
		OnMessage(WM_INPUTLANGCHANGEREQUEST, Record, 0)
		Front.Destroy()
		Other.Destroy()
	}
}
Test("keyboard layout request: the active window receives the layout handle", _KLLB_Request)





; ==========================================
; ==========================================
; ======= 2/ System layout, unported =======
; ==========================================
; ==========================================

_KLLB_LiveStatus() {
	Spec := Map("dll_name", "kbdnone1")
	Status := SystemLayout_Status(Spec)
	AssertEqual("not_installed", Status["status"], "a DLL nothing registers is not installed")
	AssertEqual("", Status["klid"])
}
Test("system layout status: the live registry is read without ports", _KLLB_LiveStatus)

_KLLB_System32() {
	Asked := []
	SystemLayout_Status(Map("dll_name", "kbdergop"), Map("klid", (Dll) => "A000040C",
		"exists", (Path) => (Asked.Push(Path), true)))
	AssertEqual(A_WinDir . "\System32\kbdergop.dll", Asked[1], "the 64-bit process reads System32 itself")
}
Test("system layout status: the DLL is looked up in System32", _KLLB_System32)
