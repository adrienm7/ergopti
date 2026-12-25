; tests/unit/core/logger/test_line_emission.ahk

; ==============================================================================
; MODULE: Log Line Emission Tests
; DESCRIPTION:
; The exact line each logger variant writes, the queues and counters it reaches,
; the consecutive dedup window and the ring, on a fixed clock and a fixed stamp.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\isolated_logger.ahk





; ===========================
; ===========================
; ======= 1/ Variants =======
; ===========================
; ===========================

_LgEm_Variants(Probe) {
	global _LOGGER_PENDING, _LOGGER_PENDING_ERRORS, LOGGER_RING_BUFFER
	Order := [[LoggerDebug, "DEBUG", "debug"], [LoggerTrace, "TRACE", "debug"], [LoggerDone, "DONE", "debug"],
		[LoggerInfo, "INFO", "info"], [LoggerEvidence, "INFO", "info"], [LoggerStart, "START", "info"],
		[LoggerSuccess, "SUCCESS", "info"], [LoggerWarn, "WARNING", "warn"], [LoggerError, "ERROR", "error"]]
	for Index, Row in Order {
		Before := LoggerVolume()
		Row[1].Call("Tag" . Index, "n={1} {2}", Index, "é")
		Expected := "2026-12-24 10:00:00:000 [" . Row[2] . "] [Tag" . Index . "] n=" . Index . " é"
		AssertEqual(Index, Probe.Lines.Length, Row[2] . " reaches the sink once")
		AssertEqual(Expected, Probe.Lines[Index])
		AssertEqual(Expected, LOGGER_RING_BUFFER[Index])
		AssertEqual(Index, _LOGGER_PENDING.Length)
		AssertEqual(Expected, _LOGGER_PENDING[Index])
		for Field, Count in LoggerVolume()
			AssertEqual(Before[Field] + (Field == Row[3] ? 1 : 0), Count, Row[2] . " counts as " . Field)
	}
	AssertEqual(2, _LOGGER_PENDING_ERRORS.Length, "the errors file receives WARNING and ERROR only")
	AssertEqual(Probe.Lines[8], _LOGGER_PENDING_ERRORS[1])
	AssertEqual(Probe.Lines[9], _LOGGER_PENDING_ERRORS[2])
	_LoggerEmit("NOTICE", "Tag", "unknown level")
	AssertEqual(9, Probe.Lines.Length, "a level nobody declared writes nothing")
}
Test("logger emission: each variant writes its exact line to the queues of its level",
	() => _LogIso_Run(_LgEm_Variants))

_LgEm_Thresholds(Probe) {
	global LOGGER_MIN_LEVEL
	Writers := [LoggerDebug, LoggerTrace, LoggerDone, LoggerInfo, LoggerEvidence, LoggerStart, LoggerSuccess, LoggerWarn, LoggerError]
	; How many of the nine writers pass at each level, the quietest ones last.
	for Row in [["DEBUG", 9], ["TRACE", 9], ["DONE", 9], ["INFO", 6], ["START", 6], ["SUCCESS", 6], ["WARNING", 2],
		["ERROR", 1], ["unknown", 6]] {
		LOGGER_MIN_LEVEL := Row[1]
		_LoggerRefreshFastFlags()
		AssertEqual(Row[2] == 9, LoggerIsDebugEnabled(), "debug at " . Row[1])
		LoggerResetVolume()
		Probe.Lines := []
		for Index, Writer in Writers
			Writer.Call("T" . Index, "at " . Row[1])
		AssertEqual(Row[2], Probe.Lines.Length, "lines written at " . Row[1])
		AssertEqual(9 - Row[2], LoggerVolume()["dropped"], "lines dropped at " . Row[1])
		if Row[2]
			AssertContains(Probe.Lines[1], "[T" . (10 - Row[2]) . "]", "the first writer that passes at " . Row[1])
	}
}
Test("logger emission: the minimum level lets through its own severity and above",
	() => _LogIso_Run(_LgEm_Thresholds))

_LgEm_Bodies(Probe) {
	AssertEqual("braces {1} stay", _LoggerFormatBody("braces {1} stay", []))
	AssertEqual("7 and 7.50", _LoggerFormatBody("{1} and {2:.2f}", [7, 7.5]))
	Failed := _LoggerFormatBody("value {1}", [Map(), 2])
	AssertEqual("value {1}  [!! log format failed: ", SubStr(Failed, 1, 34))
	AssertContains(Failed, " — 2 arg(s) not substituted]")
}
Test("logger emission: a body is substituted, or says why it was not", () => _LogIso_Run(_LgEm_Bodies))

_LgEm_SinkFailure(Probe) {
	global _LOGGER_PENDING
	LoggerSetTestSink(_LgEm_Throw)
	LoggerInfo("T", "kept")
	AssertEqual("2026-12-24 10:00:00:000 [INFO] [T] kept", _LOGGER_PENDING[1], "a failing sink does not lose the line")
	LoggerSetTestSink((Line) => Probe.Lines.Push(Line))
	LoggerInfo("T", "seen")
	LoggerClearTestSink()
	LoggerInfo("T", "unseen")
	AssertEqual(1, Probe.Lines.Length, "a removed sink receives nothing")
	AssertEqual(3, _LOGGER_PENDING.Length)
}
_LgEm_Throw(Line) {
	throw Error("sink refused")
}
Test("logger emission: a refusing sink loses no line", () => _LogIso_Run(_LgEm_SinkFailure))





; =========================================
; =========================================
; ======= 2/ Consecutive duplicates =======
; =========================================
; =========================================

