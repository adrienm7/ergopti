; tests/fixtures/platform_child_diag_snapshot_bare.ahk

; ==============================================================================
; MODULE: Bare Diagnostic Snapshot Fixture
; DESCRIPTION:
; Loads the diagnostic snapshot alone, as when the first boot line is written
; before the updater, the translations and the keyboard adapter are there.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\_generated\identifiers.ahk
#Include %A_LineFile%\..\..\..\_generated\config_keys.ahk
#Include %A_LineFile%\..\..\..\diagnostics\engine\reports\snapshot.ahk

LoggerLogsDir() => "C:\logs"
LoggerWarn(*) => 0
LoggerDebug(*) => 0
FSRead(Path) => false

Collect() {
	Values := DiagSnapshot_Collect(1)
	for Name in ["version", "locale", "keyboard_layout", "logs_dir"]
		Out(Name . "=<" . Values[Name] . ">")
}

ChildMain(Map("collect", Collect))
