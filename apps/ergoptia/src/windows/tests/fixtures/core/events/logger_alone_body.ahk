; tests/fixtures/core/events/logger_alone_body.ahk

; ==============================================================================
; MODULE: Logger Alone
; DESCRIPTION:
; The end of a script that holds the logger and nothing of the typing statistics.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off

FSFlushPath(Path) => 1
#Include ..\..\..\..\core\logger\engine\logger.ahk

try Answer := _LoggerOnExitFlush("Exit", 0)
catch as Err
	Answer := "raised " . Err.Message
FileAppend("leave without the statistics: " . Answer . "`n", A_Args[1], "UTF-8-RAW")
ExitApp(0)
