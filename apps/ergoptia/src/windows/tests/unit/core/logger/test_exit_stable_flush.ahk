; tests/unit/core/logger/test_exit_stable_flush.ahk

; ==============================================================================
; MODULE: Forced Log Writes Of An Exit
; DESCRIPTION:
; An exit flushed the log about five times, two files each, and each forced write waited
; for the disk: past 2 s AutoHotkey asks whether to go on waiting for the driver
; (2026-12-24). The lines are written at once and forced to the disk once, at the end.
; ==============================================================================

#Requires AutoHotkey v2.0

_LESF_ForcedOnceAtTheEnd() {
	global _LOGGER_STABLE_DEFERRED, _LOGGER_UNSTABLE_PATHS, LOGGER_LOG_PATH, _LOGGER_PATH_DATE
	Saved := [_LOGGER_STABLE_DEFERRED, _LOGGER_UNSTABLE_PATHS, LOGGER_LOG_PATH, _LOGGER_PATH_DATE]
	Folder := A_Temp . "\ergopti_exit_flush_" . A_TickCount . "_" . Random(1000, 9999)
	DirCreate(Folder)
	Forced := []
	try {
		LOGGER_LOG_PATH := Folder . "\unified.log", _LOGGER_PATH_DATE := "", _LOGGER_UNSTABLE_PATHS := Map()
		_LOGGER_STABLE_DEFERRED := false
		_LoggerAppendDatedQueue(["before the exit"], false, "", true)
		AssertEqual(0, _LOGGER_UNSTABLE_PATHS.Count, "a forced flush waits for the disk outside an exit")
		LoggerDeferStableFlush(true)
		for Line in ["one", "two", "three"]
			AssertTrue(_LoggerAppendDatedQueue([Line], false, "", true)["wrote"])
		AssertContains(FileRead(LOGGER_LOG_PATH, "UTF-8"), "three", "each line reaches the system at once")
		AssertEqual(1, _LOGGER_UNSTABLE_PATHS.Count, "one file waits, however many times it was flushed")
		_LoggerStabilize((Path) => Forced.Push(FSFlushPath(Path)))
		AssertEqual(1, Forced.Length, "the end forces it once")
		AssertTrue(Forced[1], "and the system accepts it")
		AssertFalse(FSFlushPath(Folder . "\missing\none.log"), "a file that cannot be opened is said")
		AssertEqual(0, _LOGGER_UNSTABLE_PATHS.Count)
	} finally {
		_LOGGER_STABLE_DEFERRED := Saved[1], _LOGGER_UNSTABLE_PATHS := Saved[2]
		LOGGER_LOG_PATH := Saved[3], _LOGGER_PATH_DATE := Saved[4]
		try DirDelete(Folder, true)
	}
}
Test("logger: an exit forces its lines to the disk once (logger-exit-stable-flush)", _LESF_ForcedOnceAtTheEnd)
