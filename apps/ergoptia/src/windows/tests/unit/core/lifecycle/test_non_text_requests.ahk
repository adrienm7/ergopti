; tests/unit/core/lifecycle/test_non_text_requests.ahk

; ==============================================================================
; MODULE: Refused Lifecycle Inputs
; DESCRIPTION:
; The driver control readers and the terminal hand-off answer an input they cannot
; use with their refusal, never with a runtime error.
; ==============================================================================

#Requires AutoHotkey v2.0


_LcNt_NoTextIsRefused() {
	global _SharedDir
	Spec := DriverControl_LoadSpec(_SharedDir . "\diagnostics\data\control\driver_control.json")
	Token := DriverControl_RandomHex(Spec["token_hex_length"])
	Text := Map(), Kind := "stale", Reason := "", Echoed := "stale"
	AssertEqual("", DriverControl_Completion(Spec, Text, 1))
	AssertEqual("", DriverControl_Resolve(Spec, Text, 1, 0, &Kind))
	AssertEqual("", Kind)
	AssertEqual("", DriverControl_ParseRequest(Spec, Text, Token, &Reason, &Echoed))
	AssertEqual("malformed", Reason)
}
Test("driver control: a request that is no text is refused, never raised", _LcNt_NoTextIsRefused)

_LcNt_RefusedPreparation() {
	Launched := []
	AssertEqual(false, ReloadTerminalInvoke("no bundle", 0, (*) => Launched.Push(1), _RTP_NewPort()))
	AssertEqual(0, Launched.Length, "nothing is launched without a hand-off record")
}
Test("terminal hand-off: a refused preparation answers false and launches nothing", _LcNt_RefusedPreparation)
