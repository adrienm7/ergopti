; tests/unit/metrics/engine/perf/test_latency_records.ahk

; ==============================================================================
; MODULE: Latency Record Tests
; DESCRIPTION:
; How long each piece of a keystroke took, as the log tells it: at once when it
; was slow, once a minute otherwise, with the operations counted meanwhile.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

#Include %A_ScriptDir%/support/metrics/perf_home.ahk

; What is kept of a segment: "count slow ge1 ge5 ge10 ge50 min max", to 0.1 ms.
_PHB_Sample(Home, Label) {
	if !Home.Stats.Stats.Series.Has(Label)
		return "none"
	Sample := Home.Stats.Stats.Series[Label]
	return Sample.Count . " " . Sample.Slow . " " . Sample.Ge1 . " " . Sample.Ge5 . " " . Sample.Ge10 . " " . Sample.Ge50 . " " . Round(Sample.MinMs, 1) . " " . Round(Sample.MaxMs, 1)
}





; ============================
; ============================
; ======= 1/ A segment =======
; ============================
; ============================

_PHB_Segment(Home) {
	global _HOTPATH_SLOW_MS, _HOTPATH_QPC_FREQ, _HOTPATH_SLOW_MS_BY_SEGMENT
	Close(Label, Ms, Detail*) => (HotPath_LogIfSlow(Label, PerfHome_Open(Home, Ms), Detail*), Home.Tracker.Depth . " " . PerfHome_Logged(Home))
	AssertEqual("0 ", Close("a", 0.5))
	AssertEqual("0 ", Close("a", 4.9))
	AssertEqual("0 WARNING Slow a: 6.00 ms own, 6.00 ms total, parent none (0 similar since the last line).|WARNING Slow a detail: why.", Close("a", 6, "why"))
	AssertEqual("3 1 2 1 0 0 0.5 6.0", _PHB_Sample(Home, "a"))
	AssertEqual("0  1 0 1 1 1 0 20.0 20.0", Close("Tooltip.Build", 20) . " " . _PHB_Sample(Home, "Tooltip.Build"), "a segment with a limit of its own")
	Start := PerfHome_Open(Home, 9)
	HotPath_LogIfSlow("b", PerfHome_Open(Home, 8)), HotPath_LogIfSlow("c", Start)
	AssertEqual("WARNING Slow b: 8.00 ms own, 8.00 ms total, parent c (0 similar since the last line).", PerfHome_Logged(Home))
	Start := PerfHome_Open(Home, 9)
	HotPath_LogIfSlow("b", PerfHome_Ago(0.5))
	AssertEqual("1", Home.Tracker.Depth, "a segment that was not opened closes no other")
	HotPath_LogIfSlow("c", Start), PerfHome_Logged(Home)
	_HOTPATH_QPC_FREQ := 0
	HotPath_LogIfSlow("f", HotPath_Now())
	AssertEqual(PerfClockFrequency() . " 1", _HOTPATH_QPC_FREQ . " " . Home.Stats.Stats.Series["f"].Count, "the counter's speed is asked for once")
	; A key can come before the driver has read its limits.
	Kept := _HOTPATH_SLOW_MS_BY_SEGMENT
	try {
		loop 3 {
			_HOTPATH_SLOW_MS := 5, _HOTPATH_QPC_FREQ := 1, _HOTPATH_SLOW_MS_BY_SEGMENT := Kept
			_PHB_Unset(A_Index)
			AssertEqual("0  none", Close("g", 9) . " " . _PHB_Sample(Home, "g"), "early " . A_Index)
		}
	} finally _HOTPATH_SLOW_MS_BY_SEGMENT := Kept, _HOTPATH_SLOW_MS := 5, _HOTPATH_QPC_FREQ := 1
	loop 33
		HotPath_Now()
	AssertEqual(1, Home.Tracker.Depth)
}
_PHB_Unset(Which) {
	global _HOTPATH_SLOW_MS, _HOTPATH_QPC_FREQ, _HOTPATH_SLOW_MS_BY_SEGMENT
	switch Which {
		case 1: _HOTPATH_SLOW_MS := unset
		case 2: _HOTPATH_QPC_FREQ := unset
		case 3: _HOTPATH_SLOW_MS_BY_SEGMENT := unset
	}
}
Test("Latency records: a slow segment is told, every one is counted (latency-segment)", PerfHome_Run.Bind(_PHB_Segment))

