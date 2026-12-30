; tests/unit/platform/input/test_keyboard_hook_guard_reports.ahk

; ==============================================================================
; MODULE: Keyboard hook guard reports, bounds and native calls
; DESCRIPTION:
; What the guard says at each step, which gap is a menu, a wait, a stall or a
; sleep when it is exactly at a bound, and what the removal of the hooks, the
; heartbeat and the memory reading ask Windows. The port is the one of
; test_keyboard_hook_guard.ahk, the described Windows the one of
; test_key_state_layout_calls.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk



_KHGE_Fresh() {
	PlatformChildExpect("hook_guard.ahk", "fresh", "running=0", "menu=0.0", "served=0", "held=0.0", "callback=0",
		"peeked", "served at its interval=1")
}
Test("keyboard hook guard: a fresh driver has counted nothing (hook-guard-reports)", _KHGE_Fresh)

; What Body raises: its message, detail and the function it names.
_KHGE_Raised(Body) {
	try Body.Call()
	catch as Err
		return Err
	return {Message: "nothing raised", Extra: "", What: ""}
}

; Runs Body with a guard over State; returns the log, its start and stop included.
_KHGE_Guarded(State, Body, Port := 0) {
	Run() {
		KeyboardHookGuard_Start(Port ? Port : _KHGT_Port(State))
		try Body.Call()
		finally KeyboardHookGuard_Stop()
	}
	return _INTS_LogOf(Run)
}

_KHGE_StartAndStop() {
	State := _KHGT_State()
	State["timeout"] := 300, State["culprit"] := {Segment: "Before"}, State["modal"] := 5
	State["pump"] := 7, State["win_events"] := 3
	Windows := [], Named := []
	Port := _KHGT_Port(State)
	Port["lifecycle"] := (NowMs, WindowMs, MaxMs := 0) => (Windows.Push(WindowMs), 0)
	Text := _TSCR_With([[_KeyboardHookGuardNativePort, (*) => Port],
		[HotPath_TimerSpan, (Self, Name, Callback) => (Named.Push(Name), Callback)]], Run)
	Run() {
		return _INTS_LogOf(Life)
	}
	Life() {
		KeyboardHookGuard_Start()
		try {
			Again := _KHGE_Raised(KeyboardHookGuard_Start)
			AssertEqual("The keyboard hook guard is already running.", Again.Message)
			AssertEqual("KeyboardHookGuard_Start", Again.What)
			AssertEqual(0, State["culprit"], "a slow part before the start is not this guard's")
			AssertEqual(0, State["modal"] + State["pump"] + State["win_events"])
			AssertEqual(0, Windows[1], "nor is a lifecycle")
		} finally KeyboardHookGuard_Stop()
	}
	AssertEqual("KeyboardHookGuard.Tick", Named[1], "the profiler can name the guard itself")
	AssertContains(Text, "[START] [KeyboardHookGuard] Starting the periodic keyboard hook reinstall")
	AssertContains(Text, "[SUCCESS] [KeyboardHookGuard] The keyboard hook is reinstalled every "
		. TimingsGet("adapters", "keyboard_hook_reinstall_interval_ms") . " ms once idle for "
		. TimingsGet("adapters", "keyboard_hook_reinstall_idle_ms") . " ms")
	AssertContains(Text, "against LowLevelHooksTimeout 300 ms")
	Refused := _KHGE_Raised(() => KeyboardHookGuard_Start(Map()))
	AssertContains(Refused.Message, "has no callable 'idle'")
	AssertEqual("KeyboardHookGuard_Start", Refused.What)
}
Test("keyboard hook guard: a start forgets what came before it and says so (hook-guard-reports)", _KHGE_StartAndStop)

; A start that Windows interrupts after its timers leaves a guard that still watches.
_KHGE_HalfStarted() {
	for Name in ["now_ms", "counters"] {
		State := _KHGT_State(), Port := _KHGT_Port(State), Broken := Name
		; The gap is counted from the start's own reading of the clock, when it had one.
		Working := Port[Name], Port[Name] := _TSAR_Fails.Bind("no answer")
		Resumed := 700000 + (Name == "counters" ? State["now"] : 0)
		AssertContains(_INTS_LogOf(Run), "The stall watchdog resumed after 700000 ms", Name)
	}
	Run() {
		try {
			AssertEqual("no answer", _KHGE_Raised(() => KeyboardHookGuard_Start(Port)).Message)
			AssertTrue(KeyboardHookGuard_IsRunning(), "its timers run")
			Port[Broken] := Working, State["now"] := Resumed
			_KHGT_Watch().Call()
		} finally KeyboardHookGuard_Stop()
	}
}
Test("keyboard hook guard: a start cut short leaves a watchdog that works (hook-guard-reports)", _KHGE_HalfStarted)

