; tests/unit/platform/input/test_keyboard_hook_guard.ahk

; ==============================================================================
; MODULE: Keyboard Hook Guard
; DESCRIPTION:
; Windows removes a slow low-level keyboard hook without telling the process
; (maintainer decision of 2026-11-26: reinstall it periodically with
; InstallKeybdHook(true, true)). The reinstall rebuilds the hook's key state,
; so it must never run while a key is held or an input transaction is in
; flight (a held key repeats, so the idle clock covers it; the driver's synthetic
; holds are read from its ledgers). A fake port replays the decisions; the real hook is never touched.
; The stall watchdog is the alarm for a main thread held past LowLevelHooksTimeout
; (a #HotIf criterion is outside [HotPath]): a late tick reports the hold with its
; culprit and makes a reinstall due at the first idle moment.
; The Node twin {tools.test}/test-keyboard-hook-guard-contract.cjs pins the
; registry keys and the wiring where AutoHotkey does not run.
; ==============================================================================

#Requires AutoHotkey v2.0




; A port recording every native call: "idle" the physical idle time, "busy" a
; synthetic hold or an input transaction, "fail" a refused reinstall, "now" the
; watchdog clock in ms, "input_idle" the idle time of any input, "timeout" the
; registry value, "culprit" the profiler's slow segment, "modal" the time a
; native menu held since the last tick, "pump" the longest stretch the message
; pump went without a pass, "pump_period" the heartbeat armed (0 when none),
; "work" the logger lifecycle to name and "work_max" the longest one the
; watchdog accepted. "timers" maps each scheduled callback to
; its period.
_KHGT_Port(State) {
	Install() {
		if State["fail"]
			throw OSError(5, -1, "InstallKeybdHook")
		State["installs"] += 1
	}
	Schedule(Fn, Ms) {
		if (Ms == 0) {
			if State["timers"].Has(Fn)
				State["timers"].Delete(Fn)
		} else
			State["timers"][Fn] := Ms
	}
	Culprit() {
		Taken := State["culprit"]
		State["culprit"] := 0
		return Taken
	}
	Modal() {
		Taken := State["modal"]
		State["modal"] := 0
		return Taken
	}
	PumpHold() {
		Taken := State["pump"]
		State["pump"] := 0
		return Taken
	}
	Lifecycle(NowMs, WindowMs, MaxMs := 0) {
		Taken := State["work"]
		State["work"] := 0
		State["work_max"] := MaxMs
		return (IsObject(Taken) && MaxMs && (Taken.Ms > MaxMs)) ? 0 : Taken
	}
	WinEvents() {
		Taken := State["win_events"]
		State["win_events"] := 0
		return Taken
	}
	return Map("idle", () => State["idle"], "busy", () => State["busy"],
		"install", Install, "schedule", Schedule,
		"now_ms", () => State["now"], "input_idle", () => State["input_idle"],
		"hook_timeout", () => State["timeout"], "culprit", Culprit, "modal_ms", Modal,
		"pump_arm", (PeriodMs) => (State["pump_period"] := PeriodMs, true), "pump_hold", PumpHold,
		"lifecycle", Lifecycle, "counters", () => State["counters"].Clone(), "memory", () => State["memory"],
		"win_events", WinEvents)
}

_KHGT_State() {
	return Map("idle", 60000, "busy", false, "fail", false, "installs", 0, "timers", Map(),
		"now", 1000.0, "input_idle", 60000, "timeout", "", "culprit", 0, "modal", 0,
		"pump", 0, "pump_period", 0, "work", 0, "work_max", 0,
		; ProcessProbeCounters' shape: cycles, kernel and user 100 ns, page faults,
		; reads, read bytes, other I/O.
		"counters", [0, 0, 0, 0, 0, 0, 0], "memory", { load_pct: 50, avail_mb: 4096 }, "win_events", 0)
}

; The running guard's reinstall tick.
_KHGT_Tick() {
	global _KeyboardHookGuard
	return _KeyboardHookGuard["tick"]
}

; The running guard's watchdog tick.
_KHGT_Watch() {
	global _KeyboardHookGuard
	return _KeyboardHookGuard["watch_tick"]
}

; The tick reinstalls once when the person is idle, at the registry cadence.
_KHGT_ReinstallsWhenIdle() {
	State := _KHGT_State()
	AssertTrue(KeyboardHookGuard_Start(_KHGT_Port(State)))
	try {
		AssertTrue(KeyboardHookGuard_IsRunning())
		AssertEqual(TimingsGet("adapters", "keyboard_hook_reinstall_interval_ms"), State["timers"][_KHGT_Tick()],
			"the guard ticks at the registry interval")
		AssertEqual(TimingsGet("adapters", "keyboard_hook_watchdog_interval_ms"), State["timers"][_KHGT_Watch()],
			"the watchdog ticks at its registry interval")
		_KHGT_Tick().Call()
		AssertEqual(1, State["installs"], "an idle tick reinstalls the hook")
		_KHGT_Tick().Call()
		AssertEqual(2, State["installs"], "every idle tick reinstalls it again")
	} finally KeyboardHookGuard_Stop()
}

; A recent physical input and a busy driver each skip the tick: the reinstall
; would rebuild the key state under the hand.
_KHGT_SkipsWhileInputIsInFlight() {
	State := _KHGT_State()
	KeyboardHookGuard_Start(_KHGT_Port(State))
	try {
		State["idle"] := TimingsGet("adapters", "keyboard_hook_reinstall_idle_ms") - 1
		_KHGT_Tick().Call()
		AssertEqual(0, State["installs"], "input within the idle requirement skips the tick")
		State["idle"] := TimingsGet("adapters", "keyboard_hook_reinstall_idle_ms")
		State["busy"] := true
		_KHGT_Tick().Call()
		AssertEqual(0, State["installs"], "a synthetic hold or an input transaction skips the tick")
		State["busy"] := false
		_KHGT_Tick().Call()
		AssertEqual(1, State["installs"], "the first idle tick after them reinstalls")
	} finally KeyboardHookGuard_Stop()
}

; The live busy test reads the driver's own ledgers: a held tap-hold modifier, a
; pending release and a held game key each keep the hook from being reinstalled.
_KHGT_LedgersMakeTheDriverBusy() {
	global _TH_SyntheticHeldKeys, _TH_SyntheticReleasePendingKeys, _GK_Held
	AssertFalse(_KeyboardHookGuardLedgersBusy(), "empty ledgers are not busy")
	for Ledger in [_TH_SyntheticHeldKeys, _TH_SyntheticReleasePendingKeys, _GK_Held] {
		Ledger["probe"] := 1
		try
			AssertTrue(_KeyboardHookGuardLedgersBusy(), "a held ledger entry makes the driver busy")
		finally
			Ledger.Delete("probe")
	}
	AssertFalse(_KeyboardHookGuardLedgersBusy(), "the ledgers are empty again")
}

; A refused reinstall is not fatal and not counted: the next tick tries again.
_KHGT_RefusedReinstallIsRetried() {
	State := _KHGT_State()
	State["fail"] := true
	KeyboardHookGuard_Start(_KHGT_Port(State))
	try {
		_KHGT_Tick().Call()
		AssertEqual(0, State["installs"], "a refused reinstall installs nothing")
		State["fail"] := false
		_KHGT_Tick().Call()
		AssertEqual(1, State["installs"], "the next tick reinstalls")
	} finally KeyboardHookGuard_Stop()
}

; A second start is refused, the stop ends the timer, and a tick queued before
; the stop reinstalls nothing.
_KHGT_Lifecycle() {
	State := _KHGT_State()
	KeyboardHookGuard_Start(_KHGT_Port(State))
	try {
		AssertThrows(() => KeyboardHookGuard_Start(_KHGT_Port(_KHGT_State())))
		StaleTick := _KHGT_Tick()
		StaleWatch := _KHGT_Watch()
		AssertTrue(KeyboardHookGuard_Stop())
		AssertEqual(0, State["timers"].Count, "the stop cancels both timers")
		AssertEqual(0, State["pump_period"], "the stop ends the message-pump heartbeat")
		AssertFalse(KeyboardHookGuard_IsRunning())
		StaleTick.Call()
		State["now"] += 5000
		State["input_idle"] := 0
		StaleWatch.Call()
		AssertEqual(0, State["installs"], "a tick queued before the stop reinstalls nothing")
		Partial := _KHGT_Port(_KHGT_State())
		Partial.Delete("culprit")
		AssertThrows(() => KeyboardHookGuard_Start(Partial), "a port without its culprit reader is refused")
		AssertFalse(KeyboardHookGuard_IsRunning(), "a refused start leaves no guard")
		AssertTrue(KeyboardHookGuard_Stop(), "stopping a stopped guard is a no-op")
	} finally KeyboardHookGuard_Stop()
}

; The entry starts the guard after the layout watch, and shutdown stops it.
_KHGT_DriverWiring() {
	Source := _DriverSourceNoComments()
	Watch := RegExMatch(Source, "m)^LayoutRegistryWatch_Start\(CheckKeyboardLayoutChange\)")
	Start := RegExMatch(Source, "m)^KeyboardHookGuard_Start\(\)")
	AssertTrue(Watch > 0 && Start > Watch, "the entry starts the keyboard hook guard at boot")
	AssertTrue(InStr(_StripFullLineComments(_DriverFuncBody("Ergopti_OnShutdown")), "KeyboardHookGuard_Stop()") > 0,
		"shutdown must stop the guard")
	AssertTrue(InStr(_DriverFuncBody("_KeyboardHookGuardNativePort"), "InstallKeybdHook(true, true)") > 0,
		"the live reinstall forces the hook (a removed one is not believed installed)")
}

Test("keyboard hook guard: an idle tick reinstalls the hook at the registry cadence", _KHGT_ReinstallsWhenIdle)
Test("keyboard hook guard: recent input or a busy driver skips the reinstall", _KHGT_SkipsWhileInputIsInFlight)
Test("keyboard hook guard: a synthetic hold makes the driver busy", _KHGT_LedgersMakeTheDriverBusy)
Test("keyboard hook guard: a refused reinstall is retried at the next tick", _KHGT_RefusedReinstallIsRetried)
Test("keyboard hook guard: one start, a stop that cancels the timer", _KHGT_Lifecycle)
Test("keyboard hook guard: boot starts it and shutdown stops it", _KHGT_DriverWiring)


; The lines a callback wrote through the logger.
_KHGT_Capture(Fn) {
	Captured := []
	LoggerSetTestSink((Line) => Captured.Push(Line))
	try Fn.Call()
	finally LoggerClearTestSink()
	return Captured
}

_KHGT_FindLine(Lines, Needle) {
	for Line in Lines {
		if InStr(Line, Needle)
			return Line
	}
	return ""
}

; The registry timeout: the system default when absent, Windows' cap above it,
; and a malformed value refused rather than guessed.
_KHGT_TimeoutFromRegistry() {
	AssertEqual(TimingsGet("adapters", "keyboard_hook_timeout_default_ms"), KeyboardHookGuard_TimeoutMs(""))
	AssertEqual(450, KeyboardHookGuard_TimeoutMs(450))
	AssertEqual(450, KeyboardHookGuard_TimeoutMs("450"), "a REG_SZ value is read as its number")
	AssertEqual(TimingsGet("adapters", "keyboard_hook_timeout_max_ms"), KeyboardHookGuard_TimeoutMs(10000),
		"Windows caps a larger value")
	AssertThrows(() => KeyboardHookGuard_TimeoutMs("slow"))
	AssertThrows(() => KeyboardHookGuard_TimeoutMs(0))
}

; A hold past the timeout while input arrived is the leak: [HotPath] ERROR with
; the culprit segment and the timeout, and the reinstall runs at the first idle
; watchdog tick rather than at the next minute.
_KHGT_StallPastTimeoutAlarmsAndReinstalls() {
	State := _KHGT_State()
	State["timeout"] := 300
	State["idle"] := 0
	KeyboardHookGuard_Start(_KHGT_Port(State))
	try {
		Watch := _KHGT_Watch()
		State["now"] += 100
		Lines := _KHGT_Capture(Watch)
		AssertEqual("", _KHGT_FindLine(Lines, "Keyboard hook stall"), "an on-time tick reports nothing")
		State["culprit"] := { Segment: "GameKeys.ForegroundDecide", OwnMs: 431.0, TotalMs: 433.5, Parent: "(none)" }
		State["now"] += 500
		State["pump"] := 500
		State["input_idle"] := 120
		Lines := _KHGT_Capture(Watch)
		Line := _KHGT_FindLine(Lines, "Keyboard hook stall")
		Assert(Line != "", "a 500 ms hold past a 300 ms timeout is reported")
		Assert(InStr(Line, "[HotPath]") > 0 || InStr(Line, "HotPath") > 0, "the alarm is a HotPath line: " . Line)
		Assert(InStr(Line, "GameKeys.ForegroundDecide (431.0 ms own") > 0, "it names the culprit segment: " . Line)
		Assert(InStr(Line, "400-500 ms") > 0 && InStr(Line, "LowLevelHooksTimeout 300 ms") > 0,
			"it bounds the hold and states the timeout: " . Line)
		Assert(InStr(Line, "may have removed the hook") > 0, "it says the hook may be gone: " . Line)
		AssertEqual(0, State["installs"], "physical input is recent: the reinstall waits for the idle gate")
		State["now"] += 100
		Watch.Call()
		AssertEqual(0, State["installs"], "still typing on a live hook: no reinstall under the hand")
		State["idle"] := TimingsGet("adapters", "keyboard_hook_reinstall_idle_ms")
		State["now"] += 100
		Lines := _KHGT_Capture(Watch)
		AssertEqual(1, State["installs"], "the due reinstall runs at the first idle watchdog tick")
		Assert(_KHGT_FindLine(Lines, "reinstalled (after a stall)") != "", "the reinstall says why")
		State["now"] += 100
		Watch.Call()
		AssertEqual(1, State["installs"], "a done reinstall is no longer due")
	} finally KeyboardHookGuard_Stop()
}

; Without a segment to blame, the alarm says the hold was outside the profiler;
; a hold with no input leaked nothing; a gap as long as the reinstall interval
; is a system sleep.
_KHGT_StallWithoutCulpritOrInput() {
	State := _KHGT_State()
	State["timeout"] := 300
	KeyboardHookGuard_Start(_KHGT_Port(State))
	try {
		Watch := _KHGT_Watch()
		State["now"] += 350
		State["pump"] := 350
		State["input_idle"] := 10
		Line := _KHGT_FindLine(_KHGT_Capture(Watch), "Keyboard hook stall")
		Assert(InStr(Line, "no [HotPath] segment and no logged lifecycle: a #HotIf criterion") > 0,
			"an unmeasured hold is named so: " . Line)
		Assert(InStr(Line, "may have leaked") > 0, "a hold that may be under the timeout is a possible leak: " . Line)
		State["now"] += 2000
		State["pump"] := 2000
		State["input_idle"] := 5000
		Line := _KHGT_FindLine(_KHGT_Capture(Watch), "Keyboard hook stall")
		Assert(InStr(Line, "no key leaked") > 0, "no input over the hold leaked nothing: " . Line)
		State["now"] += TimingsGet("adapters", "keyboard_hook_reinstall_interval_ms") + 1
		State["input_idle"] := 0
		Lines := _KHGT_Capture(Watch)
		AssertEqual("", _KHGT_FindLine(Lines, "Keyboard hook stall"), "a system sleep is not a stall")
	} finally KeyboardHookGuard_Stop()
}

; A real slow callback on the main thread, with the real clock and the real
; profiler: the segment's slow report becomes the culprit of the stall the
; watchdog measures, which the profiler alone reported only as a slow segment.
_KHGT_RealSlowCallbackIsCaught() {
	_HotPathResetForTest()
	State := _KHGT_State()
	State["timeout"] := 40
	State["input_idle"] := 0
	Port := _KHGT_Port(State)
	MsPerTick := 1000.0 / PerfClockFrequency()
	Port["now_ms"] := () => PerfClockTicks() * MsPerTick
	Port["culprit"] := HotPath_TakeStallCulprit
	; No heartbeat is armed: the busy loop below is a stretch without a pass.
	Port["pump_hold"] := KeyboardHookGuard_TakePumpHoldMs
	KeyboardHookGuard_Start(Port)
	try {
		Captured := []
		LoggerSetTestSink((Line) => Captured.Push(Line))
		try {
			_KHGT_Watch().Call()
			Started := HotPath_Now()
			Deadline := PerfClockTicks() + 250 / MsPerTick
			while (PerfClockTicks() < Deadline)
				continue
			HotPath_LogIfSlow("KhgtSlowCriterion", Started, "simulated")
			_KHGT_Watch().Call()
		} finally LoggerClearTestSink()
		Line := _KHGT_FindLine(Captured, "Keyboard hook stall")
		Assert(Line != "", "a 250 ms hold past a 40 ms timeout is caught by the watchdog")
		Assert(InStr(Line, "KhgtSlowCriterion (") > 0, "the slow segment is the culprit: " . Line)
		Assert(InStr(Line, "past LowLevelHooksTimeout 40 ms") > 0, "the hold is past the timeout: " . Line)
		AssertEqual(0, HotPath_TakeStallCulprit(), "the culprit is handed over once")
	} finally {
		KeyboardHookGuard_Stop()
		_HotPathResetForTest()
	}
}

Test("keyboard hook guard: LowLevelHooksTimeout comes from the registry, defaulted and capped",
	_KHGT_TimeoutFromRegistry)
Test("keyboard hook guard: a stall past the hook timeout alarms with its culprit and reinstalls when idle",
	_KHGT_StallPastTimeoutAlarmsAndReinstalls)
Test("keyboard hook guard: an unmeasured stall, a quiet stall and a system sleep",
	_KHGT_StallWithoutCulpritOrInput)
Test("keyboard hook guard: a real slow callback is caught by the stall watchdog", _KHGT_RealSlowCallbackIsCaught)

; (stall-evidence) The 2.3 s and 3.7 s stalls of 2026-12-14 21:12 named no
; segment on a PC out of memory, and nothing told a wait from a computation.
; Every report now carries the main thread's CPU, the page faults, the reads
; and the system's memory over the gap.
_KHGT_StallCarriesItsEvidence() {
	State := _KHGT_State()
	State["timeout"] := 300
	State["input_idle"] := 10
	KeyboardHookGuard_Start(_KHGT_Port(State))
	try {
		Watch := _KHGT_Watch()
		; A 2400 ms gap with 30 ms of CPU and 51234 faults: a wait.
		State["now"] += 2400
		State["pump"] := 2400
		State["counters"] := [0, 100000, 200000, 51234, 812, 0, 0]
		State["memory"] := { load_pct: 97, avail_mb: 180 }
		Line := _KHGT_FindLine(_KHGT_Capture(Watch), "Keyboard hook stall")
		Assert(InStr(Line, "Main thread: 30 ms of CPU over the 2400 ms gap, 51234 page fault(s) and 812 read(s)") > 0,
			"the stall states what the thread did over the gap: " . Line)
		Assert(InStr(Line, "system memory 97% in use, 180 MB available") > 0, "and the memory left: " . Line)
		Assert(InStr(Line, "mostly waited rather than computed") > 0, "little CPU is a wait: " . Line)
		; The next gap starts from the counters of the previous tick: 400 ms of CPU over 450 ms computes.
		State["now"] += 450
		State["pump"] := 450
		State["counters"] := [0, 1100000, 3200000, 51240, 812, 0, 0]
		Line := _KHGT_FindLine(_KHGT_Capture(Watch), "Keyboard hook stall")
		Assert(InStr(Line, "Main thread: 400 ms of CPU over the 450 ms gap, 6 page fault(s) and 0 read(s)") > 0,
			"the deltas are this gap's only: " . Line)
		AssertEqual(0, InStr(Line, "mostly waited"), "a busy thread computed: " . Line)
	} finally KeyboardHookGuard_Stop()
	Status := SystemMemoryStatus()
	Assert(Status.load_pct >= 0 && Status.load_pct <= 100 && Status.avail_mb > 0, "the live memory port reads the system")
	Sample := ProcessProbeCounters()
	AssertEqual(7, Sample.Length, "the live counters port has ProcessProbeCounters' shape")
}
Test("keyboard hook guard: a stall states the thread's CPU, page faults and memory over the gap (stall-evidence)",
	_KHGT_StallCarriesItsEvidence)

; Field report #119: a 3.9 s tray menu, with the pointer moving over it, was
; reported as a leaking stall and made a reinstall due. The menu's own loop
; answers the hook's #HotIf requests and takes the keys: no key can leak.
_KHGT_MenuIsNotAStall() {
	State := _KHGT_State()
	State["timeout"] := 300
	State["idle"] := TimingsGet("adapters", "keyboard_hook_reinstall_idle_ms")
	KeyboardHookGuard_Start(_KHGT_Port(State))
	try {
		Watch := _KHGT_Watch()
		State["now"] += 3950
		State["input_idle"] := 5
		State["modal"] := 3850.0
		Lines := _KHGT_Capture(Watch)
		AssertEqual("", _KHGT_FindLine(Lines, "Keyboard hook stall"), "a gap the menu explains is no stall")
		Assert(_KHGT_FindLine(Lines, "behind a native menu") != "", "it says the menu held the timers")
		AssertEqual(0, State["installs"], "no reinstall is due after a menu")
		State["now"] += 100
		Watch.Call()
		AssertEqual(0, State["installs"], "still none at the next idle tick")
		State["now"] += 3950
		State["modal"] := 1000.0
		State["pump"] := 2950.0
		Line := _KHGT_FindLine(_KHGT_Capture(Watch), "Keyboard hook stall")
		Assert(InStr(Line, "past LowLevelHooksTimeout 300 ms") > 0,
			"a hold the menu explains only in part is still a stall: " . Line)
	} finally KeyboardHookGuard_Stop()
}

; The modal accounting: an open loop counts up to the take and goes on counting.
_KHGT_ModalLoopAccounting() {
	global _KeyboardHookGuardModal
	Saved := _KeyboardHookGuardModal
	_KeyboardHookGuardModal := { open_ms: 0, ms: 0.0 }
	try {
		AssertEqual(0, KeyboardHookGuard_TakeModalMs(50), "no menu, no time")
		KeyboardHookGuard_NoteModalLoop(true, 100)
		KeyboardHookGuard_NoteModalLoop(true, 150)
		AssertEqual(300, KeyboardHookGuard_TakeModalMs(400), "an open menu counts up to the take, from its first open")
		KeyboardHookGuard_NoteModalLoop(false, 450)
		AssertEqual(50, KeyboardHookGuard_TakeModalMs(900), "then only the rest of it, up to its close")
		AssertEqual(0, KeyboardHookGuard_TakeModalMs(1000), "a closed menu is counted once")
	} finally _KeyboardHookGuardModal := Saved
}

; Field report #119 named no culprit: the hold came from no keystroke segment.
; A repeating timer wrapped in a stall span is named, with the real profiler.
_KHGT_SlowTimerSpanIsTheCulprit() {
	_HotPathResetForTest()
	State := _KHGT_State()
	State["timeout"] := 40
	State["input_idle"] := 0
	Port := _KHGT_Port(State)
	MsPerTick := 1000.0 / PerfClockFrequency()
	Port["now_ms"] := () => PerfClockTicks() * MsPerTick
	Port["culprit"] := HotPath_TakeStallCulprit
	SlowTick() {
		Deadline := PerfClockTicks() + 250 / MsPerTick
		while (PerfClockTicks() < Deadline)
			continue
	}
	Timer := HotPath_TimerSpan("KhgtSlowTimer", SlowTick)
	Port["pump_hold"] := KeyboardHookGuard_TakePumpHoldMs
	KeyboardHookGuard_Start(Port)
	try {
		Captured := []
		LoggerSetTestSink((Line) => Captured.Push(Line))
		try {
			_KHGT_Watch().Call()
			Timer.Call()
			_KHGT_Watch().Call()
		} finally LoggerClearTestSink()
		Line := _KHGT_FindLine(Captured, "Keyboard hook stall")
		Assert(InStr(Line, "KhgtSlowTimer (") > 0 && InStr(Line, "parent timer") > 0,
			"the slow timer is the culprit: " . Line)
		AssertEqual("", _KHGT_FindLine(Captured, "Slow KhgtSlowTimer"), "a span writes no slow line of its own")
		; The watchdog interrupting a span still running names it so.
		Inner() {
			_KHGT_Watch().Call()
		}
		_HotPathResetForTest()
		Captured := []
		LoggerSetTestSink((Line) => Captured.Push(Line))
		try {
			Nested := HotPath_TimerSpan("KhgtRunningTimer", () => (SlowTick(), Inner()))
			Nested.Call()
		} finally LoggerClearTestSink()
		Line := _KHGT_FindLine(Captured, "Keyboard hook stall")
		Assert(InStr(Line, "KhgtRunningTimer (still running)") > 0, "a running span is named: " . Line)
	} finally {
		KeyboardHookGuard_Stop()
		_HotPathResetForTest()
	}
}

Test("keyboard hook guard: a native menu is not a hook stall (issue-119-menu)", _KHGT_MenuIsNotAStall)
Test("keyboard hook guard: native menu time is counted once (issue-119-menu)", _KHGT_ModalLoopAccounting)
Test("keyboard hook guard: a slow timer span is named as the stall culprit (issue-119-timer-span)",
	_KHGT_SlowTimerSpanIsTheCulprit)

; The reload of 2026-12-12 17:01:30 logged two leaking stalls with no culprit,
; and neither held the hook. The start was interrupted between its clock stamp
; and its schedule by the WebView warm-up and a window shown after it: the first
; tick took those 550 ms as its gap. That report opened the error window inside
; the tick, which held the watchdog's own timer for 900 ms: the second stall.
_KHGT_StartAndReportAreNotGaps() {
	State := _KHGT_State()
	State["timeout"] := 300
	Port := _KHGT_Port(State)
	; A thread run inside the start, before the timers are scheduled.
	Modal := Port["modal_ms"]
	Port["modal_ms"] := () => (State["now"] += 550, Modal.Call())
	KeyboardHookGuard_Start(Port)
	try {
		Port["modal_ms"] := Modal
		Watch := _KHGT_Watch()
		State["now"] += 100
		State["input_idle"] := 0
		Lines := _KHGT_Capture(Watch)
		AssertEqual("", _KHGT_FindLine(Lines, "Keyboard hook stall"), "time spent inside the start is no gap")
		AssertEqual("", _KHGT_FindLine(Lines, "Main thread busy"), "nor a wait")
		; A stall whose report runs 900 ms (the error window it opens).
		State["now"] += 400
		State["pump"] := 400
		Input := Port["input_idle"]
		Port["input_idle"] := () => (State["now"] += 900, Input.Call())
		Lines := _KHGT_Capture(Watch)
		Port["input_idle"] := Input
		Assert(_KHGT_FindLine(Lines, "Keyboard hook stall") != "", "the real stall is reported")
		State["now"] += 100
		Lines := _KHGT_Capture(Watch)
		AssertEqual("", _KHGT_FindLine(Lines, "Keyboard hook stall"), "the tick's own report is no gap")
		AssertEqual("", _KHGT_FindLine(Lines, "Main thread busy"), "nor a wait")
	} finally KeyboardHookGuard_Stop()
}

; Timers late behind a thread that kept pumping (a Critical section, an await)
; held no key: a wait naming the lifecycle that ran, no stall, no reinstall.
_KHGT_PumpingThreadIsAWait() {
	State := _KHGT_State()
	State["timeout"] := 300
	State["idle"] := TimingsGet("adapters", "keyboard_hook_reinstall_idle_ms")
	KeyboardHookGuard_Start(_KHGT_Port(State))
	try {
		AssertEqual(TimingsGet("adapters", "keyboard_hook_watchdog_interval_ms"), State["pump_period"],
			"the start arms the heartbeat at the watchdog period")
		State["now"] += 900
		State["pump"] := 60
		State["input_idle"] := 0
		State["work"] := { Tag: "ErrorDialog", Msg: "Opening the error window…", Ms: 587.0, Running: false }
		Lines := _KHGT_Capture(_KHGT_Watch())
		AssertEqual("", _KHGT_FindLine(Lines, "Keyboard hook stall"), "a pumping thread is no stall")
		Line := _KHGT_FindLine(Lines, "Main thread busy 900 ms")
		Assert(InStr(Line, "within 60 ms") > 0 && InStr(Line, "no key leaked") > 0, "the wait is reported: " . Line)
		Assert(InStr(Line, "[ErrorDialog] 'Opening the error window…' (587 ms)") > 0, "it names the lifecycle: " . Line)
		State["now"] += 100
		_KHGT_Watch().Call()
		AssertEqual(0, State["installs"], "no reinstall is due after a wait")
	} finally KeyboardHookGuard_Stop()
}

; The heartbeat's accounting: the longest stretch between passes, the open one
; up to the take, and the take itself is a pass.
_KHGT_PumpAccounting() {
	global _KeyboardHookGuardPump
	Saved := _KeyboardHookGuardPump
	_KeyboardHookGuardPump := { last_ms: 0.0, max_ms: 0.0, callback: 0 }
	try {
		AssertEqual(0, KeyboardHookGuard_TakePumpHoldMs(50), "no pass yet, no hold")
		KeyboardHookGuard_NotePumpBeat(100)
		KeyboardHookGuard_NotePumpBeat(500)
		KeyboardHookGuard_NotePumpBeat(560)
		AssertEqual(400, KeyboardHookGuard_TakePumpHoldMs(610), "the longest stretch since the take")
		AssertEqual(700, KeyboardHookGuard_TakePumpHoldMs(1310), "an open stretch counts up to the take")
		KeyboardHookGuard_NotePumpBeat(1350)
		AssertEqual(40, KeyboardHookGuard_TakePumpHoldMs(1360), "the take was a pass")
	} finally _KeyboardHookGuardPump := Saved
}

; The real heartbeat: a Critical loop still pumps (the hook is answered), a
; native call does not (the hook waits).
_KHGT_RealHeartbeat() {
	global _KeyboardHookGuardPump
	Saved := _KeyboardHookGuardPump
	_KeyboardHookGuardPump := { last_ms: 0.0, max_ms: 0.0, callback: 0 }
	MsPerTick := 1000.0 / PerfClockFrequency()
	_KeyboardHookGuardPumpArm(20)
	try {
		Sleep(100)
		KeyboardHookGuard_TakePumpHoldMs()
		PreviousCritical := Critical("On")
		try {
			Deadline := PerfClockTicks() + 400 / MsPerTick
			while (PerfClockTicks() < Deadline)
				continue
		} finally Critical(PreviousCritical)
		Sleep(50)
		CriticalHold := KeyboardHookGuard_TakePumpHoldMs()
		Assert(CriticalHold < 300, "a Critical loop keeps the pump answering: " . Round(CriticalHold) . " ms")
		DllCall("Sleep", "UInt", 400)
		Sleep(50)
		NativeHold := KeyboardHookGuard_TakePumpHoldMs()
		Assert(NativeHold >= 390, "a native call holds the pump: " . Round(NativeHold) . " ms")
	} finally {
		_KeyboardHookGuardPumpArm(0)
		_KeyboardHookGuardPump := Saved
	}
}

; The logger times its lifecycles for the culprit: the longest closed one since
; the last take, or one still open that began within the window.
_KHGT_LoggerLifecycles() {
	MsPerTick := 1000.0 / PerfClockFrequency()
	Captured := []
	LoggerSetTestSink((Line) => Captured.Push(Line))
	try {
		LoggerTakeLongestLifecycle(PerfClockTicks() * MsPerTick, 0)
		LoggerStart("KhgtWork", "Doing the slow work…")
		Deadline := PerfClockTicks() + 60 / MsPerTick
		while (PerfClockTicks() < Deadline)
			continue
		LoggerSuccess("KhgtWork", "Slow work done.")
		LoggerStart("KhgtQuick", "Doing the quick work…")
		LoggerSuccess("KhgtQuick", "Quick work done.")
		Work := LoggerTakeLongestLifecycle(PerfClockTicks() * MsPerTick, 1000)
		Assert(IsObject(Work) && Work.Tag == "KhgtWork" && Work.Ms >= 55 && !Work.Running,
			"the longest closed lifecycle is named")
		AssertEqual(0, LoggerTakeLongestLifecycle(PerfClockTicks() * MsPerTick, 1000), "it is handed over once")
		LoggerStart("KhgtOpen", "Still working…")
		Work := LoggerTakeLongestLifecycle(PerfClockTicks() * MsPerTick + 200, 1000)
		Assert(IsObject(Work) && Work.Tag == "KhgtOpen" && Work.Running, "an open one within the window is named")
		AssertEqual(0, LoggerTakeLongestLifecycle(PerfClockTicks() * MsPerTick + 5000, 1000),
			"an open one older than the window is not this window's")
		LoggerError("KhgtOpen", "Failed.")
	} finally LoggerClearTestSink()
}

Test("keyboard hook guard: time inside the start or the tick's own report is no stall (reload 2026-12-12)",
	_KHGT_StartAndReportAreNotGaps)
Test("keyboard hook guard: timers late behind a pumping thread are a wait, not a stall", _KHGT_PumpingThreadIsAWait)
Test("keyboard hook guard: the message-pump heartbeat accounting", _KHGT_PumpAccounting)
Test("keyboard hook guard: a Critical loop pumps, a native call does not", _KHGT_RealHeartbeat)
Test("keyboard hook guard: the logger times lifecycles for the culprit", _KHGT_LoggerLifecycles)

; (stall-attribution-2026-12-17) The field log named « KL.AVVolume (8.7 ms own) »
; and « WPM.TrayReadout (still running) (1.8 ms own) » as the culprits of holds
; of 740-840 ms and 442-542 ms: a segment that covers a sliver of the hold is not
; what held it. And nothing told a backlog of window events from a native call.
_KHGT_SmallSegmentIsNotTheCulprit() {
	State := _KHGT_State()
	State["timeout"] := 300
	State["input_idle"] := 5000
	KeyboardHookGuard_Start(_KHGT_Port(State))
	try {
		Watch := _KHGT_Watch()
		State["culprit"] := { Segment: "KL.AVVolume", OwnMs: 8.7, TotalMs: 8.7, Parent: "timer" }
		State["now"] += 840
		State["pump"] := 840
		State["win_events"] := 37
		Line := _KHGT_FindLine(_KHGT_Capture(Watch), "Keyboard hook stall")
		Assert(InStr(Line, "Culprit: no [HotPath] segment explains it: the slowest timed one, KL.AVVolume (8.7 ms own") > 0,
			"an 8.7 ms segment is not the culprit of a 740-840 ms hold: " . Line)
		Assert(InStr(Line, "the rest is a #HotIf criterion, a native call outside the profiler or a backlog of window events") > 0,
			"and the rest is said to be outside the profiler: " . Line)
		Assert(InStr(Line, "37 window event callback(s) dispatched") > 0,
			"the window events dispatched over the gap are counted: " . Line)
		Assert(InStr(Line, "the main thread was held 740-840 ms") > 0,
			"the field-report parsers' prefix and range are unchanged: " . Line)
		; A segment covering at least half of the hold is still its culprit.
		State["culprit"] := { Segment: "UIA.WorkerSpawn", OwnMs: 655.5, TotalMs: 655.5, Parent: "none" }
		State["now"] += 700
		State["pump"] := 700
		Line := _KHGT_FindLine(_KHGT_Capture(Watch), "Keyboard hook stall")
		Assert(InStr(Line, "Culprit: UIA.WorkerSpawn (655.5 ms own") > 0, "a segment that explains the hold is named: " . Line)
		Assert(InStr(Line, "0 window event callback(s)") > 0, "the count is this gap's only: " . Line)
		; A logged lifecycle that overlapped the hold beats a sliver of a segment.
		State["culprit"] := { Segment: "WPM.TrayReadout (still running)", OwnMs: 1.8, TotalMs: 1.8, Parent: "timer" }
		State["work"] := { Tag: "Healthcheck", Msg: "Collecting the diagnostics…", Ms: 480.0, Running: false }
		State["now"] += 540
		State["pump"] := 540
		Line := _KHGT_FindLine(_KHGT_Capture(Watch), "Keyboard hook stall")
		Assert(InStr(Line, "Culprit: [Healthcheck] 'Collecting the diagnostics…' (480 ms)") > 0,
			"the lifecycle that overlapped the hold is named rather than a 1.8 ms span: " . Line)
	} finally KeyboardHookGuard_Stop()
	; The live counter: every window event procedure notes itself.
	HotPath_TakeWinEvents()
	HotPath_NoteWinEvent()
	HotPath_NoteWinEvent()
	AssertEqual(2, HotPath_TakeWinEvents(), "the live window event counter")
	AssertEqual(0, HotPath_TakeWinEvents(), "handed over once")
}

; Every window event procedure counting itself is a structural fact of the
; driver, pinned by the JS keyboard hook guard source contract.

Test("keyboard hook guard: a sliver of a segment is not the culprit, window events are counted (stall-attribution-2026-12-17)",
	_KHGT_SmallSegmentIsNotTheCulprit)

; (menu-stall-2026-12-21) The maintainer's log: « Keyboard hook stall: the main
; thread was held 553-653 ms ... Culprit: [TrayMenu] 'Native menu navigation
; started; AHK timers are blocked.' (20303 ms) » over a 20394 ms gap. The menu's
; own navigation pumped all along and was no culprit; the hold fell in a
; popup's preparation (the Hotstrings submenu, built in 160 ms, was the slowest
; timed part of it).
_KHGT_MenuPopupHoldIsNamed() {
	State := _KHGT_State()
	State["timeout"] := 300
	State["input_idle"] := 5
	KeyboardHookGuard_Start(_KHGT_Port(State))
	try {
		Watch := _KHGT_Watch()
		State["culprit"] := { Segment: "Menu.deferred_build", OwnMs: 160.04, TotalMs: 160.04, Parent: "none" }
		State["work"] := { Tag: "TrayMenu", Msg: "Native menu navigation started; AHK timers are blocked.",
			Ms: 20303.0, Running: false }
		State["now"] += 20394
		State["modal"] := 20303.0
		State["pump"] := 653.0
		Line := _KHGT_FindLine(_KHGT_Capture(Watch), "Keyboard hook stall")
		Assert(InStr(Line, "the main thread was held 553-653 ms") > 0, "the hold is still reported: " . Line)
		AssertEqual(2 * 653.0, State["work_max"], "a lifecycle is accepted only when the hold covers half of it")
		AssertEqual(0, InStr(Line, "[TrayMenu]"), "the menu's navigation is not the culprit: " . Line)
		Assert(InStr(Line, "the slowest timed one, Menu.deferred_build (160.0 ms own") > 0,
			"the submenu build is named as the slowest timed part: " . Line)
		Assert(InStr(Line, "A native menu was open for 20303 ms of the 20394 ms gap") > 0
			&& InStr(Line, "the hold fell in a popup's preparation") > 0,
			"the hold is placed inside the menu's popup preparation: " . Line)
		; Outside a menu, or with room outside it for the hold, nothing is said of one.
		State["now"] += 2000
		State["modal"] := 1000.0
		State["pump"] := 700.0
		Line := _KHGT_FindLine(_KHGT_Capture(Watch), "Keyboard hook stall")
		AssertEqual(0, InStr(Line, "A native menu was open"), "a hold that fits outside the menu is not placed in it: " . Line)
	} finally KeyboardHookGuard_Stop()
	; The live logger: a lifecycle much longer than the hold yields to a shorter one.
	MsPerTick := 1000.0 / PerfClockFrequency()
	Captured := []
	LoggerSetTestSink((Line) => Captured.Push(Line))
	try {
		LoggerTakeLongestLifecycle(PerfClockTicks() * MsPerTick, 0)
		LoggerStart("KhgtLong", "Navigating…")
		LoggerStart("KhgtShort", "Building…")
		Deadline := PerfClockTicks() + 40 / MsPerTick
		while (PerfClockTicks() < Deadline)
			continue
		LoggerSuccess("KhgtShort", "Built.")
		Deadline := PerfClockTicks() + 200 / MsPerTick
		while (PerfClockTicks() < Deadline)
			continue
		LoggerSuccess("KhgtLong", "Navigated.")
		Work := LoggerTakeLongestLifecycle(PerfClockTicks() * MsPerTick, 5000, 120)
		Assert(IsObject(Work) && Work.Tag == "KhgtShort", "the longest lifecycle within the bound is named")
		AssertEqual(0, LoggerTakeLongestLifecycle(PerfClockTicks() * MsPerTick, 5000), "the closed ones are handed over once")
	} finally LoggerClearTestSink()
}

