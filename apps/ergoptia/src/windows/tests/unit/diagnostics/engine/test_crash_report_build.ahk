; tests/unit/diagnostics/engine/test_crash_report_build.ahk

; ==============================================================================
; MODULE: Crash Report Pruning Tests (Windows)
; DESCRIPTION:
; An old report that cannot be deleted.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 1/ Files =======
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
