; tests/unit/layouts/test_layout_install_native_behaviour.ahk

; ==============================================================================
; MODULE: Layout Install Native Calls Behaviour
; DESCRIPTION:
; The elevated launch reports the exit code of the process it started, and the
; activation of an installed layout asks the foreground window to switch to it.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Elevated launch =======
; ==================================
; ==================================

Test("layout install elevation: the exit code of the launched process is returned", _LIN_Elevate)

_LIN_Elevate() {
	Command := Map("executable", A_ComSpec, "arguments", "/c exit 7")
	AssertEqual(7, LayoutInstallElevate(Command))
}





; =============================
; =============================
; ======= 2/ Activation =======
; =============================
; =============================

_LIN_Record(Seen, WParam, LParam, Msg, Hwnd) {
	Seen.Push(Map("layout", LParam, "hwnd", Hwnd))
	return 0
}

_LIN_Activate() {
	static KLID := "00000409", WM_INPUTLANGCHANGEREQUEST := 0x50
	Seen := []
	Record := _LIN_Record.Bind(Seen)
	Window := Gui()
	OnMessage(WM_INPUTLANGCHANGEREQUEST, Record)
	try {
		Window.Show("w120 h60")
		WinActivate("ahk_id " . Window.Hwnd)
		AssertTrue(WinWaitActive("ahk_id " . Window.Hwnd, , TEST_NATIVE_SETTLE_TIMEOUT_MS // 1000) != 0,
			"the test window takes the foreground")
		AssertEqual(true, LayoutInstallActivate(KLID), "Windows loads its own US layout")
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while !Seen.Length && A_TickCount < Deadline
			Sleep(10)
		AssertEqual(1, Seen.Length, "the foreground window is asked to switch once")
		AssertEqual(Window.Hwnd, Seen[1]["hwnd"])
		AssertEqual(0x0409, Seen[1]["layout"] & 0xFFFF, "with the handle of the loaded layout")
	} finally {
		OnMessage(WM_INPUTLANGCHANGEREQUEST, Record, 0)
		Window.Destroy()
	}
}
Test("layout install activation: the foreground window is asked for the installed layout", _LIN_Activate)
