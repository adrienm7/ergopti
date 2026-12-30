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
;    (the antivirus surface ceiling of {tools.ci}/security/windows-exe-av-surface.json).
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
;    Windows may remove the hook. The hold is measured on the message pump
;    (point 12): it lasted between the longest stretch without a pass minus
;    one period and that stretch. It adds nothing to a keystroke: two counter
;    reads per period, off the key path.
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
; 12. A late timer is not a held hook. The hook's requests are sent messages,
;    answered whenever the main thread pumps: a Critical section pumps at its
;    message check but runs no timer, and a timer never runs while its own
;    previous tick is suspended under another thread. So the hold is measured
;    on the pump itself: a native timer with a
;    fast callback (User32 SetTimer and its TIMERPROC, dispatched by every
;    message loop) stamps each pass, and the longest stretch without one is the
;    time the hook waited. Only that stretch is a stall; timers late behind a
;    pumping thread are logged as keys that waited, with no reinstall.
; 13. The watchdog's clock restarts when a tick ends, and the start stamps it
;    with the timers it schedules, under Critical: a thread that interrupts the
;    start or the tick's own report (the error window that report opens) is not
;    a gap of the next tick (the two false stalls after the reload of
;    2026-12-12 17:01:30).
; 14. With no slow segment to blame, the culprit is the longest logger
;    lifecycle (START to SUCCESS or ERROR of one tag) that overlapped the hold.
; 15. Every report carries the main thread's own evidence over the gap: its
;    CPU time, the process's page faults and reads, and the system's memory
;    load. A hold with little CPU was a wait (paging, disk, a blocking native
;    call), not a computation: the maintainer's 2.3 s and 3.7 s stalls of
;    2026-12-14 21:12 had no segment, on a PC out of free memory, and nothing
;    said which.
; 16. A segment that covers less than half of the hold is not its culprit: the
;    report names it as the slowest timed part and says the rest is outside the
;    profiler (field log of 2026-12-17: « KL.AVVolume (8.7 ms own) » was named
;    for an 840 ms hold). The window event callbacks dispatched over the gap are
;    counted (HotPath_NoteWinEvent): a backlog of them starves the
;    message pump's timers, and the count shows it.
; 17. A popup prepared in WM_INITMENUPOPUP holds the native menu's loop until
;    it is painted: a hold of 553-653 ms fell inside such a menu, past
;    LowLevelHooksTimeout, while the Hotstrings submenu was built (maintainer's
;    log, 2026-12-21 15:32). The menu renderer serves the hook between its rows
;    (KeyboardHookGuard_ServeHook): only the messages sent to this thread are
;    delivered, so no posted message, hotkey or timer runs inside a build.
; 18. A lifecycle is the culprit of a hold only when the hold covers at least
;    half of it: the menu's own navigation (20303 ms, pumping all along) was
;    named for that 653 ms hold. A hold the native menu's loop must have
;    contained is said to have fallen in a popup's preparation.
; 19. A lifecycle that covers less than half of the hold is not its culprit
;    either: a reload step 2 ms old was named for a hold of 3 s that had ended
;    before it began (hosted Windows, 2026-12-26).
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Constants and state =======
; ======================================
; ======================================

