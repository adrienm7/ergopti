; tests/unit/diagnostics/adapters/crash_report/test_crash_worker_limits.ahk

; ==============================================================================
; MODULE: Crash Worker Limit Tests
; DESCRIPTION:
; The sizes a crash report worker is given: how much report the fallback reads, how
; much it may answer, and how its shared memory is opened.
; ==============================================================================

#Requires AutoHotkey v2.0

_CWLI_Limits() {
	global CRASH_REPORT_WORKER_FILE_MAP_WRITE
	Given := []
	_LXO_With(ShellRunner_SpawnTreeOwned, (Self, Args*) => Given.Push(Args), () => _CrashReportWorkerSpawnOwned("x.exe", [], 0))
	AssertEqual(65536, Given[1][6], "a worker's answer is read up to 64 KB")
	Args := _CWL_Join(_CrashReportWorkerFallbackArgs(Map("mapping", Map("name", "m"))))
	AssertContains(Args, "|-MaxPayloadBytes|1048576|", "the fallback reads a report of up to 1 MB")
	AssertEqual(2, CRASH_REPORT_WORKER_FILE_MAP_WRITE, "the shared memory is opened for writing, never as a private copy")
}
Test("crash worker: its report, its answer and its shared memory are bounded (crash-worker-limits)", _CWLI_Limits)
