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

; @param {Func} Body Runs while one field keeps the focus.
; @returns {Any} What Body returned.
TestWithFixedFocus(Body) {
	Assert(!WIGetFocusedControlToken.HasOwnProp("Call"), "another case still holds the focus")
	WIGetFocusedControlToken.DefineProp("Call", { Call: (*) => TEST_FOCUSED_FIELD })
	try return Body.Call()
	finally WIGetFocusedControlToken.DeleteProp("Call")
}