_KHGE_Timeout() {
	AssertEqual(1, KeyboardHookGuard_TimeoutMs(1), "one millisecond is a timeout")
	for Raw in [0, -1, "x"] {
		Refused := _KHGE_Raised(KeyboardHookGuard_TimeoutMs.Bind(Raw))
		AssertEqual("LowLevelHooksTimeout must be a positive integer of milliseconds.", Refused.Message)
		AssertEqual("KeyboardHookGuard_TimeoutMs", Refused.What)
	}
}
Test("keyboard hook guard: a timeout is a positive number (hook-guard-reports)", _KHGE_Timeout)

_KHGE_Reinstalls() {
	State := _KHGT_State()
	Answers := []
	Body() {
		_KHGT_Tick().Call()
		State["busy"] := true
		_KHGT_Tick().Call()
		State["busy"] := false, State["fail"] := true
		_KHGT_Tick().Call()
		Answers.Push(_KeyboardHookGuardReinstall(_KeyboardHookGuard, "asked"))
		State["fail"] := false
		Answers.Push(_KeyboardHookGuardReinstall(_KeyboardHookGuard, "asked"))
	}
	Text := _KHGE_Guarded(State, Body)
	AssertContains(Text, "[START] [KeyboardHookGuard] Reinstalling the keyboard hook (periodic)…")
	AssertContains(Text, "The keyboard hook was reinstalled (periodic).")
	AssertContains(Text, "[DEBUG] [KeyboardHookGuard] The keyboard hook reinstall waits: an input transaction is in flight.")
	AssertContains(Text, "[ERROR] [KeyboardHookGuard] The keyboard hook could not be reinstalled: ")
	AssertEqual(false, Answers[1])
	AssertEqual(true, Answers[2])
	AssertContains(Text, "stopped after 2 reinstall(s), 1 skipped tick(s), 0 stall(s) and 0 wait(s)")
}
Test("keyboard hook guard: each reinstall is reported and counted (hook-guard-reports)", _KHGE_Reinstalls)

_KHGE_RetiredWatch() {
	State := _KHGT_State(), Asked := [], Watch := 0
	Port := _KHGT_Port(State)
	Port["now_ms"] := () => (Asked.Push(1), State["now"])
	_KHGE_Guarded(State, () => Watch := _KHGT_Watch(), Port)
	Before := Asked.Length
	Watch.Call()
	AssertEqual(Before, Asked.Length, "a tick of a stopped guard reads nothing")
}
Test("keyboard hook guard: a tick left by a stopped guard does nothing (hook-guard-reports)", _KHGE_RetiredWatch)

; One watchdog tick after GapMs, the pump held for HoldMs and a menu open for
; ModalMs; returns the log and the longest lifecycle accepted.
_KHGE_Gap(GapMs, HoldMs, ModalMs) {
	State := _KHGT_State()
	State["timeout"] := 300
	Body() {
		State["now"] += GapMs, State["pump"] := HoldMs, State["modal"] := ModalMs
		_KHGT_Watch().Call()
	}
	Text := _KHGE_Guarded(State, Body)
	return Map("log", Text, "work_max", State["work_max"])
}

_KHGE_Bounds() {
	Sleep := TimingsGet("adapters", "keyboard_hook_reinstall_interval_ms")
	; [gap, hold, menu, what is said, "" for nothing]
	for Row in [[Sleep, 0, 0, "The stall watchdog resumed after " . Sleep . " ms, as long as a system sleep"],
			[400, 300, 0, "Keyboard hook stall: "], [300, 0, 1, "behind a native menu open for 1 ms"],
			[301, 0, 1, "Main thread busy 301 ms"], [300, 0, 0, "Main thread busy 300 ms"], [299, 299, 0, ""]] {
		Text := _KHGE_Gap(Row[1], Row[2], Row[3])["log"]
		Said := 0
		for Marker in ["resumed after", "hook stall: ", "native menu open", "Main thread busy"]
			Said += InStr(Text, Marker) > 0
		AssertEqual(Row[4] == "" ? 0 : 1, Said, "row " . A_Index . ": " . Text)
		if (Row[4] != "")
			AssertContains(Text, Row[4], "row " . A_Index)
	}
	AssertEqual(600, _KHGE_Gap(1000, 300, 0)["work_max"], "a hold accepts lifecycles of twice its length")
	AssertEqual(2000, _KHGE_Gap(1000, 299, 0)["work_max"], "and a shorter one the gap's")
}
Test("keyboard hook guard: a gap at its very bound is named once (hook-guard-reports)", _KHGE_Bounds)

