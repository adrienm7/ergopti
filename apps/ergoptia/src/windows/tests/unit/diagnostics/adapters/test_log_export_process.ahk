; tests/unit/diagnostics/adapters/test_log_export_process.ahk

; ==============================================================================
; MODULE: Log Export Process Tests (Windows)
; DESCRIPTION:
; The hidden run of the archiver: its exit code is the only thing that tells a
; refused archive from a written one.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Hidden Run =======
; =============================
; =============================

_LXP_ExitCodes() {
	for Code in [0, 1, 7]
		AssertEqual(Code, LogExportFiles_RunHidden('"' . A_ComSpec . '" /d /c exit ' . Code), "exit " . Code)
}
Test("log export files: the hidden run answers the program's exit code (log-export-run)", _LXP_ExitCodes)

_LXP_Waits() {
	Path := A_Temp . "\diag_log_export_run_" . DllCall("Kernel32\GetCurrentProcessId", "UInt") . "_" . A_TickCount
	try {
		LogExportFiles_RunHidden('"' . A_ComSpec . '" /d /c echo done> "' . Path . '"')
		AssertTrue(FileExist(Path) != "", "the program has ended when the call returns")
		AssertContains(FileRead(Path), "done")
	} finally {
		if FileExist(Path)
			FileDelete(Path)
	}
}
Test("log export files: the hidden run waits for the program (log-export-run)", _LXP_Waits)
