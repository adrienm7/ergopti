; tests/unit/diagnostics/engine/test_crash_report_build.ahk

; ==============================================================================
; MODULE: Crash Report Build Tests (Windows)
; DESCRIPTION:
; A report of a value that is no error, the machine facts it adds, a report
; without a timestamp and an old report that cannot be deleted.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 1/ Build =======
; ========================
; ========================

_CRX_Thrown() {
	global _HealthCheckStartMs
	Had := IsSet(_HealthCheckStartMs), Saved := Had ? _HealthCheckStartMs : 0
	try {
		_HealthCheckStartMs := A_TickCount
		Report := CrashReport_Build({})
		AssertEqual("Object", Report["error_type"])
		for Key in ["error_msg", "error_extra", "error_what", "error_file", "error_line", "stack_trace"]
			AssertEqual("", Report[Key], Key)
		AssertEqual(A_ScriptDir, Report["script_dir"])
		AssertEqual(A_AhkVersion, Report["hs_version"])
		AssertEqual(A_PtrSize = 8 ? "64-bit" : "32-bit", Report["ahk_bitness"])
		AssertEqual(A_Is64bitOS ? "64 bits" : "32 bits", Report["os_arch"])
		OsInfo := DiagSnapshot_OsInfo()
		AssertEqual(OsInfo["os"], Report["os_version"])
		AssertEqual(OsInfo["os_version"], Report["os_build"])
		Commit := DiagSnapshot_ResolveCommit(A_ScriptDir)
		AssertEqual(Commit["commit"], Report["git_hash"])
		AssertEqual(Commit["source"], Report["commit_source"])
		AssertEqual(Keystats.initialized ? "true" : "false", Report["keystats_initialized"])
		for Key in ["ram_total_gb", "ram_free_gb"]
			AssertTrue(RegExMatch(Report[Key], "^\d+\.\d$") > 0, Key . "=" . Report[Key])
		AssertTrue(Report["ram_free_gb"] + 0 <= Report["ram_total_gb"] + 0, "free memory is part of the total")
		AssertTrue(RegExMatch(Report["timestamp"], "^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$") > 0)
	} finally _HealthCheckStartMs := Had ? Saved : unset
}
Test("crash report: a thrown value that is no error still yields a full report (crash-report-thrown)", _CRX_Thrown)

_CRX_NoModifiers() {
	AssertEqual(0, _CrashReport_StuckModifiers().Length, "no key is held during the suite")
}
Test("crash report: no modifier is reported when none is held (crash-report-modifiers)", _CRX_NoModifiers)

_CRX_HealthFailed() {
	global _HealthCheckStartMs
	Had := IsSet(_HealthCheckStartMs), Saved := Had ? _HealthCheckStartMs : 0
	try {
		; A start tick that is no number makes the healthcheck itself raise
		_HealthCheckStartMs := "not a tick"
		Report := CrashReport_Build(Error("boom"))
		AssertEqual("unknown", Report["session_warnings"], "an unread count is not a clean session")
		AssertEqual("unknown", Report["session_errors"])
		AssertEqual("-1", Report["uptime_sec"])
	} finally _HealthCheckStartMs := Had ? Saved : unset
}
Test("crash report: a failed healthcheck leaves the counts unknown (crash-report-counts-unknown)", _CRX_HealthFailed)





; ========================
; ========================
; ======= 2/ Files =======
; ========================
; ========================

; Runs Body(Root) with the logger's folder redirected and its ring buffer private.
_CRX_InLogs(Body) {
	_LEX_Isolated(_CRX_Scope.Bind(Body))
}
_CRX_Scope(Body) {
	global _LogsDir
	Saved := _LogsDir
	Root := _LEX_Folder("crash")
	try {
		_LogsDir := Root
		DirCreate(Root . "crash_reports")
		Body.Call(Root . "crash_reports\")
	} finally {
		_LogsDir := Saved
		try DirDelete(Root, true)
	}
}

_CRX_UndeletableBody(Dir) {
	loop 22
		FileAppend("{}", Dir . Format("2026-01-01T00-00-{:02}Z.json", A_Index))
	Held := FileOpen(Dir . "2026-01-01T00-00-01Z.json", "r -d")
	try
		AssertEqual(1, CrashReport_PruneReports(), "only what was deleted is counted")
	finally Held.Close()
	Logged := _ENR_Logged()
	AssertContains(Logged, "Old crash report '2026-01-01T00-00-01Z.json' could not be deleted: ")
	AssertContains(Logged, "Deleted 1 old crash report(s) past the cap.")
	AssertFalse(FileExist(Dir . "2026-01-01T00-00-02Z.json"), "the next one still goes")
}
Test("crash report: an old report that cannot be deleted is logged and skipped (crash-report-prune)",
	_CRX_InLogs.Bind(_CRX_UndeletableBody))

_CRX_NoStampBody(Dir) {
	Path := CrashReport_Save(Map("error_msg", "no stamp"))
	AssertEqual(1, InStr(Path, Dir), Path)
	AssertTrue(RegExMatch(Path, "\\\d{4}-\d\d-\d\dT\d\d-\d\d-\d\dZ\.json$") > 0, Path)
	AssertEqual("no stamp", JsonParse(FileRead(Path, "UTF-8"))["error_msg"])
	AssertThrows(() => CrashReport_Save(Map("timestamp", "yesterday")), "a malformed timestamp names no file")
}
Test("crash report: a report without a timestamp is named after the save (crash-report-stamp)", _CRX_InLogs.Bind(_CRX_NoStampBody))

_CRX_RefusedBody(Dir) {
	Written := []
	AssertEqual("", CrashReport_Save(Map("timestamp", "2026-01-02T03:04:05Z"),
		(Path, Text) => (Written.Push(Path), false)))
	AssertEqual(1, Written.Length)
	AssertContains(_ENR_Logged(), "Write failed for '" . Written[1] . "': durable crash report write was refused.")
}
Test("crash report: a refused write is not a saved report (crash-report-refused)", _CRX_InLogs.Bind(_CRX_RefusedBody))
