; tests/fixtures/error_net_snapshot_child.ahk

; ==============================================================================
; MODULE: Error Net Snapshot Child
; DESCRIPTION:
; The cheap crash snapshot reads the physical key state through a built-in,
; which only a script of its own may replace: here the right Windows key and the
; AltGr key of a Kana-style layout are held and one adapter lacks its function.
; The snapshot's held modifiers and adapter states are written to the file named
; by the first argument.
; ==============================================================================

#Requires AutoHotkey v2.0
#NoTrayIcon
#SingleInstance Off
#Warn All, Off
#Include %A_LineFile%\..\..\..\_generated\identifiers.ahk
#Include %A_LineFile%\..\..\..\diagnostics\engine\reports\crash_reporter.ahk
#Include %A_LineFile%\..\..\..\diagnostics\engine\reports\error_net.ahk

global _ConfigDir := "cfg"

; host-bound: a child that neither exits nor fails must not outlive its test
SetTimer(() => ExitApp(99), -30000)

Snapshot := _CrashReport_CheapSnapshot(ValueError("held"))
FileAppend(Snapshot["stuck_modifiers"] . "|" . Snapshot["adapters_ok"] . "|" . Snapshot["adapters_failed"],
	A_Args[1], "UTF-8-RAW")
ExitApp(0)

GetKeyState(Key, Mode := "") => Key = "SC138" || Key = "RWin"
_HealthCheck_AdapterSpecs() => Map("complete", ["KS_AltGrKeyName"], "partial", ["_ENRS_Absent"])
KS_AltGrKeyName() => "SC138"
DiagSnapshot_BuildCommit() => Map("commit", "")
LoggerCrashReportsDir() => "reports"
LoggerRingBufferSnapshot() => []
LoggerDebug(*) => 0
LoggerWarn(*) => 0
LoggerError(*) => 0
LoggerInfo(*) => 0
Updater_CurrentVersion() => "1"
