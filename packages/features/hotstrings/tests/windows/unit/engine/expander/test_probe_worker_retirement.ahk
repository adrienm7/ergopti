; tests/unit/hotstrings/engine/expander/test_probe_worker_retirement.ahk

; ==============================================================================
; MODULE: Retirement of the Probe Worker
; DESCRIPTION:
; The process that reads the focused field is ended for good before another one is
; started: a refused end, or a refused close of its handle, is owned until it is
; accepted, tried again from a timer, and never forgotten or tried twice at once.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================================
; ==========================================
; ======= 1/ A controller of its own =======
; ==========================================
; ==========================================

; The controller as the driver loads it: this line runs before any test.
global _HUW_AtLoad := _HUW_Copy()

_HUW_Copy() {
	Copy := {}
	for Name in UIASWState.OwnProps()
		if (Name != "Prototype" && Name != "__Init")
			Copy.%Name% := UIASWState.%Name%
	return Copy
}

; The state of a driver that has just started.
_HUW_Fresh() {
	global _HUW_AtLoad
	Fresh := _HUW_AtLoad.Clone()
	Fresh.cleanup_debt := [], Fresh.process_cleanup_debt := []
	return Fresh
}

; The system around the controller: what it is asked goes to Calls, what it answers
; is a property. Expired: whether a delay asked about is over.
_HUW_Desk() => { Calls: [], Timers: [], Logged: [], Loose: "", Peeked: 0, Orphans: 0, State: _HUW_Fresh(), Reloading: false, Expired: false, Load: 10,
	Opened: 900, Closes: true, Ends: true, Posts: true, Follows: true, Spawns: 0, TimerFails: false }

; What the driver's other threads must never see half done: each of these is read or
; written where no key, timer or message can come in between.
_HUW_IsShared(Name, Written) {
	static Alone := " handlers_registered follow_fn follow_interval_ms follow_generation spawn_deferral_logged "
	return InStr(Name, "cleanup_debt") ? true : Written && !InStr(Alone, " " . Name . " ")
}

_HUW_Watched(Desk, Name) {
	Look(Written) {
		if (!A_IsCritical && _HUW_IsShared(Name, Written))
			Desk.Loose .= Name . " "
		if (!A_IsCritical && Name = "pending" && !Written)
			Desk.Peeked += 1
	}
	Write(This, Value) {
		Look(true)
		if (Name = "handle" && !IsObject(Value) && IsObject(Desk.State.handle) && !_HUW_Owes(Desk, Desk.State.handle))
			Desk.Orphans += 1
		Desk.State.%Name% := Value
	}
	return { Get: (This) => (Look(false), Desk.State.%Name%), Set: Write }
}

; Whether the end of a worker is still owed.
_HUW_Owes(Desk, Worker) {
	for Owed in Desk.State.cleanup_debt
		if (Owed == Worker)
			return true
	return false
}

