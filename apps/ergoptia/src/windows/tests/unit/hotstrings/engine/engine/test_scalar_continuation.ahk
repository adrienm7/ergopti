; tests/unit/hotstrings/engine/engine/test_scalar_continuation.ahk

; ==============================================================================
; MODULE: Hotstring Scalar Continuation Arbitration
; DESCRIPTION:
; A consumed emoji ends a shorter END trigger whole: the high half it shares with
; the emoji of a longer STAR trigger does not. The longer trigger over an emoji is
; in collision_priority_vectors.json.
; ==============================================================================

#Requires AutoHotkey v2.0

_HSUC_Case() {
	global HSE_WORD_TERMINATORS, HSE_CONSUMED_DELIMITERS, HSE_MAX_BUFFER_LEN
	global HSE_Buffer, HSE_LastEndChar, HSE_Suppressed, _PrefixWatcherSuppressed, _PrefixLastKeyTick
	Saved := { Words: HSE_WORD_TERMINATORS, Consumed: HSE_CONSUMED_DELIMITERS,
		Capacity: HSE_MAX_BUFFER_LEN, Suppressed: HSE_Suppressed,
		PrefixSuppressed: _PrefixWatcherSuppressed, Tick: _PrefixLastKeyTick }
	try {
		HSE_TestReset()
		Face := Chr(0x1F600), Other := Chr(0x1F601)
		HSE_WORD_TERMINATORS := " " . Face . Other
		HSE_CONSUMED_DELIMITERS := Face . Other
		HSE_MAX_BUFFER_LEN := 32
		HSE_Register("C", "qr", (*) => 0, { Replacement: "END", OnlyText: true })
		HSE_Register("*C", "qr" . Face . "x", (*) => 0,
			{ Replacement: "LONG", OnlyText: true })
		HSE_FeedChar("q", true), HSE_FeedChar("r", true)
		Match := HSE_FeedChar(Other, true)
		AssertTrue(IsObject(Match), "an unrelated full scalar must not borrow another continuation's high half")
		AssertEqual("qr", Match.Trigger, "the ordinary END rule remains eligible for the different delimiter")
		AssertFalse(Match.Star)
		AssertEqual(Other, HSE_LastEndChar)
		HSE_ApplyExpansion(Match, "END", HSE_LastEndChar)
		AssertEqual("END", HSE_Buffer, "the independent consumed delimiter is removed by the real buffer publisher")
	} finally {
		HSE_WORD_TERMINATORS := Saved.Words
		HSE_CONSUMED_DELIMITERS := Saved.Consumed
		HSE_MAX_BUFFER_LEN := Saved.Capacity
		HSE_TestReset()
		HSE_Suppressed := Saved.Suppressed
		_PrefixWatcherSuppressed := Saved.PrefixSuppressed
		_PrefixLastKeyTick := Saved.Tick
	}
}

Test("HSE scalar continuation: an emoji that shares a half with a longer trigger ends the shorter one (hse-scalar-continuation)",
	_HSUC_Case)
