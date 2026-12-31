; tests/meta/hotstrings/engine/magic_key/test_no_regex_inject.ahk

; ==============================================================================
; MODULE: Magic Key No Regex Inject
; DESCRIPTION:
; Regression guard ensuring the magic key is not injected unescaped into a
; regex character class in ShouldActivateDeadkey. A configurable magic key that
; happens to be a regex metacharacter (], \, ^, -) would silently corrupt the
; pattern and could misfire or throw.
;
; SCOPE: the real dead-key check, driven with a magic key that is a regex
; metacharacter.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===================================================
; ===================================================
; ======= 1/ Test implementations ===================
; ===================================================
; ===================================================

; Whether the circumflex dead key fires after Before, with MagicKey configured:
; the engine's text ends with Before, "ê" then "x", as typed.
_MKRI_Fires(MagicKey, Before) {
	global ScriptInformation, HSE_Buffer
	Saved := ScriptInformation.Get("MagicKey", ""), SavedBuffer := HSE_Buffer
	ScriptInformation["MagicKey"] := MagicKey
	try {
		HSE_Buffer := Before . "êx"
		return ShouldActivateDeadkey("êx", "⁂", 0, true).Ok
	} finally {
		ScriptInformation["MagicKey"] := Saved
		HSE_Buffer := SavedBuffer
	}
}

; The old pattern built "^[^A-Za-z" . MK . "]$": with « ] » as the magic key it
; became "^[^A-Za-z]]$", a two-character pattern no single character matches,
; so the dead key stopped firing after a digit or a symbol.
_MKRI_CheckNoRawInject() {
	for MagicKey in ["]", "\", "^", "-"] {
		AssertTrue(_MKRI_Fires(MagicKey, "1"),
			"the dead key must fire after a digit with « " . MagicKey . " » as the magic key — the key must not be injected into a regex character class")
		AssertTrue(_MKRI_Fires(MagicKey, "/"),
			"the dead key must fire after a symbol with « " . MagicKey . " » as the magic key")
	}
}

_MKRI_CheckPlainComparison() {
	for MagicKey in ["]", "\", "^", "-"] {
		AssertFalse(_MKRI_Fires(MagicKey, MagicKey),
			"the dead key must not fire after the magic key « " . MagicKey . " » itself")
		AssertFalse(_MKRI_Fires(MagicKey, "a"), "nor after a letter")
	}
}

Test("meta magic-key: not injected raw into regex character class",
	_MKRI_CheckNoRawInject)
Test("meta magic-key: magic key membership checked with plain string comparison",
	_MKRI_CheckPlainComparison)