; Runs Body over a controller that has just started, with Desk for system.
_HUW_With(Desk, Body) {
	Saved := Map()
	Note(Name, Field) => (Args*) => (Desk.Calls.Push(Name . " " . _HUI_Join(Args)), Desk.%Field%)
	Log(Name) => (Args*) => (Desk.Calls.Push(Name), Desk.Logged.Push(Args))
	Timer(Fn, Ms) {
		if Desk.TimerFails
			throw Error("no timer left")
		Desk.Calls.Push("timer " . Ms), Desk.Timers.Push(Fn)
	}
	for Name in Desk.State.OwnProps()
		Saved[Name] := UIASWState.%Name%
	Critical("Off")
	try {
		for Name in Saved
			UIASWState.DefineProp(Name, _HUW_Watched(Desk, Name))
		Answer := _HUI_With([[SetTimer, Timer], [OnMessage, Note("message", "Posts")], [LoggerError, Log("error")], [LoggerWarn, Log("warn")], [LoggerInfo, Log("info")],
			[ReloadTerminalHandoffActive, () => IsObject(Desk.Reloading) ? Desk.Reloading.Call() : Desk.Reloading], [TickExpired64, Note("expired", "Expired")],
			[HotPath_Now, () => 41], [HotPath_LogIfSlow, Note("slow", "Posts")], [SystemMemoryStatus, () => { load_pct: Desk.Load }],
			[ShellRunner_Spawn, (Args*) => Desk.Spawns.Call(Args*)], [UIAW_OpenVerifiedWorkerProcess, Note("open", "Opened")],
			[UIAW_CloseProcessHandle, (Handle) => (Desk.Calls.Push("close " . Handle), IsObject(Desk.Closes) ? Desk.Closes.Call(Handle) : Desk.Closes)],
			[UIAW_TerminateProcessHandle, (Handle) => (Desk.Calls.Push("kill " . Handle), IsObject(Desk.Ends) ? Desk.Ends.Call(Handle) : Desk.Ends)],
			[UIAW_PostRequest, (Args*) => (Desk.Calls.Push("post " . _HUI_Join(Args)), IsObject(Desk.Posts) ? Desk.Posts.Call(Args*) : Desk.Posts)],
			[UIAW_PostFollow, Note("follow", "Follows")]], Body)
	} finally {
		for Name, Value in Saved
			UIASWState.DefineProp(Name, { Value: Value })
	}
	AssertEqual("", Desk.Loose, "read or written while another thread could come in")
	return Answer
}

; Holds two texts equal, their case included.
AssertSameText(Expected, Actual, Why := "") => AssertTrue(Expected . "" == Actual . "", Why . ": expected « " . Expected . " », found « " . Actual . " »")

; Calls Fn as an ordinary thread, which must be one again afterwards; its answer as text.
_HUW_Ask(Fn, Args*) {
	Critical("Off")
	Answer := Fn.Call(Args*)
	AssertEqual(0, A_IsCritical, "the keys come in again afterwards")
	return IsObject(Answer) ? "<" . Type(Answer) . ">" : Answer . ""
}

; What the system was asked since the last time.
_HUW_Told(Desk) {
	Text := _HUI_Join(Desk.Calls, " / ")
	Desk.Calls.Length := 0
	return Text
}

; What is known of the worker: generation, reservation, failures and process.
_HUW_Shown(Desk) {
	State := Desk.State
	return State.worker_generation . "|" . State.starting_generation . "|" . State.start_failures . "|" . (State.start_failure_tick != 0) . "|" . IsObject(State.handle)
		. "|" . State.worker_hwnd . "|" . State.worker_process_handle . "|" . IsObject(State.start_deadline_fn)
}

; Count digits.
_HUW_Long(Count) {
	Text := ""
	loop Count
		Text .= Mod(A_Index, 10)
	return Text
}

; A running worker; Answer says whether its end is accepted.
_HUW_Worker(Desk, Name := "w", Answer := true) {
	Worker := { Accepts: Answer }
	Worker.terminateAsync := (This) => (Desk.Calls.Push("end " . Name), IsObject(This.Accepts) ? This.Accepts.Call() : This.Accepts)
	return Worker
}





_HUW_Starts() {
	global _HUW_AtLoad
	Filled := ""
	for Name, Value in _HUW_AtLoad.OwnProps()
		if !IsObject(Value) && Value != 0
			Filled .= Name . " "
	AssertSameText("start_diagnostic ", Filled, "nothing runs, nothing is owed, nobody follows")
	AssertSameText("never started", _HUW_AtLoad.start_diagnostic)
	Desk := _HUW_Desk()
	_HUW_With(Desk, () => AssertTrue(!UIASW_IsReady() && !UIASW_IsIdle() && UIASW_CaretFeed() == "" && UIASW_Stop() == false))
	AssertSameText("", _HUW_Told(Desk))
}
Test("probe worker: a driver that has just started owns none (probe-worker-retirement)", _HUW_Starts)





; =============================
; =============================
; ======= 2/ One worker =======
; =============================
; =============================

