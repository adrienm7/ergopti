; tests/fixtures/keyboard/empty_key_history_body.ahk

; ==============================================================================
; MODULE: Empty Key History
; DESCRIPTION:
; Asks twice, in a process that has asked nothing yet, whether a press may tap
; while AutoHotkey's key history is empty: the driver reports that history once
; for its whole life. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
OnError((Err, *) => (FileAppend("failed: " . Err.Message . "`n", A_Args[1], "UTF-8-RAW"), ExitApp(1)))

global Reported := ""
LoggerError(Tag, Text, Values*) {
	global Reported .= Format(Text, Values*)
}
LoggerIsDebugEnabled() => false
KS_GetPhysicalInputEpoch() => 0
#Include ..\..\..\keyboard\engine\keys\constants.ahk

_TapHoldPriorKeyRead := () => ""
for Label in ["first", "second"] {
	Reported := ""
	Reason := TapHoldShouldCancelHeldTap("caps_lock", 250, "LCtrl")
	FileAppend(Label . ": " . Reason . " | " . Reported . "`n", A_Args[1], "UTF-8-RAW")
}
ExitApp()
