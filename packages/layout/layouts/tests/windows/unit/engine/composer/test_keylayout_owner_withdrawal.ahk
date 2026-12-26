; tests/unit/layouts/engine/composer/test_keylayout_owner_withdrawal.ahk

; ==============================================================================
; MODULE: Canonical Source Owner Withdrawal
; DESCRIPTION:
; A replaced constructor or vocabulary withdraws the canonical source, and a
; replay graph is built only over a complete selector inventory.
; ==============================================================================


; =====================================
; =====================================
; ======= 1/ CASES ====================
; =====================================
; =====================================

_KOW_OwnedCall() {
	_KSO_Load()
	Original := KeylayoutEmulation_KeyCodes
	Original.DefineProp("Call", {Call: (*) => Map()})
	try _KSO_Reject(KeylayoutEmulation_CaptureCanonicalSource, "constructor was withdrawn")
	finally Original.DeleteProp("Call")
	; The observed withdrawal revoked the source; only a new load serves again.
	_KSO_Reject(KeylayoutEmulation_CaptureCanonicalSource, "changed during capture")
	_KSO_Load()
}

_KOW_Vocabulary() {
	global KEYLAYOUT_MODIFIER_TOKENS
	_KSO_Load()
	Saved := KEYLAYOUT_MODIFIER_TOKENS
	KEYLAYOUT_MODIFIER_TOKENS := Saved.Clone()
	try _KSO_Reject(KeylayoutEmulation_CaptureCanonicalSource, "constructor was withdrawn")
	finally KEYLAYOUT_MODIFIER_TOKENS := Saved
}

_KOW_Selectors() {
	for Normal, Short in Map(0, [], 1, [Map(), Map()])
		_KSO_Reject(_KLE_BuildReplayGraphOwned.Bind(Map(), Map(), Short, "probe", Normal),
			"selector inventory is required")
}

Test("canonical source owner: a replaced constructor withdraws the source",
	() => _KLT_WithEmulation(_KOW_OwnedCall))
Test("canonical source owner: a replaced modifier vocabulary withdraws the source",
	() => _KLT_WithEmulation(_KOW_Vocabulary))
Test("canonical replay graph: an incomplete selector inventory is refused first", _KOW_Selectors)
