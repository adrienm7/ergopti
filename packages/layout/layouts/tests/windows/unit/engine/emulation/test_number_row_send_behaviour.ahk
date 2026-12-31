; tests/unit/layouts/engine/emulation/test_number_row_send_behaviour.ahk

; ==============================================================================
; MODULE: Number Row Send Behavior Tests
; DESCRIPTION:
; What the number-row handlers send (layouts/engine/emulation/number_row_send.ahk
; and the digit emitters of layouts/engine/digit_row_bindings.ahk), recorded by
; the send hook on layouts shaped as QWERTY and AZERTY: the text of each level,
; nothing once the layout of the press no longer applies the choice, and a last
; character recorded only when it reached the screen.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Runs Body(Sent) with the stored ordering Mode, no emulated layout, every send
; recorded, and the edge keys reordered when Edges is true.
_NRSB_With(Mode, Edges, Body, Reached := true) {
	; layout.ahk owns _EmitReachedScreen and registers hotkeys: the suite loads without it.
	global Features, CategoryEnabled, KLE_Model, _SendHook, _Stub_LastChars, _EmitReachedScreen, _NumberRowAvailabilityCache
	Saved := [Features, CategoryEnabled, KLE_Model, _SendHook, _Stub_LastChars, _NumberRowAvailabilityCache]
	WasCritical := A_IsCritical
	Sent := []
	try {
		Features := Map("layout", Map(ConfigLeaf.DIRECT_ACCESS_DIGITS, Mode, ConfigLeaf.NUMBER_ROW_REORDER_EDGES, Edges,
			ConfigLeaf.ERGOPTI_BASE, false))
		CategoryEnabled := Map("Layout", true)
		KLE_Model := 0
		_NumberRowAvailabilityCache := Map()
		_Stub_LastChars := []
		_EmitReachedScreen := () => Reached
		_SendHook := (Fn, Keys) => (Sent.Push(Fn . " " . Keys), true)
		Body.Call(Sent)
	} finally {
		Features := Saved[1], CategoryEnabled := Saved[2], KLE_Model := Saved[3], _SendHook := Saved[4]
		_Stub_LastChars := Saved[5], _NumberRowAvailabilityCache := Saved[6]
		_EmitReachedScreen := unset
		Critical(WasCritical)
	}
}

_NRSB_Join(Items) {
	Text := ""
	for Item in Items
		Text .= (A_Index == 1 ? "" : "|") . Item
	return Text
}

; What Sent got since the last call, then forgets it.
_NRSB_Take(Sent) {
	Text := _NRSB_Join(Sent)
	Sent.Length := 0
	return Text
}

; Gives the layout standing for the foreground its three edge keys.
_NRSB_AddEdges(Hkl) {
	global _DigitRowProfiles
	_DigitRowProfiles[Hkl]["edges"] := Map(0x29, Map("plain", Chr(0x60), "shift", "~"), 0x0C, Map("plain", "-", "shift", "_"),
		0x0D, Map("plain", "=", "shift", "+"))
}





; ===========================
; ===========================
; ======= 2/ Emitters =======
; ===========================
; ===========================

_NRSB_Digits() {
	global _Stub_LastChars
	_NRSB_With("digits", false, _NRSB_DigitsBody)
	_NRSB_With("digits", false, _NRSB_UnseenBody, false)
}
_NRSB_DigitsBody(Sent) {
	global _Stub_LastChars
	Critical("Off")
	_DigitRowDown("7", "SC008")
	Assert(A_IsCritical != 0, "a digit cannot be interrupted by the next key's emit")
	Critical("Off")
	_DigitRowUp("7", "SC008 Up")
	Assert(A_IsCritical != 0, "nor can its release")
	AssertEqual("SendEvent {7 Down}|SendEvent {7 Up}", _NRSB_Take(Sent), "a held digit stays down until its release")
	AssertEqual("7", _NRSB_Join(_Stub_LastChars), "typed once")
	Critical("Off")
	_DigitShiftSend("&", "+SC002")
	Assert(A_IsCritical != 0)
	AssertEqual("SendEvent {Text}&", _NRSB_Take(Sent), "a symbol goes out as text, whatever keys are held")
	AssertEqual("7|&", _NRSB_Join(_Stub_LastChars))
}
_NRSB_UnseenBody(Sent) {
	global _Stub_LastChars
	_DigitRowDown("7"), _DigitShiftSend("&")
	AssertEqual("SendEvent {7 Down}|SendEvent {Text}&", _NRSB_Take(Sent), "both are sent")
	AssertEqual("", _NRSB_Join(_Stub_LastChars), "but an armed dead key took them")
}
Test("number row send behavior: a digit is held, a symbol typed, each recorded once on screen", _NRSB_Digits)





