; tests/support/metrics/perf_home.ahk

; ==============================================================================
; MODULE: Profiler Home Fixture
; DESCRIPTION:
; Runs a test body with a profiler of its own: no open segment, empty figures, a
; slow limit of 5 ms and a counter so fast that the few microseconds a test takes
; weigh nothing beside the durations it states. Everything is put back afterwards.
; ==============================================================================

#Requires AutoHotkey v2.0

; Ticks per millisecond of the fixture's counter.
global PERF_HOME_TICKS_PER_MS := 1000000000000000

; @param Body {Func} Called with a Home: Lines, the logged lines; Tracker, Stats
;   and Counters, the profiler's own owners.
PerfHome_Run(Body) {
	global _HOTPATH_QPC_FREQ, _HOTPATH_SLOW_MS, _LOGGER_TEST_SINK, _LOGGER_DEBUG_ENABLED, _LOGGER_INFO_ENABLED, _LOGGER_WARN_ENABLED, _LOGGER_ERROR_ENABLED
	Segments := _HotPathNestingOwner(), Statistics := _HotPathStatisticsOwner(), Counters := _PerfCountersOwner()
	Home := {Lines: [], Tracker: Segments.Tracker, Stats: Statistics, Counters: Counters}
	Saved := [_HOTPATH_QPC_FREQ, IsSet(_HOTPATH_SLOW_MS) ? _HOTPATH_SLOW_MS : "", Home.Tracker.MsPerUnit, Statistics.Stats, Counters.Counts, Counters.Refused, Counters.WindowStartMs, HotPathWinEvents.count]
	Flags := [_LOGGER_TEST_SINK, _LOGGER_DEBUG_ENABLED, _LOGGER_INFO_ENABLED, _LOGGER_WARN_ENABLED, _LOGGER_ERROR_ENABLED]
	try {
		_HotPathResetForTest()
		_HOTPATH_QPC_FREQ := PERF_HOME_TICKS_PER_MS * 1000, _HOTPATH_SLOW_MS := 5, Home.Tracker.MsPerUnit := 1 / PERF_HOME_TICKS_PER_MS
		Statistics.Stats := HotPathLatencyStatistics(8), Counters.Counts := Map(), Counters.Refused := 0, Counters.WindowStartMs := 0, HotPathWinEvents.count := 0
		_LOGGER_DEBUG_ENABLED := _LOGGER_INFO_ENABLED := _LOGGER_WARN_ENABLED := _LOGGER_ERROR_ENABLED := true
		PerfHome_Logged(Home)
		LoggerSetTestSink((Line) => Home.Lines.Push(Line))
		Body.Call(Home)
	} finally {
		if Statistics.Started
			HotPath_StopStatistics()
		LoggerSetTestSink(Flags[1])
		_LOGGER_DEBUG_ENABLED := Flags[2], _LOGGER_INFO_ENABLED := Flags[3], _LOGGER_WARN_ENABLED := Flags[4], _LOGGER_ERROR_ENABLED := Flags[5]
		_HotPathResetForTest()
		_HOTPATH_QPC_FREQ := Saved[1], _HOTPATH_SLOW_MS := Saved[2] = "" ? unset : Saved[2], Home.Tracker.MsPerUnit := Saved[3], Statistics.Stats := Saved[4]
		Counters.Counts := Saved[5], Counters.Refused := Saved[6], Counters.WindowStartMs := Saved[7], HotPathWinEvents.count := Saved[8]
	}
}

; The stamp of a moment this many milliseconds ago.
PerfHome_Ago(Ms) => PerfClockTicks() - Round(Ms * PERF_HOME_TICKS_PER_MS)

; Opens a segment that began this many milliseconds ago.
PerfHome_Open(Home, Ms) {
	Start := PerfHome_Ago(Ms)
	HotPath_Now()
	Home.Tracker.Starts[Home.Tracker.Depth] := Start
	return Start
}

; The profiler's lines since the last call, "LEVEL text", joined with "|".
PerfHome_Logged(Home) {
	global _LOGGER_DEDUP_KEY
	Text := ""
	for Line in Home.Lines
		if RegExMatch(Line, "\[(\w+)\] \[(?:HotPath|Perf|Span|phase_stats)\] (.*)$", &Found)
			Text .= (Text = "" ? "" : "|") . Found[1] . " " . Found[2]
	Home.Lines.Length := 0
	_LOGGER_DEDUP_KEY := ""
	return Text
}
