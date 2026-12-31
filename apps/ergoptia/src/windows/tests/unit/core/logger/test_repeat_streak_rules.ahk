; tests/unit/core/logger/test_repeat_streak_rules.ahk

; ==============================================================================
; MODULE: Repeat Streak Rule Tests
; DESCRIPTION:
; The repeat collapser of core/logger/engine/logger.ahk on a fixed clock: what
; it keys a level on, when a streak closes, the exact summary, the order of the
; summaries and which streak gives way when the table is full.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\isolated_logger.ahk

; Runs Body(Probe) with the collapser armed; the shared isolation puts it back.
_LgRp_Run(Body) {
	_LogIso_Run(_LgRp_Armed.Bind(Body))
}
_LgRp_Armed(Body, Probe) {
	_LoggerRepeatEnable()
	Body.Call(Probe)
}

; Separates two repeats so the consecutive dedup never sees them.
_LgRp_Gap() {
	LoggerDone("gap", "x" . _LgRp_Serial())
}
_LgRp_Serial() {
	static Serial := 0
	return ++Serial
}

; The lines that are not separators, without their stamp.
_LgRp_Check(Expected, Probe, Label) {
	Kept := []
	for Line in Probe.Lines
		if !InStr(Line, "[gap]", true)
			Kept.Push(Line)
	_LogIso_Lines(Expected, Kept, Label)
}

_LgRp_Keys(Probe) {
	; DEBUG and INFO repeat by template, WARNING and ERROR by text.
	for Writer in [LoggerDebug, LoggerInfo, LoggerWarn, LoggerError, LoggerTrace, LoggerDone, LoggerStart, LoggerSuccess, LoggerEvidence] {
		Writer.Call("K" . A_Index, "v={1}", 1)
		_LgRp_Gap()
		Writer.Call("K" . A_Index, "v={1}", 2)
		_LgRp_Gap()
		Writer.Call("K" . A_Index, "v={1}", 1)
		_LgRp_Gap()
	}
	Counts := ""
	loop 9 {
		Tag := "[K" . A_Index . "]", Count := 0
		for Line in Probe.Lines
			Count += InStr(Line, Tag, true) ? 1 : 0
		Counts .= Count . " "
	}
	AssertEqual("1 1 2 2 3 3 3 3 3 ", Counts, "written of three per writer")
	AssertEqual(6, LoggerVolume()["collapsed"])
}
Test("repeat streaks: DEBUG and INFO repeat by template, WARNING and ERROR by text, lifecycles never",
	() => _LgRp_Run(_LgRp_Keys))

_LgRp_Window(Probe) {
	LoggerInfo("T", "v={1}", 1)
	Probe.Stamp := "2026-12-24 10:01:00:000", _LgRp_Gap()
	LoggerInfo("T", "v={1}", 2)
	Probe.Now += 599999, Probe.Stamp := "2026-12-24 10:02:00:000", _LgRp_Gap()
	_LgRp_Check(["[INFO] [T] v=1"], Probe, "the streak is open at 599999 ms")
	LoggerInfo("T", "v={1}", 3)
	Probe.Now += 1, Probe.Stamp := "2026-12-24 10:10:00:000", _LgRp_Gap()
	Summary := '[INFO] [T] ↑ "v={1}" repeated 2 more times between 2026-12-24 10:01:00:000 and 2026-12-24 10:02:00:000 (last: v=3).'
	_LgRp_Check(["[INFO] [T] v=1", Summary], Probe, "it closes at 600000 ms")
	AssertEqual("2026-12-24 10:10:00:000 " . Summary, Probe.Lines[Probe.Lines.Length - 1], "the summary has the closing stamp")
	LoggerInfo("T", "v={1}", 4)
	_LgRp_Check(["[INFO] [T] v=1", Summary, "[INFO] [T] v=4"], Probe, "the next occurrence is written again")
}
Test("repeat streaks: a streak closes 600000 ms after its first line with its span and last text",
	() => _LgRp_Run(_LgRp_Window))

