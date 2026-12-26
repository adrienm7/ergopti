; tests/support/core/fixed_focus.ahk

; ==============================================================================
; MODULE: Fixed Focus
; DESCRIPTION:
; A typed word belongs to the field it is typed in. The desktop of a run may move
; its focus at any moment, or have none: the word was then forgotten in the middle
; of a case that is not about the focus.
; ==============================================================================

#Requires AutoHotkey v2.0

global TEST_FOCUSED_FIELD := 0x4E1D
global TEST_FOREGROUND_WINDOW := 0x4E1C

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
