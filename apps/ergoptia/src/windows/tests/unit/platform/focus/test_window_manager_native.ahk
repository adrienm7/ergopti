; tests/unit/platform/focus/test_window_manager_native.ahk

; ==============================================================================
; MODULE: WindowManager Native Calls
; DESCRIPTION:
; What the window manager answers on real windows: title and focus lookups by
; handle or spec, child fitting, close requests and the foreground boundary.
; ==============================================================================

#Requires AutoHotkey v2.0

_WMN_Lookups() {
	Check(Window) {
		AssertEqual("wmn-fixture", WMGetTitle(Window.Hwnd), "a handle is looked up by id")
		AssertEqual("wmn-fixture", WMGetTitle("wmn-fixture"), "a title spec is passed as it is")
		Focused := WMGetFocused()
		AssertEqual(Window.Hwnd, Focused["hwnd"])
		AssertEqual("wmn-fixture", Focused["title"])
		AssertEqual(ProcessGetName(DllCall("GetCurrentProcessId", "UInt")), Focused["process"])
		AssertTrue(_WMForegroundNative.BringWindowToTop(Window.Hwnd))
		AssertTrue(WMHandleVisible(Window.Hwnd))
		Window.Hide()
		AssertFalse(WMHandleVisible(Window.Hwnd))
	}
	_WIN_WithWindow("wmn-fixture", Check)
}
Test("window manager: titles, focus and visibility are read natively (window-manager-native)", _WMN_Lookups)

_WMN_FitAndClose() {
	Closed := []
	Window := Gui("+Resize", "wmn-fit")
	try {
		Child := Window.AddText("x5 y5 w20 h20", "child")
		Window.Show("NA w240 h100")
		AssertTrue(WMFitChildToParentClient(Child.Hwnd), "a child is moved over its parent")
		ControlGetPos(&X, &Y, &W, &H, Child)
		WinGetClientPos(, , &ClientW, &ClientH, "ahk_id " . Window.Hwnd)
		AssertEqual(ClientW, W)
		AssertEqual(ClientH, H)
		AssertFalse(WMFitChildToParentClient(Window.Hwnd), "a top-level window has no parent to fill")
		Window.OnEvent("Close", (*) => Closed.Push(1))
		AssertTrue(WMRequestClose(Window.Hwnd), "an own window is asked to close")
		Started := A_TickCount
		while !Closed.Length && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(10) ; host-bound: the posted WM_CLOSE is delivered by the message loop
		AssertEqual(1, Closed.Length, "through its own Close handler")
	} finally {
		Window.Destroy()
	}
}
Test("window manager: a child fills its parent and an own window is asked to close (window-manager-native)",
	_WMN_FitAndClose)
