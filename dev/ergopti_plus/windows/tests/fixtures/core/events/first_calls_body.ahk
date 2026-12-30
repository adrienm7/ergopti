; tests/fixtures/core/events/first_calls_body.ahk

; ==============================================================================
; MODULE: Timings Before The Boot
; DESCRIPTION:
; Asks the timing registry and the reload measure in a process that has loaded
; nothing yet and knows no shared folder. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon

ParseTomlFile(Path) => Map()
IniCacheGet(Cache, Section, Key) => ""
LoggerInfo(*) => 0
LoggerError(*) => 0
PerfBudget_Report(*) => 0
global _SharedDir
#Include ..\..\..\..\core\timing\engine\config.ahk
#Include ..\..\..\..\core\timing\engine\reload_timing.ahk

try TimingsLoadShared()
catch as Err
	FileAppend("no shared folder: " . Err.Message . "`n", A_Args[1], "UTF-8-RAW")
FileAppend("reload while the boot runs: " . ReloadTimingResult() . "`n", A_Args[1], "UTF-8-RAW")
ExitApp(0)
