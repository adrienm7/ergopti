; tests/unit/diagnostics/adapters/crash_report/test_crash_worker_ownership_edges.ahk

; ==============================================================================
; MODULE: Crash Worker Ownership Edge Tests
; DESCRIPTION:
; What the worker owner keeps to itself: its bookkeeping runs uninterruptible,
; one failure is logged once however often the deadline fires, a retired primary
; leaves no armed deadline, a canceled report never calls back, and a failed
; unmap names the native call.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 1/ Fakes =======
; ========================
; ========================

; A Map that records whether each read ran in a critical section.
class _CWOE_Probe extends Map {
	Seen := []
	Get(Key, Args*) {
		this.Seen.Push(A_IsCritical ? true : false)
		return super.Get(Key, Args*)
	}
}

; Records every spawn: its arguments and its task. Before(Index) runs first.
_CWOE_Spawn(State, Executable, Args, Done) {
	State.Args.Push(Args)
	if State.Before
		State.Before.Call(State.Args.Length)
	Task := _CWRU_Task(Done)
	State.Tasks.Push(Task)
	return Task
}

_CWOE_With(Body, Before := 0) {
	State := { Args: [], Tasks: [], Before: Before, Owner: 0, Results: [] }
	try {
		State.Owner := CrashReportWorker_Start("{}", (Code, *) => State.Results.Push(Code),
			_CWOE_Spawn.Bind(State), A_ScriptFullPath)
		Body.Call(State)
	} finally {
		if State.Owner is Map
			_CrashReportWorkerCancelOwner(State.Owner)
	}
}

_CWOE_Line(Args) {
	Line := ""
	for Item in Args
		Line .= Item . " "
	return Line
}





; ====================================
; ====================================
; ======= 2/ Critical Sections =======
; ====================================
; ====================================

_CWOE_QueueBody() {
	PreviousCritical := Critical("Off")
	try {
		Mapping := _CWOE_Probe("view", 0, "handle", 0)
		AssertTrue(_CrashReportWorkerQueueMappingDebt(Mapping))
		AssertEqual(true, Mapping.Seen[1], "the queued mark is read and set with no interruption")
		AssertFalse(A_IsCritical, "the caller's thread is interruptible again")
		AssertTrue(_CrashReportWorkerDrainMappingDebt())
	} finally Critical(PreviousCritical)
}
Test("crash mapping: debt is queued inside a critical section (crash-mapping-queue-critical)",
	_CRWT_WithMappingDebtIsolated.Bind(_CWOE_QueueBody))

_CWOE_DisarmCritical() {
	PreviousCritical := Critical("Off")
	try {
		Owner := _CWOE_Probe("id", 1, "deadline_callback", 0)
		_CrashReportWorkerDisarmDeadline(Owner)
		AssertEqual(true, Owner.Seen[1], "the armed deadline is taken with no interruption")
	} finally Critical(PreviousCritical)
}
Test("crash worker: the deadline is taken inside a critical section (crash-worker-disarm-critical)",
	_CWOE_DisarmCritical)





; ===========================
; ===========================
; ======= 3/ Deadline =======
; ===========================
; ===========================

; Ticks twice with a line in between, so the logger cannot fold two equal lines.
_CWOE_TickTwice(State, TimerFn) {
	loop 2 {
		_CrashReportWorkerDeadlineTick(State.Owner, 1, TimerFn)
		LoggerError("CrashWorkerTest", "Separator {1}.", A_Index)
	}
}

_CWOE_ExpiredOnce(State) {
	State.Tasks[1].StopFn := (*) => false
	State.Tasks[1].Released := false
	try _CWOE_TickTwice(State, _CWRU_Throw.Bind("arm broke"))
	finally State.Tasks[1].Released := true
	Logged := _ENR_Logged()
	AssertEqual(1, _ENR_Count(Logged, "primary exceeded"), "the expiry is announced once")
	AssertEqual(1, _ENR_Count(Logged, "deadline cleanup failed: "), "the refused stop is told once")
	AssertEqual(1, _ENR_Count(Logged, "deadline retry was not armed: arm broke."), "the refused timer is told once")
}
Test("crash worker: repeated deadline ticks tell each failure once (crash-worker-tick-once)",
	_LEX_Isolated.Bind(_CWOE_With.Bind(_CWOE_ExpiredOnce)))





; ====================================
; ====================================
; ======= 4/ Retired Primaries =======
; ====================================
; ====================================

_CWOE_Fallback(State) {
	State.Tasks[1].Done.Call(1, "", "")
	AssertEqual(2, State.Tasks.Length, "a failed primary starts the minimal writer")
	AssertFalse(IsObject(State.Owner["deadline_callback"]), "the primary's deadline is disarmed")
	AssertFalse(InStr(_CWOE_Line(State.Args[2]), "-DeadlineExpired"),
		"a primary that failed on its own did not expire")
	AssertEqual(0, State.Results.Length)
}
Test("crash worker: a failed primary leaves no deadline behind (crash-worker-primary-failed)",
	_LEX_Isolated.Bind(_CWOE_With.Bind(_CWOE_Fallback)))

_CWOE_CancelSecond(Index) {
	global _CrashReportWorkerOwners
	if Index = 2
		for _, Owner in _CrashReportWorkerOwners
			_CrashReportWorkerCancelOwner(Owner)
}

_CWOE_CancelledBody(State) {
	State.Tasks[1].Done.Call(1, "", "")
	AssertEqual(2, State.Tasks.Length)
	AssertEqual(0, State.Results.Length, "a report canceled while its writer spawned never calls back")
	AssertTrue(State.Owner["mapping"]["closed"])
}
Test("crash worker: a cancellation during the fallback spawn is silent (crash-worker-cancel-spawn)",
	_LEX_Isolated.Bind(_CWOE_With.Bind(_CWOE_CancelledBody, _CWOE_CancelSecond)))





; ================================
; ================================
; ======= 5/ Native Errors =======
; ================================
; ================================

_CWOE_UnmapOnceRefused() {
	Original := _CrashReportMappingNative.GetOwnPropDesc("UnmapView")
	State := { Calls: 0 }
	Refuse := (Self, View) => (++State.Calls = 1) ? false : Original.Call.Call(Self, View)
	_CrashReportMappingNative.DefineProp("UnmapView", { Call: Refuse })
	Caught := 0
	try {
		try _CrashReportWorkerCreateMapping("{}", 991)
		catch as Err
			Caught := Err
	} finally _CrashReportMappingNative.DefineProp("UnmapView", Original)
	AssertTrue(Caught is OSError, "a view that cannot be unmapped refuses the mapping")
	AssertEqual("UnmapViewOfFile", Caught.What, "the error names the native call")
	AssertEqual(2, State.Calls, "the partial mapping is still released")
}
Test("crash mapping: a refused unmap names the call and releases the view (crash-mapping-unmap)",
	_CRWT_WithMappingDebtIsolated.Bind(_CWOE_UnmapOnceRefused))
