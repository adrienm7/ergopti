; tests/support/core/critical_double.ahk

; ==============================================================================
; MODULE: Critical Double
; DESCRIPTION:
; Answers for Critical() while a function runs, in that function's thread only.
; Critical is one object for the whole program: a timer of another module that
; interrupts the function calls it too. Judged as if the function had called it,
; such a timer threw outside every test and ended the whole suite.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Fn, whose own calls of Critical reach Answer.
; @param Answer {Func} (Native, This, Asked) -> what Critical returns. Native.Call(This,
;   Asked) is the real one.
; @param Fn {Func} Called without arguments.
; @returns {Any} What Fn returned.
CriticalDouble_During(Answer, Fn) {
	Native := Func.Prototype.Call
	Reply(This, Asked) {
		if _CriticalDouble_IsInterruption(Error().Stack)
			return Native.Call(This, Asked)
		return Answer.Call(Native, This, Asked)
	}
	Critical.DefineProp("Call", {Call: Reply})
	try return Fn.Call()
	finally Critical.DeleteProp("Call")
}

; Whether a call stack belongs to a thread that interrupted the function: the line that
; names how its thread started (« > Timer ») comes before the function's own frame.
; @param Stack {String} An Error's Stack.
; @returns {Boolean}
_CriticalDouble_IsInterruption(Stack) {
	Started := InStr(Stack, "`n> ")
	Frame := InStr(Stack, "[CriticalDouble_During]")
	return Started > 0 && (Frame == 0 || Started < Frame)
}
