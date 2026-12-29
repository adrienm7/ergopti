; tests/unit/diagnostics/adapters/crash_report/test_crash_worker_registry.ahk

; ==============================================================================
; MODULE: Crash Worker Registry Tests
; DESCRIPTION:
; The registry of worker owners under change: every access is uninterruptible, and
; an owner that was replaced, retired, superseded or canceled while a native call
; ran is neither published, re-armed nor closed by the thread that lost it.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\support\platform_child.ahk

; A registry that records whether each access ran in a critical section.
class _CWRG_Registry extends Map {
	Loose := 0
	Note() {
		if !A_IsCritical
			this.Loose += 1
	}
	Has(Key) {
		this.Note()
		return super.Has(Key)
	}
	Delete(Key) {
		this.Note()
		return super.Delete(Key)
	}
	__Item[Key] {
		get {
			this.Note()
			return super[Key]
		}
		set {
			this.Note()
			super[Key] := Value
		}
	}
	Count {
		get {
			this.Note()
			return super.Count
		}
	}
	__Enum(Number) {
		this.Note()
		return super.__Enum(Number)
	}
}

; Runs Body(Registry) with a private registry, uninterruptible sections counted.
_CWRG_With(Body) {
	global _CrashReportWorkerOwners
	Saved := _CrashReportWorkerOwners, PreviousCritical := Critical("Off")
	_CrashReportWorkerOwners := _CWRG_Registry()
	try Body.Call(_CrashReportWorkerOwners)
	finally {
		_CrashReportWorkerOwners := Saved
		Critical(PreviousCritical)
	}
}
_CWRG_Isolated(Body) {
	_LEX_Isolated(_CWRG_With.Bind(Body))
}

; A registered primary owner whose task refuses to end; Changes replace entries.
_CWRG_Owner(Registry, Calls, Changes := Map()) {
	Task := { requestTerminate: (Self) => (Calls.Push("stop"), true), start: (Self) => (Calls.Push("start"), true),
		terminate: (Self) => (Calls.Push("terminate"), true) }
	Owner := Map("id", 41, "attempt", 1, "phase", "primary", "task", Task, "deadline_callback", () => 0,
		"deadline_expired", false, "primary_budget_ms", 5000, "mapping", 0, "spawn_fn", (*) => Task)
	for Key, Value in Changes
		Owner[Key] := Value
	Critical("On")
	Registry[41] := Owner
	Critical("Off")
	return Owner
}





; ===========================================
; ===========================================
; ======= 1/ Uninterruptible Sections =======
; ===========================================
; ===========================================

_CWRG_Critical(Registry) {
	Tasks := []
	Spawn := (Exe, Args, Done) => (Tasks.Push(_CWRU_Task(Done)), Tasks[Tasks.Length])
	Owner := CrashReportWorker_Start("{}", (*) => 0, Spawn, A_ScriptFullPath)
	_CrashReportWorkerDeadlineTick(Owner, 1, (*) => 0)
	Tasks[1].Done.Call(3, "", "")
	AssertEqual("fallback", Owner["phase"], "the minimal writer took over")
	Tasks[2].Done.Call(0, "", "")
	Refusing := (Exe, Args, Done) => _CWRU_Task(Done, (*) => false)
	AssertEqual(0, CrashReportWorker_Start("{}", (*) => 0, Refusing, A_ScriptFullPath))
	CrashReportWorker_Start("{}", (*) => 0, Spawn, A_ScriptFullPath)
	AssertTrue(CrashReportWorker_StopAll())
	AssertFalse(A_IsCritical, "the caller stays interruptible")
	AssertEqual(0, Registry.Loose, "every access of the registry is in a critical section")
}
Test("crash worker: no access to the registry can be interrupted (crash-worker-critical)",
	_CWRG_Isolated.Bind(_CWRG_Critical))

_CWRG_DrainInterruptible() {
	Seen := []
	Native := { CloseHandle: (*) => (Seen.Push(A_IsCritical), true) }
	PreviousCritical := Critical("Off")
	try {
		_CrashReportWorkerCloseMapping(_CRWT_TestMapping(0), { CloseHandle: (*) => false })
		AssertTrue(_CrashReportWorkerDrainMappingDebt(Native))
	} finally Critical(PreviousCritical)
	AssertEqual(1, Seen.Length)
	AssertEqual(0, Seen[1], "the native cleanup can be interrupted")
}
Test("crash mapping: a debt is paid with the keyboard still served (crash-mapping-interruptible)",
	_CRWT_WithMappingDebtIsolated.Bind(_CWRG_DrainInterruptible))