_LgEm_DedupWindow(Probe) {
	LoggerWarn("T", "same")
	Probe.Now += 4999
	LoggerWarn("T", "same")
	_LogIso_Lines(["[WARNING] [T] same"], Probe.Lines, "a repeat within 5000 ms is withheld")
	AssertEqual(1, LoggerVolume()["suppressed"])
	Probe.Now += 1
	LoggerWarn("T", "same")
	_LogIso_Lines(["[WARNING] [T] same", "[WARNING] [logger] ↑ 1 identical line suppressed", "[WARNING] [T] same"],
		Probe.Lines, "the window ends at 5000 ms after the written line")
	LoggerWarn("T", "same"), LoggerWarn("T", "same")
	LoggerInfo("T", "other")
	_LogIso_Lines(["[WARNING] [T] same", "[WARNING] [logger] ↑ 1 identical line suppressed", "[WARNING] [T] same",
		"[WARNING] [logger] ↑ 2 identical lines suppressed", "[INFO] [T] other"], Probe.Lines, "another line closes the streak")
	AssertEqual("debug=0 info=1 warn=4 error=0 dropped=0 suppressed=3 collapsed=0", LoggerVolumeText(LoggerVolume()))
	LoggerInfo("T", "third")
	AssertEqual(6, Probe.Lines.Length, "a closed streak is summarised once")
}
Test("logger emission: identical lines are withheld for 5000 ms and then counted",
	() => _LogIso_Run(_LgEm_DedupWindow))

_LgEm_DedupIdentity(Probe) {
	LoggerInfo("T", "same"), LoggerWarn("T", "same"), LoggerWarn("U", "same"), LoggerWarn("U", "Same")
	AssertEqual(4, Probe.Lines.Length, "level, tag and case each make another line")
	LoggerWarn("U", "Same"), LoggerEvidence("U", "e"), LoggerEvidence("U", "e")
	_LogIso_Lines(["[INFO] [T] same", "[WARNING] [T] same", "[WARNING] [U] same", "[WARNING] [U] Same",
		"[WARNING] [logger] ↑ 1 identical line suppressed", "[INFO] [U] e", "[INFO] [U] e"], Probe.Lines,
		"an evidence record closes a streak and is never withheld")
}
Test("logger emission: only the same level, tag and text is a duplicate", () => _LogIso_Run(_LgEm_DedupIdentity))

_LgEm_DedupQueues(Probe) {
	global _LOGGER_PENDING, _LOGGER_PENDING_ERRORS, LOGGER_RING_BUFFER
	for Row in [["DEBUG", 0], ["INFO", 0], ["WARNING", 1], ["ERROR", 1]] {
		_LOGGER_PENDING := [], _LOGGER_PENDING_ERRORS := [], LOGGER_RING_BUFFER := []
		_LoggerEmitDedupSummary(Row[1], 3)
		_LogIso_Lines(["[" . Row[1] . "] [logger] ↑ 3 identical lines suppressed"], _LOGGER_PENDING, Row[1])
		AssertEqual(_LOGGER_PENDING[1], LOGGER_RING_BUFFER[1])
		AssertEqual(Row[2], _LOGGER_PENDING_ERRORS.Length, Row[1] . " in the errors file")
	}
	AssertEqual("debug=1 info=1 warn=1 error=1 dropped=0 suppressed=0 collapsed=0", LoggerVolumeText(LoggerVolume()))
}
Test("logger emission: a duplicate summary goes where the lines of its level go",
	() => _LogIso_Run(_LgEm_DedupQueues))





; ===========================
; ===========================
; ======= 3/ The ring =======
; ===========================
; ===========================

_LgEm_Ring(Probe) {
	global LOGGER_RING_BUFFER_SIZE
	LOGGER_RING_BUFFER_SIZE := 3
	Expected := ["", "a", "ab", "abc", "bcd", "cde", "def", "efg"]
	for Text in Expected {
		if (A_Index > 1)
			_LoggerPushRing(SubStr("abcdefg", A_Index - 1, 1))
		Joined := ""
		for Line in LoggerRingBufferSnapshot()
			Joined .= Line
		AssertEqual(Text, Joined, "after " . (A_Index - 1) . " lines")
	}
}
Test("logger ring: a snapshot is the last lines, oldest first", () => _LogIso_Run(_LgEm_Ring))





; =================================
; =================================
; ======= 4/ Volume figures =======
; =================================
; =================================

_LgEm_VolumeIntervals(Probe) {
	LoggerInfo("T", "a"), LoggerWarn("T", "b")
	AssertEqual("debug=0 info=1 warn=1 error=0 dropped=0 suppressed=0 collapsed=0", LoggerVolumeText(LoggerVolumeInterval()))
	LoggerInfo("T", "c")
	AssertEqual("debug=0 info=1 warn=0 error=0 dropped=0 suppressed=0 collapsed=0", LoggerVolumeText(LoggerVolumeInterval()))
	AssertEqual("debug=0 info=2 warn=1 error=0 dropped=0 suppressed=0 collapsed=0", LoggerVolumeText(LoggerVolume()))
	Copy := LoggerVolume()
	Copy["info"] := 99
	AssertEqual(2, LoggerVolume()["info"], "the caller's copy is its own")
	LoggerResetVolume()
	AssertEqual("debug=0 info=0 warn=0 error=0 dropped=0 suppressed=0 collapsed=0", LoggerVolumeText(LoggerVolume()))
	AssertEqual("debug=0 info=0 warn=0 error=0 dropped=0 suppressed=0 collapsed=0", LoggerVolumeText(LoggerVolumeInterval()),
		"a reset also restarts the interval")
	AssertEqual("debug=0 info=5 warn=0 error=0 dropped=0 suppressed=0 collapsed=0", LoggerVolumeText(Map("info", 5)))
}
Test("logger volume: an interval counts what was written since the last one", () => _LogIso_Run(_LgEm_VolumeIntervals))