_KHGE_EachGapHasItsCounters() {
	State := _KHGT_State()
	State["timeout"] := 300
	Body() {
		loop 2 {
			; 100 ms of CPU and two page faults, then twice as much.
			State["counters"] := A_Index == 1 ? [0, 1000000, 0, 2, 0, 0, 0] : [0, 3000000, 0, 6, 0, 0, 0]
			State["now"] += 400
			_KHGT_Watch().Call()
		}
	}
	Lines := StrSplit(_KHGE_Guarded(State, Body), "`n")
	Seen := 0
	for Line in Lines {
		if !InStr(Line, "Main thread busy")
			continue
		Seen += 1
		AssertContains(Line, (100 * Seen) . " ms of CPU over the 400 ms gap, " . (2 * Seen) . " page fault(s)", "gap " . Seen)
	}
	AssertEqual(2, Seen)
	AssertContains(Lines[Lines.Length - 1], "0 stall(s) and 2 wait(s)")
}
Test("keyboard hook guard: the work of one gap is not counted in the next (hook-guard-reports)",
	_KHGE_EachGapHasItsCounters)

_KHGE_MenusAndBeats() {
	global _KeyboardHookGuardModal, _KeyboardHookGuardPump, _KeyboardHookGuardServe
	Saved := [_KeyboardHookGuardModal, _KeyboardHookGuardPump, _KeyboardHookGuardServe]
	try {
		_KeyboardHookGuardModal := {open_ms: 0, ms: 0.0}
		KeyboardHookGuard_NoteModalLoop(false, 500)
		AssertEqual(0, KeyboardHookGuard_TakeModalMs(500), "a menu that never opened held nothing")
		_KeyboardHookGuardPump := {last_ms: 0.0, max_ms: 0.0, callback: 0}
		KeyboardHookGuard_NotePumpBeat(100)
		AssertEqual(50, KeyboardHookGuard_TakePumpHoldMs(150))
		AssertEqual(0, KeyboardHookGuard_TakePumpHoldMs(150), "a stretch is handed over once")
		_KeyboardHookGuardServe := {last_ms: 100, interval_ms: 20}
		Peeks := []
		AssertEqual(false, KeyboardHookGuard_ServeHook(119, () => Peeks.Push(1)))
		AssertEqual(true, KeyboardHookGuard_ServeHook(120, () => Peeks.Push(1)), "a whole interval is enough")
		AssertEqual(1, Peeks.Length)
	} finally
		_KeyboardHookGuardModal := Saved[1], _KeyboardHookGuardPump := Saved[2], _KeyboardHookGuardServe := Saved[3]
	Expected := PerfClockTicks() * 1000.0 / PerfClockFrequency()
	Assert(Abs(_KeyboardHookGuardNowMs() - Expected) < Max(20, Expected / 5000), "the clock counts milliseconds")
	AssertEqual(0, _KeyboardHookGuardPumpBeat(0, 0, 0, 0))
}
Test("keyboard hook guard: menus, beats and serves are counted once (hook-guard-reports)", _KHGE_MenusAndBeats)

; The removal of the hooks over a described AutoHotkey: Durations gives how long
; each removal takes. Returns every step in order.
_KHGE_Removal(Durations) {
	Steps := "", Clock := 0, Turn := 0
	Note(Step) {
		Steps .= (Steps == "" ? "" : " ") . Step
	}
	Remove() {
		Turn += 1, Clock += Durations[Turn]
		Note("remove")
	}
	Answer := _TSCR_With([[KeyboardHookGuard_AnswerUntilQuiet, (*) => Note("quiet")],
		[KeyboardHookGuard_AnswerNow, (*) => Note("answer")]], () => KeyboardHookGuard_RemoveHooks(Remove,
		(On, Force := false) => Note("keyboard" . On . Force), () => Clock, (On, Force := false) => Note("mouse" . On . Force)))
	return Steps . " " . Answer
}

_KHGE_RemovesTheHooks() {
	AssertEqual("mouse10 quiet remove mouse01 1", _KHGE_Removal([399]), "the thread ended in time")
	AssertEqual("mouse10 quiet remove answer keyboard11 quiet remove mouse01 1", _KHGE_Removal([400, 0]),
		"a thread given up is replaced, to be ended in turn")
	AssertEqual("mouse10 quiet remove answer keyboard11 quiet remove answer keyboard11 quiet remove answer keyboard11 mouse01 0",
		_KHGE_Removal([400, 500, 400]), "three times at most")
	Asked := []
	Install := [InstallKeybdHook, (Self, Args*) => Asked.Push(Args)]
	_TSCR_With([Install], () => KeyboardHookGuard_KeepHook())
	AssertEqual(1, Asked[1].Length)
	AssertEqual(true, Asked[1][1], "the hook stays without being installed anew")
	_TSCR_With([Install], () => _KeyboardHookGuardNativePort()["install"].Call())
	AssertEqual(true, Asked[2][1])
	AssertEqual(true, Asked[2][2], "the guard forces a new one")
}
Test("keyboard hook guard: the hooks leave even with a key in flight (hook-guard-reports)", _KHGE_RemovesTheHooks)

