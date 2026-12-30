; tests/unit/platform/input/test_keyboard_hook_guard_answers.ahk

; ==============================================================================
; MODULE: Keyboard hook guard answers
; DESCRIPTION:
; Which ports the guard refuses, what makes the driver busy, what its closing
; line counts, and how long it keeps answering the hook. The port recorders
; are those of test_keyboard_hook_guard.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk



_KHGA_EveryPortIsRequired() {
	for Name in _KHGT_Port(_KHGT_State()) {
		Port := _KHGT_Port(_KHGT_State())
		Port.Delete(Name)
		Message := ""
		try KeyboardHookGuard_Start(Port)
		catch ValueError as Err
			Message := Err.Message
		finally KeyboardHookGuard_Stop()
		AssertContains(Message, "'" . Name . "'", "a port without " . Name . " is refused by name")
		AssertFalse(KeyboardHookGuard_IsRunning())
	}
}
Test("keyboard hook guard: a port missing any reader is refused by name", _KHGA_EveryPortIsRequired)

_KHGA_LivePortIsComplete() {
	Live := _KeyboardHookGuardNativePort()
	for Name in _KHGT_Port(_KHGT_State())
		AssertTrue(Live.Has(Name) && HasMethod(Live[Name], "Call"), "the live guard can read " . Name)
}
Test("keyboard hook guard: the live port supplies every reader", _KHGA_LivePortIsComplete)

_KHGA_StopLineCounts() {
	State := _KHGT_State()
	State["busy"] := true
	State["timeout"] := 300
	State["input_idle"] := 5000
	Lines := _KHGT_Capture(() => _KHGA_RunCounted(State))
	Line := _KHGT_FindLine(Lines, "guard stopped")
	Assert(InStr(Line, "0 reinstall(s), 2 skipped tick(s), 1 stall(s) and 0 wait(s)") > 0,
		"the closing line counts what happened: " . Line)
}
_KHGA_RunCounted(State) {
	KeyboardHookGuard_Start(_KHGT_Port(State))
	try {
		_KHGT_Tick().Call()
		_KHGT_Tick().Call()
		State["now"] += 500
		State["pump"] := 500
		_KHGT_Watch().Call()
	} finally KeyboardHookGuard_Stop()
}
Test("keyboard hook guard: the stop line counts skips and stalls", _KHGA_StopLineCounts)

; A segment explains a hold only from half of it up.
_KHGA_CulpritNeedsHalfTheHold() {
	Segment := {Segment: "Khga.Part", OwnMs: 200.0, TotalMs: 200.0, Parent: "none"}
	AssertContains(_KeyboardHookGuardCulpritText(Segment, 0, 500), "no [HotPath] segment explains it")
	Segment.OwnMs := 250.0
	Text := _KeyboardHookGuardCulpritText(Segment, 0, 500)
	AssertFalse(InStr(Text, "explains"), "half of the hold names the segment: " . Text)
}
Test("keyboard hook guard: a culprit segment covers at least half of the hold", _KHGA_CulpritNeedsHalfTheHold)

; So does a lifecycle: one 2 ms old was named for a hold of 3 s that ended before it.
_KHGA_CulpritLifecycleNeedsHalfTheHold() {
	Work := {Tag: "Khga", Msg: "Waiting…", Ms: 2.0, Running: true}
	Text := _KeyboardHookGuardCulpritText(0, Work, 3060)
	AssertContains(Text, "no logged lifecycle explains it")
	AssertContains(Text, "[Khga] 'Waiting…' (2 ms, still running)", "the step is still shown, as a small part")
	AssertContains(Text, "a native call outside the profiler", "the rest is said to be unseen")
	Work.Ms := 1530.0
	AssertEqual("[Khga] 'Waiting…' (1530 ms, still running)", _KeyboardHookGuardCulpritText(0, Work, 3060),
		"half of the hold names the lifecycle")
	Segment := {Segment: "Khga.Part", OwnMs: 20.0, TotalMs: 20.0, Parent: "none"}
	Work.Ms := 2.0
	AssertContains(_KeyboardHookGuardCulpritText(Segment, Work, 3060), "the slowest timed one, Khga.Part",
		"a small segment is read before a small lifecycle")
}
Test("keyboard hook guard: a culprit lifecycle covers at least half of the hold (stall-culprit-lifecycle)",
	_KHGA_CulpritLifecycleNeedsHalfTheHold)