_HUW_EndOne() {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		AssertSameText("1", _HUW_Ask(UIASW_TerminateHandle, 0), "there is nothing to end")
		for Row in [[true, "1", "end w"], [false, "0", "end w"], [5, "0", "end w"], [_HOR_Throw, "0", "end w / error"]] {
			AssertSameText(Row[2], _HUW_Ask(UIASW_TerminateHandle, _HUW_Worker(Desk, , Row[1])), "row " . A_Index)
			AssertSameText(Row[3], _HUW_Told(Desk))
		}
		Old := {}
		AssertSameText("0", _HUW_Ask(UIASW_TerminateHandle, Old), "no way to end it")
		Old.terminate := (*) => Desk.Calls.Push("ended")
		AssertSameText("1", _HUW_Ask(UIASW_TerminateHandle, Old))
		AssertSameText("ended", _HUW_Told(Desk))
		Old.terminate := _HOR_Throw
		AssertSameText("0", _HUW_Ask(UIASW_TerminateHandle, Old))
		AssertSameText("error", _HUW_Told(Desk))
	}
}
Test("probe worker: its end is asked once and its verdict believed (probe-worker-retirement)", _HUW_EndOne)

_HUW_CloseOne() {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		AssertSameText("1", _HUW_Ask(UIASW_CloseProcessHandle, 0))
		AssertSameText("", _HUW_Told(Desk), "no handle, no call")
		for Row in [[true, "1", "close 9"], [false, "0", "close 9"], [5, "0", "close 9"], [_HOR_Throw, "0", "close 9 / error"]] {
			Desk.Closes := Row[1], Desk.State.close_process_fn := 0
			AssertSameText(Row[2], _HUW_Ask(UIASW_CloseProcessHandle, 9), "system " . A_Index)
			AssertSameText(Row[3], _HUW_Told(Desk))
			Desk.Closes := _HOR_Throw
			Desk.State.close_process_fn := ((Answer, Handle) => (Desk.Calls.Push("close " . Handle), IsObject(Answer) ? Answer.Call() : Answer)).Bind(Row[1])
			AssertSameText(Row[2], _HUW_Ask(UIASW_CloseProcessHandle, 9), "port " . A_Index)
			AssertSameText(Row[3], _HUW_Told(Desk))
		}
		AssertSameText("1", _HUW_Ask(UIASW_TerminateProcessHandle, 9))
		Desk.State.terminate_process_fn := (Handle) => "port " . Handle
		AssertSameText("port 9", _HUW_Ask(UIASW_TerminateProcessHandle, 9))
		AssertSameText("kill 9", _HUW_Told(Desk), "the port answers for the system")
	}
}
Test("probe worker: its process handle is closed once (probe-worker-retirement)", _HUW_CloseOne)

_HUW_OpenOne() {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		Release := 0
		Open(Args*) => (Release := Args[3], Desk.Calls.Push("open " . Args[1] . "|" . Args[2]), 900)
		_HUI_With([[UIAW_OpenVerifiedWorkerProcess, Open]], () => AssertSameText("900", _HUW_Ask(UIASW_OpenWorkerProcess, 42, 51)))
		AssertTrue(Release == UIASW_ReleaseProcessHandle, "a refused process is closed by the same owner")
		Desk.State.open_process_fn := (Args*) => "port " . _HUI_Join(Args)
		AssertSameText("port 42|51", _HUW_Ask(UIASW_OpenWorkerProcess, 42, 51))
		Desk.State.process_cleanup_debt.Push(9)
		AssertSameText("0", _HUW_Ask(UIASW_OpenWorkerProcess, 42, 51), "an older handle is still owed")
		AssertSameText("open 42|51", _HUW_Told(Desk))
	}
}
Test("probe worker: no process is opened while an older one is owed (probe-worker-retirement)", _HUW_OpenOne)





; =====================================
; =====================================
; ======= 3/ What is still owed =======
; =====================================
; =====================================