; Waits for quiet over a clock that moves by Step at each reading, the hook asking
; on the polls Busy names; returns the polls and the answers given.
_KHGE_Quiet(Step, Busy) {
	Clock := 0, Polls := 0, Answers := 0
	Status(Name, Args) {
		if (Name == "GetQueueStatus") {
			Polls += 1
			return Busy.Call(Polls) ? 0x400000 : 0x3F0040
		}
		Answers += 1
		return 0
	}
	Done := _TSCR_With([[BootClockWallMs, (*) => Clock += Step]], () => _KSLC_Over(Status, KeyboardHookGuard_AnswerUntilQuiet))
	Done["polls"] := Polls, Done["answers"] := Answers
	return Done
}

_KHGE_AnswersTheHook() {
	Done := _KHGE_Quiet(1, (*) => false)
	AssertEqual(2, Done["polls"], "two milliseconds without a question are quiet")
	AssertEqual(0, Done["answers"])
	AssertEqual("GetQueueStatus(UInt 64 UInt)", Done["calls"][1])
	Done := _KHGE_Quiet(1, (Poll) => Poll == 1)
	AssertEqual(1, Done["answers"])
	AssertEqual(3, Done["polls"], "a question starts the quiet time again")
	AssertEqual("PeekMessageW(Ptr buf48 Ptr 0 UInt 0 UInt 0 UInt 4194304 Int)", Done["calls"][2],
		"only the messages sent by the hook are delivered")
	Done := _KHGE_Quiet(2, (*) => true)
	AssertEqual(13, Done["polls"], "a hook that never stops asking is left after fifty milliseconds")
	for Row in [[1, true], [0, false]] {
		Answer := Row[1]
		Done := _KSLC_Over((*) => Answer, KeyboardHookGuard_KeysQueued)
		AssertEqual(Row[2], Done["answer"])
		AssertEqual("PeekMessageW(Ptr buf48 Ptr 0 UInt 1024 UInt 1025 UInt 0 Int)", Done["calls"][1],
			"a hotkey or a hotstring, left in the queue")
	}
}
Test("keyboard hook guard: the hook's questions are answered until it is quiet (hook-guard-reports)",
	_KHGE_AnswersTheHook)

_KHGE_Heartbeat() {
	global _KeyboardHookGuardPump
	Saved := _KeyboardHookGuardPump
	_KeyboardHookGuardPump := {last_ms: 5.0, max_ms: 6.0, callback: 0}
	Created := []
	Over(Answer, Body) {
		return _TSCR_With([[CallbackCreate, (Self, Args*) => (Created.Push(Args), 999)]], () => _KSLC_Over((*) => Answer, Body))
	}
	try {
		Done := Over(1, () => _KeyboardHookGuardPumpArm(250))
		AssertEqual(true, Done["answer"])
		AssertEqual("SetTimer(Ptr " . A_ScriptHwnd . " UPtr 19272 UInt 250 Ptr 999 UPtr)", Done["calls"][1])
		AssertEqual("F", Created[1][2], "a pass is noted inside any thread")
		AssertEqual(4, Created[1][3])
		AssertEqual(0, _KeyboardHookGuardPump.last_ms, "a new heartbeat starts from nothing")
		AssertEqual(0, _KeyboardHookGuardPump.max_ms)
		Done := Over(1, () => _KeyboardHookGuardPumpArm(0))
		AssertEqual(true, Done["answer"])
		AssertEqual(1, Done["calls"].Length)
		AssertEqual("KillTimer(Ptr " . A_ScriptHwnd . " UPtr 19272)", Done["calls"][1])
		Refused := Over(0, () => _KHGE_Raised(() => _KeyboardHookGuardPumpArm(250)))["answer"]
		AssertEqual("The keyboard hook guard's message-pump heartbeat could not be armed.", Refused.Extra)
		AssertEqual("_KeyboardHookGuardPumpArm", Refused.What)
	} finally
		_KeyboardHookGuardPump := Saved
}
Test("keyboard hook guard: the heartbeat is one timer of the driver's window (hook-guard-reports)", _KHGE_Heartbeat)

