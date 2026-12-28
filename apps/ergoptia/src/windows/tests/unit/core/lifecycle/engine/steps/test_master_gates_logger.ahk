; tests/unit/core/lifecycle/engine/steps/test_master_gates_logger.ahk

; ==============================================================================
; MODULE: Master Gates Logger Tests
; DESCRIPTION:
; The debug logger of the gates is optional: only a value with a Call method is
; one.
; ==============================================================================

#Requires AutoHotkey v2.0

_MGLG_OnlyACallableIsALogger() {
	; It answers any method name through __Call, so it would take the line while
	; declaring no Call method of its own.
	Heard := []
	Proxy := {}
	Proxy.DefineProp("__Call", { Call: (Self, Name, Args) => Heard.Push(Name) })
	ApplyMasterGatesToFeatures(Map(), Map(), (*) => true, Proxy)
	AssertEqual(0, Heard.Length, "a value without a Call method is not called")

	Lines := []
	ApplyMasterGatesToFeatures(Map(), Map(), (*) => true, (Args*) => Lines.Push(Args[1]))
	AssertEqual(1, Lines.Length, "control: a callable logger gets its line")
}
Test("master gates: a logger without a Call method is left alone (gates-logger)", _MGLG_OnlyACallableIsALogger)
