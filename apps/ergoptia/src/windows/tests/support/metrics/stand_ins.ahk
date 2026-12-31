; tests/support/metrics/stand_ins.ahk

; ==============================================================================
; MODULE: Function Stand-ins Fixture
; DESCRIPTION:
; Lets a test answer in place of functions its module calls, so a failure the
; host cannot be made to produce is met, and puts every one of them back.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs a body while other functions answer for some.
; @param Answers {Array} Function, answer pairs. An answer takes the function's
;   parameters; one with by-reference parameters is {call: (This, &Out) => ...}.
; @param Body {Func} Called without a parameter.
StandIns_Run(Answers, Body) {
	try {
		loop Answers.Length // 2
			_StandIns_Put(Answers[A_Index * 2 - 1], Answers[A_Index * 2])
		return Body()
	} finally {
		loop Answers.Length // 2
			if Answers[A_Index * 2 - 1].HasOwnProp("Call")
				Answers[A_Index * 2 - 1].DeleteProp("Call")
	}
}

_StandIns_Put(Function, Answer) {
	Function.DefineProp("Call", Answer is Func ? {call: (This, Args*) => Answer(Args*)} : Answer)
}