_KHGE_CulpritWords() {
	Part := {Segment: "Khge.Part", OwnMs: 0, TotalMs: 1, Parent: "none"}
	AssertEqual("Khge.Part (0.0 ms own, 1.0 ms total, parent none)", _KeyboardHookGuardCulpritText(Part, 0),
		"without a hold the slowest part is the culprit")
	Work := {Tag: "Khge", Msg: "Waiting…", Ms: 200, Running: false}
	AssertContains(_KeyboardHookGuardCulpritText(0, Work, 500), "covers less than half of it")
	; [evidence, hold, whether the menu explains it]
	for Row in [[0, 300, false], [{gap_ms: 400}, 300, false], [{gap_ms: 400, modal_ms: 0}, 300, false],
			[{gap_ms: 400, modal_ms: 100}, 300, false], [{gap_ms: 400, modal_ms: 101}, 300, true]] {
		Text := _KeyboardHookGuardMenuText(Row[1], Row[2])
		if Row[3]
			AssertContains(Text, "A native menu was open for 101 ms of the 400 ms gap", "row " . A_Index)
		else
			AssertEqual("", Text, "row " . A_Index)
	}
	for Evidence in [0, {before: 0, after: [1]}, {before: [1], after: 0}]
		AssertEqual("", KeyboardHookGuard_EvidenceText(Evidence), "half an evidence proves nothing")
}
Test("keyboard hook guard: the culprit covers half of the hold (hook-guard-reports)", _KHGE_CulpritWords)

_KHGE_StallVerdicts() {
	; [hold, last input, verdict, what is said]
	for Row in [[100, 50, "possible", "held 0-100 ms against LowLevelHooksTimeout 300 ms while input arrived"],
			[500, 50, "leak", "held 300-500 ms, past LowLevelHooksTimeout 300 ms"],
			[499, 50, "possible", "held 299-499 ms against"],
			[500, 500, "quiet", "no input arrived"]] {
		Guard := Map("stalls", 0, "watch_ms", 200, "timeout_ms", 300, "reinstall_due", false)
		Verdict := ["unset"]
		Report(Hold, Idle) {
			Verdict[1] := KeyboardHookGuard_ReportStall(Guard, Hold, Idle, 0)
		}
		Text := _INTS_LogOf(Report.Bind(Row[1], Row[2]))
		AssertEqual(Row[3], Verdict[1], "row " . A_Index)
		AssertContains(Text, Row[4], "row " . A_Index)
		AssertContains(Text, "a backlog of window events.", "the culprit ends the sentence")
		AssertEqual(1, Guard["stalls"])
	}
}
Test("keyboard hook guard: a stall is judged by its shortest length (hook-guard-reports)", _KHGE_StallVerdicts)

_KHGE_BusyDriver() {
	; An idle driver, then an exit that left the hooks out, a held Space, and a
	; capture state nobody can read.
	PlatformChildExpect("hook_guard.ahk", "busy", "idle: 0", "leaving: 1", "holding Space: 1",
		"debug KeyboardHookGuard: The capture state could not be read (no screen); the guard treats the driver as busy.",
		"unread: 1")
}
Test("keyboard hook guard: nothing in flight is interrupted (hook-guard-reports)", _KHGE_BusyDriver)

_KHGE_SystemReadings() {
	Asked := []
	AssertEqual("", _TSCR_With([[RegRead, (Self, Args*) => (Asked.Push(Args), Args[3])]],
		() => _KeyboardHookGuardNativePort()["hook_timeout"].Call()), "an absent timeout is the default one")
	AssertEqual("HKCU\Control Panel\Desktop", Asked[1][1])
	AssertEqual("LowLevelHooksTimeout", Asked[1][2])
	Fill(Name, Args) {
		NumPut("UInt", 63, Args[2], 4), NumPut("Int64", 3 * 1048576, Args[2], 16)
		return 1
	}
	Done := _KSLC_Over(Fill, SystemMemoryStatus)
	AssertEqual("GlobalMemoryStatusEx(Ptr buf64,0=64 Int)", Done["calls"][1])
	AssertEqual(63, Done["answer"].load_pct)
	AssertEqual(3, Done["answer"].avail_mb)
	Refused := _KSLC_Over((*) => 0, () => _KHGE_Raised(SystemMemoryStatus))["answer"]
	AssertEqual("GlobalMemoryStatusEx", Refused.Extra)
	AssertEqual("SystemMemoryStatus", Refused.What)
}
Test("keyboard hook guard: the system's timeout and memory are read (hook-guard-reports)", _KHGE_SystemReadings)
