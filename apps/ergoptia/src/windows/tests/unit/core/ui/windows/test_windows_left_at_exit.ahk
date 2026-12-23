; tests/unit/core/ui/windows/test_windows_left_at_exit.ahk

; ==============================================================================
; MODULE: Windows Left At Exit Tests
; DESCRIPTION:
; An exit that met a WebView2 window still opening crashed (hosted Windows,
; 2026-12-23): AutoHotkey destroys the windows left after the script's own objects,
; and WebView2 answers the loss of its window through them. These tests pin that the
; windows go while the script still hears them; try-ahk-exit-while-opening.cjs ends the
; real driver on Windows, and test_onexit_terminal_order.ahk holds the place in the exit.
; ==============================================================================

#Requires AutoHotkey v2.0

_WLE_EveryKindGoes() {
	Shown := Gui_Create("", "exit-window-left shown")
	Hidden := Gui_Create("", "exit-window-left hidden")
	Owned := Gui_Create("+Owner" . Shown.Hwnd, "exit-window-left owned")
	Shown.Show("NA x-4000 y-4000 w50 h50")
	Handles := [Shown.Hwnd, Hidden.Hwnd, Owned.Hwnd]
	try {
		Own := Map()
		for Hwnd in _Gui_ListOwn()
			Own[Hwnd] := true
		for Hwnd in Handles
			AssertTrue(Own.Has(Hwnd), "the exit sees every window, hidden or not")
		Heard := []
		Watch := (Param, Data, Message, Hwnd) => Heard.Push(Hwnd)
		OnMessage(0x2, Watch)
		try AssertTrue(Gui_DestroyAll(() => Handles) >= 2)
		finally OnMessage(0x2, Watch, 0)
		for Hwnd in Handles
			AssertFalse(DllCall("User32\IsWindow", "Ptr", Hwnd, "Int"), "none is left to AutoHotkey")
		AssertEqual(Handles.Length, Heard.Length, "and the script hears each of them go (WM_DESTROY)")
	} finally {
		for Window in [Owned, Hidden, Shown]
			try Window.Destroy()
	}
	AssertEqual(0, Gui_DestroyAll(() => Handles), "a window already gone is no error")
}
Test("exit: every window left is destroyed while the script hears it (exit-window-left)", _WLE_EveryKindGoes)
