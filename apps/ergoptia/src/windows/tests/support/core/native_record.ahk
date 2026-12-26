; tests/support/core/native_record.ahk

; ==============================================================================
; MODULE: Native Call Record
; DESCRIPTION:
; Writes down what a function asks Windows for, and answers in its place. A wrong
; type or number there works on one machine and fails on another, so a test reads
; the whole request.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\native_calls.ahk

; Runs Fn while the named functions are answered by the test.
; @param Answers {Map} "Library\Function" to the value it returns, or to a
;   function called with the request's own arguments.
; @param Fn {Func}
; @returns {Array} One text per call: the function, then each type and value,
;   a reference as &, a buffer as its size in brackets. Its Result is what Fn returned.
NativeRecord_Of(Answers, Fn) {
	Calls := [], Doubles := []
	for Target, Answer in Answers
		Doubles.Push([Target, _NativeRecord_Answer(Calls, Target, Answer)])
	Calls.Result := NativeCalls_With(Doubles, Fn)
	return Calls
}

_NativeRecord_Answer(Calls, Target, Answer) {
	Name := RegExReplace(Target, "^.*\\")
	Record(Args*) {
		Text := Name
		for Value in Args
			Text .= " " . (Value is VarRef ? "&" : Value is Buffer ? "[" . Value.Size . "]" : Value)
		Calls.Push(Text)
		return HasMethod(Answer, "Call") ? Answer(Args*) : Answer
	}
	return Record
}