; ===============================
; ===============================
; ======= 2/ The Deadline =======
; ===============================
; ===============================

_CWRG_DeadlineGuards(Registry) {
	global _CrashReportWorkerOwners
	Tick(Changes, Change := 0) {
		Calls := []
		Owner := _CWRG_Owner(Registry, Calls, Changes)
		if Change
			Change.Call(Owner)
		_CrashReportWorkerDeadlineTick(Owner, 1, (Callback, *) => Calls.Push(IsObject(Callback) ? "arm" : "arm nothing"))
		return _CWL_Join(Calls)
	}
	AssertEqual("stop|arm|", Tick(Map()), "a live primary without optional entries is stopped, then looked at again")
	for Label, Changes in Map("attempt", Map("attempt", 2), "phase", Map("phase", "fallback"),
			"cancel", Map("cancel_requested", true), "busy", Map("deadline_busy", true),
			"disarmed", Map("deadline_callback", 0))
		AssertEqual("", Tick(Changes), Label)
	Unregister := (Owner) => (Critical("On"), Registry.Delete(41), Critical("Off"))
	Replace := (Owner) => (Critical("On"), Registry[41] := Owner.Clone(), Critical("Off"))
	AssertEqual("", Tick(Map(), Unregister), "an owner already retired")
	AssertEqual("", Tick(Map(), Replace), "an owner already replaced")
	AssertEqual("arm|", Tick(Map("task", 0)), "nothing to stop yet")
}
Test("crash worker: a deadline acts only for the primary it was armed for (crash-worker-deadline-guards)",
	_CWRG_Isolated.Bind(_CWRG_DeadlineGuards))

; The owner changes while its task is asked to stop.
_CWRG_DeadlineLost(Registry) {
	Lost(Change) {
		Calls := [], Owner := 0
		Task := { requestTerminate: (*) => (Calls.Push("busy" . Owner["deadline_busy"]), Change.Call(Owner), true) }
		Owner := _CWRG_Owner(Registry, Calls, Map("task", Task))
		_CrashReportWorkerDeadlineTick(Owner, 1, (Callback, *) => Calls.Push("arm"))
		return _CWL_Join(Calls)
	}
	Critically(Fn, Owner) {
		Critical("On"), Fn.Call(Owner), Critical("Off")
	}
	AssertEqual("busy1|arm|", Lost((Owner) => 0))
	for Label, Change in Map("retired", Critically.Bind((Owner) => Registry.Delete(41)),
			"replaced", Critically.Bind((Owner) => Registry[41] := Owner.Clone()),
			"superseded", (Owner) => Owner["attempt"] := 2, "fallback", (Owner) => Owner["phase"] := "fallback",
			"canceled", (Owner) => Owner["cancel_requested"] := true)
		AssertEqual("busy1|", Lost(Change), Label)
}
Test("crash worker: a primary lost while it is stopped is not looked at again (crash-worker-deadline-lost)",
	_CWRG_Isolated.Bind(_CWRG_DeadlineLost))

_CWRG_Disarm(Registry) {
	Fired := []
	Callback := () => Fired.Push(1)
	SetTimer(Callback, -40)
	Owner := _CWRG_Owner(Registry, [], Map("deadline_callback", Callback))
	AssertTrue(_CrashReportWorkerClaim(41, Owner) == Owner)
	AssertEqual(0, Owner["deadline_callback"], "a claimed owner has no deadline")
	Sleep(100) ; host-bound: a delivery that must not happen can only be observed over a window
	AssertEqual(0, Fired.Length, "its timer is canceled")
	_CrashReportWorkerDisarmDeadline(Owner)
	AssertFalse(InStr(_ENR_Logged(), "deadline cancellation failed"), "nothing armed, nothing to cancel")
	Claimed := _CrashReportWorkerClaim(41)
	AssertTrue(Claimed is Integer && Claimed = 0, "an owner is claimed once")
}
Test("crash worker: a claimed owner's deadline never fires (crash-worker-claim)", _CWRG_Isolated.Bind(_CWRG_Disarm))





; =============================
; =============================
; ======= 3/ An Attempt =======
; =============================
; =============================

