; core/lifecycle/engine/shutdown/key_release.ahk

; ==============================================================================
; MODULE: Key release of an accepted exit
; DESCRIPTION:
; Gives the keys back to Windows as soon as an exit is accepted, before the
; teardown. OnExit runs on the thread that answers the #HotIf criteria: a key
; struck during the teardown waited there up to a second for each criterion, came
; out nowhere, and held the native hook's own stop behind it. The exit then
; outlasted what a reload's successor waits for, and no driver was left
; (hosted Windows, 2026-12-23).
;
; FEATURES & RATIONALE:
; 1. Native Suspend: a suspended hotkey is skipped by the hook, so no later key
;    asks anything and each one reaches the application as typed.
; 2. The question already asked is answered, before the suspension and after it:
;    lifting the hotkeys itself waits for the hook thread.
; 3. Its suspension is not a pause. What the exit still saves asks
;    ExitKeyReleaseHoldsSuspend, so the last moments of an active driver are kept
;    and a driver quit while paused stays silent.
; 4. For the last refusal gate's far side only: nothing lifts the suspension.
; ==============================================================================

#Requires AutoHotkey v2.0

; Whether this process released its keys, and whether that took the suspension; a
; test passes its own ExitKeyReleaseNew().
_ExitKeyReleaseState() {
	static State := ExitKeyReleaseNew()
	return State
}

/**
 * A release that has not happened.
 * @returns {Map}
 */
ExitKeyReleaseNew() {
	return Map("released", false, "took_suspend", false)
}

/**
 * Releases the keys once.
 * @param {Map} State The process's own by default.
 * @param {Func} AnswerFn Test seam: answers what the keyboard hook asks.
 * @param {Func} SuspendFn Test seam for the Suspend built-in.
 * @param {Func} IsSuspendedFn Test seam returning A_IsSuspended.
 * @returns {Boolean} Whether this call took the suspension.
 */
ExitKeyRelease(State := _ExitKeyReleaseState(), AnswerFn := KeyboardHookGuard_AnswerNow,
		SuspendFn := Suspend, IsSuspendedFn := _ExitKeyReleaseIsSuspended) {
	if State["released"]
		return false
	State["released"] := true
	AnswerFn.Call()
	State["took_suspend"] := !IsSuspendedFn.Call()
	if State["took_suspend"]
		SuspendFn.Call(true)
	AnswerFn.Call()
	return State["took_suspend"]
}

/**
 * Whether the current suspension is the exit's own, not a user's pause.
 * @param {Map} State The process's own by default.
 * @returns {Boolean}
 */
ExitKeyReleaseHoldsSuspend(State := _ExitKeyReleaseState()) {
	return State["took_suspend"]
}

_ExitKeyReleaseIsSuspended() {
	return A_IsSuspended ? true : false
}
