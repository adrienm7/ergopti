; tests/fixtures/platform_child_report_start.ahk

; ==============================================================================
; MODULE: Report Start Fixture
; DESCRIPTION:
; Loads the diagnostics report owner alone over a recorder standing for the
; program starts, one of which Windows refuses.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\_generated\identifiers.ahk
#Include %A_LineFile%\..\..\..\diagnostics\ui\healthcheck\report.ahk

ShellRunner_SystemProgramCommand(Name, Arguments) => "[" . Name . "] " . Arguments
LoggerWarn(Module, Template, Args*) => Out("warn " . Module . " " . Format(Template, Args*))
Run(Command) {
	Out("run " . Command)
	if InStr(Command, "refused")
		throw Error("no such program")
}

Starts() {
	Out(_HCReport_Reveal("C:\My logs\a.md"))
	Out(_HCReport_Open(A_WinDir))
	Out(_HCReport_Open("C:\refused.md"))
}

ChildMain(Map("starts", Starts))