_LgRp_Summaries(Probe) {
	global _LOGGER_PENDING_ERRORS, _LOGGER_PENDING, LOGGER_RING_BUFFER
	LoggerWarn("W", "disk {1}", "full"), _LgRp_Gap(), LoggerInfo("I", "plain"), _LgRp_Gap()
	LoggerWarn("W", "disk {1}", "full"), _LgRp_Gap(), LoggerInfo("I", "plain"), _LgRp_Gap(), LoggerInfo("once", "o")
	Before := LoggerVolume()
	_LoggerFlushRepeats(true)
	Span := " repeated 1 more time between 2026-12-24 10:00:00:000 and 2026-12-24 10:00:00:000."
	_LgRp_Check(["[WARNING] [W] disk full", "[INFO] [I] plain", "[INFO] [once] o",
		'[WARNING] [W] ↑ "disk full"' . Span, '[INFO] [I] ↑ "plain"' . Span], Probe,
		"in the order the streaks opened, a line seen once needing no summary")
	AssertEqual(2, _LOGGER_PENDING_ERRORS.Length, "a warning's summary reaches the errors file")
	AssertEqual(Probe.Lines[Probe.Lines.Length - 1], _LOGGER_PENDING_ERRORS[2])
	AssertEqual(Probe.Lines[Probe.Lines.Length], _LOGGER_PENDING[_LOGGER_PENDING.Length])
	AssertEqual(Probe.Lines[Probe.Lines.Length], LOGGER_RING_BUFFER[LOGGER_RING_BUFFER.Length])
	AssertEqual(Before["warn"] + 1, LoggerVolume()["warn"])
	AssertEqual(Before["info"] + 1, LoggerVolume()["info"])
	Count := Probe.Lines.Length
	_LoggerFlushRepeats(true)
	AssertEqual(Count, Probe.Lines.Length, "a closed streak is not summarised again")
}
Test("repeat streaks: the terminal flush summarises every open streak in opening order",
	() => _LgRp_Run(_LgRp_Summaries))

_LgRp_DedupFirst(Probe) {
	LoggerInfo("T", "v={1}", 1), _LgRp_Gap(), LoggerInfo("T", "v={1}", 2)
	LoggerWarn("D", "dup"), LoggerWarn("D", "dup"), LoggerWarn("D", "dup")
	_LoggerFlushRepeats(true)
	_LgRp_Check(["[INFO] [T] v=1", "[WARNING] [D] dup", "[WARNING] [logger] ↑ 2 identical lines suppressed",
		'[INFO] [T] ↑ "v={1}" repeated 1 more time between 2026-12-24 10:00:00:000 and 2026-12-24 10:00:00:000 (last: v=2).'],
		Probe, "the most recent lines are accounted for first, once")
	LoggerWarn("D", "after")
	AssertEqual("[WARNING] [D] after", SubStr(Probe.Lines[Probe.Lines.Length], 25), "no second duplicate summary")
}
Test("repeat streaks: an open duplicate streak is closed before the repeats", () => _LgRp_Run(_LgRp_DedupFirst))

_LgRp_Midnight(Probe) {
	Probe.Stamp := "2026-12-24 23:59:59:999"
	LoggerInfo("T", "v={1}", 1), _LgRp_Gap(), LoggerInfo("T", "v={1}", 2), _LgRp_Gap()
	_LoggerFlushRepeats(false)
	_LgRp_Check(["[INFO] [T] v=1"], Probe, "nothing is due the same day")
	Probe.Stamp := "2026-12-25 00:00:00:000"
	_LoggerFlushRepeats(false)
	Summary := '[INFO] [T] ↑ "v={1}" repeated 1 more time between 2026-12-24 23:59:59:999 and 2026-12-24 23:59:59:999 (last: v=2).'
	_LgRp_Check(["[INFO] [T] v=1", Summary], Probe, "a streak never spans two days")
	LoggerInfo("T", "v={1}", 3), _LgRp_Gap(), LoggerInfo("T", "v={1}", 4), _LgRp_Gap()
	_LgRp_Check(["[INFO] [T] v=1", Summary, "[INFO] [T] v=3"], Probe, "the new day opens its own streak")
}
Test("repeat streaks: the periodic flush closes every streak at midnight", () => _LgRp_Run(_LgRp_Midnight))