; The two kinds of debt under one set of names.
_HUW_Kinds() => [{ List: "cleanup_debt", Busy: "cleanup_draining", Queue: UIASW_QueueTerminationDebt, Drop: UIASW_RemoveTerminationDebt, Drain: UIASW_DrainTerminationDebt,
	New: (Desk, Name, Accepts) => _HUW_Worker(Desk, Name, Accepts), Verb: "end ", Accept: (Desk, Items) => (Items[1].Accepts := true, Items[2].Accepts := true) },
	{ List: "process_cleanup_debt", Busy: "process_cleanup_draining", Queue: UIASW_QueueProcessCleanupDebt, Drop: UIASW_RemoveProcessCleanupDebt, Drain: UIASW_DrainProcessCleanupDebt,
	New: (Desk, Name, Accepts) => Name, Verb: "close ", Accept: (Desk, Items) => Desk.Closes := true }]

_HUW_Queues() {
	for Kind in _HUW_Kinds() {
		Desk := _HUW_Desk()
		_HUW_With(Desk, Body.Bind(Kind, Desk))
	}
	Body(Kind, Desk) {
		State := Desk.State, List := State.%Kind.List%
		One := Kind.New.Call(Desk, "1", true), Two := Kind.New.Call(Desk, "2", true)
		AssertSameText("0", _HUW_Ask(Kind.Queue, 0), "nothing to owe")
		AssertTrue(List.Length == 0 && Desk.Calls.Length == 0)
		AssertSameText("1", _HUW_Ask(Kind.Queue, One, false))
		AssertSameText("", _HUW_Told(Desk), "its owner is about to pay it")
		AssertSameText("1", _HUW_Ask(Kind.Queue, Two))
		AssertSameText("timer -250", _HUW_Told(Desk), "paid from a timer")
		AssertTrue(Desk.Timers[1] == UIASW_RetryTerminationDebt && State.cleanup_retry_armed == true)
		State.cleanup_retry_armed := false
		AssertSameText("0", _HUW_Ask(Kind.Queue, One), "owed once")
		AssertSameText("", _HUW_Told(Desk))
		AssertTrue(List.Length == 2 && List[1] == One && List[2] == Two)
		AssertSameText("1", _HUW_Ask(Kind.Drop, Two))
		AssertTrue(List.Length == 1 && List[1] == One, "the paid one only")
		AssertSameText("0", _HUW_Ask(Kind.Drop, Two), "it is not owed any more")
	}
}
Test("probe worker: what is owed is written down once (probe-worker-retirement)", _HUW_Queues)

_HUW_Drains() {
	for Kind in _HUW_Kinds() {
		Desk := _HUW_Desk()
		_HUW_With(Desk, Body.Bind(Kind, Desk))
	}
	Body(Kind, Desk) {
		State := Desk.State, Seen := ""
		Look(*) => (Seen .= State.%Kind.Busy% . State.%Kind.List%.Length . " ", false)
		AssertSameText("1", _HUW_Ask(Kind.Drain), "nothing is owed")
		One := Kind.New.Call(Desk, "1", Look), Two := Kind.New.Call(Desk, "2", true)
		Desk.Closes := (Handle) => Handle == "1" ? Look() : true
		State.%Kind.List%.Push(One, Two)
		State.%Kind.Busy% := true
		AssertSameText("0", _HUW_Ask(Kind.Drain), "another thread is at it")
		AssertSameText("", _HUW_Told(Desk))
		AssertTrue(State.%Kind.Busy% == true, "and still is")
		State.%Kind.Busy% := false
		AssertSameText("0", _HUW_Ask(Kind.Drain))
		AssertSameText(Kind.Verb . "1 / " . Kind.Verb . "2 / timer -250", _HUW_Told(Desk), "the refused one is tried again later")
		AssertSameText("12 ", Seen, "owed until it is accepted")
		AssertTrue(State.%Kind.List%.Length == 1 && State.%Kind.List%[1] == One && State.%Kind.Busy% == false)
		Kind.Accept.Call(Desk, [IsObject(One) ? One : {}, {}])
		State.cleanup_retry_armed := false
		AssertSameText("1", _HUW_Ask(Kind.Drain))
		AssertSameText(Kind.Verb . "1", _HUW_Told(Desk), "paid, nothing more to do")
		AssertTrue(State.%Kind.List%.Length == 0 && State.%Kind.Busy% == false)
	}
}
Test("probe worker: a refused end stays owed and is tried again (probe-worker-retirement)", _HUW_Drains)