; The message of a refusal of exactly this kind.
_PHB_Refusal(Callback, Kind := "ValueError") {
	try Callback()
	catch Error as Err
		return (Type(Err) == Kind ? "" : Type(Err) . " ") . Err.Message
	return ""
}
_PHB_Limit(Home) {
	global _HOTPATH_SLOW_MS, _TimingsCache
	_HOTPATH_SLOW_MS := 77
	HotPath_LoadTimings()
	AssertEqual(TimingsGet("logger", "hotpath_slow_ms"), _HOTPATH_SLOW_MS)
	Saved := _TimingsCache
	try {
		for Value in [0, -1] {
			_TimingsCache := Map("logger", Map("hotpath_slow_ms", Value, "hotpath_statistics_interval_ms", Value))
			AssertEqual("[logger] hotpath_slow_ms must be positive, got " . Value . ".", _PHB_Refusal(HotPath_LoadTimings))
			AssertEqual("[logger] hotpath_statistics_interval_ms must be positive, got " . Value . ". 0", _PHB_Refusal(HotPath_StartStatistics) . " " . Home.Stats.Started)
		}
		AssertEqual(Saved["logger"]["hotpath_slow_ms"], _HOTPATH_SLOW_MS, "the last good one stays")
		_TimingsCache := Map("logger", Map("hotpath_statistics_interval_ms", 1))
		HotPath_StartStatistics()
		AssertTrue(HotPath_StopStatistics(), "one millisecond is the shortest")
	} finally _TimingsCache := Saved
}
Test("Latency records: the limit is the one the three systems share (latency-limit)", PerfHome_Run.Bind(_PHB_Limit))

_PHB_Spans(Home) {
	global _LOGGER_DEBUG_ENABLED, _HOTPATH_QPC_FREQ
	Before := PerfClockTicks(), Stamp := HotPath_SpanTrace("a.b")
	AssertTrue(Stamp >= Before && Stamp <= PerfClockTicks())
	AssertEqual("TRACE a.b… 0", PerfHome_Logged(Home) . " " . Home.Tracker.Depth)
	AssertEqual("12.00 DONE a.b done in 12.00 ms.", Format("{:.2f}", HotPath_SpanDone("a.b", PerfHome_Ago(12))) . " " . PerfHome_Logged(Home))
	HotPath_SpanDone("a.b", PerfHome_Ago(1.234), "two rows")
	AssertEqual("DONE a.b done in 1.23 ms (two rows).", PerfHome_Logged(Home))
	HotPath_SpanDone("a.b", PerfHome_Ago(1), 5)
	AssertEqual("DONE a.b done in 1.00 ms.", PerfHome_Logged(Home))
	_LOGGER_DEBUG_ENABLED := false
	AssertTrue(HotPath_SpanTrace("a.b") >= Stamp)
	AssertEqual("0.0 ", HotPath_SpanDone("a.b", PerfHome_Ago(12)) . " " . PerfHome_Logged(Home))
	_LOGGER_DEBUG_ENABLED := true, _HOTPATH_QPC_FREQ := 0
	HotPath_SpanDone("a.b", PerfClockTicks())
	AssertEqual(PerfClockFrequency(), _HOTPATH_QPC_FREQ)
}
Test("Latency records: a span is a pair of lines in a detailed log (latency-spans)", PerfHome_Run.Bind(_PHB_Spans))

