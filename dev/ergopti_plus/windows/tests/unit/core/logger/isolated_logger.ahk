; tests/unit/core/logger/isolated_logger.ahk

; ==============================================================================
; MODULE: Isolated Logger Test Helpers
; DESCRIPTION:
; Shared by the logger, locale, timer and timing tests: runs a body on an empty
; logger with a driven clock, compares the lines it wrote and gives it a folder.
; It registers no test and changes no state by being included.
; ==============================================================================

#Requires AutoHotkey v2.0

; Every global the logger owns that a test here may change.
_LogIso_Names() {
	return ["LOGGER_MIN_LEVEL", "LOGGER_LOG_PATH", "LOGGER_ERRORS_LOG_PATH", "LOGGER_PENDING_CAP", "LOGGER_RING_BUFFER",
		"LOGGER_RING_BUFFER_SIZE", "LOGGER_RING_CURSOR", "LOGGER_RETENTION_DAYS", "LOGGER_REPEAT_WINDOW_MS",
		"LOGGER_REPEAT_CAPACITY", "_LOGGER_PENDING", "_LOGGER_PENDING_ERRORS", "_LOGGER_DEDUP_KEY", "_LOGGER_DEDUP_LEVEL",
		"_LOGGER_DEDUP_COUNT", "_LastErrTime", "_LOGGER_FLUSH_ACTIVE", "_LOGGER_FORCE_FLUSH_PENDING",
		"_LOGGER_DROPPED_LINES", "_LOGGER_PATH_DATE", "_LOGGER_TEST_SINK", "_LOGGER_CLOCK_FN", "_LOGGER_STAMP_FN",
		"_LOGGER_REPEAT_ENABLED", "_LOGGER_REPEAT_STREAKS", "_LOGGER_REPEAT_DATE", "_LOGGER_REPEAT_OLDEST",
		"_LOGGER_REPEAT_SEQ", "_LOGGER_REPEAT_USE", "_LOGGER_APPEND_DEBTS", "_LOGGER_APPEND_DEBT_REPAIRS",
		"_LOGGER_APPEND_OWNERS", "_LOGGER_LAST_APPEND_FAILURE", "_LOGGER_VOLUME", "_LOGGER_VOLUME_MARK",
		"_LOGGER_MIN_SEVERITY", "_LOGGER_DEBUG_ENABLED", "_LOGGER_INFO_ENABLED", "_LOGGER_WARN_ENABLED",
		"_LOGGER_ERROR_ENABLED"]
}

; Runs Body(Probe) on an empty logger without files, at DEBUG, collapser off.
; Probe.Now and Probe.Stamp drive the suppression clock and the line stamp;
; Probe.Lines receives what the logger writes.
_LogIso_Run(Body) {
	global LOGGER_MIN_LEVEL, LOGGER_LOG_PATH, LOGGER_ERRORS_LOG_PATH, LOGGER_RING_BUFFER, LOGGER_RING_CURSOR
	global _LOGGER_PENDING, _LOGGER_PENDING_ERRORS, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_LEVEL, _LOGGER_DEDUP_COUNT
	global _LastErrTime, _LOGGER_FLUSH_ACTIVE, _LOGGER_FORCE_FLUSH_PENDING, _LOGGER_DROPPED_LINES, _LOGGER_PATH_DATE
	global _LOGGER_TEST_SINK, _LOGGER_CLOCK_FN, _LOGGER_STAMP_FN, _LOGGER_REPEAT_ENABLED, _LOGGER_REPEAT_STREAKS
	global _LOGGER_REPEAT_DATE, _LOGGER_REPEAT_OLDEST, _LOGGER_REPEAT_SEQ, _LOGGER_REPEAT_USE, _LOGGER_APPEND_DEBTS
	global _LOGGER_APPEND_DEBT_REPAIRS, _LOGGER_APPEND_OWNERS, _LOGGER_LAST_APPEND_FAILURE, _LOGGER_VOLUME
	global _LOGGER_VOLUME_MARK, _LOGGER_MIN_SEVERITY, _LOGGER_DEBUG_ENABLED, _LOGGER_INFO_ENABLED
	global _LOGGER_WARN_ENABLED, _LOGGER_ERROR_ENABLED, LOGGER_PENDING_CAP, LOGGER_RING_BUFFER_SIZE
	global LOGGER_RETENTION_DAYS, LOGGER_REPEAT_WINDOW_MS, LOGGER_REPEAT_CAPACITY
	Saved := Map()
	for Name in _LogIso_Names()
		Saved[Name] := %Name%
	Probe := { Now: 1000000, Stamp: "2026-12-24 10:00:00:000", Lines: [] }
	try {
		LOGGER_LOG_PATH := "", LOGGER_ERRORS_LOG_PATH := "", _LOGGER_PATH_DATE := ""
		LOGGER_RING_BUFFER := [], LOGGER_RING_CURSOR := 0
		_LOGGER_PENDING := [], _LOGGER_PENDING_ERRORS := []
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_LEVEL := "", _LOGGER_DEDUP_COUNT := 0, _LastErrTime := 0
		_LOGGER_FLUSH_ACTIVE := false, _LOGGER_FORCE_FLUSH_PENDING := false, _LOGGER_DROPPED_LINES := 0
		_LOGGER_REPEAT_ENABLED := false, _LOGGER_REPEAT_STREAKS := Map(), _LOGGER_REPEAT_DATE := ""
		_LOGGER_REPEAT_OLDEST := "", _LOGGER_REPEAT_SEQ := 0, _LOGGER_REPEAT_USE := 0
		_LOGGER_APPEND_DEBTS := Map(), _LOGGER_APPEND_DEBT_REPAIRS := Map(), _LOGGER_APPEND_OWNERS := Map()
		_LOGGER_LAST_APPEND_FAILURE := "none"
		_LOGGER_VOLUME := Map("debug", 0, "info", 0, "warn", 0, "error", 0, "dropped", 0, "suppressed", 0, "collapsed", 0)
		_LOGGER_VOLUME_MARK := _LOGGER_VOLUME.Clone()
		_LOGGER_CLOCK_FN := () => Probe.Now
		_LOGGER_STAMP_FN := () => Probe.Stamp
		_LOGGER_TEST_SINK := (Line) => Probe.Lines.Push(Line)
		LOGGER_MIN_LEVEL := "DEBUG"
		_LoggerRefreshFastFlags()
		Body.Call(Probe)
	} finally {
		for Name, Value in Saved
			%Name% := Value
	}
}

; Compares Lines with the expected ones, each without its 24-character stamp.
_LogIso_Lines(Expected, Lines, Label) {
	Text := ""
	for Line in Lines
		Text .= SubStr(Line, 25) . "`n"
	Wanted := ""
	for Line in Expected
		Wanted .= Line . "`n"
	AssertEqual(Wanted, Text, Label)
}

; A fresh folder with its trailing backslash.
_LgQs_Folder() {
	static Serial := 0
	Path := A_Temp . "\isolated_logger_" . DllCall("GetCurrentProcessId", "UInt") . "_" . (++Serial) . "\"
	DirCreate(Path)
	return Path
}

_LgQs_Join(Lines) {
	Text := ""
	for Line in Lines
		Text .= Line . "|"
	return Text
}
