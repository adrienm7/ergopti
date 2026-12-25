; tests/unit/hotstrings/engine/expander/test_probe_worker_start.ahk

; ==============================================================================
; MODULE: Start of the Probe Worker
; DESCRIPTION:
; When the process that reads the focused field may start, what it is given, and
; what is left when its start fails, is cancelled meanwhile or never becomes ready:
; no second worker, no worker nobody ends, and a longer wait after each failure.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ A start admitted =======
; ===================================
; ===================================

; The worker the system creates: Start is what its start answers or does.
_HUW_Startable(Desk, Start := true) {
	Worker := _HUW_Worker(Desk)
	Worker.start := (This) => (Desk.Calls.Push("start"), IsObject(Start) ? Start.Call() : Start)
	return Worker
}

_HUW_Handlers() {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		State := Desk.State, Heard := []
		_HUI_With([[OnMessage, (Args*) => Heard.Push(Args)]], Listen)
		Listen() {
			UIASW_ShutdownHandlers()
			AssertEqual(0, Heard.Length, "nothing listens yet")
			UIASW_EnsureHandlers(), UIASW_EnsureHandlers()
			AssertTrue(Heard.Length == 1 && State.handlers_registered == true, "one listener")
			AssertTrue(Heard[1].Length == 2 && Heard[1][1] == 0x4A && Heard[1][2] == UIASW_OnCopyData)
			UIASW_ShutdownHandlers(), UIASW_ShutdownHandlers()
			AssertTrue(Heard.Length == 2 && State.handlers_registered == false)
			AssertTrue(Heard[2][1] == 0x4A && Heard[2][2] == UIASW_OnCopyData && Heard[2][3] == 0, "the listener is gone before the exit")
		}
	}
}
Test("probe worker: its answers are heard from the start to the exit (probe-worker-start)", _HUW_Handlers)

_HUW_StartsOne() {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		State := Desk.State, Given := 0
		State.worker_generation := 6, State.worker_hwnd := 5, State.worker_process_handle := 5
		Worker := _HUW_Startable(Desk)
		Create(Args*) {
			Given := Args
			AssertSameText("7|7|0|0|0|5|5|0", _HUW_Shown(Desk), "the place is taken before the process exists")
			AssertSameText("ready message not received", State.start_diagnostic)
			return Worker
		}
		Desk.Spawns := Create
		AssertSameText("1", _HUW_Ask(UIASW_Start))
		AssertSameText("message 74|<Func> / timer -5000 / start", _HUW_Told(Desk), "its deadline is set before it runs")
		AssertSameText("7|0|0|0|1|0|0|1", _HUW_Shown(Desk))
		AssertTrue(State.handle == Worker && State.start_deadline_fn == Desk.Timers[1])
		AssertTrue(Given[1] == A_AhkPath && Given.Length == 3)
		Line := Given[2]
		AssertSameText("/force|/ErrorStdOut|--uia-selection-worker|" . A_ScriptHwnd . "|7", _HUI_Join([Line[1], Line[2], Line[4], Line[5], Line[6]]))
		AssertTrue(FileExist(Line[3]) != "" && !InStr(FileExist(Line[3]), "D"), "the script it runs is there")
		AssertSameText("1", _HUW_Ask(UIASW_Start))
		AssertSameText("", _HUW_Told(Desk), "one worker")
		Given[3].Call(3, "", "")
		AssertSameText("8|0|1|1|0|0|0|0", _HUW_Shown(Desk), "its exit is told to its own generation")
		_HUW_Told(Desk)
		State.start_failure_tick := 0, Desk.Spawns := _HOR_Throw
		Ported := 0
		State.spawn_fn := (Args*) => (Ported := Args.Length, _HUW_Startable(Desk))
		AssertSameText("1", _HUW_Ask(UIASW_Start))
		AssertEqual(3, Ported, "the port answers for the system")
	}
}
Test("probe worker: one process, told who asks and since when (probe-worker-start)", _HUW_StartsOne)

; Refused before any process is created; Prepare says why.
_HUW_NotStarted(Prepare, Expected := "0", Asked := "message 74|<Func>") {
	Desk := _HUW_Desk()
	Desk.Spawns := (Args*) => (Desk.Calls.Push("created"), _HUW_Startable(Desk))
	_HUW_With(Desk, Body)
	Body() {
		Desk.State.worker_generation := 6
		try {
			Prepare.Call(Desk, Desk.State)
			AssertSameText(Expected, _HUW_Ask(UIASW_Start), Asked)
		} finally Suspend(false)
		AssertSameText(Asked, _HUW_Told(Desk))
		AssertEqual(6, Desk.State.worker_generation, "no place was taken")
	}
}