_PHB_Steps(Home) {
	global _HOTPATH_QPC_FREQ
	Marks := HotPath_BreakdownBegin(), Other := HotPath_BreakdownBegin()
	AssertEqual("0 ", Marks.Length . " " . HotPath_BreakdownDetail(Marks))
	HotPath_BreakdownMark("one", PerfHome_Open(Home, 1.5), Marks), HotPath_BreakdownMark("two", PerfHome_Open(Home, 7), Marks), HotPath_BreakdownMark("far", PerfHome_Open(Home, 3), Other)
	AssertEqual("0 1 0 1 0 0 0 1.5 1.5|1 1 1 1 0 0 7.0 7.0", Home.Tracker.Depth . " " . _PHB_Sample(Home, "Substep.one") . "|" . _PHB_Sample(Home, "Substep.two"))
	AssertEqual("", PerfHome_Logged(Home), "a step is told with its whole")
	AssertEqual("one 1.5 ms + two 7.0 ms||1", RegExReplace(HotPath_BreakdownDetail(Marks), "(\.\d)0 ", "$1 ") . "|" . HotPath_BreakdownDetail(Marks) . "|" . Other.Length)
	loop 25
		HotPath_BreakdownMark("s", PerfHome_Open(Home, 1), Marks)
	AssertEqual("24 24 0", Marks.Length . " " . Home.Stats.Stats.Series["Substep.s"].Count . " " . Home.Tracker.Depth, "twenty-four at most, each closed")
	Marks := [], _HOTPATH_QPC_FREQ := 0
	Start := HotPath_Now()
	HotPath_BreakdownMark("s", Start, Marks), After := PerfClockTicks()
	AssertEqual(PerfClockFrequency(), _HOTPATH_QPC_FREQ)
	AssertTrue(Marks[1].Ms <= (After - Start) / _HOTPATH_QPC_FREQ * 1000)
	_PHB_Unset(1)
	HotPath_BreakdownMark("early", HotPath_Now(), Marks)
	AssertEqual("2 none", Marks.Length . " " . _PHB_Sample(Home, "Substep.early"))
	AssertThrows(() => HotPath_BreakdownDetail(0)), AssertThrows(() => _HotPathBreakdown([], "other"))
	AssertEqual("Hot-path breakdown requires an owned marks array.", _PHB_Refusal(() => HotPath_BreakdownDetail(0), "TypeError"))
	AssertEqual("Unknown hot-path breakdown operation.", _PHB_Refusal(() => _HotPathBreakdown([], "other")))
	Marks := []
	loop 25
		AssertEqual("", _HotPathBreakdown(Marks, "mark"), "only the end of a whole answers a text")
	AssertEqual(" ", SubStr(HotPath_BreakdownDetail(Marks), 1, 1), "a step without a name is told without one")
}
Test("Latency records: a whole tells its steps (latency-steps)", PerfHome_Run.Bind(_PHB_Steps))





; ==============================
; ==============================
; ======= 2/ Each minute =======
; ==============================
; ==============================

_PHB_Kept(Home) {
	for Wrong in [0, -1, "4", 1.5]
		AssertEqual("Latency statistics limit must be a positive integer", _PHB_Refusal(HotPathLatencyStatistics.Call.Bind(HotPathLatencyStatistics, Wrong)))
	AssertEqual("128 1", HotPathLatencyStatistics().Limit . " " . HotPathLatencyStatistics(1).Limit)
	loop 8
		HotPath_RecordLatency("l" . A_Index, 0.5, 5)
	HotPath_RecordLatency("l9", 0.5, 5), HotPath_RecordLatency("l10", 7, 5)
	AssertEqual("8 2 WARNING Latency statistics label capacity reached; refused samples are counted.", Home.Stats.Stats.Series.Count . " " . Home.Stats.Stats.Refused . " " . PerfHome_Logged(Home), "said once")
	for Ms in [0.2, 0.7, 49.9, 10, 1]
		HotPath_RecordLatency("l1", Ms, 5)
	AssertEqual("6 2 3 2 2 0 0.2 49.9 62.3", _PHB_Sample(Home, "l1") . " " . Round(Home.Stats.Stats.Series["l1"].TotalMs, 1))
	for Mode in [50, "Off"] {
		Previous := Critical(Mode), Before := A_IsCritical
		HotPath_RecordLatency("l1", 9, 5), After := A_IsCritical, Critical(Previous)
		AssertEqual(Before, After)
	}
}
Test("Latency records: a bounded number of segments is kept (latency-kept)", PerfHome_Run.Bind(_PHB_Kept))

