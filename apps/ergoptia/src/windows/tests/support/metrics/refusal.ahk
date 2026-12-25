; tests/support/metrics/refusal.ahk

; ==============================================================================
; MODULE: Refusal Assertion
; DESCRIPTION:
; Asserts that a call is refused with an error of the expected type that says why:
; an error without a word leaves the log with nothing to read.
; ==============================================================================

#Requires AutoHotkey v2.0

; @param Kind {String} The exact type of the error.
; @param Word {String} What its message must name.
; @param Body {Func} The call.
AssertRefused(Kind, Word, Body) {
	Refusal := ""
	try Body.Call()
	catch Any as Err
		Refusal := Err
	AssertEqual(Kind, Type(Refusal), "refusal naming " . Word)
	AssertContains(Refusal.Message, Word)
}
