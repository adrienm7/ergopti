; tests/unit/core/process/test_uia_worker_feed.ahk

; ==============================================================================
; MODULE: UIA Worker Feed Tests
; DESCRIPTION:
; What the caret feed asks of Windows, and what it sends for windows without a
; surface or a caret Windows leaves empty. A hook given back by a wrong name, or
; a place read where nobody wrote one, would last as long as the worker.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\core\native_calls.ahk
#Include %A_LineFile%\..\test_uia_probe_follow.ahk
#Include %A_LineFile%\..\test_uia_worker_place.ahk





; ============================
; ============================
; ======= 1/ The hooks =======
; ============================
; ============================

; What the feed's entry point was before any subscription.
global UWF_BOOT_CALLBACK := UIASWFollowState.callback

_UWF_Hooks() {
	Saved := UIASWFollowState.callback, Made := [], Hooked := [], Given := []
	Hook(Arguments*) => (Hooked.Push(Arguments[8]), 501)
	Subscribe(Timers) {
		UIASWFollowState.callback := UWF_BOOT_CALLBACK
		UIASW_WorkerHandleFollow(900, 3, 60000, 0, 0)
		AssertEqual(4242, Hooked[1], "a new worker makes the entry point Windows calls")
		; Fast: an event starts no thread of its own, so a burst of them costs little.
		AssertEqual("1 F 7", _UPF_Joined(Made))
		UIASWFollowState.process_hooks := [88, 89]
		UIASW_WorkerStopFollow()
		AssertEqual("Ptr 501|Ptr 88|Ptr 89", _UPF_Joined(Given), "each hook is given back as the handle it is")
	}
	Unhook(Arguments*) => (Given.Push(Arguments[1] . " " . Arguments[2]), 1)
	try
		NativeCalls_With([["User32\SetWinEventHook", Hook], ["User32\UnhookWinEvent", Unhook]], () => _UPF_With(Subscribe,
			[[CallbackCreate, (Fn, Options, Count) => (Made.Push((Fn == UIASW_WorkerOnWinEvent) . " " . Options . " " . Count), 4242)]]))
	finally
		UIASWFollowState.callback := Saved
}
Test("UIA worker feed: its entry point is made once, its hooks are given back", _UWF_Hooks)

_UWF_Unfocused(Timers) {
	Asked := 0
	NativeCalls_With([["User32\GetWindowThreadProcessId", (*) => (Asked += 1, 0)]],
		() => UpdaterDoubles_With([[WIGetFocusedControlToken, () => 0]], UIASW_WorkerScopeFollow))
	AssertEqual("0 0", Asked . " " . UIASWFollowState.process_id, "no control, no application to look for")
}
Test("UIA worker feed: without a focused control Windows is not asked", () => _UPF_With(_UWF_Unfocused))





; ============================
; ============================
; ======= 2/ The place =======
; ============================
; ============================

; The place pushed for this caret in a window of this size at 100,100.
; @returns {String} "x,y,right,bottom,source", or "" when the field has no caret.
_UWF_Place(Hwnd, Width, Height, Caret) {
	_UWP_Size(Hwnd, Width, Height)
	Asked := []
	Text := NativeCalls_With([["User32\GetForegroundWindow", (Arguments*) => (Asked.Push(_UPF_Joined(Arguments)), Hwnd)]],
		() => UpdaterDoubles_With([[WIGetFocusedControlToken, () => 22], [UIASW_WorkerGuiCaret, () => Caret]],
			() => UIASW_WorkerCaretPush(3)))
	AssertEqual("Ptr|Ptr", _UPF_Joined(Asked), "the window in front is read as a handle, before and after")
	Parts := StrSplit(Text, "`n", , 5)
	AssertEqual("3 " . Hwnd . " 22", Parts[2] . " " . Parts[3] . " " . Parts[4])
	return StrReplace(Parts[5], "`n", ",")
}

_UWF_Surface(Hwnd) {
	Caret := {X: 110, Y: 110, W: 0, H: 18}, Flat := {X: 110, Y: 100, W: 0, H: 1}
	AssertEqual("110,110,111,128,gui_caret", _UWF_Place(Hwnd, 50, 50, Caret))
	AssertEqual("110,110,111,128,gui_caret", _UWF_Place(Hwnd, 1, 50, Caret), "one pixel is a surface")
	AssertEqual("110,100,111,101,gui_caret", _UWF_Place(Hwnd, 50, 1, Flat))
	AssertEqual("", _UWF_Place(Hwnd, 0, 50, Caret), "a window without a width shows no caret")
	AssertEqual("", _UWF_Place(Hwnd, 50, 0, Flat), "nor does one without a height")
}
Test("UIA worker feed: a caret is shown in a window with a surface", () => _UPC_WithWindow(_UWF_Surface))

; Asks the system's caret while Windows only writes down how it is asked.
; @param Window {Integer} The caret's window, or 0 to write nothing at all.
; @returns {String} Each question, "offset" being where the corner lies.
_UWF_Asked(Window) {
	Asked := [], Block := 0
	Tell(Arguments*) {
		Block := Arguments[4].Ptr
		Asked.Push(Arguments[1] . " " . Arguments[2] . " " . Arguments[3] . " " . Arguments[5])
		if Window
			NumPut("Ptr", Window, Block, 8 + 5 * A_PtrSize)
		return 1
	}
	Convert(Arguments*) {
		Asked.Push(Arguments[1] . " " . Arguments[2] . " " . Arguments[3] . " " . Arguments[4] - Block . " " . Arguments[5])
		return 1
	}
	AssertEqual(0, NativeCalls_With([["User32\GetGUIThreadInfo", Tell], ["User32\ClientToScreen", Convert]], UIASW_WorkerGuiCaret))
	return _UPF_Joined(Asked)
}

_UWF_SystemCaret() {
	AssertEqual("UInt 0 Ptr Int", _UWF_Asked(0), "a caret Windows did not write is none")
	Corner := 8 + 6 * A_PtrSize
	AssertEqual("UInt 0 Ptr Int|Ptr 33 Ptr " . Corner . " Int|Ptr 33 Ptr " . Corner + 8 . " Int", _UWF_Asked(33),
		"both corners of the caret become places of the screen")
}
Test("UIA worker feed: the system's caret is asked of the thread in front", _UWF_SystemCaret)