_PHB_Minute(Home) {
	HotPath_RecordLatency("a", 0.5, 5)
	HotPath_FlushStatistics()
	AssertEqual("1  0", Home.Stats.Stats.Series.Count . " " . PerfHome_Logged(Home) . " " . HotPath_StopStatistics(), "nothing before the start")
	HotPath_StartStatistics()
	AssertEqual("INFO Latency statistics started (interval=" . TimingsGet("logger", "hotpath_statistics_interval_ms") . " ms, labels=8). 1", PerfHome_Logged(Home) . " " . Home.Stats.Started)
	AssertEqual("Latency statistics already started", _PHB_Refusal(HotPath_StartStatistics, "Error"))
	HotPath_RecordLatency("a", 60, 5), HotPath_RecordLatency("b", 1, 5), Home.Stats.Stats.Refused := 3
	HotPath_Now(), HotPath_Now(), PerfHome_Logged(Home)
	HotPath_FlushStatistics()
	Text := PerfHome_Logged(Home)
	AssertContains(Text, "|INFO Latency 'a': count=2, mean=30.2500 ms, min=0.5000 ms, max=60.0000 ms, slow=1, ge1=1, ge5=1, ge10=1, ge50=1.|INFO Latency 'b': count=1, mean=1.0000 ms, min=1.0000 ms, max=1.0000 ms, slow=0, ge1=1, ge5=0, ge10=0, ge50=0."
		. "|WARNING Latency statistics refused 3 samples beyond its label capacity.")
	AssertContains(Text, "hotpath.frames_swept=2", "what was left open is counted")
	AssertEqual("0 0 8 0", Home.Stats.Stats.Series.Count . " " . Home.Stats.Stats.Refused . " " . Home.Stats.Stats.Limit . " " . Home.Tracker.Depth)
	Kept := Home.Stats.Stats
	HotPath_FlushStatistics()
	Text := PerfHome_Logged(Home)
	AssertEqual("1 0 0", (Home.Stats.Stats == Kept) . " " . InStr(Text, "Latency") . " " . InStr(Text, "frames_swept"))
	Home.Stats.Stats.Refused := 1
	HotPath_FlushStatistics()
	AssertContains(PerfHome_Logged(Home), "WARNING Latency statistics refused 1 samples")
	HotPath_RecordLatency("a", 0.5, 5), HotPath_FlushStatistics()
	Text := PerfHome_Logged(Home)
	AssertEqual("1 0", (InStr(Text, "INFO Latency 'a': count=1") > 0) . " " . InStr(Text, "refused"), "nothing refused, nothing said of it")
	AssertEqual("1 0 0", HotPath_StopStatistics() . " " . Home.Stats.Started . " " . Home.Stats.Timer)
	AssertTrue(RegExMatch(PerfHome_Logged(Home), "INFO Latency statistics stopped\.$"))
}
Test("Latency records: the minute's figures are told and start over (latency-minute)", PerfHome_Run.Bind(_PHB_Minute))

