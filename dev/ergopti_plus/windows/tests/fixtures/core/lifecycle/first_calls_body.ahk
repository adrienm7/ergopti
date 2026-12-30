; tests/fixtures/core/lifecycle/first_calls_body.ahk

; ==============================================================================
; MODULE: What A Driver Answers Before It Did Anything
; DESCRIPTION:
; The first answer of the Quit setting and of the mutex words, in a process that
; has made no other call. The argument is the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk

class ConfigKey {
	static SCRIPT_CONFIRM_QUIT := "script.confirm_quit"
}
ManifestFindEntryByPath(Path) => Map("default", true)

#Include ..\..\..\..\core\lifecycle\engine\reload\single_instance_gate.ahk
#Include ..\..\..\..\core\lifecycle\engine\shutdown\quit_confirmation.ahk

Story.One("quit asks", () => QuitConfirmation_IsEnabled())
Story.One("mutex word of a process that took none", () => DRIVER_MUTEX_EXEMPT)
ExitApp(0)
