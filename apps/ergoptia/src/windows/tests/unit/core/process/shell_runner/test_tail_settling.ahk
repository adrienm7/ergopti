; tests/unit/core/process/shell_runner/test_tail_settling.ahk

; ==============================================================================
; MODULE: Task Settling Tests
; DESCRIPTION:
; How a finished task lets everything go: its result is given once, its output
; folder removed or kept for a later try, its handles closed once, and a task
; that ends while another one is being looked at is left alone.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\support\core\native_record.ahk
#Include %A_LineFile%\..\test_job_task_end.ahk

_SRTS_Test(Name, Fn) => Test("task settling: " . Name, () => ScriptedProcesses_With(Fn))

; A finished job task's own record, which its poll would settle.
_SRTS_Claim(World, Private := false) {
	Task := _SRK_Started(World, Private)
	Claim := _SR_TreeClaimTask(Task.State, true)
	return {Claim: Claim, State: Task.State, Results: Task.Results, Handle: Task.Handle}
}





; =============================
; =============================
; ======= 1/ The Result =======
; =============================
; =============================

_SRTS_NotYet(World) {
	Given := _SRTS_Claim(World)
	State := Given.State
	AssertEqual("1 1 0 0 0", State["TerminalClaimed"] . " " . State["FinalizationPending"] . " " . State["Starting"] . " "
		. State["OnDone"] . " " . State["PendingTerminationCallback"])
	AssertEqual(false, Given.Claim["AccountingConfirmedZero"], "nobody counted its processes yet")
	AssertEqual(false, _SR_TreeFinishClaim(0))
	AssertEqual(false, _SR_TreeFinishClaim(Map()), "a child nobody saw end has no result")
	AssertEqual(false, _SR_TreeFinishClaim(Given.Claim))
	AssertEqual(0, Given.Results.Length)
	World.Exited := true, World.Active := 0
	AssertEqual(true, _SR_TreeQuiesceNative(Given.Claim, true))
	AssertEqual(true, _SR_TreeFinishClaim(Given.Claim))
	AssertEqual(false, _SR_TreeFinishClaim(Given.Claim), "a result is given once")
	AssertEqual(1, Given.Results.Length)
}
_SRTS_Test("a result waits for the end and is given once", _SRTS_NotYet)

_SRTS_OneByte(World) {
	Results := []
	Handle := ShellRunner_SpawnTreeOwned("C:\tools\worker.exe", ["x"], (Code, Output, *) => Results.Push(Code . "/" . Output), , , 1)
	Handle.start()
	FileAppend("abcd", World.Created[1].Capture, "UTF-8-RAW")
	World.Exited := true, World.Active := 0
	_SRK_Log(_SR_TreePoll)
	AssertEqual("63/", Results[1], "a limit of one byte is a limit")
}
_SRTS_Test("an output longer than one byte is refused when one was asked", _SRTS_OneByte)

_SRTS_LetGo(World) {
	World.ObeysEnd := false
	Task := _SRK_Started(World)
	_SRK_Log(() => AssertEqual(false, Task.Handle.requestTerminate()))
	AssertEqual(true, Task.Handle.detach(), "the reader leaves while the child still ends")
	World.Exited := true, World.Active := 0
	_SR_TreePoll()
	AssertEqual("0 0", World.Held() . " " . Task.Results.Length, "nobody is told")
}
_SRTS_Test("a reader who left is not told", _SRTS_LetGo)

_SRTS_ThreadTwice(World) {
	World.Refuse("close thread")
	Task := _SRK_Started(World)
	Log := _SRK_Log(() => AssertEqual(false, Task.Handle.terminate()))
	AssertContains(Log, "native teardown diagnostic: CloseHandle(thread) failed (Win32 5). CloseHandle(thread) failed (Win32 5).",
		"both tries are said")
	World.Accept("close thread")
	_SR_TreePoll()
	AssertEqual(0, World.Held())
}
_SRTS_Test("a thread that stays open is named", _SRTS_ThreadTwice)





; ===========================
; ===========================
; ======= 2/ The Poll =======
; ===========================
; ===========================

