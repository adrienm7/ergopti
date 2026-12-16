; tests/meta/keyboard/tap_hold/test_tapholdwriter_int_before_bool.ahk

; ==============================================================================
; MODULE: TapHoldWriter Integer/Float Before Boolean Guard
; DESCRIPTION:
; Behaviour guard for the _TH_TomlFormatLine Integer/Float type-check ordering
; fix: the real formatter renders 0, 1 and decimals as numbers.
;
; ROOT CAUSE ENCODED:
; In AHK v2, integer 0 satisfies (Value == false) because AHK uses truthiness
; comparison. If the boolean branch ran before the numeric branch, any config
; value of 0 (e.g. a key-delay set to 0 ms) would be serialised as "false"
; rather than as the integer 0. This silently corrupted the config file on the
; next write cycle.
;
; The fix adds a comment and moves the Integer/Float Type() check BEFORE the
; boolean comparison, ensuring that numeric values (including 0) are formatted
; as numbers and only actual boolean true/false reach the boolean branch.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================================================================
; ===========================================================================
; ======= 1/ Integer/Float check precedes boolean comparison in formatter ====
; ===========================================================================
; ===========================================================================

_TTIB_IntBeforeBool() {
	AssertEqual("time_activation_ms = 0", _TH_TomlFormatLine("time_activation_ms", 0),
		"a zero must be written as the number 0 — AHK 0 satisfies == false, so a boolean check first wrote « false »")
	AssertEqual("time_activation_ms = 1", _TH_TomlFormatLine("time_activation_ms", 1),
		"and a one as the number 1, not « true »")
	AssertEqual("time_activation_seconds = 0.5", _TH_TomlFormatLine("time_activation_seconds", 0.5),
		"a decimal keeps its value")
	AssertEqual('tap_action = "enter"', _TH_TomlFormatLine("tap_action", "enter"),
		"a string is quoted, so the numeric branch is not taking every value")
}
Test("tap_hold_writer: _TH_TomlFormatLine checks Integer/Float type before boolean comparison", _TTIB_IntBeforeBool)
