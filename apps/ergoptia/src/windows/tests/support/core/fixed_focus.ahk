; tests/support/core/fixed_focus.ahk

; ==============================================================================
; MODULE: Fixed Focus
; DESCRIPTION:
; A typed word belongs to the field it is typed in. The desktop of a run may move
; its focus at any moment, or have none: the word was then forgotten in the middle
; of a case that is not about the focus. A case that needs its own window in front
; asks for it until it is there: another one may take the front at any moment too.
; ==============================================================================

#Requires AutoHotkey v2.0

global TEST_FOCUSED_FIELD := 0x4E1D
global TEST_FOREGROUND_WINDOW := 0x4E1C

; How long the front is awaited before it is asked for again.
global TEST_FRONT_ASK_AGAIN_SECONDS := 0.25

; Brings a window of the test in front, and asks again while the desktop keeps it: one
; WinActivate insists for a fifth of a second only, and the case then waited in vain.
; @param {Integer} Hwnd
TestWindowInFront(Hwnd) {
	global TEST_NATIVE_SETTLE_TIMEOUT_MS, TEST_FRONT_ASK_AGAIN_SECONDS
	Asked := A_TickCount
	loop {
		WinActivate("ahk_id " . Hwnd)
		if WinWaitActive("ahk_id " . Hwnd, , TEST_FRONT_ASK_AGAIN_SECONDS)
			return
	} until A_TickCount - Asked >= TEST_NATIVE_SETTLE_TIMEOUT_MS
	Assert(false, "the test window never came in front of " . _TestFrontName())
}

; @returns {String} What the desktop has in front, for a case that explains itself.
_TestFrontName() {
	Hwnd := WinExist("A")
	return Hwnd ? WinGetProcessName(Hwnd) . " " . WinGetClass(Hwnd) . " « " . WinGetTitle(Hwnd) . " »" : "no window"
}

; @param {Func} Body Runs while one field of one window keeps the focus.
; @returns {Any} What Body returned.
TestWithFixedFocus(Body) {
	Assert(!WIGetFocusedControlToken.HasOwnProp("Call"), "another case still holds the focus")
	Assert(!WIGetForegroundHwnd.HasOwnProp("Call"), "another case still holds the foreground")
	WIGetFocusedControlToken.DefineProp("Call", { Call: (*) => TEST_FOCUSED_FIELD })
	WIGetForegroundHwnd.DefineProp("Call", { Call: (*) => TEST_FOREGROUND_WINDOW })
	try return Body.Call()
	finally {
		WIGetForegroundHwnd.DeleteProp("Call")
		WIGetFocusedControlToken.DeleteProp("Call")
	}
}
