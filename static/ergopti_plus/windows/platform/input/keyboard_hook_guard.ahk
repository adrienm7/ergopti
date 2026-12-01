; platform/input/keyboard_hook_guard.ahk

; ==============================================================================
; MODULE: Keyboard Hook Guard
; DESCRIPTION:
; Reinstalls AutoHotkey's low-level keyboard hook periodically, as the guard
; against a removal Windows does not report. Windows 7 and later remove a
; low-level hook whose callback overruns LowLevelHooksTimeout and tell the
; process nothing (maintainer decision of 2026-11-26: no tray row, a periodic
; InstallKeybdHook(true, true) instead).
;
; FEATURES & RATIONALE:
; 1. InstallKeybdHook(true, true) forces the reinstall even when AutoHotkey
;    believes the hook is installed, which is exactly the silently removed case.
;    The reinstall rebuilds the hook's own key state, so a key held while it
;    runs could be seen down by the application and up by the hook: the guard
;    reinstalls only when nothing can be in flight.
; 2. Idle means all of: the physical idle time reached
;    [adapters] keyboard_hook_reinstall_idle_ms (a key held down repeats its
;    key-down at the typematic rate, which resets that clock, so an idle clock
;    past the requirement means no key is held; a removed hook sees no key, so
;    the idle time grows by itself and the guard repairs what it guards), the
;    driver holds no key synthetically (tap-hold modifiers, game keys: their
;    ledgers are empty), and no dead-key sequence, hotstring expansion,
;    prefix-watcher suppression or suppressing input hook is active. A busy
;    tick is skipped and tried again at the next. The asynchronous key state is
;    not scanned: it would add a key-state polling call to the compiled script
;    (the antivirus surface ceiling of tools/ci/windows-exe-av-surface.json).
; 3. The cadence is [adapters] keyboard_hook_reinstall_interval_ms, the one
;    source of both drivers' timings. A reinstall costs microseconds and the
;    gate keeps it off typing, so a minute bounds the outage to the user's next
;    pause after it.
; 4. The guard acts while the driver is paused too: Suspend() does not remove
;    the hook, and a hook lost during a pause must be back when it ends.
; 5. Explicit lifecycle: a start refuses a running guard, the stop (driver
;    shutdown) ends the timer, and a failed reinstall is logged and retried.
; 6. Every native call is a port, so the tests replay the decisions without
;    touching the real hook.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Constants and state =======
; ======================================
; ======================================

; The running guard, 0 when none: "port", "tick" (the bound timer), "idle_ms",
; "reinstalls" and "skips" (counts).
global _KeyboardHookGuard := 0





; =================================
; =================================
; ======= 2/ Start and stop =======
; =================================
; =================================

/**
 * Starts the periodic reinstall of the keyboard hook.
 * @param {Map} Port Optional native port (_KeyboardHookGuardNativePort's
 *   shape); the live hook when omitted.
 * @returns {Boolean} True once running.
 */
KeyboardHookGuard_Start(Port := 0) {
	global _KeyboardHookGuard
	if IsSet(_KeyboardHookGuard) && IsObject(_KeyboardHookGuard)
		throw Error("The keyboard hook guard is already running.", -1)
	if !(Port is Map)
		Port := _KeyboardHookGuardNativePort()
	try LoggerStart("KeyboardHookGuard", "Starting the periodic keyboard hook reinstall…")
	Guard := Map("port", Port, "tick", 0, "idle_ms", TimingsGet("adapters", "keyboard_hook_reinstall_idle_ms"),
		"reinstalls", 0, "skips", 0)
	IntervalMs := TimingsGet("adapters", "keyboard_hook_reinstall_interval_ms")
	Guard["tick"] := _KeyboardHookGuardTick.Bind(Guard)
	_KeyboardHookGuard := Guard
	Port["schedule"].Call(Guard["tick"], IntervalMs)
	try LoggerSuccess("KeyboardHookGuard", "The keyboard hook is reinstalled every {1} ms once idle for {2} ms.",
		IntervalMs, Guard["idle_ms"])
	return true
}

/**
 * Stops the guard: ends its timer. Nothing to do when none runs.
 * @returns {Boolean} Always true (nothing can fail to stop).
 */
KeyboardHookGuard_Stop() {
	global _KeyboardHookGuard
	; The lifecycle teardown can run before boot reached this file's top-level
	; assignment: the global is then unset and no guard runs.
	if !IsSet(_KeyboardHookGuard) || !IsObject(_KeyboardHookGuard)
		return true
	Guard := _KeyboardHookGuard
	_KeyboardHookGuard := 0
	Guard["port"]["schedule"].Call(Guard["tick"], 0)
	try LoggerInfo("KeyboardHookGuard", "The keyboard hook guard stopped after {1} reinstall(s) and {2} skipped tick(s).",
		Guard["reinstalls"], Guard["skips"])
	return true
}

