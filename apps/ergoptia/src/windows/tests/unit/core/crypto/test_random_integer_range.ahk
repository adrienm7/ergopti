; tests/unit/core/crypto/test_random_integer_range.ahk

; ==============================================================================
; MODULE: Random Integer Range
; DESCRIPTION:
; CryptoRandomInteger draws from 48 random bits. A range those bits cannot cover
; is a bug of the caller and is refused: the rejection limit became zero, so the
; draw looped forever and froze the keyboard thread.
; ==============================================================================

#Requires AutoHotkey v2.0

; 2 ** 48 values, the widest range 48 random bits cover
global _TCRI_WIDEST := 281474976710656

; The refusal runs in this process, where the old loop never came back, so a red run
; of this test is the runner's timeout.
_TCRI_TooWide() {
	AssertThrows(() => CryptoRandomInteger(0, _TCRI_WIDEST), "one value more than 48 bits cover")
	AssertThrows(() => CryptoRandomInteger(-1, _TCRI_WIDEST - 1), "the width counts, not the upper bound")
	AssertThrows(() => CryptoRandomInteger(-9223372036854775807 - 1, 9223372036854775807), "a width that wraps to zero")
	AssertThrows(() => CryptoRandomInteger(-2, 9223372036854775807), "a width that wraps below zero")
}
Test("crypto: a range wider than the random bits is refused, never drawn forever (random-integer-range)", _TCRI_TooWide)

_TCRI_WidestDraws() {
	loop 20 {
		Value := CryptoRandomInteger(0, _TCRI_WIDEST - 1)
		Assert(Value is Integer && Value >= 0 && Value < _TCRI_WIDEST, "drawn inside the widest range")
		Shifted := CryptoRandomInteger(-5, _TCRI_WIDEST - 6)
		Assert(Shifted is Integer && Shifted >= -5 && Shifted <= _TCRI_WIDEST - 6, "drawn inside a shifted widest range")
	}
}
Test("crypto: the widest range still draws (random-integer-range)", _TCRI_WidestDraws)