_PHB_Phases(Home) {
	; Counters or phases that cannot be told do not keep the latencies back.
	HotPath_StartStatistics(), HotPath_RecordLatency("a", 0.5, 5)
	Kept := Home.Counters.Counts, Home.Counters.Counts := 0, PerfHome_Logged(Home)
	try HotPath_FlushStatistics()
	finally Home.Counters.Counts := Kept
	Text := PerfHome_Logged(Home)
	AssertContains(Text, "ERROR Interval counters could not be published: "), AssertContains(Text, "INFO Latency 'a': count=1")
	Store := PhaseStats(), Clock := Store.NowMsFn
	Failing(*) {
		throw Error("no clock")
	}
	Store.NowMsFn := Failing, HotPath_RecordLatency("b", 0.5, 5)
	try HotPath_FlushStatistics()
	finally Store.NowMsFn := Clock
	Text := PerfHome_Logged(Home)
	AssertContains(Text, "ERROR Phase summary could not be published: no clock."), AssertContains(Text, "INFO Latency 'b': count=1")
}
Test("Latency records: one summary that fails keeps no other back (latency-failures)", PerfHome_Run.Bind(_PHB_Phases))





; =============================
; =============================
; ======= 3/ Operations =======
; =============================
; =============================

_PHB_Stages(Home) {
	global _HOTPATH_QPC_FREQ, _LOGGER_DEBUG_ENABLED
	Before := PerfClockTicks(), Start := PerfStage_Begin()
	AssertTrue(Start >= Before && Start <= PerfClockTicks())
	AssertEqual("3000", PerfElapsedUs(PerfHome_Ago(3)))
	AssertEqual("6.00 DEBUG Stage 's' took 6.000 ms (count=4).", Format("{:.2f}", PerfStage_End("s", PerfHome_Ago(6), 4)) . " " . PerfHome_Logged(Home))
	AssertEqual("1 1 1 1 0 0 6.0 6.0 6000", _PHB_Sample(Home, "s") . " " . Home.Counters.Counts["us.s"])
	_LOGGER_DEBUG_ENABLED := false
	PerfStage_End("s", PerfHome_Ago(2))
	AssertEqual("8000 ", Home.Counters.Counts["us.s"] . " " . PerfHome_Logged(Home))
	_LOGGER_DEBUG_ENABLED := true
	PerfStage_End("s", PerfHome_Ago(2))
	AssertContains(PerfHome_Logged(Home), "(count=-1)")
	for Ask in [() => PerfElapsedUs(PerfClockTicks()), () => PerfStage_End("s", PerfClockTicks())] {
		_HOTPATH_QPC_FREQ := 0
		Ask()
		AssertEqual(PerfClockFrequency(), _HOTPATH_QPC_FREQ)
	}
	_PHB_Unset(1)
	AssertEqual("0.0", PerfStage_End("t", PerfClockTicks()))
	_PHB_Unset(2)
	AssertEqual("0 0.0 none", PerfElapsedUs(0) . " " . PerfStage_End("t", 0) . " " . _PHB_Sample(Home, "t"))
	_HOTPATH_QPC_FREQ := 1
}
Test("Latency records: a stage is timed, counted and told (latency-stages)", PerfHome_Run.Bind(_PHB_Stages))

_PHB_Counters(Home) {
	AssertEqual("| a=1|a=1 b=2 c=3", "|" . PerfCountersText(Map()) . " " . PerfCountersText(Map("a", 1)) . "|" . PerfCountersText(Map("c", 3, "b", 2, "a", 1)))
	AssertEqual("a=1 B=2 c=3", PerfCountersText(Map("B", 2, "a", 1, "c", 3)), "in the order of names, capitals or not")
	AssertEqual("x|y", _PerfJoin(["x", "y"]))
	loop 192
		PerfCount("c" . A_Index, 2)
	AssertEqual("0 0 1 2 5", PerfCount("more") . " " . PerfCount("more") . " " . PerfCount("c1", 3) . " " . Home.Counters.Refused . " " . Home.Counters.Counts["c1"])
	State := PerfProcessState()
	for Name in ["WorkingSetMb", "PeakWorkingSetMb", "PrivateMb", "Handles", "GdiObjects", "UserObjects"]
		AssertTrue(IsNumber(State.%Name%) && State.%Name% >= 0, Name)
}
Test("Latency records: operations are counted under a bounded number of names (latency-counters)", PerfHome_Run.Bind(_PHB_Counters))

