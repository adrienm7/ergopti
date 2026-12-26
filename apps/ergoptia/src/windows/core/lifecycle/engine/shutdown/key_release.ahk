; core/lifecycle/engine/shutdown/key_release.ahk

; ==============================================================================
; MODULE: Key release of an accepted exit
; DESCRIPTION:
; Gives the keys back to Windows as soon as an exit is accepted, before the
; teardown. OnExit runs on the thread that answers the #HotIf criteria: a key
; struck during the teardown waited there up to a second for each criterion, came
; out nowhere, and held the native hook's own stop behind it: about one press
; lost at each reload (hosted Windows, 2026-12-23).
;
; FEATURES & RATIONALE:
; 1. An exit has no hook from its first line. A key the hook takes meanwhile starts a
;    hotkey on a thread that ends: the press came out nowhere, one at each reload once
;    the gates took 200 ms. Without a hook it comes out as typed. A refused exit
;    installs the hooks again.
; 2. A key taken just before is served first. No hook can take another one by then, so
;    looking once is enough: the reload is asked again as soon as that hotkey ran.
; 3. The successor's request interrupts whatever runs, a key's own hotkey included, and
;    an accepted exit ends that thread where it stands: a slow PC lost the press. A
;    reload asked while the user types is therefore asked again from a timer, which
;    waits for the hotkey. The hooks stay meanwhile, so the keys stay in order.
; 4. Native Suspend: a suspended hotkey is skipped by the hook, so no later key
;    asks anything and each one reaches the application as typed.
; 5. Every question already asked is answered, before the suspension and after it:
;    lifting the hotkeys itself waits for the hook thread. One key asks once for each
;    hotkey it has, and AutoHotkey ends the hook with the key whose question is left.
; 6. Its suspension is not a pause. What the exit still saves asks
;    ExitKeyReleaseHoldsSuspend, so the last moments of an active driver are kept
;    and a driver quit while paused stays silent.
; 7. The release is for the last refusal gate's far side only: nothing lifts the suspension.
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
	return Map("released", false, "took_suspend", false, "waits", 0, "let_through", false,
		"last_wait", "no")
}

/**
 * Lets every key and click through while the exit asks its gates, which can take a
 * second on a slow PC. Suspending would do it too, but the gates save what an active
 * driver knows, and a suspended one saves nothing.
 * @param {Func} RemoveFn Test seam: removes the hooks, and returns whether they are gone.
 * @param {Map} State The process's own by default.
 * @returns {Boolean} Whether the hooks are gone.
 */
ExitKeysLetThrough(RemoveFn := KeyboardHookGuard_RemoveHooks, State := _ExitKeyReleaseState()) {
	; Removing the keyboard hook puts the mouse one in first, which AutoHotkey cannot do
	; without the keyboard one its hotkeys ask for: a key taken in between is never served.
	if State["last_wait"] == "hooks out" {
		State["last_wait"] := "over"
		return true
	}
	State["let_through"] := true
	return RemoveFn.Call()
}

/**
 * Serves the keys again: the exit was refused. An exit refused before it gave them back
 * leaves the hooks alone, and one that waits for its last key leaves them out.
 * @param {Func} RestoreFn Test seam: installs the hooks the driver needs again.
 * @param {Map} State The process's own by default.
 */
ExitKeysServeAgain(RestoreFn := KeyboardHookGuard_RestoreHooks, State := _ExitKeyReleaseState()) {
	if State["last_wait"] == "asked" {
		State["last_wait"] := "hooks out"
		return
	}
	if !State["let_through"]
		return
	State["let_through"] := false
	State["last_wait"] := "no"
	RestoreFn.Call()
}

/**
 * Whether an exit has given the keys back and not taken them again: a hook installed now
 * would take a key that nobody serves.
 * @param {Map} State The process's own by default.
 * @returns {Boolean}
 */
ExitKeysAreOut(State := _ExitKeyReleaseState()) {
	return State["let_through"]
}

/**
 * Whether an exit asked from outside may have interrupted a key being served. Its own
 * thread cannot be seen from here: input this recent says there may be one.
 * @param {Func} IdleFn Test seam: ms since the last input.
 * @returns {Boolean}
 */
ExitMayInterruptKey(IdleFn := _ExitKeyReleaseIdleMs) {
	return IdleFn.Call() < TimingsGet("ui", "reload_recent_input_ms")
}

/**
 * Whether a key the hook already took still waits for this thread: a reload that waits
 * for it loses nothing. At most a few times for one driver, so typing cannot hold a
 * reload back for ever. The hooks stay out for the last one: it is served, and no other
 * key can be taken before the exit. On a PC that serves each key in 100 ms, the key
 * after the last wait was lost (13 presses in 50 reloads, hosted Windows, 2026-12-24).
 * @param {Func} PendingFn Test seam: whether a hotkey or a hotstring is queued.
 * @param {Map} State The process's own by default.
 * @returns {Boolean}
 */
ExitKeysMustServeFirst(PendingFn := KeyboardHookGuard_KeysQueued, State := _ExitKeyReleaseState()) {
	static WAITS_AT_MOST := 3
	if State["waits"] >= WAITS_AT_MOST || !PendingFn.Call()
		return false
	State["waits"] += 1
	if State["waits"] == WAITS_AT_MOST
		State["last_wait"] := "asked"
	return true
}

/**
 * Releases the keys once.
 * @param {Map} State The process's own by default.
 * @param {Func} AnswerFn Test seam: answers what the keyboard hook asks.
 * @param {Func} SuspendFn Test seam for the Suspend built-in.
 * @param {Func} IsSuspendedFn Test seam returning A_IsSuspended.
 * @returns {Boolean} Whether this call took the suspension.
 */
ExitKeyRelease(State := _ExitKeyReleaseState(), AnswerFn := KeyboardHookGuard_AnswerUntilQuiet,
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

_ExitKeyReleaseIdleMs() {
	return A_TimeIdle
}

_ExitKeyReleaseIsSuspended() {
	return A_IsSuspended ? true : false
}