_HUW_Arms() {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		State := Desk.State
		AssertSameText("1", _HUW_Ask(UIASW_ArmTerminationRetry))
		AssertTrue(Desk.Calls.Length == 0 && State.cleanup_retry_armed == false, "nothing is owed")
		for Name in ["cleanup_debt", "process_cleanup_debt"] {
			State.%Name%.Push({})
			AssertSameText("1", _HUW_Ask(UIASW_ArmTerminationRetry))
			AssertSameText("timer -250", _HUW_Told(Desk), Name)
			AssertSameText("1", _HUW_Ask(UIASW_ArmTerminationRetry))
			AssertSameText("", _HUW_Told(Desk), "one timer")
			State.cleanup_retry_armed := false, State.%Name%.Length := 0
		}
		State.cleanup_debt.Push({})
		Desk.TimerFails := true
		AssertSameText("0", _HUW_Ask(UIASW_ArmTerminationRetry))
		AssertSameText("error", _HUW_Told(Desk))
		AssertTrue(State.cleanup_retry_armed == false, "the next refusal may arm one")
		State.cleanup_timer_fn := (Fn, Ms) => Desk.Calls.Push("port " . (Fn == UIASW_RetryTerminationDebt) . " " . Ms)
		AssertSameText("1", _HUW_Ask(UIASW_ArmTerminationRetry))
		AssertSameText("port 1 -250", _HUW_Told(Desk))
		AssertTrue(State.cleanup_retry_armed == true)
	}
}
Test("probe worker: one timer pays what is owed (probe-worker-retirement)", _HUW_Arms)

_HUW_Retries() {
	for Row in [[true, true, "1", "end w / close 9"], [false, true, "0", "end w / timer -250 / close 9"], [true, false, "0", "end w / close 9 / timer -250"]] {
		Desk := _HUW_Desk()
		_HUW_With(Desk, Body.Bind(Row, Desk))
	}
	Body(Row, Desk) {
		Desk.State.cleanup_debt.Push(_HUW_Worker(Desk, , Row[1])), Desk.State.process_cleanup_debt.Push(9)
		Desk.Closes := Row[2], Desk.State.cleanup_retry_armed := true
		AssertSameText(Row[3], _HUW_Ask(UIASW_RetryTerminationDebt))
		AssertSameText(Row[4], _HUW_Told(Desk), "both are tried, whatever the first answers")
		AssertSameText(Row[3] == "1" ? 0 : 1, Desk.State.cleanup_retry_armed)
	}
}
Test("probe worker: the timer tries the worker and its handle (probe-worker-retirement)", _HUW_Retries)

_HUW_Releases() {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		AssertSameText("1", _HUW_Ask(UIASW_ReleaseProcessHandle, 0))
		AssertSameText("", _HUW_Told(Desk))
		AssertSameText("1", _HUW_Ask(UIASW_ReleaseProcessHandle, 9))
		AssertSameText("close 9", _HUW_Told(Desk))
		Desk.Closes := false
		AssertSameText("0", _HUW_Ask(UIASW_ReleaseProcessHandle, 9))
		AssertSameText("close 9 / timer -250", _HUW_Told(Desk))
		AssertTrue(Desk.State.process_cleanup_debt.Length == 1 && Desk.State.process_cleanup_debt[1] == 9)
	}
}
Test("probe worker: a handle the system keeps is owed (probe-worker-retirement)", _HUW_Releases)





; ===================================
; ===================================
; ======= 4/ A worker retired =======
; ===================================
; ===================================

