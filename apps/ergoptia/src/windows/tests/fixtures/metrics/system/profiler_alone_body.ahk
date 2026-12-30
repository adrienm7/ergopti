; tests/fixtures/metrics/system/profiler_alone_body.ahk

; ==============================================================================
; MODULE: Profiler Alone Child
; DESCRIPTION:
; The profiler in a process that holds neither the settings readers nor the
; logger's flags, over a clock that only moves when a case says so: one tick is
; one millisecond.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk

global Ticks := 1000, Speed := 1000, Protections := 0

; The counter is called by its address; every other question about the process is refused.
DllCall(Target, Parts*) {
	if Target is Integer || Target == "QueryPerformanceFrequency" {
		Place := Parts[2], %Place% := Target is Integer ? Ticks : Speed
		return 1
	}
	return Target ~= "^Get(ModuleHandle|ProcAddress)$" ? 9 : 0
}
; Counts the times a thread asked not to be interrupted, and gave that back.
Critical(Mode) {
	global Protections += 1
	return 0
}
SetTimer(Callback, Period, Priority := 0) => Called("timer", Callback, Period, Priority)
TimingsGet(Section, Key) => Child.answers.Get(Key, 60000)
LoggerTrace(Tag, Message, Values*) => Child_Log("trace", Tag, Message, Values*)
LoggerEvidence(Tag, Message, Values*) => Child_Log("evidence", Tag, Message, Values*)
LoggerIsDebugEnabled() => false
LoggerVolumeInterval() => 0
LoggerVolumeText(Volume) => "lines=0"

#Include ../../../../metrics/engine/perf/hotpath_profiler.ahk

; What the profiler answers before anything ran, asked before the first reset.
global First := HotPath_TakeWinEvents() . " " . HotPath_TakeStallCulprit() . " " . PerfElapsedUs(Ticks - 3)

Reset() {
	global Speed := 1000, _HOTPATH_QPC_FREQ := 0, _HOTPATH_SLOW_MS := 5
	_HotPathResetForTest()
	_HotPathStatisticsOwner().Stats := HotPathLatencyStatistics(), _PerfCountersOwner().Counts := Map()
}

Pass(Ms) {
	global Ticks += Ms
}

; What the log says of a segment that lasts this long.
Took(Name, Ms) {
	Start := HotPath_Now()
	Pass(Ms)
	HotPath_LogIfSlow(Name, Start)
	return Logs()
}

; A stack of its own; Said holds "segment<parent own@time" for each report.
Stack(MsPerUnit := 1) {
	Said := []
	Made := HotPathNesting((Report, Now) => Said.Push(Report.Segment . "<" . Report.Parent . " " . Round(Report.OwnMs, 1) . "@" . Round(Now, 1)), MsPerUnit)
	Made.Said := Said
	return Made
}

; A timer's tick that lasts this long.
Tick(Label, Ms) => HotPath_TimerSpan(Label, (*) => Pass(Ms)).Call()





; =========================
; =========================
; ======= 1/ Clocks =======
; =========================
; =========================

Case_Early() {
	Same("1000 ", HotPath_SpanTrace("a.b") . " " . Logs(), "before the logger is ready a span has only its stamp")
}

Case_Ties() {
	Tick("limit", 5)
	Same("limit 5.0", (Held := HotPath_TakeStallCulprit()).Segment . " " . Held.OwnMs, "a tick at the limit is slow")
	Tick("first", 7), Tick("second", 7)
	HotPath_TimerSpan("third", (*) => (Pass(7), Child.answers["held"] := HotPath_TakeStallCulprit())).Call()
	Same("first", Child.answers["held"].Segment, "of equal ones the first is named")
}

Case_Elapsed() {
	Start := PerfStage_Begin()
	Pass(3000)
	Same(3000000, PerfElapsedUs(Start))
}

; The computer's counter may tell seconds, or not tell its speed at all.
Case_Speeds() {
	global Speed, _HOTPATH_QPC_FREQ
	for Told, Expected in Map(1, "s 3000.0 ms", 0, "s 0.0 ms") {
		Speed := Told, _HOTPATH_QPC_FREQ := 0, Marks := HotPath_BreakdownBegin(), Start := HotPath_Now()
		Pass(3)
		HotPath_BreakdownMark("s", Start, Marks)
		Same(Expected, RegExReplace(HotPath_BreakdownDetail(Marks), "\.0+ ", ".0 "), "speed " . Told)
	}
}



Case_First() {
	Same("0 0 3000", First, "no event, no culprit, and the counter's own speed")
}





; ===========================
; ===========================
; ======= 2/ Segments =======
; ===========================
; ===========================

Case_OwnLimits() {
	for Name, Limit in Map("UIA.SelectionPoll", 60, "Tooltip.Present", 30, "Tooltip.Build", 30) {
		Same("", Took(Name, Limit), Name . " at its limit")
		Same(Format("warn HotPath Slow {1}: {2:.2f} ms own, {2:.2f} ms total, parent none (0 similar since the last line).", Name, Limit + 0.5), Took(Name, Limit + 0.5))
	}
}

Case_SmallestLimit() {
	Child.answers["hotpath_slow_ms"] := 1
	HotPath_LoadTimings()
	Same("", Took("a", 1))
	Same(true, InStr(Took("a", 1.5), "Slow a: 1.50 ms own") > 0, "one millisecond is a limit")
}

Case_Figures() {
	Took("long", 3), Took("short", 0.5)
	Series := _HotPathStatisticsOwner().Stats.Series
	Same("3.0 3.0 0.5 0.5", Series["long"].MinMs . " " . Series["long"].MaxMs . " " . Series["short"].MinMs . " " . Series["short"].MaxMs)
}

