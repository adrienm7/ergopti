; tests/fixtures/core/ui/spotlight_second_body.ahk

; ==============================================================================
; MODULE: Second Spotlight
; DESCRIPTION:
; Ends the second highlight of a process by a caller that names none: only the
; first one ever carried the number a caller could name by mistake.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk
#Include ..\..\..\..\core\ui\ui\spotlight\init.ahk

class NoTimer {
	static Arm() => 0
	static Stop() => 0
}
Second() {
	State := _Spotlight_State
	_SpotlightClaimStart(State, NoTimer), _SpotlightAbandonStart(State, 1), _SpotlightClaimStart(State, NoTimer)
	_SpotlightPublishStart(State, 2, _SpotlightSessionNewReceipt(), Map("StartX", 1, "StartY", 2, "StartedTick", 3, "DurationMs", 4), NoTimer)
	return _SpotlightDismiss() . " " . State["Phase"] . " " . State["Generation"]
}
Story.One("second highlight put out", Second)
ExitApp(0)
