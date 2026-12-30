; tests/fixtures/layouts/layout_engine_edge_setup.ahk

; ==============================================================================
; MODULE: Layout Engine Edge Setup
; DESCRIPTION:
; Replaces, before the driver file loads, the digit keys with the full pair of
; layouts whose scan codes end in a letter, records the hotkey context the
; emulation registers under, and owns what the digit hotkeys call.
; ==============================================================================

#Include %A_LineFile%\..\..\..\..\platform\input\created_hotkeys.ahk

global _SHIFT_DIGIT_SCS := Map("SC009", "8", "SC00A", "9", "SC00B", "0")
global _ContextAtBegin := "unrecorded", _Digits := []

LayoutEmulationHotkeysBegin.DefineProp("Call", {call: _LE_RecordBegin})
_LE_RecordBegin(This, Enabled) {
	global _ContextAtBegin := _HotIfNow
	Note("load:begin:" . Enabled)
}

NumberRowEffectiveMode() => "digits"
NumberRowTypesDigits(*) => true
TapHoldKanaAltGrHeld() => false
_DigitRowDown(Digit, *) => _Digits.Push("down " . Digit)
_DigitRowUp(Digit, *) => _Digits.Push("up " . Digit)
