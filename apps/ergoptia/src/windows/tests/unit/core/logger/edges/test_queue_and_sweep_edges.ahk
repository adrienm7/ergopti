; tests/unit/core/logger/edges/test_queue_and_sweep_edges.ahk

; ==============================================================================
; MODULE: Log Queue And Sweep Edge Tests
; DESCRIPTION:
; The ends of two rules: a queue allowed no line at all, and a sweep given no folder.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\isolated_logger.ahk

_LgEd_NoLineAllowed(Probe) {
	global LOGGER_PENDING_CAP, _LOGGER_DROPPED_LINES, _LOGGER_PENDING, _LOGGER_PENDING_ERRORS
	LOGGER_PENDING_CAP := 0
	_LoggerRequeue(["a", "b"], [])
	AssertEqual(0, _LOGGER_PENDING.Length)
	AssertEqual(0, _LOGGER_PENDING_ERRORS.Length)
	AssertEqual(2, _LOGGER_DROPPED_LINES, "an empty queue loses nothing")
}
Test("logger queue: a cap of zero keeps no line and counts each (queue-and-sweep-edges)", () => _LogIso_Run(_LgEd_NoLineAllowed))

; A sweep without a folder must not fall back on the one the driver runs in.
_LgEd_NoFolder(Probe) {
	Folder := _LgQs_Folder(), Saved := A_WorkingDir, Old := AppDirsLogUnifiedPrefix() . "2020-01-01" . AppDirsLogExtension()
	FileAppend("x", Folder . Old, "UTF-8-RAW")
	SetWorkingDir(Folder)
	try {
		_LoggerPurgeOldLogs("", 3)
		AssertTrue(FileExist(Folder . Old) != "", "a log of the current folder is not swept")
		_LoggerPurgeOldLogs(Folder, 3)
		AssertEqual("", FileExist(Folder . Old), "the same one is, once its folder is named")
	} finally {
		SetWorkingDir(Saved)
		DirDelete(Folder, true)
	}
}
Test("log retention: no folder sweeps nothing (queue-and-sweep-edges)", () => _LogIso_Run(_LgEd_NoFolder))