_SRTS_EndedByAnother(World) {
	First := _SRK_Started(World)
	World.Exited := true, World.Active := 1
	Second := _SRK_Started(World)
	World.Exited := true
	_SR_TreePoll()
	; Both first processes are gone. The first result ends the other task.
	Tasks := []
	for Id, State in _SR_TreeOwnedTasks
		Tasks.Push(State)
	AssertEqual(2, Tasks.Length)
	Other := Tasks[1] == First.State ? Second : First
	Tasks[1]["OnDone"] := (*) => Other.Handle.terminate()
	World.Active := 0, World.Calls := []
	AssertEqual("", _SRK_Log(_SR_TreePoll), "a task ended meanwhile is not looked at")
	AssertEqual(2, _SRK_Count(World, "close job"))
	AssertEqual(0, World.Held())
}
_SRTS_Test("a task ended by another one's result is left alone", _SRTS_EndedByAnother)

_SRTS_InOneStep(World) {
	Task := _SRK_Started(World)
	Held := []
	NativeCalls_With([["Kernel32\WaitForSingleObject", (*) => (Held.Push(A_IsCritical), 258)]], _SR_TreePoll)
	AssertTrue(Held.Length == 1 && Held[1] != 0, "a task cannot change while it is looked at")
	Task.Handle.terminate()
}
_SRTS_Test("a look at a task is one step", _SRTS_InOneStep)

_SRTS_Timer(World) {
	global _SR_TreePollRunning
	Periods := []
	Previous := Critical("On")
	try {
		_SR_TreeSetPollerRunningLocked(true, (Period) => Periods.Push(Period))
		_SR_TreeSetPollerRunningLocked(false, (Period) => Periods.Push(Period))
	} finally Critical(Previous)
	AssertEqual("100 0", Periods[1] . " " . Periods[2], "0 stops a timer")
	AssertEqual(0, _SR_TreePollRunning)
	_SR_TreeSetCaptureDebt(Map(), false)
	AssertEqual("", World.Periods(_SR_TreePoll), "nothing left, nothing to come back for")
}
_SRTS_Test("the poll runs only for what is left", _SRTS_Timer)





; ====================================
; ====================================
; ======= 3/ The Output Folder =======
; ====================================
; ====================================

; What a folder's removal answers: gone, held by another program, or refused.
_SRTS_Folder(World) {
	Claim() => Map("TaskId", 5, "TmpFile", "C:\x\output.tmp", "CaptureDir", "", "NativeErrors", [])
	Refuse(Code) => (*) => (A_LastError := Code, 0)
	Owned := Claim()
	AssertEqual(true, _SR_TreeCleanupCapture(Owned, (*) => 1))
	Owned := Claim()
	AssertEqual(false, _SR_TreeCleanupCapture(Owned, Refuse(32)), "another program reads it: a later try removes it")
	AssertEqual(1, _SR_TreeCaptureDebts.Count)
	_SRK_Log(() => AssertEqual(true, _SR_TreeCleanupCapture(Owned, Refuse(5)), "a refusal nobody can lift is not tried again"))
	AssertEqual(0, _SR_TreeCaptureDebts.Count)
	Removed := 0
	First := Claim(), Second := Claim()
	for Each in [First, Second]
		_SR_TreeCleanupCapture(Each, Refuse(32))
	Delete_(*) {
		Removed += 1
		_SR_TreeCaptureDebts.Clear()
		return 1
	}
	_SR_TreeDrainCaptureDebts(Delete_)
	AssertEqual(1, Removed, "a folder settled meanwhile is not removed twice")
}
_SRTS_Test("a folder is removed, kept for later or given up", _SRTS_Folder)

; The largest number of a process is still one; a longer one names no process.
_SRTS_Sweep(World) {
	Root := A_Temp . "\sweep_" . DllCall("GetCurrentProcessId", "UInt") . "_" . A_TickCount
	Name(Owner) => Root . "\" . SR_CAPTURE_DIR_PREFIX . Owner . "_1"
	try {
		DirCreate(Name("4294967295")), DirCreate(Name("4294967296")), DirCreate(Root . "\sub")
		FileAppend("x", Name("4294967295") . "\transport.json")
		Counts := _SR_CaptureSweepStale(Root, 1)
		AssertEqual("1 0", Counts["removed"] . " " . Counts["kept"])
		AssertEqual("", DirExist(Name("4294967295")))
		AssertTrue(DirExist(Name("4294967296")) != "", "a folder this driver could not have made stays")
	} finally
		DirDelete(Root, true)
}
_SRTS_Test("only a former driver's folders are removed", _SRTS_Sweep)





