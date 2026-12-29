; tests/support/updater/answering_child.ahk

; ==============================================================================
; MODULE: Answering Child Fixture
; DESCRIPTION:
; A real process that plays the network worker of one request: it writes the
; answer where it is told and says on its output that the request succeeded.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, StdOut

if A_Args.Length != 2
	throw Error("Exactly one answer file and one header file are required.")
FileAppend("the answer", A_Args[1], "UTF-8-RAW")
FileAppend("HTTP/1.1 200 OK`r`n`r`n", A_Args[2], "UTF-8-RAW")
FileAppend('{"schema_version":1,"child_quiesced":true,"ok":true,"status":200}', "*", "UTF-8-RAW")
ExitApp(0)