_LgRp_PartialExpiry(Probe) {
	LoggerInfo("old", "a"), _LgRp_Gap(), LoggerInfo("old", "a")
	Probe.Now += 300000
	LoggerInfo("new", "b"), _LgRp_Gap(), LoggerInfo("new", "b"), _LgRp_Gap()
	Probe.Now += 300000
	_LoggerFlushRepeats(false)
	Span := " repeated 1 more time between 2026-12-24 10:00:00:000 and 2026-12-24 10:00:00:000."
	_LgRp_Check(["[INFO] [old] a", "[INFO] [new] b", '[INFO] [old] ↑ "a"' . Span], Probe, "only the due streak closes")
	Probe.Now += 299999
	_LoggerFlushRepeats(false)
	AssertEqual(3, _LgRp_Written(Probe), "the younger one keeps its own window")
	Probe.Now += 1
	_LoggerFlushRepeats(false)
	AssertEqual(4, _LgRp_Written(Probe))
}
_LgRp_Written(Probe) {
	Count := 0
	for Line in Probe.Lines
		Count += InStr(Line, "[gap]", true) ? 0 : 1
	return Count
}
Test("repeat streaks: each streak closes on its own window", () => _LgRp_Run(_LgRp_PartialExpiry))

_LgRp_Capacity(Probe) {
	global LOGGER_REPEAT_CAPACITY, _LOGGER_REPEAT_STREAKS
	LOGGER_REPEAT_CAPACITY := 3
	LoggerInfo("A", "a"), LoggerInfo("B", "b"), LoggerInfo("C", "c")
	AssertEqual(3, _LOGGER_REPEAT_STREAKS.Count, "the table fills up to its capacity")
	LoggerInfo("B", "b"), LoggerInfo("A", "a")
	LoggerInfo("D", "d")
	AssertEqual(3, _LOGGER_REPEAT_STREAKS.Count, "and never past it")
	; C was the least recently used and had no repeat to report.
	_LogIso_Lines(["[INFO] [A] a", "[INFO] [B] b", "[INFO] [C] c", "[INFO] [D] d"], Probe.Lines, "a streak without repeat leaves silently")
	LoggerInfo("E", "e")
	_LogIso_Lines(["[INFO] [A] a", "[INFO] [B] b", "[INFO] [C] c", "[INFO] [D] d",
		'[INFO] [B] ↑ "b" repeated 1 more time between 2026-12-24 10:00:00:000 and 2026-12-24 10:00:00:000.', "[INFO] [E] e"],
		Probe.Lines, "the next one out is B, with its summary before the line that evicts it")
	LoggerInfo("A", "a")
	AssertEqual(6, Probe.Lines.Length, "A, used last, is still open")
}
Test("repeat streaks: a full table drops its least recently used streak", () => _LgRp_Run(_LgRp_Capacity))

_LgRp_EvictionKeepsWindow(Probe) {
	global LOGGER_REPEAT_CAPACITY
	LOGGER_REPEAT_CAPACITY := 2
	LoggerInfo("A", "a")
	Probe.Now += 100000
	LoggerInfo("B", "b")
	Probe.Now += 100000
	LoggerInfo("C", "c"), LoggerInfo("B", "b")
	Probe.Now += 499999
	_LoggerFlushRepeats(false)
	AssertEqual(3, Probe.Lines.Length, "B, now the oldest, is one millisecond short")
	Probe.Now += 1
	_LoggerFlushRepeats(false)
	AssertEqual(4, Probe.Lines.Length, "and closes on its own window")
	AssertContains(Probe.Lines[4], "[B] ↑")
}
Test("repeat streaks: dropping the oldest streak leaves the next one its window",
	() => _LgRp_Run(_LgRp_EvictionKeepsWindow))

