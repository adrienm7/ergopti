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
;    shutdown) ends both timers, and a failed reinstall is logged and retried.
; 6. Every native call is a port, so the tests replay the decisions without
;    touching the real hook.
; 7. The stall watchdog is the alarm the profiler cannot raise. The hook thread
;    waits on the main thread for every #HotIf criterion, and those criteria
;    are outside [HotPath]: a main thread held past LowLevelHooksTimeout (a
;    slow criterion, a Critical section, a native call no segment times) lets
;    the native key through while AutoHotkey still sends the remapped one, and
;    Windows may remove the hook. Nothing runs on the main thread during such
;    a hold, the watchdog's timer included, so a tick late by more than the
;    timeout measured one: the hold lasted between the gap minus one period
;    and the gap. It adds nothing to a keystroke: one counter read per period,
;    off the key path.
; 8. A stall logs [HotPath] with its culprit: the slow segment with the most
;    own time the profiler reported over the same interval, or the statement
;    that no segment covered it. LowLevelHooksTimeout is read once at start
;    (HKCU\Control Panel\Desktop; the system default when absent, capped as
;    Windows caps it).
; 9. A stall during which input arrived makes a reinstall due: from the next
;    watchdog tick on it runs as soon as the idle gate of point 2 passes,
;    instead of at the next interval. A removed hook no longer sees keys, so
;    its physical idle clock grows by itself and the gate opens even while the
;    person types. A gap as long as the reinstall interval is a system sleep,
;    not a stall.
; 10. A native menu (the tray menu) runs its own message loop on the main
;    thread: AutoHotkey runs no timer inside it, but the loop still delivers the
;    hook's #HotIf requests (AHK_HOT_IF_EVAL is answered by the window
;    procedure, script2.cpp), and the keys go to the menu. A gap the menu
;    explains is logged as such, with no reinstall: it held no key (field
;    report #119 read a 3.9 s menu as a leak).
; 11. A repeating timer wrapped in HotPath_TimerSpan is named as the culprit
;    of a stall it caused, still running or not.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Constants and state =======
; ======================================
; ======================================

; The running guard, 0 when none: "port", "tick" and "watch_tick" (the bound
; timers), "idle_ms", "interval_ms", "watch_ms", "timeout_ms", "last_ms" (the
; previous watchdog tick), "reinstall_due", and "reinstalls", "skips" and
; "stalls" (counts).
global _KeyboardHookGuard := 0
; Native modal loops (menus) since the last watchdog tick: "open_ms" the
; performance-counter time the open one started (0 when none), "ms" the closed
; ones' total.
global _KeyboardHookGuardModal := { open_ms: 0, ms: 0.0 }





; =================================
; =================================
; ======= 2/ Start and stop =======
; =================================
; =================================

/**
 * Starts the periodic reinstall of the keyboard hook.
 * Starts the periodic keyboard hook reinstall and the stall watchdog.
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
	for Name in ["idle", "busy", "install", "schedule", "now_ms", "input_idle", "hook_timeout", "culprit", "modal_ms"] {
		if !Port.Has(Name) || !HasMethod(Port[Name], "Call")
			throw ValueError("The keyboard hook guard port has no callable '" . Name . "'.", -1)
	}
	try LoggerStart("KeyboardHookGuard", "Starting the periodic keyboard hook reinstall and the stall watchdog…")
	Guard := Map("port", Port, "tick", 0, "watch_tick", 0,
		"idle_ms", TimingsGet("adapters", "keyboard_hook_reinstall_idle_ms"),
		"interval_ms", TimingsGet("adapters", "keyboard_hook_reinstall_interval_ms"),
		"watch_ms", TimingsGet("adapters", "keyboard_hook_watchdog_interval_ms"),
		"timeout_ms", KeyboardHookGuard_TimeoutMs(Port["hook_timeout"].Call()),
		"last_ms", Port["now_ms"].Call(), "reinstall_due", false,
		"reinstalls", 0, "skips", 0, "stalls", 0)
	Guard["tick"] := HotPath_TimerSpan("KeyboardHookGuard.Tick", _KeyboardHookGuardTick.Bind(Guard))
	Guard["watch_tick"] := _KeyboardHookGuardWatch.Bind(Guard)
	; A slow segment or a menu before the start is not this interval's.
	Port["culprit"].Call()
	Port["modal_ms"].Call()
	_KeyboardHookGuard := Guard
	Port["schedule"].Call(Guard["tick"], Guard["interval_ms"])
	Port["schedule"].Call(Guard["watch_tick"], Guard["watch_ms"])
	try LoggerSuccess("KeyboardHookGuard",
		"The keyboard hook is reinstalled every {1} ms once idle for {2} ms; the stall watchdog ticks every {3} ms against LowLevelHooksTimeout {4} ms.",
		Guard["interval_ms"], Guard["idle_ms"], Guard["watch_ms"], Guard["timeout_ms"])
	return true
}

/**
 * The LowLevelHooksTimeout Windows applies, from the registry value.
 * @param {Any} Raw The registry value; "" when absent.
 * @returns {Integer} Milliseconds: the system default when absent, the value
 *   capped at the largest timeout Windows honours otherwise.
 */
KeyboardHookGuard_TimeoutMs(Raw) {
	if (Raw == "")
		return TimingsGet("adapters", "keyboard_hook_timeout_default_ms")
	if !IsInteger(Raw) || (Integer(Raw) <= 0)
		throw ValueError("LowLevelHooksTimeout must be a positive integer of milliseconds.", -1, Raw)
	return Min(Integer(Raw), TimingsGet("adapters", "keyboard_hook_timeout_max_ms"))
}

/**
 * Stops the guard: ends both timers. Nothing to do when none runs.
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
	Guard["port"]["schedule"].Call(Guard["watch_tick"], 0)
	try LoggerInfo("KeyboardHookGuard",
		"The keyboard hook guard stopped after {1} reinstall(s), {2} skipped tick(s) and {3} stall(s).",
		Guard["reinstalls"], Guard["skips"], Guard["stalls"])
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
	_KeyboardHookGuardReinstall(Guard, "periodic")
}

; Reinstalls the hook once; a refusal is logged and left to the next tick.
; @param {Map} Guard The running guard.
; @param {String} Why "periodic" or "after a stall".
; @returns {Boolean} True once reinstalled.
_KeyboardHookGuardReinstall(Guard, Why) {
	try LoggerStart("KeyboardHookGuard", "Reinstalling the keyboard hook ({1})…", Why)
	try Guard["port"]["install"].Call()
	catch as Err {
		try LoggerError("KeyboardHookGuard", "The keyboard hook could not be reinstalled: {1}. It is tried again at the next tick.",
			Err.Message)
		return false
	}
	Guard["reinstalls"] += 1
	Guard["reinstall_due"] := false
	try LoggerSuccess("KeyboardHookGuard", "The keyboard hook was reinstalled ({1}).", Why)
	return true
}





; =====================================
; =====================================
; ======= 4/ The stall watchdog =======
; =====================================
; =====================================

; One watchdog tick: measures how late it came, reports a stall, and runs a due
; reinstall once the idle gate passes.
_KeyboardHookGuardWatch(Guard) {
	global _KeyboardHookGuard
	if !IsSet(_KeyboardHookGuard) || (_KeyboardHookGuard != Guard)
		return
	Port := Guard["port"]
	Now := Port["now_ms"].Call()
	GapMs := Now - Guard["last_ms"]
	Guard["last_ms"] := Now
	; Taken at every tick, so a segment named is one of this interval only.
	Culprit := Port["culprit"].Call()
	ModalMs := Port["modal_ms"].Call()
	if (GapMs >= Guard["interval_ms"]) {
		try LoggerInfo("KeyboardHookGuard",
			"The stall watchdog resumed after {1} ms, as long as a system sleep: not judged as a stall.", Round(GapMs))
	} else if (GapMs >= Guard["timeout_ms"]) && (GapMs - ModalMs < Guard["timeout_ms"]) {
		try LoggerInfo("KeyboardHookGuard",
			"The stall watchdog waited {1} ms behind a native menu open for {2} ms: its loop answered the keyboard hook and took the keys, so none leaked.",
			Round(GapMs), Round(ModalMs))
	} else if (GapMs >= Guard["timeout_ms"]) {
		KeyboardHookGuard_ReportStall(Guard, GapMs, Port["input_idle"].Call(), Culprit)
	}
	if Guard["reinstall_due"] && (KeyboardHookGuard_BusyReason(Port, Guard["idle_ms"]) == "")
		_KeyboardHookGuardReinstall(Guard, "after a stall")
}

/**
 * Records a native menu loop opening or closing (WM_ENTERMENULOOP and
 * WM_EXITMENULOOP): the watchdog does not take the time it spent as a hold.
 * @param {Boolean} Open True when the loop starts.
 * @param {Number} NowMs Test seam: the performance counter in milliseconds.
 */
KeyboardHookGuard_NoteModalLoop(Open, NowMs := unset) {
	global _KeyboardHookGuardModal
	Now := IsSet(NowMs) ? NowMs : _KeyboardHookGuardNowMs()
	if Open {
		if !_KeyboardHookGuardModal.open_ms
			_KeyboardHookGuardModal.open_ms := Now
		return
	}
	if _KeyboardHookGuardModal.open_ms {
		_KeyboardHookGuardModal.ms += Now - _KeyboardHookGuardModal.open_ms
		_KeyboardHookGuardModal.open_ms := 0
	}
}

/**
 * Hands over the time native menu loops held since the last call, an open one
 * counted up to now, and starts the next interval.
 * @param {Number} NowMs Test seam: the performance counter in milliseconds.
 * @returns {Number} Milliseconds.
 */
KeyboardHookGuard_TakeModalMs(NowMs := unset) {
	global _KeyboardHookGuardModal
	Now := IsSet(NowMs) ? NowMs : _KeyboardHookGuardNowMs()
	Taken := _KeyboardHookGuardModal.ms
	_KeyboardHookGuardModal.ms := 0.0
	if _KeyboardHookGuardModal.open_ms {
		Taken += Now - _KeyboardHookGuardModal.open_ms
		_KeyboardHookGuardModal.open_ms := Now
	}
	return Taken
}

_KeyboardHookGuardNowMs() {
	static MsPerTick := 1000.0 / PerfClockFrequency()
	return PerfClockTicks() * MsPerTick
}

/**
 * Reports a main-thread stall measured by a late watchdog tick.
 * @param {Map} Guard The running guard.
 * @param {Number} GapMs Milliseconds since the previous tick.
 * @param {Integer} InputIdleMs Milliseconds since the last input of any kind.
 * @param {Object|Integer} Culprit HotPath_TakeStallCulprit's answer.
 * @returns {String} "leak" (input arrived over a hold past the timeout),
 *   "possible" (input arrived, the hold may have stayed under it) or "quiet".
 */
KeyboardHookGuard_ReportStall(Guard, GapMs, InputIdleMs, Culprit) {
	Guard["stalls"] += 1
	MinMs := Max(0, GapMs - Guard["watch_ms"])
	TimeoutMs := Guard["timeout_ms"]
	Named := IsObject(Culprit)
		? Format("{1} ({2:.1f} ms own, {3:.1f} ms total, parent {4})",
			Culprit.Segment, Culprit.OwnMs, Culprit.TotalMs, Culprit.Parent)
		: "no [HotPath] segment: a #HotIf criterion, a Critical section, a native call outside the profiler or a backlog of window events"
	if (InputIdleMs >= GapMs) {
		try LoggerWarn("HotPath",
			"Keyboard hook stall: the main thread was held {1}-{2} ms against LowLevelHooksTimeout {3} ms; no input arrived, so no key leaked. Culprit: {4}.",
			Round(MinMs), Round(GapMs), TimeoutMs, Named)
		return "quiet"
	}
	Guard["reinstall_due"] := true
	if (MinMs >= TimeoutMs) {
		try LoggerError("HotPath",
			"Keyboard hook stall: the main thread was held {1}-{2} ms, past LowLevelHooksTimeout {3} ms, while input arrived: Windows let the native key through and may have removed the hook, which is reinstalled at the first idle moment. Culprit: {4}.",
			Round(MinMs), Round(GapMs), TimeoutMs, Named)
		return "leak"
	}
	try LoggerWarn("HotPath",
		"Keyboard hook stall: the main thread was held {1}-{2} ms against LowLevelHooksTimeout {3} ms while input arrived: a native key may have leaked; the hook is reinstalled at the first idle moment. Culprit: {4}.",
		Round(MinMs), Round(GapMs), TimeoutMs, Named)
	return "possible"
}





; ===========================
; ===========================
; ======= 5/ The port =======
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

; The live port: the idle clocks, the hook itself, the repeating timers
; (TimerSetCallback; a period of 0 ends one), the performance counter in
; milliseconds, the registry timeout, the profiler's culprit and the time native
; menu loops held.
_KeyboardHookGuardNativePort() {
	return Map(
		"idle", () => A_TimeIdlePhysical,
		"busy", _KeyboardHookGuardInputBusy,
		"install", () => InstallKeybdHook(true, true),
		"schedule", TimerSetCallback,
		"now_ms", _KeyboardHookGuardNowMs,
		; Any input, injected or not: a removed hook no longer updates the
		; physical clock, and a leaked key is input all the same.
		"input_idle", () => A_TimeIdle,
		"hook_timeout", () => RegRead("HKCU\Control Panel\Desktop", "LowLevelHooksTimeout", ""),
		"culprit", HotPath_TakeStallCulprit,
		"modal_ms", KeyboardHookGuard_TakeModalMs)
}
