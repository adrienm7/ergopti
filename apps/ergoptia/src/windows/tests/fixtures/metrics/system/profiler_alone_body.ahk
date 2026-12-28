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

global Ticks := 1000, Speed := 1000

; The counter is called by its address; every other question about the process is refused.
DllCall(Target, Parts*) {
	if Target is Integer || Target == "QueryPerformanceFrequency" {
		Place := Parts[2], %Place% := Target is Integer ? Ticks : Speed
		return 1
	}
	return Target ~= "^Get(ModuleHandle|ProcAddress)$" ? 9 : 0
}
SetTimer(Callback, Period, Priority := 0) => Called("timer", Callback, Period, Priority)
TimingsGet(Section, Key) => Child.answers.Get(Key, 60000)
LoggerTrace(Tag, Message, Values*) => Child_Log("trace", Tag, Message, Values*)
LoggerEvidence(Tag, Message, Values*) => Child_Log("evidence", Tag, Message, Values*)
LoggerIsDebugEnabled() => false
LoggerVolumeInterval() => 0
LoggerVolumeText(Volume) => "lines=0"

#Include ../../../../metrics/engine/perf/hotpath_profiler.ahk

Reset() {
	global Speed := 1000, _HOTPATH_QPC_FREQ := 0, _HOTPATH_SLOW_MS := 5
	_HotPathResetForTest()
}

Pass(Ms) {
	global Ticks += Ms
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





; ==============================
; ==============================
; ======= 2/ Each minute =======
; ==============================
; ==============================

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

Child_RunCases(Reset, Case_Early, Case_Ties, Case_Elapsed, Case_Speeds, Case_Process, Case_Timer)