_PHB_Published(Home) {
	global _TOML_DocumentParseOwners, _TOML_ParseRepeatOwners, _ConfigTomlSnapshotReadOwners, _ConfigMigrateDeepCompareOwners
	Owners := [_TOML_DocumentParseOwners, _TOML_ParseRepeatOwners["document"], _TOML_ParseRepeatOwners["flat"], _ConfigTomlSnapshotReadOwners, _ConfigMigrateDeepCompareOwners]
	try {
		PerfCount("b"), PerfCount("a", 2), Home.Counters.Refused := 4
		_TOML_DocumentParseOwners := Map("p", 1), _TOML_ParseRepeatOwners["document"] := Map("q", 2), _TOML_ParseRepeatOwners["flat"] := Map("r", 3), _ConfigTomlSnapshotReadOwners := Map("s", 4), _ConfigMigrateDeepCompareOwners := Map("t", 5)
		Before := A_TickCount
		PerfCounters_Flush()
		After := A_TickCount
		Lines := StrSplit(PerfHome_Logged(Home), "|")
		Expected := ["INFO Interval counters (0 ms): a=2 b=1.", "WARNING Interval counters refused 4 increment(s) beyond the registry capacity.", "INFO Document parses by owner (0 ms): p=1.", "INFO Document re-parses by owner (0 ms): q=2.",
			"INFO Flat re-parses by owner (0 ms): r=3.", "INFO Snapshot reads by owner (0 ms): s=4.", "INFO Registry deep compares by owner (0 ms): t=5."]
		for Line in Expected
			AssertEqual(Line, Lines[A_Index])
		AssertEqual("8 1", Lines.Length . " " . RegExMatch(Lines[8], "^INFO Process state: working_set_mb=[\d.]+ peak_working_set_mb=[\d.]+ private_mb=[\d.]+ handles=\d+ gdi_objects=\d+ user_objects=\d+\. Log volume over 0 s: \w+=\d+.*\.$"), Lines[8])
		AssertEqual("0 0", Home.Counters.Counts.Count . " " . Home.Counters.Refused)
		AssertTrue(Home.Counters.WindowStartMs >= Before && Home.Counters.WindowStartMs <= After, "the next window starts now")
		Home.Counters.Refused := 1, PerfCounters_Flush()
		AssertContains(PerfHome_Logged(Home), "WARNING Interval counters refused 1 increment(s)")
		PerfCount("a"), Began := A_TickCount - 65000, Home.Counters.WindowStartMs := Began
		PerfCounters_Flush()
		After := A_TickCount
		Text := PerfHome_Logged(Home)
		AssertTrue(RegExMatch(Text, "^INFO Interval counters \((\d+) ms\): a=1\.\|INFO Process state: .* over (\d+) s: ", &Told), "nothing else happened: " . Text)
		AssertTrue(Told[1] >= 65000 && Told[1] <= After - Began && Told[2] = Told[1] // 1000, Text)
		for Mode in [50, "Off"] {
			Previous := Critical(Mode), Before := A_IsCritical
			PerfCounters_Flush(), After := A_IsCritical, Critical(Previous)
			AssertEqual(Before, After)
		}
	} finally {
		_TOML_DocumentParseOwners := Owners[1], _TOML_ParseRepeatOwners["document"] := Owners[2], _TOML_ParseRepeatOwners["flat"] := Owners[3], _ConfigTomlSnapshotReadOwners := Owners[4], _ConfigMigrateDeepCompareOwners := Owners[5]
	}
}
Test("Latency records: the counted operations are told by owner (latency-published)", PerfHome_Run.Bind(_PHB_Published))
Test("Latency records: exact times, with no driver around the profiler (latency-alone)", ChildCases_Run.Bind("system\profiler_alone_body.ahk", 22))