/** Whether the guard runs. */
KeyboardHookGuard_IsRunning() {
	global _KeyboardHookGuard
	return IsSet(_KeyboardHookGuard) && IsObject(_KeyboardHookGuard)
}





; =====================================
; =====================================
; ======= 3/ The reinstall tick =======
; =====================================
; =====================================

/**
 * Whether a reinstall may run now: the person is idle and nothing the hook
 * tracks is in flight (no synthetic hold, no input transaction).
 * @param {Map} Port The guard's port.
 * @param {Integer} IdleRequiredMs The idle time the physical input must reach.
 * @returns {String} "" when it may, else the reason it may not.
 */
KeyboardHookGuard_BusyReason(Port, IdleRequiredMs) {
	if (Port["idle"].Call() < IdleRequiredMs)
		return "physical input is recent"
	if (Port["busy"].Call())
		return "an input transaction is in flight"
	return ""
}

; One tick: reinstalls the hook when idle, else skips and waits for the next.
_KeyboardHookGuardTick(Guard) {
	global _KeyboardHookGuard
	; A tick queued before the stop belongs to a retired guard.
	if !IsSet(_KeyboardHookGuard) || (_KeyboardHookGuard != Guard)
		return
	Port := Guard["port"]
	Reason := KeyboardHookGuard_BusyReason(Port, Guard["idle_ms"])
	if (Reason != "") {
		Guard["skips"] += 1
		try LoggerDebug("KeyboardHookGuard", "The keyboard hook reinstall waits: {1}.", Reason)
		return
	}
	try LoggerStart("KeyboardHookGuard", "Reinstalling the keyboard hook…")
	try Port["install"].Call()
	catch as Err {
		try LoggerError("KeyboardHookGuard", "The keyboard hook could not be reinstalled: {1}. It is tried again at the next tick.",
			Err.Message)
		return
	}
	Guard["reinstalls"] += 1
	try LoggerSuccess("KeyboardHookGuard", "The keyboard hook was reinstalled.")
}





; ===========================
; ===========================
; ======= 4/ The port =======
; ===========================
; ===========================

; Whether the driver holds a key or an input transaction is in flight: a
; synthetic hold (tap-hold modifiers and their pending releases, a held game
; key), a dead-key sequence, a hotstring expansion or prefix watcher holding
; suppression, or a suppressing input hook (_EmitReachedScreen). Every name is
; guarded: the headless harness loads a subset of the driver.
_KeyboardHookGuardInputBusy() {
	if _KeyboardHookGuardLedgersBusy()
		return true
	if IsSet(InDeadKeySequence) && InDeadKeySequence
		return true
	if IsSet(HSE_Suppressed) && (HSE_Suppressed > 0)
		return true
	if IsSet(_PrefixWatcherSuppressed) && (_PrefixWatcherSuppressed > 0)
		return true
	if IsSet(_SpaceHoldInputHook) && IsObject(_SpaceHoldInputHook)
		return true
	; A driver that cannot say whether a suppressing capture is live is not
	; proven idle: the guard waits for the next tick rather than reinstalling.
	try return !_EmitReachedScreen()
	catch as Err {
		try LoggerDebug("KeyboardHookGuard", "The capture state could not be read ({1}); the guard treats the driver as busy.", Err.Message)
		return true
	}
}

; Whether a synthetic hold is recorded in the driver's ledgers: a held tap-hold
; modifier, a pending release or a held game key. Declared global one by one:
; a dynamic %Name% reference inside a function looks for a local first and
; throws on an unassigned one.
_KeyboardHookGuardLedgersBusy() {
	global _TH_SyntheticHeldKeys, _TH_SyntheticReleasePendingKeys, _GK_Held
	if IsSet(_TH_SyntheticHeldKeys) && (_TH_SyntheticHeldKeys.Count > 0)
		return true
	if IsSet(_TH_SyntheticReleasePendingKeys) && (_TH_SyntheticReleasePendingKeys.Count > 0)
		return true
	return IsSet(_GK_Held) && (_GK_Held.Count > 0)
}

; The live port: the idle clock, the hook itself and the repeating timer
; (TimerSetCallback; a period of 0 ends it).
_KeyboardHookGuardNativePort() {
	return Map(
		"idle", () => A_TimeIdlePhysical,
		"busy", _KeyboardHookGuardInputBusy,
		"install", () => InstallKeybdHook(true, true),
		"schedule", TimerSetCallback)
}
