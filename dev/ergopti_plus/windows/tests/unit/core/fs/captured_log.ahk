; tests/unit/core/fs/captured_log.ahk

; ==============================================================================
; MODULE: Captured Log Fixture
; DESCRIPTION:
; Runs one body with the logger's test sink and returns the lines it wrote, for
; the core/fs, core/network and core/crypto behaviour tests. A refusal nobody can
; read in the log is a silent failure, so those tests compare the lines.
;
; FEATURES & RATIONALE:
; 1. Every level is on and the repeat collapser is off during the body, so the
;    result does not depend on the test that ran before.
; 2. The logger state is put back on every path, a throwing body included.
; ==============================================================================

#Requires AutoHotkey v2.0

; @param Body {Func} Called once, without parameters.
; @returns {Array} The logged lines, oldest first.
CoreCapturedLog(Body) {
	global _LOGGER_TEST_SINK, _LOGGER_DEBUG_ENABLED, _LOGGER_INFO_ENABLED, _LOGGER_WARN_ENABLED
	global _LOGGER_ERROR_ENABLED, _LOGGER_REPEAT_ENABLED, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
	global _LOGGER_DEDUP_LEVEL, _LastErrTime
	Saved := [_LOGGER_TEST_SINK, _LOGGER_DEBUG_ENABLED, _LOGGER_INFO_ENABLED, _LOGGER_WARN_ENABLED,
		_LOGGER_ERROR_ENABLED, _LOGGER_REPEAT_ENABLED, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT,
		_LOGGER_DEDUP_LEVEL, _LastErrTime]
	Lines := []
	try {
		LoggerSetTestSink((Line) => Lines.Push(Line))
		_LOGGER_DEBUG_ENABLED := true, _LOGGER_INFO_ENABLED := true
		_LOGGER_WARN_ENABLED := true, _LOGGER_ERROR_ENABLED := true
		_LOGGER_REPEAT_ENABLED := false
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		Body.Call()
	} finally {
		_LOGGER_TEST_SINK := Saved[1]
		_LOGGER_DEBUG_ENABLED := Saved[2], _LOGGER_INFO_ENABLED := Saved[3]
		_LOGGER_WARN_ENABLED := Saved[4], _LOGGER_ERROR_ENABLED := Saved[5]
		_LOGGER_REPEAT_ENABLED := Saved[6]
		_LOGGER_DEDUP_KEY := Saved[7], _LOGGER_DEDUP_COUNT := Saved[8]
		_LOGGER_DEDUP_LEVEL := Saved[9], _LastErrTime := Saved[10]
	}
	return Lines
}

; How many lines hold every given text, compared with their case.
; @param Lines {Array} From CoreCapturedLog.
; @param Texts {String} The texts one line must hold together.
; @returns {Integer}
CoreCapturedLogCount(Lines, Texts*) {
	Count := 0
	for Line in Lines {
		Holds := true
		for Text in Texts
			Holds := Holds && InStr(Line, Text, true) > 0
		Count += Holds ? 1 : 0
	}
	return Count
}