_HUW_RefusesStarts() {
	Later(Turns) => () => (Turns -= 1) < 0
	Paused(Desk, State) {
		Suspend(true)
	}
	Owes(Desk, State) {
		State.cleanup_debt.Push(_HUW_Worker(Desk, , false))
	}
	OwesProcess(Desk, State) {
		State.process_cleanup_debt.Push(9), Desk.Closes := false
	}
	PausedMeanwhile(Desk, State) {
		State.cleanup_debt.Push(_HUW_Worker(Desk, , () => (Suspend(true), true)))
	}
	_HUW_NotStarted(Paused, "0", "")
	_HUW_NotStarted((Desk, State) => Desk.Reloading := true, "0", "")
	_HUW_NotStarted((Desk, State) => Desk.Reloading := Later(1))
	_HUW_NotStarted(Owes, "0", "message 74|<Func> / end w / timer -250")
	_HUW_NotStarted(OwesProcess, "0", "message 74|<Func> / close 9 / timer -250")
	_HUW_NotStarted(PausedMeanwhile, "0", "message 74|<Func> / end w")
	_HUW_NotStarted((Desk, State) => State.handle := {}, "1")
	_HUW_NotStarted((Desk, State) => State.starting_generation := 6)
	_HUW_NotStarted((Desk, State) => (State.start_failure_tick := 500, State.start_failures := 2), "0", "message 74|<Func> / expired 500|60000")
}
Test("probe worker: none starts paused, reloading, owed or too soon after a failure (probe-worker-start)", _HUW_RefusesStarts)

_HUW_StartsAgain() {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		State := Desk.State, AtCreation := ""
		State.start_failure_tick := 500, State.start_failures := 1, Desk.Expired := true
		Desk.Spawns := (Args*) => (AtCreation := _HUW_Shown(Desk), _HUW_Startable(Desk))
		AssertSameText("1", _HUW_Ask(UIASW_Start))
		AssertSameText("1|1|1|0|0|0|0|0", AtCreation, "the wait is over, the failure still counts")
	}
}
Test("probe worker: another start once the wait is over (probe-worker-start)", _HUW_StartsAgain)





; =====================================
; =====================================
; ======= 2/ A start that fails =======
; =====================================
; =====================================

; Starts a worker the system creates with Create; the state and what was asked after.
_HUW_FailedStart(Create, Shown, Asked, Owed := 0) {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		Desk.State.worker_generation := 6, Desk.State.handlers_registered := true
		Desk.Spawns := (Args*) => Create.Call(Desk, Desk.State)
		try AssertSameText("0", _HUW_Ask(UIASW_Start), Asked)
		finally Suspend(false)
		AssertSameText(Asked, _HUW_Told(Desk))
		AssertSameText(Shown, _HUW_Shown(Desk), Asked)
		AssertEqual(Owed, Desk.State.cleanup_debt.Length, Asked)
		if InStr(Asked, "end w")
			AssertEqual(0, Desk.Orphans, "a worker always has an owner")
	}
	return Desk
}

_HUW_FailsToCreate() {
	Before := A_TickCount
	Desk := _HUW_FailedStart((Desk, State) => _HOR_Throw(), "7|0|1|1|0|0|0|0", "error")
	AssertTrue(Desk.State.start_failure_tick >= Before && Desk.State.start_failure_tick <= A_TickCount, "the wait starts now")
	AssertEqual(2, Desk.Logged[1].Length - 1, "the system's reason is written")
	Desk := _HUW_FailedStart((Desk, State) => 0, "7|0|1|1|0|0|0|0", "error")
	AssertEqual(2, Desk.Logged[1].Length, "there is no reason to write")
	; Cancelled while the process was being created: not a failure of the next one.
	_HUW_FailedStart((Desk, State) => (State.worker_generation := 8, 0), "8|7|0|0|0|0|0|0", "error")
	_HUW_FailedStart((Desk, State) => (State.starting_generation := 8, 0), "7|8|0|0|0|0|0|0", "error")
}
Test("probe worker: a process that cannot be created delays the next (probe-worker-start)", _HUW_FailsToCreate)

