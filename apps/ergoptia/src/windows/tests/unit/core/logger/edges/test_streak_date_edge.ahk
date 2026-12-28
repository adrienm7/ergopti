; tests/unit/core/logger/edges/test_streak_date_edge.ahk

; ==============================================================================
; MODULE: Repeat Streak Date Edge Test
; DESCRIPTION:
; A repeat never spans two days, whichever part of the date changed: here the
; clock of the computer, set a thousand years ahead, is put right.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\isolated_logger.ahk

_LgEd_AnotherMillennium(Probe) {
	_LoggerRepeatEnable()
	Probe.Stamp := "3026-12-24 10:00:00:000"
	LoggerInfo("T", "same"), LoggerDone("gap", "1")
	LoggerInfo("T", "same"), LoggerDone("gap", "2")
	AssertEqual(3, Probe.Lines.Length, "the repeat is held back")
	Probe.Stamp := "2026-12-24 10:00:00:000"
	LoggerInfo("T", "same")
	_LogIso_Lines(["[INFO] [T] same", "[DONE] [gap] 1", "[DONE] [gap] 2",
		'[INFO] [T] ↑ "same" repeated 1 more time between 3026-12-24 10:00:00:000 and 3026-12-24 10:00:00:000.',
		"[INFO] [T] same"], Probe.Lines, "the summary, then the line of the other day")
}
Test("repeat streaks: a clock put back a thousand years is another day (streak-date-edge)",
	() => _LogIso_Run(_LgEd_AnotherMillennium))
