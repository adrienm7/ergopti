; tests/fixtures/crash_title_child.ahk

; ==============================================================================
; MODULE: Crash Title Child
; DESCRIPTION:
; The title of the active window can name a document or a person, so no crash
; report holds it. The window queries are built-ins, which only a script of its
; own may replace: both builders run over a window with a telling title, and
; the title and application each wrote go to the file named by the argument.
; ==============================================================================

#Requires AutoHotkey v2.0
#NoTrayIcon
#SingleInstance Off
#Warn All, Off
#Include %A_LineFile%\..\..\..\_generated\identifiers.ahk
#Include %A_LineFile%\..\..\..\diagnostics\engine\reports\snapshot.ahk
#Include %A_LineFile%\..\..\..\diagnostics\engine\reports\crash_reporter.ahk
#Include %A_LineFile%\..\..\..\diagnostics\engine\reports\error_net.ahk

global _ConfigDir := "cfg"

; A failed build is printed, never left in a dialog nobody answers
OnError((Err, *) => (FileAppend(Err.Message . " " . Err.File . " " . Err.Line, "**"), ExitApp(3)))

; host-bound: a child that neither exits nor fails must not outlive its test
SetTimer(() => ExitApp(99), -30000)

Snapshot := _CrashReport_CheapSnapshot(ValueError("boom"))
Report := CrashReport_Build(ValueError("boom"))
FileAppend("[" . Snapshot["active_title"] . "]" . Snapshot["active_app"] . "|[" . Report["active_title"] . "]"
	. Report["active_app"], A_Args[1], "UTF-8-RAW")
ExitApp(0)

WinGetTitle(*) => "Secret letter to Zoeline"
WinGetProcessName(*) => "editor.exe"
KS_AltGrKeyName() => "RAlt"
LoggerCrashReportsDir() => "reports"
LoggerRingBufferSnapshot() => []
LoggerDebug(*) => 0
LoggerTrace(*) => 0
LoggerDone(*) => 0
LoggerWarn(*) => 0
LoggerError(*) => 0
LoggerInfo(*) => 0
Updater_CurrentVersion() => "1"
_HealthCheck_AdapterSpecs() => Map()
FSRead(Path) => FileRead(Path, "UTF-8")