_LgRp_ClockRollover(Probe) {
	for Row in [[5, 2, 3], [2, 0xFFFFFFFF, 3], [7, 7, 0], [0x7FFFFFFF, 0, 0x7FFFFFFF], [0x80000000, 0, 0], [5, 6, 0]]
		AssertEqual(Row[3], _LoggerElapsedMs(Row[1], Row[2]), "from " . Row[2] . " to " . Row[1])
	Probe.Now := 0xFFFFFFFF
	LoggerInfo("T", "a"), _LgRp_Gap(), LoggerInfo("T", "a"), _LgRp_Gap()
	Probe.Now := 599998
	_LoggerFlushRepeats(false)
	AssertEqual(1, _LgRp_Written(Probe))
	Probe.Now := 599999
	_LoggerFlushRepeats(false)
	AssertEqual(2, _LgRp_Written(Probe), "600000 ms went by across the 32-bit rollover")
}
Test("repeat streaks: a window is measured across the 32-bit tick rollover", () => _LgRp_Run(_LgRp_ClockRollover))

; A hotkey may log between the moment a line, or the periodic flush, reads the clock
; and the moment it closes what is due: Outer is what that hotkey interrupts.
_LgRp_OpenedMeanwhile(Outer, Probe) {
	global _LOGGER_CLOCK_FN
	LoggerInfo("early", "a"), _LgRp_Gap()
	; Its window ends now: the streak opened meanwhile is then the only one left.
	Probe.Now += 600000
	Steady := _LOGGER_CLOCK_FN
	Interrupted() {
		_LOGGER_CLOCK_FN := Steady
		Read := Probe.Now
		Probe.Now += 5
		LoggerInfo("T", "b"), _LgRp_Gap()
		return Read
	}
	_LOGGER_CLOCK_FN := Interrupted
	Outer.Call()
	LoggerInfo("T", "b")
	_LgRp_Check(["[INFO] [early] a", "[INFO] [T] b"], Probe, "the streak opened meanwhile holds its repeat back")
}
Test("repeat streaks: a streak opened while a flush runs stays open (streak-opened-meanwhile)",
	() => _LgRp_Run(_LgRp_OpenedMeanwhile.Bind(() => _LoggerFlushRepeats(false))))
Test("repeat streaks: a streak opened while another line is written stays open (streak-opened-meanwhile)",
	() => _LgRp_Run(_LgRp_OpenedMeanwhile.Bind(_LgRp_Gap)))

_LgRp_Arming(Probe) {
	global _LOGGER_REPEAT_STREAKS, _LOGGER_REPEAT_ENABLED
	LoggerInfo("T", "a"), _LgRp_Gap(), LoggerInfo("T", "a")
	Message := ""
	try _LoggerRepeatEnable()
	catch as Err
		Message := Err.Message
	AssertEqual("logger: repeat collapsing is already enabled", Message)
	AssertEqual(1, _LOGGER_REPEAT_STREAKS.Count, "a refused arming keeps the open streaks")
	_LoggerRepeatDisable()
	AssertFalse(_LOGGER_REPEAT_ENABLED)
	AssertEqual(0, _LOGGER_REPEAT_STREAKS.Count)
	_LgRp_Gap(), LoggerInfo("T", "a"), _LgRp_Gap(), LoggerInfo("T", "a")
	AssertEqual(3, _LgRp_Written(Probe), "a disarmed collapser withholds nothing and reports nothing")
	_LoggerFlushRepeats(true)
	AssertEqual(3, _LgRp_Written(Probe))
}
Test("repeat streaks: the collapser is armed once and forgets when disarmed", () => _LgRp_Run(_LgRp_Arming))
