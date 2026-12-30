; tests/unit/core/logger/test_clock_and_budget_rules.ahk

; ==============================================================================
; MODULE: Logger Clock And Budget Rule Tests
; DESCRIPTION:
; Literal values for the small owners beside the logger: the wall-clock text and
; its field ranges, the two tick domains, the overrun warning, the registry of
; exact file readers and the lifecycles timed for the keyboard hook guard.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\isolated_logger.ahk

_LgCk_Refusal(Callback) {
	try Callback.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return "accepted"
}





; =============================
; =============================
; ======= 1/ Wall clock =======
; =============================
; =============================

_LgCk_Sample(Changes*) {
	Sample := Map("year", 2026, "month", 12, "day", 24, "hour", 9, "minute", 8, "second", 7, "millisecond", 6)
	loop Changes.Length // 2
		Sample[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
	return Sample
}

_LgCk_WallText(Changes*) {
	return WallClockTimestamp(":", () => _LgCk_Sample(Changes*))
}

_LgCk_WallClock() {
	AssertEqual("2026-12-24 09:08:07:006", _LgCk_WallText())
	AssertEqual("2026-12-24 09:08:07.042", WallClockTimestamp(".", () => _LgCk_Sample("millisecond", 42)))
	; Each neighbouring sample differs by one field: no cached second may survive it.
	for Row in [["second", 8, "2026-12-24 09:08:08:006"], ["minute", 9, "2026-12-24 09:09:07:006"],
		["hour", 10, "2026-12-24 10:08:07:006"], ["day", 25, "2026-12-25 09:08:07:006"],
		["month", 11, "2026-11-24 09:08:07:006"], ["year", 2027, "2027-12-24 09:08:07:006"]] {
		AssertEqual(Row[3], _LgCk_WallText(Row[1], Row[2]))
		AssertEqual("2026-12-24 09:08:07:006", _LgCk_WallText())
	}
	for Row in [["year", 1601, 9999], ["month", 1, 12], ["day", 1, 31], ["hour", 0, 23], ["minute", 0, 59],
		["second", 0, 59], ["millisecond", 0, 999]] {
		Field := Row[1]
		for Accepted in [Row[2], Row[3]]
			AssertEqual(23, StrLen(_LgCk_WallText(Field, Accepted)), Field . " " . Accepted)
		for Refused in [Row[2] - 1, Row[3] + 1] {
			Value := Refused
			AssertEqual("ValueError: Wall-clock capture contains an out-of-range field.",
				_LgCk_Refusal(() => _LgCk_WallText(Field, Value)), Field . " " . Refused)
		}
		AssertEqual("TypeError: Wall-clock capture field must be an integer.", _LgCk_Refusal(() => _LgCk_WallText(Field, "7")))
		Partial := _LgCk_Sample()
		Partial.Delete(Field)
		AssertEqual("TypeError: Wall-clock capture field must be an integer.",
			_LgCk_Refusal(() => WallClockTimestamp(":", () => Partial)), "without " . Field)
	}
	AssertEqual("TypeError: Millisecond separator must be a string.", _LgCk_Refusal(() => WallClockTimestamp(5)))
	AssertEqual("TypeError: Wall-clock capture must return a Map.", _LgCk_Refusal(() => WallClockTimestamp(":", () => 0)))
}
Test("wall clock: one sample gives one text, each field within its range", _LgCk_WallClock)

_LgCk_NativeWallClock() {
	Before := A_Now
	Text := WallClockTimestamp()
	After := A_Now
	AssertTrue(RegExMatch(Text, "^(\d{4})-(\d\d)-(\d\d) (\d\d):(\d\d):(\d\d):(\d{3})$", &Part))
	Seconds := Part[1] . Part[2] . Part[3] . Part[4] . Part[5] . Part[6]
	Assert(Seconds >= Before && Seconds <= After, Text . " is between " . Before . " and " . After)
	Previous := Critical("Off")
	try {
		WallClockTimestamp()
		AssertEqual(0, A_IsCritical, "the caller's interruptibility is put back")
		Critical("On")
		WallClockTimestamp()
		AssertTrue(A_IsCritical)
	} finally
		Critical(Previous)
}
Test("wall clock: the native sample is the local time", _LgCk_NativeWallClock)





; ===============================
; ===============================
; ======= 2/ Tick domains =======
; ===============================
; ===============================

_LgCk_Durations() {
	Duration := "stale"
	for Row in [[0, 0], [1, 1000], [0.25, 250], [0.0004, 0], [0.0006, 1], [4294967, 4294967000], [4294967.295, 4294967295]] {
		AssertEqual(true, TickTryDurationMsFromSeconds(Row[1], &Duration), Row[1] . " s")
		AssertEqual(Row[2], Duration)
	}
	for Bad in [-1, -0.001, 4294967.296, 4294968, "1", "", Map()] {
		Duration := "stale"
		AssertEqual(false, TickTryDurationMsFromSeconds(Bad, &Duration), "case " . A_Index)
		AssertEqual(0, Duration)
	}
}
Test("ticks: seconds become milliseconds up to the 32-bit cap", _LgCk_Durations)

_LgCk_Ticks() {
	AssertEqual(5, TickElapsed(10, 15))
	AssertEqual(7, TickElapsed(0xFFFFFFFE, 5), "across the 32-bit rollover")
	AssertEqual(0, TickElapsed(0, 0x100000000), "a whole cycle is invisible to the 32-bit domain")
	for Row in [[99, false, 1], [100, true, 0], [101, true, 0]] {
		AssertEqual(Row[2], TickExpired(1000, 100, 1000 + Row[1]))
		AssertEqual(Row[3], TickRemaining(1000, 100, 1000 + Row[1]))
		AssertEqual(Row[2], TickExpired64(1000, 100, 1000 + Row[1]))
		AssertEqual(Row[3], TickRemaining64(1000, 100, 1000 + Row[1]))
	}
	AssertEqual(0x100000000, TickElapsed64(0, 0x100000000))
	AssertEqual(0, TickElapsed64(5, 5))
	AssertEqual(true, TickExpired64(5, 0, 5), "no duration is expired at once")
	; The default is the current tick: each answer lies between two readings of it.
	Age := 700, Origin := A_TickCount - Age
	Elapsed := [TickElapsed(Origin), TickElapsed64(Origin)]
	Left := [TickRemaining(Origin, 900000), TickRemaining64(Origin, 900000)]
	Oldest := A_TickCount - Origin
	for Index, Value in Elapsed {
		Assert(Value >= Age && Value <= Oldest, "the current tick is the default")
		Assert(Left[Index] <= 900000 - Age && Left[Index] >= 900000 - Oldest)
	}
	AssertEqual(true, TickExpired(Origin, Age))
	AssertEqual(false, TickExpired(Origin, 900000))
	AssertEqual(true, TickExpired64(Origin, Age))
	AssertEqual(false, TickExpired64(Origin, 900000))
	Ticks := "ValueError: Monotonic ticks must be nonnegative Integers with current tick at or after origin."
	for Bad in [[-1, 5], ["1", 5], [1.0, 5], [6, 5], [1, 5.0], [1, "5"]]
		AssertEqual(Ticks, _LgCk_Refusal(TickElapsed64.Bind(Bad*)), "case " . A_Index)
	for Reader in [TickExpired64, TickRemaining64]
		for Bad in [-1, 1.0, "1"]
			AssertEqual("ValueError: Monotonic duration must be a nonnegative Integer.", _LgCk_Refusal(Reader.Bind(1, Bad, 5)))
}
Test("ticks: both domains expire exactly at the duration", _LgCk_Ticks)





; ===========================================
; ===========================================
; ======= 3/ Budgets and file readers =======
; ===========================================
; ===========================================

_LgCk_Budget(Probe) {
	AssertEqual(false, PerfBudget_Report("Tag", "boot", 100, 100), "within its budget")
	AssertEqual(false, PerfBudget_Report("Tag", "boot", 0, 0.5))
	AssertEqual(0, Probe.Lines.Length)
	AssertEqual(true, PerfBudget_Report("Tag", "llm.a_b:c-D9", 100.6, 99.9))
	AssertEqual(true, PerfBudget_Report("Tag", "boot", 101, 100))
	_LogIso_Lines(["[WARNING] [Tag] Over budget: llm.a_b:c-D9 took 101 ms (budget 99 ms).",
		"[WARNING] [Tag] Over budget: boot took 101 ms (budget 100 ms)."], Probe.Lines, "an overrun is one warning")
	for Row in [["a b", 1, 1, "the measure must be a closed code, got a b"], ["", 1, 1, "the measure must be a closed code, got "],
		["C:\x", 1, 1, "the measure must be a closed code, got C:\x"],
		["boot", -1, 1, "ElapsedMs must be a nonnegative number"], ["boot", "x", 1, "ElapsedMs must be a nonnegative number"],
		["boot", 1, 0, "BudgetMs must be positive"], ["boot", 1, "x", "BudgetMs must be positive"]]
		AssertEqual("ValueError: PerfBudget_Report: " . Row[4], _LgCk_Refusal(PerfBudget_Report.Bind("Tag", Row[1], Row[2], Row[3])))
}
Test("perf budget: only a measure over its budget writes the warning", () => _LogIso_Run(_LgCk_Budget))

_LgCk_Readers() {
	Path := "C:/Dir/Reader-Rules.toml"
	AssertEqual("c:\dir\reader-rules.toml", FileReadActivityKey(Path))
	AssertFalse(FileReadActivityBusy(), "no reader before the test")
	First := FileReadActivityEnter(Path), Second := FileReadActivityEnter("c:\DIR\reader-rules.toml")
	try {
		AssertTrue(FileReadActivityBusy())
		AssertTrue(FileReadActivityBusy("C:\dir\READER-rules.toml"), "one file has one key")
		AssertFalse(FileReadActivityBusy("C:\dir\other.toml"))
		Bound := "ValueError: An exact reader handle can only be bound once."
		AssertEqual(Bound, _LgCk_Refusal(() => FileReadActivityBind(First, -1)), "an invalid handle")
		FileReadActivityBind(First, 40)
		AssertEqual(40, _FileReadActivityState().owners[ObjPtr(First)].handle)
		AssertEqual(Path, _FileReadActivityState().owners[ObjPtr(First)].path)
		AssertEqual(-1, _FileReadActivityState().owners[ObjPtr(Second)].handle)
		AssertEqual(Bound, _LgCk_Refusal(() => FileReadActivityBind(First, 41)))
		AssertEqual(true, FileReadActivityLeave(First))
		AssertTrue(FileReadActivityBusy(Path), "the other reader is still there")
		AssertEqual(false, FileReadActivityLeave(First), "a reader leaves once")
		AssertEqual("ValueError: The exact reader no longer owns its activity.", _LgCk_Refusal(() => FileReadActivityBind(First, 42)))
	} finally {
		FileReadActivityLeave(First)
		Left := FileReadActivityLeave(Second)
	}
	AssertEqual(true, Left)
	AssertFalse(FileReadActivityBusy(Path))
	AssertFalse(FileReadActivityBusy())
	AssertEqual(false, FileReadActivityLeave(0))
	AssertEqual(false, FileReadActivityLeave({}))
	AssertEqual("ValueError: The exact reader no longer owns its activity.", _LgCk_Refusal(() => FileReadActivityBind({}, 1)))
	AssertEqual("ValueError: The exact reader no longer owns its activity.", _LgCk_Refusal(() => FileReadActivityBind(5, 1)))
	AssertEqual("ValueError: An exact reader requires a nonempty path.", _LgCk_Refusal(() => FileReadActivityEnter("")))
}
Test("file readers: a path is busy until each of its readers has left", _LgCk_Readers)





; ==================================
; ==================================
; ======= 4/ Lifecycle times =======
; ==================================
; ==================================

; Runs Body(Owner) on an empty lifecycle registry, put back afterwards.
_LgCk_WithLifecycles(Body, Probe) {
	Owner := _LoggerLifecycles()
	Saved := [Owner.Open, Owner.Closed, Owner.Kept]
	try {
		Owner.Open := Map(), Owner.Closed := []
		Body.Call(Owner)
	} finally
		Owner.Open := Saved[1], Owner.Closed := Saved[2], Owner.Kept := Saved[3]
}

_LgCk_Closed(Tag, Ms) {
	return { Tag: Tag, Msg: "m " . Tag, Ms: Ms, Running: false }
}

_LgCk_Describe(Found) {
	return IsObject(Found) ? Found.Tag . "|" . Found.Msg . "|" . Found.Ms . "|" . (Found.Running ? "running" : "closed") : "none"
}

_LgCk_Longest(Owner) {
	Open(Tag, Start) => Owner.Open[Tag] := { Msg: "m " . Tag, Start: Start }
	AssertEqual("none", _LgCk_Describe(LoggerTakeLongestLifecycle(1000, 100)))
	for Row in [[0, "B|m B|20|closed"], [20, "B|m B|20|closed"], [19, "C|m C|15|closed"], [9, "none"]] {
		Owner.Closed := [_LgCk_Closed("A", 10), _LgCk_Closed("B", 20), _LgCk_Closed("C", 15)]
		AssertEqual(Row[2], _LgCk_Describe(LoggerTakeLongestLifecycle(1000, 100, Row[1])), "at most " . Row[1])
		AssertEqual(0, Owner.Closed.Length, "a take forgets the closed ones")
	}
	Open("O", 900), Open("P", 950)
	for Row in [[100, 0, "O|m O|100|running"], [99, 0, "P|m P|50|running"], [100, 100, "O|m O|100|running"],
		[100, 99, "P|m P|50|running"], [49, 0, "none"], [100, 49, "none"]]
		AssertEqual(Row[3], _LgCk_Describe(LoggerTakeLongestLifecycle(1000, Row[1], Row[2])), "window " . Row[1] . " max " . Row[2])
	AssertEqual(2, Owner.Open.Count, "an open one stays open")
	Owner.Closed := [_LgCk_Closed("A", 99)]
	AssertEqual("O|m O|100|running", _LgCk_Describe(LoggerTakeLongestLifecycle(1000, 100)))
	Owner.Closed := [_LgCk_Closed("A", 101)]
	AssertEqual("A|m A|101|closed", _LgCk_Describe(LoggerTakeLongestLifecycle(1000, 100)))
}
Test("lifecycles: the longest one of the window is named", () => _LogIso_Run(_LgCk_WithLifecycles.Bind(_LgCk_Longest)))

_LgCk_Pairs(Owner) {
	global _LOGGER_INFO_ENABLED, _LOGGER_ERROR_ENABLED
	; At a level that writes neither half, the guard still needs the times.
	_LOGGER_INFO_ENABLED := false, _LOGGER_ERROR_ENABLED := false
	Before := BootClockWallMs()
	LoggerStart("T", "Work {1}…", 1)
	After := BootClockWallMs()
	AssertEqual("Work {1}…", Owner.Open["T"].Msg)
	Assert(Owner.Open["T"].Start >= Before - 0.01 && Owner.Open["T"].Start <= After + 0.01, "on the performance counter, in ms")
	Owner.Open["T"].Start -= 5000
	Opened := Owner.Open["T"].Start
	LoggerSuccess("T", "Worked.")
	Longest := BootClockWallMs() - Opened
	AssertEqual(0, Owner.Open.Count)
	AssertEqual(1, Owner.Closed.Length)
	AssertEqual("T", Owner.Closed[1].Tag)
	AssertEqual("Work {1}…", Owner.Closed[1].Msg)
	AssertEqual(false, Owner.Closed[1].Running)
	Assert(Owner.Closed[1].Ms >= 5000 && Owner.Closed[1].Ms <= Longest + 0.01, "from its start to its end")
	LoggerSuccess("T", "Worked."), LoggerError("U", "Failed.")
	AssertEqual(1, Owner.Closed.Length, "an end without its start is no lifecycle")
	LoggerStart("U", "Other…"), LoggerError("U", "Failed.")
	AssertEqual(2, Owner.Closed.Length, "an error ends a lifecycle too")
	AssertEqual(32, _LoggerLifecyclesNew().Kept)
	Owner.Kept := 3
	Owner.Closed := [_LgCk_Closed("A", 9000000), _LgCk_Closed("B", 1000000)]
	LoggerStart("C", "c"), Owner.Open["C"].Start -= 5000000, LoggerSuccess("C", "c")
	AssertEqual(3, Owner.Closed.Length, "up to its limit, every closed one is kept")
	LoggerStart("D", "d"), Owner.Open["D"].Start -= 3000000, LoggerSuccess("D", "d")
	Tags := ""
	for Kept in Owner.Closed
		Tags .= Kept.Tag
	AssertEqual("ACD", Tags, "past it, the shortest goes")
}
Test("lifecycles: a start and its end are timed whatever the level", () => _LogIso_Run(_LgCk_WithLifecycles.Bind(_LgCk_Pairs)))