; Whatever the driver has in flight keeps the hook from being reinstalled; with
; nothing in flight it may be.
_KHGA_InFlightInputIsBusy() {
	global _PrefixWatcherSuppressed, HSE_Suppressed, InDeadKeySequence
	Saved := [_PrefixWatcherSuppressed, HSE_Suppressed, InDeadKeySequence]
	Visible := () => _KeyboardHookGuardInputBusy(() => true)
	try {
		_PrefixWatcherSuppressed := 0, HSE_Suppressed := 0, InDeadKeySequence := false
		AssertFalse(Visible.Call(), "nothing in flight")
		AssertTrue(_KeyboardHookGuardInputBusy(() => false), "a suppressing capture is live")
		_PrefixWatcherSuppressed := 1
		AssertTrue(Visible.Call(), "the prefix watcher holds suppression")
		_PrefixWatcherSuppressed := 0, HSE_Suppressed := 1
		AssertTrue(Visible.Call(), "a hotstring expansion runs")
		HSE_Suppressed := 0, InDeadKeySequence := true
		AssertTrue(Visible.Call(), "a dead-key sequence is open")
	} finally {
		_PrefixWatcherSuppressed := Saved[1], HSE_Suppressed := Saved[2], InDeadKeySequence := Saved[3]
	}
}
Test("keyboard hook guard: an idle driver is not busy and each transaction is", _KHGA_InFlightInputIsBusy)

_KHGA_HeartbeatCallbackIsReused() {
	global _KeyboardHookGuardPump
	Saved := _KeyboardHookGuardPump
	_KeyboardHookGuardPump := {last_ms: 0.0, max_ms: 0.0, callback: 0}
	try {
		_KeyboardHookGuardPumpArm(1000)
		First := _KeyboardHookGuardPump.callback
		_KeyboardHookGuardPumpArm(0)
		_KeyboardHookGuardPumpArm(1000)
		AssertEqual(First, _KeyboardHookGuardPump.callback, "arming again creates no second native callback")
	} finally {
		_KeyboardHookGuardPumpArm(0)
		_KeyboardHookGuardPump := Saved
	}
}
Test("keyboard hook guard: the heartbeat keeps one native callback", _KHGA_HeartbeatCallbackIsReused)

; One key asks one question per hotkey, each after the last answer: the loop
; returns only once the hook has been quiet for a moment.
_KHGA_AnswersUntilQuiet() {
	MsPerTick := 1000.0 / PerfClockFrequency()
	Shortest := 1000.0
	loop 5 {
		Started := PerfClockTicks()
		KeyboardHookGuard_AnswerUntilQuiet()
		Shortest := Min(Shortest, (PerfClockTicks() - Started) * MsPerTick)
	}
	Assert(Shortest >= 0.9, "a call with nothing to answer still waits for quiet: " . Shortest . " ms")
}
Test("keyboard hook guard: answering the hook waits for a quiet moment", _KHGA_AnswersUntilQuiet)

_KHGA_DefaultRemovalForcesTheHookOut() {
	PlatformChildExpect("hook_removal.ahk", "removal", "keyboard 0 1", "1")
}
Test("keyboard hook guard: removing the hooks forces the keyboard hook out", _KHGA_DefaultRemovalForcesTheHookOut)

; The thread's counters are kernel and user time in 100 ns units.
_KHGA_EvidenceComparesCpuWithTheGap() {
	Memory := () => {load_pct: 40, avail_mb: 100}
	Before := [0, 1000000, 2000000, 10, 1, 0, 0]
	Evidence := {gap_ms: 400, before: Before, after: [0, 1600000, 2400000, 12, 4, 0, 0],
		memory: Memory, win_events: 0}
	Text := KeyboardHookGuard_EvidenceText(Evidence)
	AssertContains(Text, "100 ms of CPU over the 400 ms gap, 2 page fault(s) and 3 read(s)")
	AssertFalse(InStr(Text, "mostly waited"), "a quarter of the gap counts as computing: " . Text)
	Evidence.after := [0, 1590000, 2400000, 12, 4, 0, 0]
	AssertContains(KeyboardHookGuard_EvidenceText(Evidence), "mostly waited")
}
Test("keyboard hook guard: evidence tells a wait from a computation by the thread's CPU",
	_KHGA_EvidenceComparesCpuWithTheGap)

_KHGA_MemoryStatusReadsTheSystem() {
	Status := SystemMemoryStatus()
	Assert(Status.load_pct >= 0 && Status.load_pct <= 100 && Status.avail_mb > 0,
		"load " . Status.load_pct . "%, " . Status.avail_mb . " MB available")
}
Test("keyboard hook guard: the memory port reads the system", _KHGA_MemoryStatusReadsTheSystem)

_KHGA_LiveClocks() {
	Live := _KeyboardHookGuardNativePort()
	Physical := A_TimeIdlePhysical, Any := A_TimeIdle
	Read := [Live["idle"].Call(), Live["input_idle"].Call()]
	; A key struck by nobody: both clocks only grow while they are read.
	AssertTrue(Physical <= Read[1] && Read[1] <= A_TimeIdlePhysical, "the time since a key of the keyboard: " . Read[1])
	AssertTrue(Any <= Read[2] && Read[2] <= A_TimeIdle, "the time since any input: " . Read[2])
}
Test("keyboard hook guard: the live port reads both idle clocks", _KHGA_LiveClocks)