; The running guard, 0 when none: "port", "tick" and "watch_tick" (the bound
; timers), "idle_ms", "interval_ms", "watch_ms", "timeout_ms", "last_ms" (the
; previous watchdog tick), "counters" (ProcessProbeCounters at that tick),
; "reinstall_due", and "reinstalls", "skips" and "stalls" (counts).
global _KeyboardHookGuard := 0
; Native modal loops (menus) since the last watchdog tick: "open_ms" the
; performance-counter time the open one started (0 when none), "ms" the closed
; ones' total.
global _KeyboardHookGuardModal := { open_ms: 0, ms: 0.0 }
; The message pump's heartbeat: "last_ms" the performance-counter time of the
; latest pass (0 before the first), "max_ms" the longest stretch without one
; since the last take, "callback" the native TIMERPROC (0 until armed).
global _KeyboardHookGuardPump := { last_ms: 0.0, max_ms: 0.0, callback: 0 }
; The hook served from inside long work: "last_ms" the performance-counter time
; of the latest serve, "interval_ms" the running guard's
; [adapters] keyboard_hook_serve_interval_ms (0 while no guard runs).
global _KeyboardHookGuardServe := { last_ms: 0.0, interval_ms: 0 }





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
	global _KeyboardHookGuard, _KeyboardHookGuardServe
	if IsSet(_KeyboardHookGuard) && IsObject(_KeyboardHookGuard)
		throw Error("The keyboard hook guard is already running.", -1)
	if !(Port is Map)
		Port := _KeyboardHookGuardNativePort()
	for Name in ["idle", "busy", "install", "schedule", "now_ms", "input_idle", "hook_timeout", "culprit", "modal_ms",
		"pump_arm", "pump_hold", "lifecycle", "counters", "memory", "win_events"] {
		if !Port.Has(Name) || !HasMethod(Port[Name], "Call")
			throw ValueError("The keyboard hook guard port has no callable '" . Name . "'.", -1)
	}
	try LoggerStart("KeyboardHookGuard", "Starting the periodic keyboard hook reinstall and the stall watchdog…")
	Guard := Map("port", Port, "tick", 0, "watch_tick", 0,
		"idle_ms", TimingsGet("adapters", "keyboard_hook_reinstall_idle_ms"),
		"interval_ms", TimingsGet("adapters", "keyboard_hook_reinstall_interval_ms"),
		"watch_ms", TimingsGet("adapters", "keyboard_hook_watchdog_interval_ms"),
		"serve_ms", TimingsGet("adapters", "keyboard_hook_serve_interval_ms"),
		"timeout_ms", KeyboardHookGuard_TimeoutMs(Port["hook_timeout"].Call()),
		"last_ms", 0, "counters", 0, "reinstall_due", false,
		"reinstalls", 0, "skips", 0, "stalls", 0, "waits", 0)
	Guard["tick"] := HotPath_TimerSpan("KeyboardHookGuard.Tick", _KeyboardHookGuardTick.Bind(Guard))
	Guard["watch_tick"] := _KeyboardHookGuardWatch.Bind(Guard)
	; The clock starts with the timers, in one uninterrupted step: a thread run
	; between the stamp and the schedule would be the first tick's gap.
	PreviousCritical := Critical("On")
	try {
		; A slow segment, a menu or a lifecycle before the start is not this interval's.
		Port["culprit"].Call()
		Port["modal_ms"].Call()
		Port["pump_arm"].Call(Guard["watch_ms"])
		Port["pump_hold"].Call()
		Port["win_events"].Call()
		_KeyboardHookGuard := Guard
		_KeyboardHookGuardServe.interval_ms := Guard["serve_ms"]
		Port["schedule"].Call(Guard["tick"], Guard["interval_ms"])
		Port["schedule"].Call(Guard["watch_tick"], Guard["watch_ms"])
		Guard["last_ms"] := Port["now_ms"].Call()
		Guard["counters"] := Port["counters"].Call()
		Port["lifecycle"].Call(Guard["last_ms"], 0)
	} finally Critical(PreviousCritical)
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
	global _KeyboardHookGuard, _KeyboardHookGuardServe
	; The lifecycle teardown can run before boot reached this file's top-level
	; assignment: the global is then unset and no guard runs.
	if !IsSet(_KeyboardHookGuard) || !IsObject(_KeyboardHookGuard)
		return true
	Guard := _KeyboardHookGuard
	_KeyboardHookGuard := 0
	_KeyboardHookGuardServe.interval_ms := 0
	Guard["port"]["schedule"].Call(Guard["tick"], 0)
	Guard["port"]["schedule"].Call(Guard["watch_tick"], 0)
	Guard["port"]["pump_arm"].Call(0)
	try LoggerInfo("KeyboardHookGuard",
		"The keyboard hook guard stopped after {1} reinstall(s), {2} skipped tick(s), {3} stall(s) and {4} wait(s) behind a pumping thread.",
		Guard["reinstalls"], Guard["skips"], Guard["stalls"], Guard["waits"])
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