; Retires a worker: its handle ("" for none), its process, the answers of the
; system, then what is expected: the verdict, what was asked, what is owed.
_HUW_RetireRow(Worker, Process, Ends, Closes, Verdict, Asked, Owed, OwedProcesses) {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		State := Desk.State, Busy := ""
		Desk.Ends := (Handle) => (Busy := State.cleanup_draining . State.cleanup_debt.Length, IsObject(Ends) ? Ends.Call() : Ends)
		Desk.Closes := Closes
		Handle := Worker == "" ? 0 : _HUW_Worker(Desk, , () => (Busy := State.cleanup_draining . State.cleanup_debt.Length, Worker == "ends"))
		if IsObject(Handle)
			Handle.detach := (*) => (Desk.Calls.Push("detach"), Ends == "torn" ? _HOR_Throw() : 0)
		AssertSameText(Verdict, _HUW_Ask(UIASW_TerminateWorker, Handle, Process), Asked)
		AssertSameText(Asked, _HUW_Told(Desk))
		AssertSameText(Owed . "|" . OwedProcesses . "|0", State.cleanup_debt.Length . "|" . State.process_cleanup_debt.Length . "|" . State.cleanup_draining, Asked)
		if (Asked != "")
			AssertSameText(Worker == "" ? "00" : "11", Busy, "owned while its end is asked")
	}
}

_HUW_Retires() {
	_HUW_RetireRow("", 0, true, true, "0", "", 0, 0)
	_HUW_RetireRow("ends", 0, true, true, "1", "end w", 0, 0)
	_HUW_RetireRow("refuses", 0, true, true, "0", "end w / timer -250", 1, 0)
	_HUW_RetireRow("refuses", 9, true, true, "1", "kill 9 / close 9 / detach", 0, 0)
	_HUW_RetireRow("refuses", 9, "torn", true, "1", "kill 9 / close 9 / detach", 0, 0)
	_HUW_RetireRow("refuses", 9, true, false, "0", "kill 9 / close 9 / timer -250 / detach", 0, 1)
	_HUW_RetireRow("ends", 9, false, true, "1", "kill 9 / close 9 / end w", 0, 0)
	_HUW_RetireRow("ends", 9, _HOR_Throw, true, "1", "kill 9 / close 9 / end w", 0, 0)
	_HUW_RetireRow("refuses", 9, false, true, "0", "kill 9 / close 9 / end w / timer -250", 1, 0)
	_HUW_RetireRow("", 9, true, true, "1", "kill 9 / close 9", 0, 0)
	_HUW_RetireRow("", 9, false, true, "0", "kill 9 / close 9", 0, 0)
	_HUW_RetireRow("", 9, true, false, "0", "kill 9 / close 9 / timer -250", 0, 1)
}
Test("probe worker: its process is killed, else its tree is ended (probe-worker-retirement)", _HUW_Retires)

_HUW_RetiresBeside() {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		State := Desk.State, Other := _HUW_Worker(Desk, "other"), Mine := _HUW_Worker(Desk)
		State.cleanup_debt.Push(Other), State.cleanup_draining := true
		AssertSameText("0", _HUW_Ask(UIASW_TerminateWorker, Mine), "another thread is ending workers")
		AssertSameText("", _HUW_Told(Desk))
		AssertTrue(State.cleanup_debt.Length == 2 && State.cleanup_debt[2] == Mine, "it is owed meanwhile")
		AssertTrue(State.cleanup_draining == true, "that thread goes on")
		AssertSameText("1", _HUW_Ask(UIASW_TerminateWorker, 0, 9), "a process alone")
		AssertTrue(State.cleanup_debt.Length == 2 && State.cleanup_draining == true)
		AssertSameText("kill 9 / close 9", _HUW_Told(Desk))
		State.cleanup_draining := false
		AssertSameText("1", _HUW_Ask(UIASW_TerminateWorker, Mine, 9), "a handle that cannot be detached")
		AssertTrue(State.cleanup_debt.Length == 1 && State.cleanup_debt[1] == Other, "only its own debt is paid")
	}
}
Test("probe worker: retiring one leaves the others owed (probe-worker-retirement)", _HUW_RetiresBeside)
