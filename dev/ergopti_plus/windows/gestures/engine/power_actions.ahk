; gestures/engine/power_actions.ahk

; ==============================================================================
; MODULE: Power Actions (Windows)
; DESCRIPTION:
; The actions of the shared catalogue that put the computer to sleep, log out,
; restart it or shut it down.
;
; FEATURES & RATIONALE:
; 1. Nothing is forced: shutdown.exe without /f lets an application with an
;    unsaved document hold the session, as the Start menu does.
; 2. Logging out, restarting and shutting down are asked for first, by
;    GestureInvokeAction, because the catalogue declares them `confirm = true`.
; 3. Sleep waits for the keys that fired it to be released, which would wake the
;    computer straight back up.
; ==============================================================================

#Requires AutoHotkey v2.0

; What shutdown.exe is given for each action: /l logs out, /r restarts, /s shuts
; down; /t 0 leaves out the 30 s wait, and never implies /f.
global GESTURE_POWER_ARGUMENTS := Map(
	"log_out", ["/l"],
	"restart_computer", ["/r", "/t", "0"],
	"shut_down", ["/s", "/t", "0"])

; Puts the computer to sleep, once the keys that fired the action are released.
GestureSysSleepComputer(Sys := 0) {
	global GESTURE_SYS_DISPLAY_SLEEP_DELAY_MS, _LifecycleLatestTransition
	Transition := _LifecycleLatestTransition
	Sys := _GestureSys(Sys)
	Sys.Defer(_GestureSysSuspend.Bind(Sys, Transition), GESTURE_SYS_DISPLAY_SLEEP_DELAY_MS)
}

_GestureSysSuspend(Sys, Transition) {
	global _LifecycleLatestTransition
	if A_IsSuspended || Transition != _LifecycleLatestTransition {
		LoggerInfo("gestures", "sleep_computer was cancelled before its delayed execution: suspended or original lifecycle transition retired.")
		return false
	}
	try {
		Sleeps := Sys.SleepCapabilities()
		if !Sleeps.Standby && Sleeps.ModernStandby {
			LoggerInfo("gestures", "This computer has modern standby: it sleeps once its displays are off.")
			return _GestureSysPowerOffDisplays(Sys, Transition)
		}
		LoggerInfo("gestures", "Putting the computer to sleep.")
		if Sys.Suspend()
			return true
		LoggerError("gestures", "sleep_computer was refused by Windows (is standby disabled on this computer?).")
	} catch as Err {
		LoggerError("gestures", "The computer could not be put to sleep: {1}", Err.Message)
	}
	return false
}

; Ends the session through shutdown.exe, whose refusal is observed.
; @param {String} Action A GESTURE_POWER_ARGUMENTS id.
GestureSysEndSession(Action, Sys := 0) {
	global GESTURE_POWER_ARGUMENTS
	Sys := _GestureSys(Sys)
	try {
		Started := Sys.SpawnObserved(A_WinDir . "\System32\shutdown.exe", GESTURE_POWER_ARGUMENTS[Action],
			_GestureSysEndSessionDone.Bind(Action))
	} catch as Err {
		LoggerError("gestures", "{1} could not start: {2}", Action, Err.Message)
		return false
	}
	if !Started {
		LoggerError("gestures", "{1}: shutdown.exe did not start.", Action)
		return false
	}
	LoggerInfo("gestures", "{1} was requested.", Action)
	return true
}

_GestureSysEndSessionDone(Action, ExitCode, Output := "", *) {
	if ExitCode != 0
		LoggerError("gestures", "{1} was refused by Windows ({2}): {3}", Action, ExitCode, Trim(Output, " `t`r`n"))
}

GESTURE_ACTIONS["sleep_computer"] := { Fn: _GestureMakeSystemRunner("sleep_computer", GestureSysSleepComputer) }
for _PowerActionId in GESTURE_POWER_ARGUMENTS
	GESTURE_ACTIONS[_PowerActionId] := { Fn: _GestureMakeSystemRunner(_PowerActionId,
		GestureSysEndSession.Bind(_PowerActionId)) }
