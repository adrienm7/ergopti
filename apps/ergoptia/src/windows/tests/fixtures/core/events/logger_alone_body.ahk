; tests/fixtures/core/events/logger_alone_body.ahk

; ==============================================================================
; MODULE: Logger Alone
; DESCRIPTION:
; A script that holds the logger, and nothing of the health check, of the error
; window or of the typing statistics: its first state, a warning, an error, its end.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off

FSFlushPath(Path) => 1
WallClockTimestamp(*) => "2026-01-02 10:00:00:000"
#Include ..\..\..\..\core\logger\engine\logger.ahk

Tell(Label, Work) {
	try Answer := Work.Call()
	catch as Err
		Answer := "raised " . Err.Message
	FileAppend(Label . ": " . Answer . "`n", A_Args[1], "UTF-8-RAW")
}
Tell("writes put off at first", () => _LOGGER_STABLE_DEFERRED)
Tell("warning without a health check", () => (LoggerWarn("a", "b"), _LOGGER_PENDING.Length))
Tell("error without a health check", () => (LoggerError("a", "c"), _LOGGER_PENDING.Length))
Tell("leave without the statistics", () => _LoggerOnExitFlush("Exit", 0))
ExitApp(0)
