; tests/unit/ai/actions/tone/test_tone_wrapping_quotes.ahk

; ==============================================================================
; MODULE: Quotes Around A Whole Rewrite (Windows)
; DESCRIPTION:
; When the quotes at both ends of an answer are one pair around all of it, and
; when they belong to two quoted parts of the text itself.
;
; ROOT CAUSE ENCODED:
; An answer that begins and ends with two different quoted parts lost its first
; and its last quote.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ One Pair Or Two =======
; ==================================
; ==================================

; Each row: text, opening quote, closing quote, one pair around the whole text.
_LTWQ_Pairs() {
	for Row in [
			['"a"', '"', '"', true], ['""', '"', '"', true], ['"', '"', '"', false],
			['"a', '"', '"', false], ['a"', '"', '"', false], ["a", '"', '"', false],
			['"a" et "b"', '"', '"', false], ['"dit "oui" ici"', '"', '"', true], ['""a""', '"', '"', true],
			['"a("b")"', '"', '"', true], ['"a["b"]"', '"', '"', true], ['"a{"b"}"', '"', '"', false],
			["«a»", "«", "»", true], ["«a» et «b»", "«", "»", false], ["«a «b» c»", "«", "»", true], ["«a» b»", "«", "»", false],
			; A pair of two characters on each side
			["<<a>>", "<<", ">>", true], ["<<>>", "<<", ">>", true], ["<<>", "<<", ">>", false], ["###", "##", "##", false], ["####", "##", "##", true],
			["<a>>", "<<", ">>", false], ["<<a>", "<<", ">>", false],
			; The exact quote, its case included
			["QaZ", "q", "Z", false], ["qaz", "q", "Z", false], ["qazbZ", "q", "Z", true], ["qQbZcZ", "q", "Z", false]]
		AssertEqual(Row[4], _LLM_Tone_WrapsWhole(Row[1], Row[2], Row[3]), "<" . Row[1] . ">, case " . A_Index)
}
Test("LLM tone quotes: one pair is told from two quoted parts", _LTWQ_Pairs)

_LTWQ_InnerOpening() {
	; A straight quote after any blank opens a quoted part
	for Code in [0x20, 0x09, 0x0A, 0x0B, 0x0C, 0x0D]
		AssertTrue(_LLM_Tone_WrapsWhole('"a' . Chr(Code) . '"b" c"', '"', '"'), "after the blank " . Code)
	for Sign in [",", ")", "]", "b"]
		AssertFalse(_LLM_Tone_WrapsWhole('"a' . Sign . '"b" c"', '"', '"'), "after <" . Sign . ">")
}
Test("LLM tone quotes: a straight quote opens after a blank or a bracket", _LTWQ_InnerOpening)
