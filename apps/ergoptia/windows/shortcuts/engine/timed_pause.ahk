;  shortcuts/engine/timed_pause.ahk

; ==============================================================================
; MODULE: Timed Pause
; DESCRIPTION:
; Pauses the Windows driver for a number of minutes, then resumes it: « pause
; 15 » in the hotstring palette. The rules are the macOS and Linux drivers'
; (_shared/shortcuts/engine/timed_pause.lua, its contract
; _shared/tests/lua/shortcuts/timed_pause_contract.lua): a pause the user
; ends by hand stays ended, the timer resumes only a pause it saw begin (a
; suspension can be deferred while a prefix key is held), and a new request
; replaces the running one. The tray icon's state refresh reports every change
; through TimedPause_Changed.
; ==============================================================================

; Whether a timed pause may last Minutes: a whole number within the bounds of
; [ui] timed_pause_min_minutes and timed_pause_max_minutes, the palette's too.
TimedPause_Admits(Minutes) {
	return (Minutes is Integer) && Minutes >= TimingsGet("ui", "timed_pause_min_minutes")
		&& Minutes <= TimingsGet("ui", "timed_pause_max_minutes")
}

; The running timer (a BoundFunc, or 0), and whether the suspension in force is
; the one it ends (false until the suspension it asked for has settled).
global _TimedPauseTimer := 0
global _TimedPauseOwned := false
global _TimedPauseMinutes := 0

/**
 * Pauses now, if not paused, and resumes after the given minutes.
 * @param {Integer} Minutes A whole number of minutes within the bounds.
 * @param {Func} ToggleFn Test seam: the suspend toggle, ToggleSuspend by default.
 * @param {Func} SuspendedFn Test seam: () => whether the driver is suspended.
 * @param {Func} ScheduleFn Test seam: (Fn, Ms) => void, SetTimer by default.
 * @returns {Boolean} Whether the timed pause started.
 */
TimedPause_Start(Minutes, ToggleFn := 0, SuspendedFn := 0, ScheduleFn := 0) {
	global _TimedPauseTimer, _TimedPauseOwned, _TimedPauseMinutes
	if !TimedPause_Admits(Minutes) {
		LoggerWarn("TimedPause", "The timed pause of {1} min was refused.", String(Minutes))
		return false
	}
	ToggleFn := HasMethod(ToggleFn, "Call") ? ToggleFn : ToggleSuspend
	SuspendedFn := HasMethod(SuspendedFn, "Call") ? SuspendedFn : () => A_IsSuspended
	ScheduleFn := HasMethod(ScheduleFn, "Call") ? ScheduleFn : (Fn, Ms) => SetTimer(Fn, Ms)
	LoggerInfo("TimedPause", "Pausing for {1} min…", Minutes)
	TimedPause_Stop(ScheduleFn)
	Timer := _TimedPause_Fire.Bind(Minutes, ToggleFn, SuspendedFn)
	_TimedPauseTimer := Timer
	_TimedPauseMinutes := Minutes
	ScheduleFn.Call(Timer, -Minutes * 60000)
	if SuspendedFn.Call()
		_TimedPauseOwned := true
	else
		ToggleFn.Call()
	LoggerInfo("TimedPause", "Paused for {1} min.", Minutes)
	return true
}

/**
 * Takes one change of the driver's suspension, whoever made it: a resume the
 * timer did not make cancels it.
 * @param {Boolean} Suspended The suspension now in force.
 * @param {Func} ScheduleFn Test seam: (Fn, Ms) => void.
 */
TimedPause_Changed(Suspended, ScheduleFn := 0) {
	global _TimedPauseTimer, _TimedPauseOwned
	; The boot refreshes the tray icon before this file's globals may run.
	if !IsSet(_TimedPauseTimer) || !IsObject(_TimedPauseTimer)
		return
	if Suspended
		_TimedPauseOwned := true
	else
		TimedPause_Stop(ScheduleFn)
}

/**
 * Cancels the running timed pause, if any.
 * @param {Func} ScheduleFn Test seam: (Fn, Ms) => void.
 */
TimedPause_Stop(ScheduleFn := 0) {
	global _TimedPauseTimer, _TimedPauseOwned
	if IsObject(_TimedPauseTimer) {
		ScheduleFn := HasMethod(ScheduleFn, "Call") ? ScheduleFn : (Fn, Ms) => SetTimer(Fn, Ms)
		ScheduleFn.Call(_TimedPauseTimer, 0)
	}
	_TimedPauseTimer := 0
	_TimedPauseOwned := false
}

/** Whether a timed pause is running. */
TimedPause_Pending() {
	global _TimedPauseTimer
	return IsObject(_TimedPauseTimer)
}

; Ends the pause the timer saw begin, unless the user changed it since.
_TimedPause_Fire(Minutes, ToggleFn, SuspendedFn) {
	global _TimedPauseTimer, _TimedPauseOwned
	Ours := _TimedPauseOwned
	_TimedPauseTimer := 0
	_TimedPauseOwned := false
	if !Ours || !SuspendedFn.Call()
		return
	ToggleFn.Call()
	LoggerInfo("TimedPause", "Timed pause of {1} min over: resumed.", Minutes)
}
