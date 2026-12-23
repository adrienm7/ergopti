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
; 3. Native Suspend: a suspended hotkey is skipped by the hook, so no later key
;    asks anything and each one reaches the application as typed.
; 4. Every question already asked is answered, before the suspension and after it:
;    lifting the hotkeys itself waits for the hook thread. One key asks once for each
;    hotkey it has, and AutoHotkey ends the hook with the key whose question is left.
; 5. Its suspension is not a pause. What the exit still saves asks
;    ExitKeyReleaseHoldsSuspend, so the last moments of an active driver are kept
;    and a driver quit while paused stays silent.
; 6. The release is for the last refusal gate's far side only: nothing lifts the suspension.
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
	return Map("released", false, "took_suspend", false, "waits", 0)
}

/**
 * Lets every key and click through while the exit asks its gates, which can take a
 * second on a slow PC. Suspending would do it too, but the gates save what an active
 * driver knows, and a suspended one saves nothing.
 * @param {Func} RemoveFn Test seam: removes the hooks, and returns whether they are gone.
 * @returns {Boolean} Whether the hooks are gone.
 */
ExitKeysLetThrough(RemoveFn := KeyboardHookGuard_RemoveHooks) {
	return RemoveFn.Call()
}

/**
 * Serves the keys again: the exit was refused. AutoHotkey then installs the hooks its
 * hotkeys and input hooks need, and no other.
 * @param {Func} InstallFn Test seam for the InstallKeybdHook built-in.
 */
ExitKeysServeAgain(InstallFn := InstallKeybdHook) {
	InstallFn.Call(false)
}

/**
 * Whether a key the hook already took still waits for this thread: a reload that waits
 * for it loses nothing. At most a few times for one driver, so typing cannot hold a
 * reload back for ever.
 * @param {Func} PendingFn Test seam: whether a hotkey or a hotstring is queued.
 * @param {Map} State The process's own by default.
 * @returns {Boolean}
 */
ExitKeysMustServeFirst(PendingFn := _ExitKeysQueued, State := _ExitKeyReleaseState()) {
	static WAITS_AT_MOST := 3
	if State["waits"] >= WAITS_AT_MOST || !PendingFn.Call()
		return false
	State["waits"] += 1
	return true
}

; The hook posts AHK_HOOK_HOTKEY (WM_USER) and AHK_HOTSTRING, the next one, to this
; thread (AutoHotkey 2.0, hook.h).
_ExitKeysQueued() {
	static AHK_HOOK_HOTKEY := 0x400, AHK_HOTSTRING := 0x401, PM_NOREMOVE := 0
	static Msg := Buffer(A_PtrSize == 8 ? 48 : 28, 0)
	return DllCall("User32\PeekMessageW", "Ptr", Msg, "Ptr", 0, "UInt", AHK_HOOK_HOTKEY,
		"UInt", AHK_HOTSTRING, "UInt", PM_NOREMOVE, "Int") ? true : false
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

_ExitKeyReleaseIsSuspended() {
	return A_IsSuspended ? true : false
}