; A thread the system protects for its first moments loses that by asking for more:
; the usual segment asks for nothing, even exactly at its limit.
Case_Unprotected() {
	global _HOTPATH_SLOW_MS := 0.5, Protections
	Took("a", 0.25), Before := Protections
	Took("a", 0.25), Took("a", 0.5)
	Same("0 3", Protections - Before . " " . _HotPathStatisticsOwner().Stats.Series["a"].Count)
}

Case_OneMillisecond() {
	Whole := HotPath_Now()
	Took("part", 1), Pass(5)
	HotPath_LogIfSlow("whole", Whole)
	Same("", Logs(), "a part of one millisecond is not its whole's own time")
}

Case_NeverOpened() {
	Start := Ticks
	Pass(0.5)
	HotPath_LogIfSlow("a", Start)
	Same("0 1 ", _HotPathNestingOwner().Tracker.Depth . " " . _HotPathStatisticsOwner().Stats.Series["a"].Count . " " . Logs())
}

Case_EqualSegments() {
	Took("first", 6), Took("second", 6)
	Same("first", HotPath_TakeStallCulprit().Segment, "of equal ones the first is named")
}

Case_Refused() {
	Refusal(Fn) {
		try HotPath_TimerSpan("t", Fn)
		catch TypeError as Thrown
			return Thrown.What . ": " . Thrown.Message
		return "nothing thrown"
	}
	Same("HotPath_TimerSpan: A timer span needs a callable.", Refusal(0))
}

Case_Units() {
	Halves := Stack(0.5)
	Halves.Open(0), Halves.Open(1), Halves.Close("part", 1, 2, 5), Halves.Close("whole", 0, 11, 5)
	Same("whole<none 5.5@5.5", Child_Take(Halves.Said), "half a millisecond is billed to nobody, whatever the unit")
}

Case_ShortAtLimit() {
	Whole := Stack()
	Whole.Open(0), Whole.Open(1), Whole.Close("part", 1, 1.5, 0.5), Whole.Close("whole", 0, 5.5, 5)
	Same("whole<none 5.5@5.5", Child_Take(Whole.Said), "nor is one exactly at its limit")
}

Case_Abandoned() {
	Left := Stack()
	Left.Open(0), Left.Open(1), Left.Open(2), Left.Close("deep", 2, 12, 50), Left.Close("whole", 0, 20, 50)
	Left.Open(30), Left.Open(31), Left.Close("next", 31, 40, 5), Left.Close("whole", 30, 41, 50)
	Same("next<whole 9.0@41.0", Child_Take(Left.Said), "the next one carries nothing of what was left open")
}

Case_TwoSlowParts() {
	Whole := Stack()
	Whole.Open(0), Whole.Open(1), Whole.Close("b", 1, 8, 5), Whole.Open(8), Whole.Close("c", 8, 16, 5), Whole.Close("a", 0, 17, 50)
	Same("b<a 7.0@17.0, c<a 8.0@17.0", Child_Take(Whole.Said), "each slow part is told")
	Whole.Close("other", 20, 30, 5)
	Same("other<none 10.0@30.0", Child_Take(Whole.Said), "one that was not opened has all its time")
}

Case_StartsOver() {
	Took("a", 6), HotPath_Now(), Took("part", 2)
	HotPath_TimerSpan("t", (*) => (_HotPathResetForTest(), Child.answers["held"] := HotPath_TakeStallCulprit())).Call()
	Same(0, Child.answers["held"], "no timer under way")
	Same("warn HotPath Slow a: 6.00 ms own, 6.00 ms total, parent none (0 similar since the last line).", Took("a", 6), "and nothing of the time or the lines before")
}





; ==============================
; ==============================
; ======= 3/ Each minute =======
; ==============================
; ==============================

Case_Full() {
	_HotPathStatisticsOwner().Stats := HotPathLatencyStatistics(1)
	Kept(Name) => (HotPath_RecordLatency(Name, 2, 5), Logs())
	Same("", Kept("a"))
	Same("warn HotPath Latency statistics label capacity reached; refused samples are counted.", Kept("b"))
	Same(" ", Kept("a") . " " . Kept("c"), "said once")
}

Case_Quiet() {
	Start := PerfStage_Begin()
	Pass(2)
	Same("2.0 ", PerfStage_End("s", Start) . " " . Logs(), "a stage writes no line in a log without details")
}

Case_Process() {
	State := PerfProcessState()
	Same("-1 -1 -1 -1", State.WorkingSetMb . " " . State.PeakWorkingSetMb . " " . State.PrivateMb . " " . State.Handles)
	PerfCount("b")
	PerfCounters_Flush()
	Same("evidence Perf Interval counters (0 ms): b=1., evidence Perf Process state: ", SubStr(Text := Logs(), 1, 75),
		"what the process does not hold is left out")
	Same("lines=0.", SubStr(Text, -8))
}

Case_Timer() {
	Same(0, _HotPathStatisticsOwner().Timer)
	HotPath_StartStatistics()
	Same("timer HotPath_FlushStatistics 60000 -1", Calls())
	Same(true, HotPath_StopStatistics())
	Same("timer HotPath_FlushStatistics 0 0", Calls(), "no timer is left behind")
}

Child_RunCases(Reset, Case_Early, Case_Ties, Case_Elapsed, Case_Speeds, Case_First, Case_OwnLimits, Case_SmallestLimit, Case_Figures, Case_Unprotected,
	Case_OneMillisecond, Case_NeverOpened, Case_EqualSegments, Case_Refused, Case_Units, Case_ShortAtLimit, Case_Abandoned,
	Case_TwoSlowParts, Case_StartsOver, Case_Full, Case_Quiet, Case_Process, Case_Timer)
