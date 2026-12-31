; core/lifecycle/engine/boot_hotkey_window.ahk

; ==============================================================================
; MODULE: Boot hotkey registration window
; DESCRIPTION:
; Creates the boot's dynamic hotkeys under native Suspend and lifts it once
; they all exist. AutoHotkey re-manifests every hotkey and rebuilds its hook
; tables after each enabled Hotkey() call, so creating N enabled hotkeys costs
; O(N²): 1,500 enabled variants took 3.7 s in a standalone probe, the same
; variants created suspended 0.19 s plus 26 ms for the one manifest the lift
; does. A suspended hotkey is skipped by that manifest.
;
; FEATURES & RATIONALE:
; 1. Only the boot's own suspension: a process already suspended (the
;    quarantined startup smoke, a detached worker) is left as it is, and the
;    window never lifts a pause it did not take. A pause handed off by a reload
;    is restored later by the suspend watchdog, which starts after the window.
; 2. One window per process: a second open or a close without an open throws.
; 3. The window covers registration only, before the suspend watchdog, the
;    tray and the prefix watcher exist; a key pressed inside it passes natively,
;    as it did before its own hotkey was created.
; 4. Its suspension is not a pause. A step that records the pause while it
;    registers (the ★ broker's admission) asks BootHotkeyWindowHoldsSuspend, and
;    work that a pause stops but a start must not (a network request) asks
;    DriverIsPaused in the place of A_IsSuspended.
; ==============================================================================

#Requires AutoHotkey v2.0

; The process's one window; a test passes its own BootHotkeyWindowNew().
_BootHotkeyWindowState() {
	static State := BootHotkeyWindowNew()
	return State
}

/**
 * A window that has not opened yet.
 * @returns {Map}
 */
BootHotkeyWindowNew() {
	return Map("stage", "idle", "took_suspend", false)
}

/**
 * Opens the window: suspends the hotkeys unless the process already is.
 * @param {Map} State The window, the process's own by default.
 * @param {Func} SuspendFn Test seam for the Suspend built-in.
 * @param {Func} IsSuspendedFn Test seam returning A_IsSuspended.
 * @returns {Boolean} Whether this window took the suspension.
 */
BootHotkeyWindowOpen(State := _BootHotkeyWindowState(), SuspendFn := Suspend,
		IsSuspendedFn := _BootHotkeyWindowIsSuspended) {
	if State["stage"] != "idle"
		throw Error("The boot hotkey window is " . State["stage"] . ", not idle.")
	Took := !IsSuspendedFn.Call()
	if Took
		SuspendFn.Call(true)
	State["took_suspend"] := Took
	State["stage"] := "open"
	return Took
}

/**
 * Closes the window: lifts the suspension it took, once every hotkey exists.
 * @param {Map} State The window, the process's own by default.
 * @param {Func} SuspendFn Test seam for the Suspend built-in.
 * @returns {Boolean} Whether a suspension was lifted.
 */
BootHotkeyWindowClose(State := _BootHotkeyWindowState(), SuspendFn := Suspend) {
	if State["stage"] != "open"
		throw Error("The boot hotkey window is " . State["stage"] . ", not open.")
	State["stage"] := "closed"
	if !State["took_suspend"]
		return false
	SuspendFn.Call(false)
	return true
}

/**
 * Whether the window is open: a boot that prepares beside the previous driver opens
 * it at its first statement.
 * @param {Map} State The window, the process's own by default.
 * @returns {Boolean}
 */
BootHotkeyWindowIsOpen(State := _BootHotkeyWindowState()) {
	return State["stage"] == "open"
}

/**
 * Whether the window is over: the keys are served.
 * @param {Map} State The window, the process's own by default.
 * @returns {Boolean}
 */
BootHotkeyWindowIsOver(State := _BootHotkeyWindowState()) {
	return State["stage"] == "closed"
}

/**
 * Whether the current suspension is this window's own, not a user's pause.
 * @param {Map} State The window, the process's own by default.
 * @returns {Boolean}
 */
BootHotkeyWindowHoldsSuspend(State := _BootHotkeyWindowState()) {
	return State["stage"] == "open" && State["took_suspend"]
}

/**
 * Whether the driver is paused: its hotkeys are suspended, and not by this window.
 * @returns {Boolean}
 */
DriverIsPaused() {
	return A_IsSuspended && !BootHotkeyWindowHoldsSuspend() ? true : false
}

_BootHotkeyWindowIsSuspended() {
	return A_IsSuspended ? true : false
}