; One watchdog tick: measures how late it came and how long the message pump
; went without a pass, reports a stall, and runs a due reinstall once the idle
; gate passes.
_KeyboardHookGuardWatch(Guard) {
	global _KeyboardHookGuard
	if !IsSet(_KeyboardHookGuard) || (_KeyboardHookGuard != Guard)
		return
	Port := Guard["port"]
	Now := Port["now_ms"].Call()
	GapMs := Now - Guard["last_ms"]
	; Taken at every tick, so a segment named is one of this interval only.
	Culprit := Port["culprit"].Call()
	ModalMs := Port["modal_ms"].Call()
	HoldMs := Port["pump_hold"].Call()
	; A lifecycle explains a hold only when the hold covers half of it (point 18).
	Work := Port["lifecycle"].Call(Now, GapMs, 2 * (HoldMs >= Guard["timeout_ms"] ? HoldMs : GapMs))
	Evidence := { gap_ms: GapMs, before: Guard["counters"], after: Port["counters"].Call(), memory: Port["memory"],
		win_events: Port["win_events"].Call(), modal_ms: ModalMs }
	if (GapMs >= Guard["interval_ms"]) {
		try LoggerInfo("KeyboardHookGuard",
			"The stall watchdog resumed after {1} ms, as long as a system sleep: not judged as a stall.", Round(GapMs))
	} else if (HoldMs >= Guard["timeout_ms"]) {
		KeyboardHookGuard_ReportStall(Guard, HoldMs, Port["input_idle"].Call(), Culprit, Work, Evidence)
	} else if (GapMs >= Guard["timeout_ms"]) && (GapMs - ModalMs < Guard["timeout_ms"]) {
		try LoggerInfo("KeyboardHookGuard",
			"The stall watchdog waited {1} ms behind a native menu open for {2} ms: its loop answered the keyboard hook and took the keys, so none leaked.",
			Round(GapMs), Round(ModalMs))
	} else if (GapMs >= Guard["timeout_ms"]) {
		KeyboardHookGuard_ReportWait(Guard, GapMs, HoldMs, Culprit, Work, Evidence)
	}
	if Guard["reinstall_due"] && (KeyboardHookGuard_BusyReason(Port, Guard["idle_ms"]) == "")
		_KeyboardHookGuardReinstall(Guard, "after a stall")
	; The next gap starts once this tick is done: its own report, and any
	; thread that interrupted it, held this timer and not the hook.
	Guard["last_ms"] := Port["now_ms"].Call()
	Guard["counters"] := Port["counters"].Call()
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
 * Records one pass of the message pump: the heartbeat's TIMERPROC, run by
 * whichever message loop dispatches it.
 * @param {Number} NowMs Test seam: the performance counter in milliseconds.
 */
KeyboardHookGuard_NotePumpBeat(NowMs := unset) {
	global _KeyboardHookGuardPump
	Now := IsSet(NowMs) ? NowMs : _KeyboardHookGuardNowMs()
	if _KeyboardHookGuardPump.last_ms && (Now - _KeyboardHookGuardPump.last_ms > _KeyboardHookGuardPump.max_ms)
		_KeyboardHookGuardPump.max_ms := Now - _KeyboardHookGuardPump.last_ms
	_KeyboardHookGuardPump.last_ms := Now
}

/**
 * Hands over the longest stretch the message pump went without a pass since
 * the last call, the open one counted up to now. The caller runs on the pump
 * (a timer is dispatched by it), so now is a pass and starts the next stretch.
 * @param {Number} NowMs Test seam: the performance counter in milliseconds.
 * @returns {Number} Milliseconds; 0 before the first pass.
 */
KeyboardHookGuard_TakePumpHoldMs(NowMs := unset) {
	global _KeyboardHookGuardPump
	Now := IsSet(NowMs) ? NowMs : _KeyboardHookGuardNowMs()
	Taken := _KeyboardHookGuardPump.max_ms
	if _KeyboardHookGuardPump.last_ms
		Taken := Max(Taken, Now - _KeyboardHookGuardPump.last_ms)
	_KeyboardHookGuardPump.max_ms := 0.0
	_KeyboardHookGuardPump.last_ms := Now
	return Taken
}

/**
 * Answers the keyboard hook from inside long work that holds the message
 * loop: a submenu built before paint holds the native menu's loop (point 17). The hook thread waits on the main thread for every #HotIf
 * criterion; PeekMessage with PM_QS_SENDMESSAGE delivers only the messages sent
 * to this thread, the hook's requests among them, and removes nothing, so no
 * posted message, hotkey or timer runs inside the caller. At most one serve per
 * [adapters] keyboard_hook_serve_interval_ms, and none while no guard runs;
 * each one is a pass of the pump heartbeat.
 * @param {Number} NowMs Test seam: the performance counter in milliseconds.
 * @param {Func} PeekFn Test seam replacing the native peek.
 * @returns {Boolean} True when this call served the hook.
 */
KeyboardHookGuard_ServeHook(NowMs := unset, PeekFn := 0) {
	global _KeyboardHookGuardServe
	if !_KeyboardHookGuardServe.interval_ms
		return false
	Now := IsSet(NowMs) ? NowMs : _KeyboardHookGuardNowMs()
	if (Now - _KeyboardHookGuardServe.last_ms < _KeyboardHookGuardServe.interval_ms)
		return false
	_KeyboardHookGuardServe.last_ms := Now
	(HasMethod(PeekFn, "Call") ? PeekFn : _KeyboardHookGuardPeekSent).Call()
	KeyboardHookGuard_NotePumpBeat(Now)
	return true
}

/**
 * Answers the keyboard hook now, whatever the serve interval and with no guard
 * running: for the exit, which stops the guard and must not leave a key waiting.
 */
KeyboardHookGuard_AnswerNow() {
	_KeyboardHookGuardPeekSent()
}

/**
 * Keeps the keyboard hook installed while the hotkeys are suspended. It then lets
 * every key through and asks this thread nothing.
 *
 * Without it, suspending the last hotkey makes AutoHotkey end the hook's thread and
 * wait 500 ms at most. A key that is waiting for a #HotIf answer holds that thread
 * for up to a second: AutoHotkey gives up, keeps the handle of a thread that ends
 * later, and its next Hotkey() call waits for that thread for ever (v2.0.26,
 * WaitHookIdle). One prepared boot in 45 hung that way with a key every 15 ms.
 */
KeyboardHookGuard_KeepHook() {
	InstallKeybdHook(true)
}

/**
 * Removes this process's keyboard and mouse hooks, whatever hotkey still asks for
 * them: another driver takes the keys, and every key it sends would wait here.
 * @param {Func} RemoveFn Test seam: removes the keyboard hook.
 * @param {Func} InstallFn Test seam: installs the keyboard hook.
 * @param {Func} NowFn Test seam: ms.
 * @param {Func} InstallMouseFn Test seam for the InstallMouseHook built-in.
 * @returns {Boolean} Whether the hook's thread ended.
 */
KeyboardHookGuard_RemoveHooks(RemoveFn := () => InstallKeybdHook(false, true), InstallFn := InstallKeybdHook,
		NowFn := () => A_TickCount, InstallMouseFn := InstallMouseHook) {
	; AutoHotkey stops waiting for the thread after 500 ms (KeyboardHookGuard_KeepHook):
	; a new hook gives it a thread it knows, to be ended in turn.
	static ATTEMPTS := 3, GAVE_UP_MS := 400
	; The keyboard's goes first, beside a mouse hook: while one stays, AutoHotkey waits
	; with PeekMessage, which answers the key the hook holds at that moment. With none
	; left it only sleeps: that key waited 500 ms, and could vanish with the thread.
	InstallMouseFn.Call(true)
	loop ATTEMPTS {
		KeyboardHookGuard_AnswerUntilQuiet()
		Started := NowFn.Call()
		RemoveFn.Call()
		if NowFn.Call() - Started < GAVE_UP_MS {
			InstallMouseFn.Call(false, true)
			return true
		}
		KeyboardHookGuard_AnswerNow()
		InstallFn.Call(true, true)
	}
	InstallMouseFn.Call(false, true)
	return false
}

/**
 * Installs the hooks this process's hotkeys and input hooks need again, and no other,
 * after KeyboardHookGuard_RemoveHooks.
 * @param {Func} InstallFn Test seam for the InstallKeybdHook built-in.
 */
KeyboardHookGuard_RestoreHooks(InstallFn := InstallKeybdHook) {
	InstallFn.Call(false)
}

/**
 * Whether a hotkey or a hotstring the hook has taken still waits for this thread.
 * Once the hooks are gone, none can be added.
 * @returns {Boolean}
 */
KeyboardHookGuard_KeysQueued() {
	; The hook posts AHK_HOOK_HOTKEY (WM_USER) and AHK_HOTSTRING, the next one (hook.h).
	static AHK_HOOK_HOTKEY := 0x400, AHK_HOTSTRING := 0x401, PM_NOREMOVE := 0
	static Msg := Buffer(A_PtrSize == 8 ? 48 : 28, 0)
	return DllCall("User32\PeekMessageW", "Ptr", Msg, "Ptr", 0, "UInt", AHK_HOOK_HOTKEY,
		"UInt", AHK_HOTSTRING, "UInt", PM_NOREMOVE, "Int") ? true : false
}

/**
 * Answers the keyboard hook until it asks nothing for a moment: one key asks one
 * question for each hotkey of that key, each after the answer to the last.
 */
KeyboardHookGuard_AnswerUntilQuiet() {
	static QS_SENDMESSAGE := 0x40, QUIET_MS := 2, BUDGET_MS := 50
	Started := QuietSince := BootClockWallMs()
	loop {
		Now := BootClockWallMs()
		if (DllCall("User32\GetQueueStatus", "UInt", QS_SENDMESSAGE, "UInt") >> 16) & QS_SENDMESSAGE {
			KeyboardHookGuard_AnswerNow()
			QuietSince := BootClockWallMs()
		} else if Now - QuietSince >= QUIET_MS
			return
		if Now - Started >= BUDGET_MS
			return
	}
}

; Delivers the messages other threads sent to this one, and only those.
_KeyboardHookGuardPeekSent() {
	; PM_NOREMOVE (0) with PM_QS_SENDMESSAGE (QS_SENDMESSAGE 0x40, shifted 16).
	static PM_QS_SENDMESSAGE := 0x400000, Msg := Buffer(A_PtrSize == 8 ? 48 : 28, 0)
	DllCall("User32\PeekMessageW", "Ptr", Msg, "Ptr", 0, "UInt", 0, "UInt", 0, "UInt", PM_QS_SENDMESSAGE, "Int")
}

; The heartbeat's TIMERPROC (hwnd, message, id, time): fast mode, so it runs
; inside the loop that dispatched it, Critical section or menu included.
_KeyboardHookGuardPumpBeat(Hwnd, Message, Id, Time) {
	KeyboardHookGuard_NotePumpBeat()
	return 0
}

; Arms the heartbeat at PeriodMs on the script's window, or ends it at 0.
_KeyboardHookGuardPumpArm(PeriodMs) {
	global _KeyboardHookGuardPump
	; A timer id of this module on the script's window: AutoHotkey's own script
	; timers use low ids and a null TIMERPROC.
	static TIMER_ID := 0x4B48
	if !PeriodMs {
		DllCall("User32\KillTimer", "Ptr", A_ScriptHwnd, "UPtr", TIMER_ID)
		return true
	}
	if !_KeyboardHookGuardPump.callback
		_KeyboardHookGuardPump.callback := CallbackCreate(_KeyboardHookGuardPumpBeat, "F", 4)
	_KeyboardHookGuardPump.last_ms := 0.0
	_KeyboardHookGuardPump.max_ms := 0.0
	if !DllCall("User32\SetTimer", "Ptr", A_ScriptHwnd, "UPtr", TIMER_ID, "UInt", PeriodMs,
			"Ptr", _KeyboardHookGuardPump.callback, "UPtr")
		throw OSError(A_LastError, -1, "The keyboard hook guard's message-pump heartbeat could not be armed.")
	return true
}

/**
 * The culprit, in words: the slow segment that covers at least half of the
 * hold, else the longest lifecycle that overlapped it and covers as much, else
 * the slowest timed one named as a small part of it, else what neither can see.
 * @param {Object|Integer} Culprit HotPath_TakeStallCulprit's answer.
 * @param {Object|Integer} Work LoggerTakeLongestLifecycle's answer.
 * @param {Number} HoldMs The shortest the hold can have been.
 * @returns {String}
 */
_KeyboardHookGuardCulpritText(Culprit, Work, HoldMs := 0) {
	static Unseen := "a #HotIf criterion, a native call outside the profiler or a backlog of window events"
	Segment := IsObject(Culprit)
		? Format("{1} ({2:.1f} ms own, {3:.1f} ms total, parent {4})",
			Culprit.Segment, Culprit.OwnMs, Culprit.TotalMs, Culprit.Parent)
		: ""
	if IsObject(Culprit) && (Culprit.OwnMs * 2 >= HoldMs)
		return Segment
	Step := IsObject(Work)
		? Format("[{1}] '{2}' ({3:.0f} ms{4})", Work.Tag, Work.Msg, Work.Ms, Work.Running ? ", still running" : "")
		: ""
	if IsObject(Work) && (Work.Ms * 2 >= HoldMs)
		return Step
	if IsObject(Culprit)
		return Format("no [HotPath] segment explains it: the slowest timed one, {1}, covers less than half of it; the rest is {2}",
			Segment, Unseen)
	if IsObject(Work)
		return Format("no [HotPath] segment and no logged lifecycle explains it: the longest one, {1}, covers less than half of it; the rest is {2}",
			Step, Unseen)
	return "no [HotPath] segment and no logged lifecycle: " . Unseen
}

/**
 * Where a hold fell when a native menu was open: the time outside the menu's
 * loop too short to hold it, the loop held it, and inside that loop only a
 * popup's preparation runs script code (its submenu built before paint, its
 * rows converted and measured).
 * @param {Object|Integer} Evidence The watchdog tick's evidence (gap_ms,
 *   modal_ms), or 0.
 * @param {Number} HoldMs The shortest the hold can have been.
 * @returns {String} A sentence to append to a report, "" when the hold may lie
 *   outside every menu.
 */
_KeyboardHookGuardMenuText(Evidence, HoldMs) {
	if !IsObject(Evidence) || !Evidence.HasOwnProp("modal_ms") || !Evidence.modal_ms
		return ""
	if (Evidence.gap_ms - Evidence.modal_ms >= HoldMs)
		return ""
	return Format(" A native menu was open for {1:.0f} ms of the {2:.0f} ms gap and its loop pumps between popups, so the hold fell in a popup's preparation: a submenu built before paint, its rows converted or measured.",
		Evidence.modal_ms, Evidence.gap_ms)
}

/**
 * The main thread's own account of a gap: what it computed against what the
 * process waited for, and how much memory the system had left.
 * @param {Object|Integer} Evidence { gap_ms, before, after, memory, win_events }
 *   from the watchdog tick (ProcessProbeCounters samples, the memory port and
 *   the window event count), or 0.
 * @returns {String} A sentence to append to a report, "" without evidence.
 */
KeyboardHookGuard_EvidenceText(Evidence) {
	if !IsObject(Evidence) || !IsObject(Evidence.before) || !IsObject(Evidence.after)
		return ""
	Before := Evidence.before, After := Evidence.after
	; Kernel and user times are 100 ns units.
	CpuMs := ((After[2] - Before[2]) + (After[3] - Before[3])) / 10000
	Memory := Evidence.memory.Call()
	Text := Format(" Main thread: {1:.0f} ms of CPU over the {2:.0f} ms gap, {3} page fault(s) and {4} read(s) in the process; system memory {5}% in use, {6} MB available; {7} window event callback(s) dispatched.",
		CpuMs, Evidence.gap_ms, After[4] - Before[4], After[5] - Before[5], Memory.load_pct, Memory.avail_mb,
		Evidence.win_events)
	; Thread times advance by scheduler ticks (about 16 ms): a quarter of the
	; gap leaves that granularity far behind for any hold past the timeout.
	if CpuMs < Evidence.gap_ms / 4
		Text .= " It mostly waited rather than computed: paging, disk or a blocking native call."
	return Text
}

/**
 * Reports timers held past LowLevelHooksTimeout by a thread that kept pumping
 * messages (a Critical section, an await, a Sleep): the hook was answered and
 * no key leaked, but hotkeys waited for that thread.
 * @param {Map} Guard The running guard.
 * @param {Number} GapMs Milliseconds since the previous tick ended.
 * @param {Number} HoldMs The longest stretch the pump went without a pass.
 * @param {Object|Integer} Culprit HotPath_TakeStallCulprit's answer.
 * @param {Object|Integer} Work LoggerTakeLongestLifecycle's answer.
 * @param {Object|Integer} Evidence KeyboardHookGuard_EvidenceText's input, or 0.
 */
KeyboardHookGuard_ReportWait(Guard, GapMs, HoldMs, Culprit, Work := 0, Evidence := 0) {
	Guard["waits"] += 1
	try LoggerWarn("HotPath",
		"Main thread busy {1} ms: its message loop answered the keyboard hook within {2} ms, so no key leaked, but hotkeys and timers waited. Culprit: {3}.{4}",
		Round(GapMs), Round(HoldMs), _KeyboardHookGuardCulpritText(Culprit, Work, GapMs), KeyboardHookGuard_EvidenceText(Evidence))
}

/**
 * Reports a main-thread stall measured by a late watchdog tick.
 * @param {Map} Guard The running guard.
 * @param {Number} GapMs The longest stretch the message pump went without a pass.
 * @param {Integer} InputIdleMs Milliseconds since the last input of any kind.
 * @param {Object|Integer} Culprit HotPath_TakeStallCulprit's answer.
 * @param {Object|Integer} Work LoggerTakeLongestLifecycle's answer.
 * @param {Object|Integer} Evidence KeyboardHookGuard_EvidenceText's input, or 0.
 * @returns {String} "leak" (input arrived over a hold past the timeout),
 *   "possible" (input arrived, the hold may have stayed under it) or "quiet".
 */
KeyboardHookGuard_ReportStall(Guard, GapMs, InputIdleMs, Culprit, Work := 0, Evidence := 0) {
	Guard["stalls"] += 1
	MinMs := Max(0, GapMs - Guard["watch_ms"])
	TimeoutMs := Guard["timeout_ms"]
	Named := _KeyboardHookGuardCulpritText(Culprit, Work, MinMs) . "." . _KeyboardHookGuardMenuText(Evidence, MinMs)
		. KeyboardHookGuard_EvidenceText(Evidence)
	if (InputIdleMs >= GapMs) {
		try LoggerWarn("HotPath",
			"Keyboard hook stall: the main thread was held {1}-{2} ms against LowLevelHooksTimeout {3} ms; no input arrived, so no key leaked. Culprit: {4}",
			Round(MinMs), Round(GapMs), TimeoutMs, Named)
		return "quiet"
	}
	Guard["reinstall_due"] := true
	if (MinMs >= TimeoutMs) {
		try LoggerError("HotPath",
			"Keyboard hook stall: the main thread was held {1}-{2} ms, past LowLevelHooksTimeout {3} ms, while input arrived: Windows let the native key through and may have removed the hook, which is reinstalled at the first idle moment. Culprit: {4}",
			Round(MinMs), Round(GapMs), TimeoutMs, Named)
		return "leak"
	}
	try LoggerWarn("HotPath",
		"Keyboard hook stall: the main thread was held {1}-{2} ms against LowLevelHooksTimeout {3} ms while input arrived: a native key may have leaked; the hook is reinstalled at the first idle moment. Culprit: {4}",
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
; suppression, a suppressing input hook (_EmitReachedScreen), or an exit that left the
; hooks out and is asked again in a moment. Every name is
; guarded: the headless harness loads a subset of the driver. ScreenFn is the
; test seam for _EmitReachedScreen, which that subset does not load.
_KeyboardHookGuardInputBusy(ScreenFn := 0) {
	if _KeyboardHookGuardLedgersBusy()
		return true
	if IsSet(ExitKeysAreOut) && ExitKeysAreOut()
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
	try return !(ScreenFn ? ScreenFn.Call() : _EmitReachedScreen())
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
; milliseconds, the registry timeout, the profiler's culprit, the time native
; menu loops held, the message pump's heartbeat, the logger's lifecycles, the
; main thread's counters and the system's memory status.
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
		"modal_ms", KeyboardHookGuard_TakeModalMs,
		"pump_arm", _KeyboardHookGuardPumpArm,
		"pump_hold", KeyboardHookGuard_TakePumpHoldMs,
		"lifecycle", LoggerTakeLongestLifecycle,
		"counters", ProcessProbeCounters,
		"memory", SystemMemoryStatus,
		"win_events", HotPath_TakeWinEvents)
}

; The system's memory load and available physical memory (GlobalMemoryStatusEx).
; @returns {Object} { load_pct, avail_mb }
SystemMemoryStatus() {
	Status := Buffer(64, 0)
	NumPut("UInt", 64, Status, 0)
	if !DllCall("Kernel32\GlobalMemoryStatusEx", "Ptr", Status, "Int")
		throw OSError(A_LastError, -1, "GlobalMemoryStatusEx")
	; dwMemoryLoad at 4, ullAvailPhys at 16.
	return { load_pct: NumGet(Status, 4, "UInt"), avail_mb: NumGet(Status, 16, "Int64") // 1048576 }
}