_CWRG_AttemptLost(Registry) {
	Attempt(Change, Method := "start") {
		Calls := [], Owner := 0
		Task := { terminate: (*) => (Calls.Push("terminate"), true), start: (*) => true }
		Task.DefineProp(Method, { Call: (*) => (Critical("On"), Change.Call(Owner), Critical("Off"), true) })
		Owner := _CWRG_Owner(Registry, Calls, Map("task", 0, "deadline_callback", 0, "spawn_fn", (*) => Task))
		Result := _CrashReportWorkerStartAttempt(Owner, "primary", [])
		Armed := IsObject(Owner["deadline_callback"])
		_CrashReportWorkerDisarmDeadline(Owner)
		return Type(Result) . Result . " armed" . Armed
	}
	AssertEqual("Integer1 armed1", Attempt((Owner) => 0), "an owner without optional entries starts")
	for Label, Change in Map("retired", (Owner) => Registry.Delete(41),
			"replaced", (Owner) => Registry[41] := Owner.Clone(), "superseded", (Owner) => Owner["attempt"] := 9,
			"canceled", (Owner) => Owner["cancel_requested"] := true)
		AssertEqual("Integer0 armed0", Attempt(Change), Label)
}
Test("crash worker: an attempt lost while it starts arms no deadline (crash-worker-attempt-lost)",
	_CWRG_Isolated.Bind(_CWRG_AttemptLost))

_CWRG_AttemptRefused(Registry) {
	Spawned := []
	Spawn := Map("spawn_fn", (*) => Spawned.Push(1), "task", 0)
	Owner := _CWRG_Owner(Registry, [], Spawn)
	Start() {
		Result := _CrashReportWorkerStartAttempt(Owner, "primary", [])
		return Type(Result) . Result
	}
	Critical("On"), Registry[41] := Owner.Clone(), Critical("Off")
	AssertEqual("Integer0", Start(), "a replaced owner starts nothing")
	Critical("On"), Registry.Delete(41), Critical("Off")
	AssertEqual("Integer0", Start(), "a retired owner starts nothing")
	AssertEqual(0, Spawned.Length)
	AssertEqual(1, Owner["attempt"])
	Owner := _CWRG_Owner(Registry, [], Map("task", 0, "spawn_fn", (*) => 0))
	AssertEqual("Integer0", Start())
	AssertFalse(InStr(_ENR_Logged(), "start threw"), "a spawn that gave no task has nothing to start")
	AssertEqual(false, _CrashReportWorkerCancelPendingTask(Owner))
	AssertFalse(Owner.Has("cancel_requested"), "an owner without a task is not canceled")
	AssertEqual(false, _CrashReportWorkerCancelOwner(Owner))
	AssertFalse(InStr(_ENR_Logged(), "termination threw"), "nor is anything stopped")
}
Test("crash worker: an attempt that has no task ends quietly (crash-worker-attempt-refused)",
	_CWRG_Isolated.Bind(_CWRG_AttemptRefused))

; The task neither starts nor dies: nothing may be started beside it.
_CWRG_Undead(Registry) {
	Tasks := []
	Spawn := (Exe, Args, Done) => (Tasks.Push(_CWRU_Task(Done, _CWRU_Throw.Bind("start broke"),
		_CWRU_Throw.Bind("stop broke"))), Tasks[Tasks.Length])
	AssertEqual(0, CrashReportWorker_Start("{}", (*) => 0, Spawn, A_ScriptFullPath))
	AssertEqual(1, Tasks.Length, "no second worker runs beside one that may still live")
	Logged := _ENR_Logged()
	AssertContains(Logged, "Crash-report worker start threw: start broke.")
	AssertFalse(InStr(Logged, "worker launch failed"), "the refusal is no other failure")
	AssertFalse(CrashReportWorker_StopAll(), "it stays retained")
	Tasks[1].Released := true
	AssertTrue(CrashReportWorker_StopAll())
}
Test("crash worker: a worker that cannot be stopped is not joined by another (crash-worker-undead)",
	_CWRG_Isolated.Bind(_CWRG_Undead))





; ===========================
; ===========================
; ======= 4/ Outcomes =======
; ===========================
; ===========================