; (menu-stall-2026-12-21) The renderer answers the keyboard hook between its
; rows: a serve delivers the sent messages, at most once per registry interval,
; counts as a pass of the pump, and does nothing while no guard runs.
_KHGT_ServeHookBetweenRows() {
	global _KeyboardHookGuardPump, _KeyboardHookGuardServe
	SavedPump := _KeyboardHookGuardPump, SavedServe := _KeyboardHookGuardServe
	_KeyboardHookGuardPump := { last_ms: 0.0, max_ms: 0.0, callback: 0 }
	_KeyboardHookGuardServe := { last_ms: 0.0, interval_ms: 0 }
	Peeks := { Count: 0 }
	Peek := () => Peeks.Count += 1
	try {
		AssertFalse(KeyboardHookGuard_ServeHook(1000, Peek), "no guard runs: nothing is served")
		AssertEqual(0, Peeks.Count)
		State := _KHGT_State()
		KeyboardHookGuard_Start(_KHGT_Port(State))
		try {
			IntervalMs := TimingsGet("adapters", "keyboard_hook_serve_interval_ms")
			Assert(IntervalMs > 0 && IntervalMs * 3 < 300, "a serve interval far under the default hook timeout")
			KeyboardHookGuard_NotePumpBeat(1000)
			AssertTrue(KeyboardHookGuard_ServeHook(1000 + IntervalMs, Peek), "a due serve peeks")
			AssertFalse(KeyboardHookGuard_ServeHook(1000 + IntervalMs + IntervalMs - 1, Peek), "then waits its interval")
			AssertEqual(1, Peeks.Count, "one peek per interval")
			; A 300 ms build whose rows take 10 ms each.
			Served := [1000 + IntervalMs]
			Now := 1000 + 2 * IntervalMs
			loop 30 {
				Now += 10
				if KeyboardHookGuard_ServeHook(Now, Peek)
					Served.Push(Now)
			}
			AssertEqual(Served.Length, Peeks.Count, "each serve peeks once")
			loop Served.Length - 1
				Assert(Served[A_Index + 1] - Served[A_Index] <= IntervalMs + 10,
					"the hook waits no more than one interval and one row: " . (Served[A_Index + 1] - Served[A_Index]) . " ms")
			Assert(KeyboardHookGuard_TakePumpHoldMs(Now) <= IntervalMs + 10, "each serve is a pass of the pump")
			; The live peek returns at once with nothing to deliver.
			AssertTrue(KeyboardHookGuard_ServeHook(Now + IntervalMs), "the native peek serves")
		} finally KeyboardHookGuard_Stop()
		AssertFalse(KeyboardHookGuard_ServeHook(100000, Peek), "a stopped guard serves nothing")
	} finally {
		_KeyboardHookGuardPump := SavedPump
		_KeyboardHookGuardServe := SavedServe
	}
	; The renderer makes the installed call before each row it draws.
	Installed := MenuRenderer_BetweenRows()
	Calls := { Count: 0 }
	MenuRenderer_BetweenRows(() => Calls.Count += 1)
	try {
		Drawn := _MR_RenderRows(Menu(), [Map("label", "One"), Map("label", "Two"), Map("label", "Three")], "khgt_rows", 1)
		AssertEqual(3, Drawn, "the rows are drawn")
		AssertEqual(3, Calls.Count, "the hook is served before each row")
	} finally MenuRenderer_BetweenRows(Installed)
	AssertThrows(() => MenuRenderer_BetweenRows("KeyboardHookGuard_ServeHook"), "only a callable or 0 is installed")
}

