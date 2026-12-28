; tests/fixtures/core/network/http_client_first_moments_body.ahk

; ==============================================================================
; MODULE: Request Transport First Moments
; DESCRIPTION:
; What the request transport answers in a process that has sent nothing yet. No
; request starts. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, Off

#Include ..\..\..\..\core\network\adapters\http_client.ahk

HFM_File := CurlAsyncRequest().BodyPath
FileAppend("active: " . HTTPIsActive() . "`nfirst file: " . SubStr(HFM_File, InStr(HFM_File, "_", , -1)) . "`n", A_Args[1], "UTF-8-RAW")
ExitApp(0)
