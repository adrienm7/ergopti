; tests/fixtures/core/stand_ins/references.ahk

; ==============================================================================
; MODULE: References Given To Windows
; DESCRIPTION:
; What the built-in DllCall asks of a reference, for the stand-ins that take its
; place. Without it a stand-in writes through a reference the real one refuses, and
; a variable that lost its first value goes unnoticed.
; ==============================================================================

#Requires AutoHotkey v2.0

; Raises, as DllCall does, when « Type* » or « TypeP » comes with a variable that holds no value.
; @param Parts {Array} What follows the function's name: types and values by turns.
DllCallRefuseUnsetReferences(Parts) {
	loop Parts.Length // 2
		if Parts[2 * A_Index - 1] ~= "i)[*P]$" && Parts[2 * A_Index] is VarRef && !IsSetRef(Parts[2 * A_Index])
			throw UnsetError("This variable, given by reference to DllCall, has not been assigned a value.", -2)
}
