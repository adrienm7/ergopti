; tests/unit/core/logger/test_clock_number_limits.ahk

; ==============================================================================
; MODULE: Clock Number Limits
; DESCRIPTION:
; The last numbers the clock helpers accept: a duration in seconds just outside
; its range, one that is no number, and two minutes of the last year a timestamp
; can name.
; ==============================================================================

#Requires AutoHotkey v2.0

_ClockLimit_Duration(Seconds) {
	Accepted := TickTryDurationMsFromSeconds(Seconds, &DurationMs)
	return (Accepted ? "accepted " : "refused ") . DurationMs
}

_ClockLimit_Seconds() {
	AssertEqual("refused 0", _ClockLimit_Duration(-0.0004), "a negative duration is refused even when it rounds to zero")
	AssertEqual("accepted 0", _ClockLimit_Duration(0.0004))
	AssertEqual("accepted 4294967295", _ClockLimit_Duration(4294967.295), "the longest duration")
	AssertEqual("refused 0", _ClockLimit_Duration(4294967.2954), "a longer one is refused even when it rounds to the longest")
}
Test("tick domain: a duration outside its range is refused before it is rounded (clock-number-limits)", _ClockLimit_Seconds)

; A comparison with it is always false, so it passes a check of its two bounds.
_ClockLimit_NotANumber() {
	Bits := Buffer(8), NumPut("Int64", 0x7FF8000000000000, Bits)
	AssertEqual("refused 0", _ClockLimit_Duration(NumGet(Bits, "Double")))
}
Test("tick domain: a duration that is no number is refused (clock-number-limits)", _ClockLimit_NotANumber)

_ClockLimit_Stamp(Minute) {
	return WallClockTimestamp(".", () => Map("year", 9999, "month", 12, "day", 31, "hour", 23, "minute", Minute, "second", 0, "millisecond", 0))
}
_ClockLimit_LastYear() {
	AssertEqual("9999-12-31 23:01:00.000", _ClockLimit_Stamp(1))
	AssertEqual("9999-12-31 23:02:00.000", _ClockLimit_Stamp(2), "the text of the minute before is not given again")
}
Test("wall clock: two minutes of the last year are told apart (clock-number-limits)", _ClockLimit_LastYear)
