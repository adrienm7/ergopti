; tests/fixtures/platform_child_log_export_files.ahk

; ==============================================================================
; MODULE: Log Export Process Fixture
; DESCRIPTION:
; Loads the log export's file adapter over recorders standing for the process
; starts, so what it asks Windows to run can be read without a window.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\diagnostics\adapters\log_export_files.ahk

ShellRunner_SystemProgramCommand(Name, Arguments := "") => "[" . Name . "] " . Arguments

Run(Command, Folder := "", Options := "") {
	Out("run " . Command . " <" . Folder . "> <" . Options . ">")
}

RunWait(Command, Folder := "", Options := "") {
	Out("wait " . Command . " <" . Folder . "> <" . Options . ">")
	return 4
}

Reveal() {
	LogExportFiles_SelectInExplorer("C:\My logs\a.zip")
}

Hidden() {
	Out(LogExportFiles_RunHidden("tar.exe -c"))
}

ChildMain(Map("reveal", Reveal, "hidden", Hidden))
