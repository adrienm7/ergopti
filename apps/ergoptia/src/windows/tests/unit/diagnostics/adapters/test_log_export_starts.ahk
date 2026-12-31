; tests/unit/diagnostics/adapters/test_log_export_starts.ahk

; ==============================================================================
; MODULE: Log Export Process Start Tests (Windows)
; DESCRIPTION:
; What the export asks Windows to run: Explorer with the archive selected, and
; the archiver without a console window (fixtures/platform_child_log_export_files.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

_LXS_Reveal() {
	PlatformChildExpect("log_export_files.ahk", "reveal", 'run [explorer.exe] /select,"C:\My logs\a.zip" <> <>')
}
Test("log export files: Explorer opens with the archive selected (log-export-starts)", _LXS_Reveal)

_LXS_Hidden() {
	PlatformChildExpect("log_export_files.ahk", "hidden", "wait tar.exe -c <> <Hide>", "4")
}
Test("log export files: the archiver shows no console window (log-export-starts)", _LXS_Hidden)
