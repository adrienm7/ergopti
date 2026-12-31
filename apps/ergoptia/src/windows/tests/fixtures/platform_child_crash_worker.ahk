; tests/fixtures/platform_child_crash_worker.ahk

; ==============================================================================
; MODULE: Crash Worker Fixture
; DESCRIPTION:
; Loads the crash report worker alone, to read the number of the first request of a
; process.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\diagnostics\adapters\crash_report_worker.ahk

ShellRunner_WinPsArgs(Args*) => Args
LoggerError(Tag, Text, Args*) => Out(Format(Text, Args*))

ChildFirst() {
	Owner := CrashReportWorker_Start("{}", (*) => 0, (*) => { start: (*) => true, terminate: (*) => true }, A_ScriptFullPath)
	Out("request " . Owner["id"])
	CrashReportWorker_StopAll()
}

ChildMain(Map("first", ChildFirst))
