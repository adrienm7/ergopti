; tests/support/log_capture.ahk

; ==============================================================================
; MODULE: Log Capture
; DESCRIPTION:
; Runs one test body with the real logger writing its lines to an Array as well,
; every level on and no line held back as a repeat, then puts the logger's own
; state back. A test reads what a person would find in the log.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body and returns the lines it logged, each "[LEVEL] [Tag] text".
; @param Body {Func} Called without argument.
; @param DebugOn {Boolean} Whether the DEBUG level is on.
; @returns {Array} The lines, without their time.
TestCaptureLog(Body, DebugOn := true) {
	global _LOGGER_TEST_SINK, _LOGGER_DEBUG_ENABLED, _LOGGER_INFO_ENABLED, _LOGGER_WARN_ENABLED
	global _LOGGER_MIN_SEVERITY, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_LEVEL, _LOGGER_DEDUP_COUNT
	global _LastErrTime, _LOGGER_REPEAT_ENABLED
	Saved := {Sink: _LOGGER_TEST_SINK, Debug: _LOGGER_DEBUG_ENABLED, Info: _LOGGER_INFO_ENABLED,
		Warn: _LOGGER_WARN_ENABLED, Severity: _LOGGER_MIN_SEVERITY, Key: _LOGGER_DEDUP_KEY,
		Level: _LOGGER_DEDUP_LEVEL, Count: _LOGGER_DEDUP_COUNT, Time: _LastErrTime,
		Repeat: _LOGGER_REPEAT_ENABLED}
	Lines := []
	try {
		_LOGGER_DEBUG_ENABLED := DebugOn, _LOGGER_INFO_ENABLED := true, _LOGGER_WARN_ENABLED := true
		_LOGGER_MIN_SEVERITY := 0, _LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		_LOGGER_REPEAT_ENABLED := false
		_LOGGER_TEST_SINK := (Line) => Lines.Push(SubStr(Line, InStr(Line, "[")))
		Body.Call()
	} finally {
		_LOGGER_TEST_SINK := Saved.Sink, _LOGGER_DEBUG_ENABLED := Saved.Debug
		_LOGGER_INFO_ENABLED := Saved.Info, _LOGGER_WARN_ENABLED := Saved.Warn
		_LOGGER_MIN_SEVERITY := Saved.Severity, _LOGGER_DEDUP_KEY := Saved.Key
		_LOGGER_DEDUP_LEVEL := Saved.Level, _LOGGER_DEDUP_COUNT := Saved.Count
		_LastErrTime := Saved.Time, _LOGGER_REPEAT_ENABLED := Saved.Repeat
	}
	return Lines
}
