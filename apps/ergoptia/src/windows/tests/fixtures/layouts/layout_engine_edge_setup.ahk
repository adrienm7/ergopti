; tests/fixtures/layouts/layout_engine_edge_setup.ahk

; ==============================================================================
; MODULE: Layout Engine Edge Setup
; DESCRIPTION:
; Replaces, before the driver file loads, the digit keys with the full pair of
; layouts whose scan codes end in a letter, records the hotkey context the
; emulation registers under, and owns what the number-row hotkeys ask and call.
; ==============================================================================

#Include %A_LineFile%\..\..\..\..\platform\input\created_hotkeys.ahk

global _SHIFT_DIGIT_SCS := Map("SC009", "8", "SC00A", "9", "SC00B", "0")
global _ContextAtBegin := "unrecorded", _Digits := []

LayoutEmulationHotkeysBegin.DefineProp("Call", {call: _LE_RecordBegin})
_LE_RecordBegin(This, Enabled) {
	global _ContextAtBegin := _HotIfNow
	Note("load:begin:" . Enabled)
}

global _RowMode := "digits", _RowOwned := false, _RowEdges := false, _RowKana := false
NumberRowEffectiveMode() => _RowMode
NumberRowRegistryOwnsRow() => _RowOwned
NumberRowEdgesEffective() => _RowEdges
TapHoldKanaAltGrHeld() => _RowKana
NumberRowTypesDigits(*) => _RowMode == "digits" && !_RowKana
_DigitRowDown(Digit, *) => _Digits.Push("down " . Digit)
_DigitRowUp(Digit, *) => _Digits.Push("up " . Digit)
_NumberRowSymbolsFirstSend(Sc, Shift, *) => _Digits.Push("symbol " . Format("{:03X}", Sc) . (Shift ? "+" : ""))
_NumberRowEdgeSend(Sc, Shift, *) => _Digits.Push("edge " . Format("{:03X}", Sc) . (Shift ? "+" : ""))
