; tests/unit/core/text/test_tail_scalar_words.ahk

; ==============================================================================
; MODULE: Tail Character Of A Word Tests
; DESCRIPTION:
; The last character of a whole word, whatever the word: the refusals and the
; surrogate boundaries are in test_character_boundaries.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_TTSW_AWordEndsWithItsLastLetter() {
	for Row in [["", ""], ["a", "a"], ["mutated", "d"]]
		AssertEqual(Row[2], _TextCompleteTailScalar(Row[1]), "the word <" . Row[1] . ">")
}
Test("text characters: any word ends with its last letter (tail-scalar-words)", _TTSW_AWordEndsWithItsLastLetter)