_HUW_CancelledMeanwhile() {
	Paused(Desk, State) {
		Suspend(true)
		return _HUW_Startable(Desk)
	}
	NoTimer(Desk, State) {
		Desk.TimerFails := true
		return _HUW_Startable(Desk)
	}
	_HUW_FailedStart((Desk, State) => (State.worker_generation := 8, _HUW_Startable(Desk)), "8|7|0|0|0|0|0|0", "end w")
	_HUW_FailedStart((Desk, State) => (State.starting_generation := 8, _HUW_Startable(Desk)), "7|8|0|0|0|0|0|0", "end w")
	_HUW_FailedStart((Desk, State) => (Desk.Reloading := true, _HUW_Startable(Desk)), "7|0|0|0|0|0|0|0", "end w")
	_HUW_FailedStart(Paused, "7|0|0|0|0|0|0|0", "end w")
	_HUW_FailedStart(NoTimer, "8|0|1|1|0|0|0|0", "end w / error")
}
Test("probe worker: a worker nobody waits for any more is ended (probe-worker-start)", _HUW_CancelledMeanwhile)

_HUW_FailsToRun() {
	Starting(Start) => (Desk, State) => _HUW_Startable(Desk, Start.Bind(Desk, State))
	Exits(Desk, State) {
		UIASW_OnWorkerExit(7, 4, "", "")
		return true
	}
	Desk := _HUW_FailedStart(Starting((Desk, State) => _HOR_Throw()), "8|0|1|1|0|0|0|0", "timer -5000 / start / error / timer 0 / warn")
	AssertEqual(1, Desk.Logged[2][3], "an exit without a code of its own")
	AssertSameText("worker exited without a diagnostic", Desk.State.start_diagnostic)
	AssertTrue(Desk.Timers[2] == Desk.Timers[1], "its deadline is taken off")
	Desk := _HUW_FailedStart(Starting((Desk, State) => false), "8|0|1|1|0|0|0|0", "timer -5000 / start / timer 0 / warn")
	AssertEqual(1, Desk.Logged[1][3])
	AssertSameText("worker exited without a diagnostic", Desk.State.start_diagnostic)
	; Already told by its own exit: one failure, not two.
	Desk := _HUW_FailedStart(Starting(Exits), "8|0|1|1|0|0|0|0", "timer -5000 / start / timer 0 / warn")
	AssertEqual(4, Desk.Logged[1][3])
	_HUW_FailedStart(Starting((Desk, State) => (State.worker_generation := 9, true)), "9|0|0|0|1|0|0|1", "timer -5000 / start")
	_HUW_FailedStart(Starting((Desk, State) => (State.cleanup_debt.Push(State.handle), State.handle := 0, false)), "7|0|0|0|0|0|0|1", "timer -5000 / start", 1)
}
Test("probe worker: a process that does not run is counted once (probe-worker-start)", _HUW_FailsToRun)

_HUW_Waits() {
	global UIASW_START_BACKOFF_MAX_MS
	Desk := _HUW_Desk(), Most := UIASW_START_BACKOFF_MAX_MS
	try _HUW_With(Desk, Body)
	finally UIASW_START_BACKOFF_MAX_MS := Most
	Body() {
		global UIASW_START_BACKOFF_MAX_MS
		State := Desk.State
		for Row in [[0, 30000], [1, 30000], [2, 60000], [3, 120000], [40, Most]] {
			State.start_failures := Row[1]
			AssertEqual(Row[2], UIASW_StartBackoffMs(), Row[1] . " failures")
		}
		UIASW_START_BACKOFF_MAX_MS := 1 << 60
		State.start_failures := 17
		Longest := UIASW_StartBackoffMs()
		State.start_failures := 90
		AssertTrue(UIASW_StartBackoffMs() == Longest && Longest == 30000 * 65536, "the doubling never overflows")
		UIASW_START_BACKOFF_MAX_MS := Most
		State.start_failures := 2
		AssertSameText("0", _HUW_Ask(UIASW_StartBackedOff))
		AssertSameText("", _HUW_Told(Desk), "no failure to wait for")
		State.start_failure_tick := 500
		AssertSameText("1", _HUW_Ask(UIASW_StartBackedOff))
		AssertSameText("expired 500|60000", _HUW_Told(Desk))
		Desk.Expired := true
		AssertSameText("0", _HUW_Ask(UIASW_StartBackedOff))
	}
}
Test("probe worker: the wait doubles with each failure, up to its bound (probe-worker-start)", _HUW_Waits)





; ====================================
; ====================================
; ======= 3/ At a quiet moment =======
; ====================================
; ====================================