; Another thread claimed the owner first: its mapping is that thread's to close.
_CWRG_ClaimedElsewhere(Registry) {
	Run(Step) {
		Owner := _CWRG_Owner(Registry, [], Map("cancel_requested", true))
		return _LXO_With(_CrashReportWorkerClaim, (*) => 0, Step.Bind(Owner))
	}
	Run((Owner) => _CrashReportWorkerDone(41, 1, 0, "", ""))
	AssertEqual(true, Run(_CrashReportWorkerCancelOwner))
	Task := { terminate: (*) => true }
	Owner := _CWRG_Owner(Registry, [], Map("task", 0, "cancel_requested", true, "spawn_fn", (*) => Task))
	AssertEqual(false, _LXO_With(_CrashReportWorkerClaim, (*) => 0,
		_CrashReportWorkerStartAttempt.Bind(Owner, "primary", [])))
	AssertEqual("", _ENR_Logged(), "and nothing failed")
}
Test("crash worker: an owner claimed elsewhere is left to its claimer (crash-worker-claimed-elsewhere)",
	_CWRG_Isolated.Bind(_CWRG_ClaimedElsewhere))

_CWRG_Closed(Registry) {
	Owners := []
	Spawn(*) {
		Critical("On")
		for _, Owner in Registry
			Owners.Push(Owner)
		Critical("Off")
		return 0
	}
	AssertEqual(0, CrashReportWorker_Start("{}", (*) => 0, Spawn, A_ScriptFullPath))
	AssertTrue(Owners[1]["mapping"]["closed"], "a launch that failed releases its snapshot")
}
Test("crash worker: a failed launch releases its snapshot (crash-worker-failed-closed)",
	_CWRG_Isolated.Bind(_CWRG_Closed))

_CWRG_Finish(Registry) {
	Results := []
	Owner := _CWRG_Owner(Registry, [], Map("on_done", (Args*) => Results.Push(Args)))
	_CrashReportWorkerDone(41, 1, 0, "out", "err")
	AssertEqual(1, Results.Length, "an owner without a cancellation entry is not canceled")
	Owner := _CWRG_Owner(Registry, [], Map("on_done", (*) => 0))
	AssertEqual(true, _CrashReportWorkerFinish(Owner, 0, "", ""))
	AssertEqual(false, _CrashReportWorkerFinish(Owner, 0, "", ""))
	Refused := _CWRG_Owner(Registry, [], Map("task", { terminate: (*) => false }))
	AssertFalse(_CrashReportWorkerCancelOwner(Refused))
	AssertEqual(0, Refused["deadline_callback"], "a canceled owner has no deadline, even when its worker stays")
}
Test("crash worker: each end says whether it was the one (crash-worker-finish)", _CWRG_Isolated.Bind(_CWRG_Finish))

_CWRG_StopAnswers(Registry) {
	_CWRG_Owner(Registry, [])
	Gone := (Self, Owner) => (Critical("On"), Registry.Delete(41), Critical("Off"), false)
	AssertEqual(false, _LXO_With(_CrashReportWorkerCancelOwner, Gone, CrashReportWorker_StopAll),
		"a refused stop is a refusal, whatever is left")
	AssertEqual(false, _LXO_With(_CrashReportWorkerDrainMappingDebt, (*) => false, CrashReportWorker_StopAll),
		"a snapshot still mapped is a refusal")
	AssertEqual(true, CrashReportWorker_StopAll())
}
Test("crash worker: a shutdown is clean only when everything is (crash-worker-stop-answers)",
	_CWRG_Isolated.Bind(_CWRG_StopAnswers))

_CWRG_Requests(Registry) {
	Log := _CWL_Log()
	First := CrashReportWorker_Start("{}", (*) => 0, _CWL_Spawn.Bind(Log), , Map("primary_budget_ms", 1))
	AssertTrue(First is Map, "one millisecond is a budget")
	AssertTrue(RegExMatch(_CWL_Join(Log.Args[1]), "\\\w+_crash_worker\.ps1\|-MappingName\|") > 0,
		"the shipped worker: " . _CWL_Join(Log.Args[1]))
	AssertEqual(1, First["attempt"])
	Second := CrashReportWorker_Start("{}", (*) => 0, _CWL_Spawn.Bind(Log), A_ScriptFullPath)
	AssertEqual(First["id"] + 1, Second["id"])
	AssertTrue(CrashReportWorker_StopAll())
}
Test("crash worker: the first request of a process is number one (crash-worker-first)",
	() => PlatformChildExpect("crash_worker.ahk", "first", "request 1"))
Test("crash worker: each request gets the next number and the shipped worker (crash-worker-requests)",
	_CWRG_Isolated.Bind(_CWRG_Requests))
