; metrics/adapters/display_held.ahk

; ==============================================================================
; MODULE: Display Held On
; DESCRIPTION:
; Tells whether a program asks Windows to keep the screen on, as players and
; browsers do for a video. SystemExecutionState answers without a process or a
; window.
; ==============================================================================

#Requires AutoHotkey v2.0

; @returns {Boolean} False when Windows did not say, which is logged.
KL_DisplayIsHeld() {
	static SYSTEM_EXECUTION_STATE := 16 ; system-api: POWER_INFORMATION_LEVEL
	static ES_DISPLAY_REQUIRED := 0x2 ; system-api: EXECUTION_STATE
	Status := DllCall("powrprof\CallNtPowerInformation", "Int", SYSTEM_EXECUTION_STATE,
		"Ptr", 0, "UInt", 0, "UInt*", &State := 0, "UInt", 4, "Int")
	if Status != 0 {
		LoggerWarn("Keystats", "Windows did not say whether the screen is kept on (status {1}).", Status)
		return false
	}
	return (State & ES_DISPLAY_REQUIRED) != 0
}