_HUW_Quiet() {
	global UIASW_SPAWN_IDLE_MS
	Desk := _HUW_Desk(), Idle := UIASW_SPAWN_IDLE_MS, Verdict := true
	Fakes := [[UIASW_Start, () => (Desk.Calls.Push("go"), Verdict)]]
	_HUW_With(Desk, () => _HUI_With(Fakes, Body))
	Body() {
		State := Desk.State, Went := "go / slow UIA.WorkerSpawn|41|"
		State.idle_ms_fn := () => Idle
		AssertSameText("1", _HUW_Ask(UIASW_StartWhenQuiet))
		AssertSameText(Went, _HUW_Told(Desk), "timed under its own name")
		Verdict := false
		AssertSameText("0", _HUW_Ask(UIASW_StartWhenQuiet), "the start's own verdict")
		Verdict := true, State.idle_ms_fn := () => Idle - 1
		_HUW_Told(Desk)
		AssertSameText("0", _HUW_Ask(UIASW_StartWhenQuiet))
		AssertSameText("0", _HUW_Ask(UIASW_StartWhenQuiet, true))
		AssertSameText("", _HUW_Told(Desk), "someone is typing")
		AssertSameText("1", _HUW_Ask(UIASW_StartWhenQuiet, false))
		AssertSameText("1", _HUW_Ask(UIASW_WarmStart), "a person asked, or the driver just started")
		AssertSameText(Went . " / " . Went, _HUW_Told(Desk))
		State.handle := {}
		AssertSameText("1", _HUW_Ask(UIASW_WarmStart), "there is one already")
		State.handle := 0, State.starting_generation := 3
		AssertSameText("0", _HUW_Ask(UIASW_WarmStart), "one is starting")
		State.starting_generation := 0
		Suspend(true)
		try AssertSameText("0", _HUW_Ask(UIASW_WarmStart), "paused")
		finally Suspend(false)
		AssertSameText("", _HUW_Told(Desk))
		State.start_failure_tick := 500
		AssertSameText("0", _HUW_Ask(UIASW_WarmStart), "too soon after a failure")
		AssertSameText("expired 500|30000", _HUW_Told(Desk))
	}
}
Test("probe worker: it starts when nobody types (probe-worker-start)", _HUW_Quiet)

_HUW_Memory() {
	global UIASW_SPAWN_MAX_MEMORY_LOAD_PCT
	Desk := _HUW_Desk(), Most := UIASW_SPAWN_MAX_MEMORY_LOAD_PCT
	_HUW_With(Desk, () => _HUI_With([[UIASW_Start, () => (Desk.Calls.Push("go"), true)]], Body))
	Body() {
		State := Desk.State, Went := "go / slow UIA.WorkerSpawn|41|"
		Desk.Load := Most - 1
		AssertSameText("1", _HUW_Ask(UIASW_WarmStart))
		AssertSameText(Went, _HUW_Told(Desk))
		Desk.Load := Most
		AssertSameText("0", _HUW_Ask(UIASW_WarmStart))
		AssertSameText("0", _HUW_Ask(UIASW_WarmStart))
		AssertSameText("info", _HUW_Told(Desk), "said once")
		AssertSameText(Most . "|" . Most, Desk.Logged[1][3] . "|" . Desk.Logged[1][4])
		AssertTrue(State.spawn_deferral_logged == true)
		State.memory_load_fn := () => Most - 2
		AssertSameText("1", _HUW_Ask(UIASW_WarmStart), "the port answers for the system")
		AssertSameText("info / " . Went, _HUW_Told(Desk), "and so is the end of it")
		AssertEqual(Most - 2, Desk.Logged[2][3])
		AssertSameText("1", _HUW_Ask(UIASW_WarmStart))
		AssertSameText(Went, _HUW_Told(Desk))
	}
}
Test("probe worker: it waits for the system to have memory to give (probe-worker-start)", _HUW_Memory)





; ========================================
; ========================================
; ======= 4/ Ready, or never ready =======
; ========================================
; ========================================

; A worker that has started and is not ready yet.
_HUW_Started(Desk) {
	State := Desk.State, Worker := _HUW_Startable(Desk)
	Worker.processId := (*) => 51
	State.handle := Worker, State.worker_generation := 7, State.start_failures := 2, State.start_failure_tick := 500, State.start_diagnostic := "waiting"
	State.start_deadline_fn := (*) => 0
	return Worker
}

