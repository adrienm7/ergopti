; tests/support/updater/function_double.ahk

; ==============================================================================
; MODULE: Function Doubles For The Updater
; DESCRIPTION:
; Replaces functions, built-in ones included, while a test runs: what they would
; do to the machine is recorded instead, and each one is put back afterwards.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\scripted_request.ahk

; Runs Fn while each function of Pairs answers with its replacement.
; @param Pairs {Array} A function, its replacement, the next function, and so on.
; @param Fn {Func}
; @returns {Any} What Fn returned.
UpdaterDouble_During(Pairs, Fn) {
	Doubles := []
	loop Pairs.Length // 2
		Doubles.Push([Pairs[A_Index * 2 - 1], Pairs[A_Index * 2]])
	return UpdaterDoubles_With(Doubles, Fn)
}
