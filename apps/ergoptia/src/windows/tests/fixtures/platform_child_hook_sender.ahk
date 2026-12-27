; tests/fixtures/platform_child_hook_sender.ahk

; ==============================================================================
; MODULE: Sent-message producer
; DESCRIPTION:
; A second thread for the keyboard hook guard tests: it sends one message to a
; window of the suite, as the hook thread does for a #HotIf criterion, and then
; writes the ready file: the message is in the other thread's queue by then.
; ==============================================================================

#Requires AutoHotkey v2.0
#NoTrayIcon

Target := Integer(A_Args[1])
Message := Integer(A_Args[2])
DllCall("User32\SendNotifyMessageW", "Ptr", Target, "UInt", Message, "Ptr", 0, "Ptr", 0)
FileAppend("ready", A_Args[3])
ExitApp(0)