_HUW_Ready() {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		State := Desk.State, Worker := _HUW_Started(Desk), Deadline := State.start_deadline_fn
		Before := _HUW_Shown(Desk), Rejected := "ready message rejected by receiver/generation/owner validation"
		for Row in [[42, 7, A_ScriptHwnd + 1, Rejected], [42, 6, A_ScriptHwnd, "waiting"], [0, 7, A_ScriptHwnd, Rejected]] {
			AssertSameText("0", _HUW_Ask(UIASW_OnWorkerReady, Row[1], Row[2], 0x4A, Row[3]))
			AssertSameText(Row[4], State.start_diagnostic, "row " . A_Index)
			State.start_diagnostic := "waiting"
		}
		State.handle := 0
		AssertSameText("0", _HUW_Ask(UIASW_OnWorkerReady, 42, 7, 0x4A, A_ScriptHwnd), "nobody waits for it")
		State.handle := Worker, Desk.Opened := 0
		AssertSameText("", _HUW_Told(Desk))
		AssertSameText("0", _HUW_Ask(UIASW_OnWorkerReady, 42, 7, 0x4A, A_ScriptHwnd))
		AssertSameText("open 42|51|<Func>", _HUW_Told(Desk), "its process is held, or it is not ready")
		AssertSameText("ready message received but the child process handle could not be opened", State.start_diagnostic)
		AssertSameText(Before, _HUW_Shown(Desk), "nothing else has changed")
		Desk.Opened := 900, State.follow_generation := 3
		AssertSameText("1", _HUW_Ask(UIASW_OnWorkerReady, 42, 7, 0x4A, A_ScriptHwnd))
		AssertSameText("open 42|51|<Func> / timer 0 / follow 42|3|0", _HUW_Told(Desk), "its deadline goes, and it is told who follows the caret")
		AssertTrue(Desk.Timers[1] == Deadline)
		AssertSameText("7|0|0|0|1|42|900|0", _HUW_Shown(Desk), "the failures are forgotten")
		AssertSameText("ready accepted", State.start_diagnostic)
		AssertSameText("1", _HUW_Ask(UIASW_OnWorkerReady, 42, 7, 0x4A, A_ScriptHwnd), "said twice")
		AssertSameText("0", _HUW_Ask(UIASW_OnWorkerReady, 43, 7, 0x4A, A_ScriptHwnd), "another window")
		AssertSameText("", _HUW_Told(Desk))
	}
}
Test("probe worker: it is ready once its own process is held (probe-worker-start)", _HUW_Ready)

_HUW_ReadyUnnamed() {
	for Root in [0, (*) => _HOR_Throw()] {
		Desk := _HUW_Desk()
		_HUW_With(Desk, Body.Bind(Root, Desk))
	}
	Body(Root, Desk) {
		Worker := _HUW_Started(Desk), Desk.State.start_deadline_fn := 0
		if IsObject(Root)
			Worker.processId := Root
		else
			Worker.DeleteProp("processId")
		AssertSameText("1", _HUW_Ask(UIASW_OnWorkerReady, 42, 7, 0x4A, A_ScriptHwnd))
		AssertSameText("open 42|0|<Func>", _HUW_Told(Desk), "the system decides without its number")
	}
}
Test("probe worker: a worker that cannot name its process is still checked (probe-worker-start)", _HUW_ReadyUnnamed)

_HUW_NeverReady() {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		State := Desk.State, Worker := _HUW_Started(Desk), Before := _HUW_Shown(Desk)
		AssertSameText("0", _HUW_Ask(UIASW_OnStartDeadline, 6), "an earlier worker's deadline")
		AssertSameText(Before, _HUW_Shown(Desk))
		State.worker_hwnd := 42
		AssertSameText("0", _HUW_Ask(UIASW_OnStartDeadline, 7), "it became ready")
		State.worker_hwnd := 0, State.handle := 0
		AssertSameText("0", _HUW_Ask(UIASW_OnStartDeadline, 7), "it is gone")
		AssertSameText("", _HUW_Told(Desk))
		State.handle := Worker, State.worker_process_handle := 9, Asked := A_TickCount
		AssertSameText("1", _HUW_Ask(UIASW_OnStartDeadline, 7))
		AssertSameText("kill 9 / close 9 / warn", _HUW_Told(Desk))
		AssertSameText("8|0|3|1|0|0|0|0", _HUW_Shown(Desk))
		AssertTrue(State.start_failure_tick >= Asked, "the wait starts now")
		AssertSameText("5000|120000|waiting", _HUI_Join([Desk.Logged[1][3], Desk.Logged[1][4], Desk.Logged[1][5]]))
		AssertTrue(Desk.Orphans == 0 && State.cleanup_debt.Length == 0, "ended by its owner")
	}
}
Test("probe worker: one that never gets ready is ended (probe-worker-start)", _HUW_NeverReady)
