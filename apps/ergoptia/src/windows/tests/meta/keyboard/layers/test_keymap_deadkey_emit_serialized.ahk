; tests/meta/keyboard/layers/test_keymap_deadkey_emit_serialized.ahk

; ==============================================================================
; MODULE: No dead key is registered around its dispatcher
; DESCRIPTION:
; The dead keys (SC01B, SC02B) carry the same callback on two layers. On the base
; layer it was once handed to Hotkey() as a bare lambda, so nothing serialized
; its emit and a neighboring key could transpose with it. What the dispatcher
; does is run by the tests of the dead keys; what is read here is that no
; registration goes around it.
; ==============================================================================

#Requires AutoHotkey v2.0

_DKE_NoInlineEmitLambdaIsRegistered() {
	Src := _DriverDirsConcat("layouts/engine", "hotstrings/engine/expander", "ai/engine")
	Assert(InStr(Src, "_DeadKeyDispatch") > 0, "the keymap source must register the dead-key dispatcher")
	Assert(!InStr(Src, "(*) => (InDeadKeySequence ? SendNewResult"),
		"a dead key must go through its dispatcher, never a bare lambda that nothing serializes")
}
Test("meta keymap: no dead-key emit is registered as a bare lambda", _DKE_NoInlineEmitLambdaIsRegistered)
