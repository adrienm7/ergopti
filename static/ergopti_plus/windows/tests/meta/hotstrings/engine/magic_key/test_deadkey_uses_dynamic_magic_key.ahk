; tests/meta/hotstrings/engine/magic_key/test_deadkey_uses_dynamic_magic_key.ahk

; ==============================================================================
; MODULE: ShouldActivateDeadkey Dynamic Magic Key Guard
; DESCRIPTION:
; Behaviour guard for the ShouldActivateDeadkey dynamic magic-key fix.
;
; ROOT CAUSE ENCODED:
; The original implementation hardcoded the magic key glyph (the star character
; Chr(0x2605)) directly in the regex character class. If the user configured a
; different magic key via ScriptInformation["MagicKey"], the deadkey activation
; logic would still test against the hardcoded star — causing incorrect behaviour
; whenever the configured magic key differed from the default.
;
; The fix reads the magic key at runtime from ScriptInformation["MagicKey"] and
; falls back to the static star only when the key is absent. This test drives
; the check with a custom magic key and with the default one.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================================================================
; ==============================================================================
; ======= 1/ ShouldActivateDeadkey reads MagicKey from ScriptInformation =======
; ==============================================================================
; ==============================================================================

; Whether the circumflex dead key fires after Before, with MagicKey configured:
; the ring holds Before, "ê" then "x", as typed.
_TDUDMK_Fires(MagicKey, Before) {
	global ScriptInformation
	Saved := ScriptInformation.Get("MagicKey", "")
	ScriptInformation["MagicKey"] := MagicKey
	try {
		_LSCResetFrom([Before, "ê", "x"])
		return ShouldActivateDeadkey("êx", "⁂", 0, true).Ok
	} finally {
		ScriptInformation["MagicKey"] := Saved
		_LSCResetFrom([])
	}
}

; With a custom magic key, the configured key blocks the dead key and the
; default star glyph is an ordinary symbol: a hardcoded star would invert both.
_TDUDMK_DynamicMagicKeyUsed() {
	AssertFalse(_TDUDMK_Fires("¤", "¤"), "the configured magic key must block the dead key")
	AssertTrue(_TDUDMK_Fires("¤", Chr(0x2605)),
		"the default star glyph must count as an ordinary symbol once another magic key is configured")
	AssertFalse(_TDUDMK_Fires(Chr(0x2605), Chr(0x2605)), "and the default key still blocks it when configured")
}
Test("hotstrings: ShouldActivateDeadkey reads MagicKey from ScriptInformation (not hardcoded)", _TDUDMK_DynamicMagicKeyUsed)


; F41 (audit 2026-07-20): two SFB triggers in hotstrings_distances.ahk re-typed the
; DEFAULT magic-key glyph as a literal instead of composing ScriptInformation["MagicKey"],
; so with a custom trigger_char those expansions silently never fired. The glyph may
; only reach a trigger through ScriptInformation (§5.2 — the key lives in one place).
_TDUDMK_NoHardcodedMagicGlyphInTriggers() {
	SplitPath(A_ScriptDir, , &WindowsDir)
	Src := ""
	try Src := FileRead(WindowsDir . "\hotstrings\engine\catalogue\distances.ahk")
	Assert(Src != "", "hotstrings/engine/catalogue/distances.ahk must be readable")
	Code := _StripFullLineComments(Src)
	Assert(InStr(Code, Chr(0x2605)) = 0,
		"no trigger may hardcode the magic-key glyph — compose it from ScriptInformation[MagicKey] so a custom trigger_char still fires (§5.2)")
}
Test("hotstrings: SFB triggers compose the magic key, never hardcode its glyph", _TDUDMK_NoHardcodedMagicGlyphInTriggers)