; ===================================
; ===================================
; ======= 4/ The Direct Tasks =======
; ===================================
; ===================================

; A direct task that ended, with the handles it still holds.
_SRTS_Direct(World) {
	Results := []
	Handle := ShellRunner_Spawn("C:\tools\worker.exe", ["x"], (Code, *) => Results.Push(Code))
	AssertEqual(true, Handle.start())
	for Id, State in _SR_ActiveTasks
		return {State: State, Id: Id, Handle: Handle, Results: Results}
}

_SRTS_ReleasedOnce(World) {
	Task := _SRTS_Direct(World)
	World.Exited := true
	Claim := _SR_LegacyObserveCompletion(Task.Id, Task.State)
	Closed := [], Again := []
	Close(Native) {
		Closed.Push(Native)
		Again.Push(_SR_LegacyReleaseProcess(Claim, Close))
		return 1
	}
	Armed := 0
	Released := _SR_LegacyReleaseProcess(Claim, Close, () => Armed += 1)
	for Answer in Again
		AssertEqual(false, Answer, "a closing under way is not doubled")
	Seen := Map()
	for Native in Closed
		AssertEqual(false, Seen.Has(Native), "each handle is closed once"), Seen[Native] := true
	AssertTrue(Closed.Length > 0)
	AssertEqual(Released ? 0 : 1, Armed, "a later try is asked for only when something is left")
	_SR_LegacyFinishCompletion(Claim, 0)
	_SR_Poll()
	AssertEqual(0, World.Held())
}
_SRTS_Test("a direct task closes each handle once", _SRTS_ReleasedOnce)

_SRTS_Drain(World) {
	Claim(Fields*) {
		Made := Map("TaskId", 5, "TeardownRequested", false, "CompletionBusy", false, "ReleaseRequested", false, "Finished", false,
			"CapturePending", false, "ProcessExited", true, "TmpFile", "", "CaptureDir", "")
		Made.Set(Fields*)
		return Made
	}
	Drained(Fields*) {
		global _SR_LegacyReleaseOwners
		Released := []
		Owner := Claim(Fields*)
		_SR_LegacyReleaseOwners.Clear()
		_SR_LegacyReleaseOwners[ObjPtr(Owner)] := Owner
		Answer := UpdaterDoubles_With([[_SR_LegacyReleaseProcess, (*) => (Released.Push(1), false)],
			[_SR_LegacyCleanupCaptureDirectory, (*) => (Released.Push(2), false)]], _SR_LegacyDrainReleases)
		_SR_LegacyReleaseOwners.Clear()
		Text := Answer
		for Each in Released
			Text .= " " . Each
		return Text
	}
	AssertEqual("1", Drained(), "a task that keeps nothing holds nobody up")
	AssertEqual("1", Drained("CompletionBusy", true), "a result being given is not a debt")
	AssertEqual("0", Drained("CompletionBusy", true, "ReleaseRequested", true), "unless its handles are to be closed")
	AssertEqual("0 2", Drained("Finished", true, "CapturePending", true))
	AssertEqual("1", Drained("Finished", true), "without a folder nothing is removed")
	AssertEqual("1", Drained("CapturePending", true), "the folder of a task that runs stays")
	AssertEqual("0 1", Drained("ReleaseRequested", true))
}
_SRTS_Test("what is left of the direct tasks is tried again", _SRTS_Drain)

_SRTS_DirectLook(World) {
	Task := _SRTS_Direct(World)
	Calls := NativeRecord_Of(Map("Kernel32\WaitForSingleObject", 258), () => _SR_LegacyObserveCompletion(Task.Id, Task.State))
	AssertEqual("WaitForSingleObject Ptr " . ScriptedProcesses.PROCESS . " UInt 0 UInt", Calls[1], "a look never waits")
	AssertEqual(0, Calls.Result)
	World.Exited := true
	_SR_Poll()
	AssertEqual(1, Task.Results.Length)
}
_SRTS_Test("a look at a direct task never waits", _SRTS_DirectLook)