; ============================
; ============================
; ======= 3/ Orderings =======
; ============================
; ============================

_NRSB_SymbolsFirst() => _NRSB_With("symbols", false, _NRSB_SymbolsFirstBody)
_NRSB_SymbolsFirstBody(Sent) {
	_NRP_WithQwertyShapedForeground((Hkl) => (_NumberRowSymbolsFirstSend(0x03, false), _NumberRowSymbolsFirstSend(0x03, true),
		_NumberRowSymbolsFirstSend(0x0B, true)))
	AssertEqual("SendEvent {Text}@|SendEvent {Text}2|SendEvent {Text}0", _NRSB_Take(Sent), "the symbol first, the digit with Shift")
	_NRP_WithAzertyShapedForeground((Hkl) => (_NumberRowSymbolsFirstSend(0x03, false), _NumberRowSymbolsFirstSend(0x03, true)))
	AssertEqual("", _NRSB_Take(Sent), "a layout already symbols first gets nothing from the handler")
}
Test("number row send behavior: symbols first types each level of the layout of the press", _NRSB_SymbolsFirst)

_NRSB_DigitsFirst() => _NRSB_With("digits", false, _NRSB_DigitsFirstBody)
_NRSB_DigitsFirstBody(Sent) {
	global _ALTGR_KANA_FIXUP, _TapHoldModifierIsHeld
	_NRP_WithAzertyShapedForeground((Hkl) => (AssertTrue(_DigitRowSwapIsLive(0x02, () => Hkl)),
		AssertTrue(_DigitRowSwapIsLive(0x0B, () => Hkl), "to the 0 key"),
		AssertFalse(_DigitRowSwapIsLive(0x0C, () => Hkl), "no further"), AssertFalse(_DigitRowSwapIsLive(0x01, () => Hkl)),
		_DigitRowSwapSend(0x02, () => Hkl)))
	AssertEqual("SendEvent {Text}&", _NRSB_Take(Sent), "Shift types the layout's unshifted symbol")
	_NRP_WithQwertyShapedForeground((Hkl) => (AssertFalse(_DigitRowSwapIsLive(0x02, () => Hkl)), _DigitRowSwapSend(0x02, () => Hkl)))
	AssertEqual("", _NRSB_Take(Sent), "a layout switched during the press gets nothing")
	; Under a held Kana AltGr the key is the AltGr layer's.
	Saved := [_ALTGR_KANA_FIXUP, _TapHoldModifierIsHeld]
	Held := true
	try {
		_ALTGR_KANA_FIXUP := true, _TapHoldModifierIsHeld := (Key) => Held
		_NRP_WithAzertyShapedForeground((Hkl) => (AssertFalse(_DigitRowSwapIsLive(0x02, () => Hkl)), Held := false,
			AssertTrue(_DigitRowSwapIsLive(0x02, () => Hkl))))
	} finally _ALTGR_KANA_FIXUP := Saved[1], _TapHoldModifierIsHeld := Saved[2]
}
Test("number row send behavior: digits first gives Shift the symbol while the layout applies it", _NRSB_DigitsFirst)

_NRSB_Edges() {
	_NRSB_With("symbols", true, _NRSB_EdgesBody)
	_NRSB_With("symbols", false, _NRSB_EdgesOffBody)
}
_NRSB_EdgesBody(Sent) {
	_NRP_WithQwertyShapedForeground((Hkl) => (_NRSB_AddEdges(Hkl), _NumberRowEdgeSend(0x0C, false), _NumberRowEdgeSend(0x0C, true),
		_NumberRowEdgeSend(0x29, false), _NumberRowEdgeSend(0x0D, false)))
	AssertEqual("SendEvent {Text}_|SendEvent {Text}-|SendEvent {Text}~|SendEvent {Text}+", _NRSB_Take(Sent),
		"an edge key types its other level")
	_NRP_WithQwertyShapedForeground((Hkl) => (_NRSB_AddEdges(Hkl), _NumberRowEdgeSend(0x0E, false)))
	AssertEqual("", _NRSB_Take(Sent), "Backspace is no edge key")
}
_NRSB_EdgesOffBody(Sent) {
	_NRP_WithQwertyShapedForeground((Hkl) => (_NRSB_AddEdges(Hkl), _NumberRowEdgeSend(0x0C, false)))
	AssertEqual("", _NRSB_Take(Sent), "edge keys left alone type nothing here")
}
Test("number row send behavior: a reordered edge key types its other level", _NRSB_Edges)