Test("keyboard hook guard: a hold inside a menu names its popup, not the menu (menu-stall-2026-12-21)",
	_KHGT_MenuPopupHoldIsNamed)
Test("keyboard hook guard: a long build serves the hook between its rows (menu-stall-2026-12-21)",
	_KHGT_ServeHookBetweenRows)

; What removing the hooks asks of AutoHotkey, in order, when it gives up GaveUp times.
_KHGR_Steps(GaveUp) {
	Steps := "", Now := 0, Left := GaveUp
	Remove() {
		Steps .= "keyboard-off "
		Now += Left-- > 0 ? 500 : 1
	}
	Ended := KeyboardHookGuard_RemoveHooks(Remove,
		(Install, Force) => Steps .= "keyboard-new ", () => Now,
		(Install, Force := false) => Steps .= Install ? "mouse-on " : "mouse-off ")
	return Steps . (Ended ? "ended" : "left")
}

_KHGR_KeyboardGoesFirst() {
	AssertEqual("mouse-on keyboard-off mouse-off ended", _KHGR_Steps(0),
		"the mouse hook stays until the keyboard's is gone: AutoHotkey then answers the key it holds")
	AssertEqual("mouse-on keyboard-off keyboard-new keyboard-off mouse-off ended", _KHGR_Steps(1),
		"a thread AutoHotkey gave up on is replaced, then ended")
	AssertEqual("mouse-on keyboard-off keyboard-new keyboard-off keyboard-new keyboard-off keyboard-new mouse-off left",
		_KHGR_Steps(9), "a hook that never goes is said")
	Restored := []
	KeyboardHookGuard_RestoreHooks((Install) => Restored.Push(Install))
	AssertEqual(1, Restored.Length)
	AssertEqual(0, Restored[1], "AutoHotkey is asked for the hooks it needs, and none is forced")
}
Test("keyboard hook guard: the keyboard hook goes before the mouse's (exit-key-release)", _KHGR_KeyboardGoesFirst)

_KHGR_SeesAQueuedHotkey() {
	static AHK_HOTSTRING := 0x401, PM_REMOVE := 1, Msg := Buffer(A_PtrSize == 8 ? 48 : 28, 0)
	PreviousCritical := Critical("On")
	try {
		AssertFalse(KeyboardHookGuard_KeysQueued(), "no hotkey is queued")
		; To the thread, with no window: nothing can dispatch it.
		DllCall("User32\PostThreadMessageW", "UInt", DllCall("Kernel32\GetCurrentThreadId", "UInt"),
			"UInt", AHK_HOTSTRING, "Ptr", 0, "Ptr", 0)
		AssertTrue(KeyboardHookGuard_KeysQueued(), "a queued one is seen")
		AssertTrue(KeyboardHookGuard_KeysQueued(), "and stays queued")
	} finally {
		DllCall("User32\PeekMessageW", "Ptr", Msg, "Ptr", -1, "UInt", AHK_HOTSTRING,
			"UInt", AHK_HOTSTRING, "UInt", PM_REMOVE, "Int")
		Critical(PreviousCritical)
	}
}
Test("keyboard hook guard: a hotkey the hook posted is seen in the queue (exit-key-release)", _KHGR_SeesAQueuedHotkey)
