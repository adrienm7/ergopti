; tests/unit/diagnostics/adapters/crash_report/test_crash_worker_refusals.ahk

; ==============================================================================
; MODULE: Crash Worker Refusal Tests
; DESCRIPTION:
; The whole message of each refusal of the worker owner, the shipped limits and
; the lines a failed launch leaves in the log.
; ==============================================================================

#Requires AutoHotkey v2.0

_CWRF_Refused(Kind, Message, Fn) {
	try Fn.Call()
	catch as Err {
		AssertEqual(Kind, Type(Err), Message)
		AssertEqual(Message, Err.Message)
		return
	}
	throw Error("not refused: " . Message)
}

_CWRF_Limits() {
	AssertEqual(1048576, CRASH_REPORT_WORKER_MAX_PAYLOAD_BYTES)
	AssertEqual(65536, CRASH_REPORT_WORKER_MAX_OUTPUT_BYTES)
	AssertEqual(5000, CRASH_REPORT_WORKER_PRIMARY_BUDGET_MS)
	AssertEqual(100, CRASH_REPORT_WORKER_DEADLINE_RETRY_MS)
	AssertEqual(4, CRASH_REPORT_WORKER_PAGE_READWRITE, "PAGE_READWRITE of the Windows headers")
	AssertEqual(2, CRASH_REPORT_WORKER_FILE_MAP_WRITE, "FILE_MAP_WRITE of the Windows headers")
}
Test("crash worker: the shipped limits (crash-worker-limits)", _CWRF_Limits)

_CWRF_Requests() {
	Spawn := (*) => 0
	Done := (*) => 0
	_CWRF_Refused("TypeError", "CrashReportWorker_Start requires a callback", () => CrashReportWorker_Start("{}", 0))
	_CWRF_Refused("TypeError", "CrashReportWorker_Start requires a spawn function",
		() => CrashReportWorker_Start("{}", Done, 0))
	_CWRF_Refused("TypeError", "CrashReportWorker_Start requires a worker path",
		() => CrashReportWorker_Start("{}", Done, Spawn, 5))
	for Budget in [0, -1, 5001, "10", 1.0]
		_CWRF_Refused("ValueError",
			"Crash worker primary budget must be a positive integer within the production ceiling",
			CrashReportWorker_Start.Bind("{}", Done, Spawn, "x", Map("primary_budget_ms", Budget)))
	_CWRF_Refused("TypeError", "Crash-report worker payload must be a String",
		() => CrashReportWorker_Start(5, Done, Spawn, "x"))
	_CWRF_Refused("ValueError", "Crash-report worker payload exceeds its bounded mapping",
		() => CrashReportWorker_Start("", Done, Spawn, "x"))
}
Test("crash worker: a malformed request is named (crash-worker-refusals)", _CWRF_Requests)

; One native call refuses once; the mapping is refused by its name.
_CWRF_MapRefused() {
	Original := _CrashReportMappingNative.GetOwnPropDesc("MapView")
	Asked := []
	_CrashReportMappingNative.DefineProp("MapView", { Call: (Self, Args*) => (Asked.Push(Args), 0) })
	try {
		_CrashReportWorkerCreateMapping("{}", 992)
		throw Error("the mapping was accepted")
	} catch OSError as Err {
		AssertEqual("MapViewOfFile", Err.What)
	} finally _CrashReportMappingNative.DefineProp("MapView", Original)
	AssertEqual(CRASH_REPORT_WORKER_FILE_MAP_WRITE, Asked[1][2])
	AssertEqual(6, Asked[1][3], "two bytes and their four byte length")
	AssertEqual(0, _CrashReportWorkerMappingCleanupDebt.Length, "its handle was closed")
}
Test("crash mapping: a refused view names the call (crash-mapping-view)",
	_CRWT_WithMappingDebtIsolated.Bind(_CWRF_MapRefused))

_CWRF_Pending() {
	Native := { UnmapView: (*) => false, CloseHandle: (*) => false }
	Mapping := _CRWT_TestMapping(0)
	AssertFalse(_CrashReportWorkerCloseMapping(Mapping, Native))
	AssertFalse(_CrashReportWorkerQueueMappingDebt(Mapping), "a debt is queued once")
	AssertEqual(1, _CrashReportWorkerMappingCleanupDebt.Length)
	Broken := { CloseHandle: _CWRU_Throw.Bind("close broke") }
	AssertFalse(_CrashReportWorkerMappingRelease(Mapping, Broken), "a call that raises released nothing")
	AssertFalse(_CrashReportWorkerDrainMappingDebt(Native))
	AssertEqual(true, _CrashReportWorkerDrainMappingDebt({ CloseHandle: (*) => true }))
	AssertEqual(true, Mapping["closed"])
	AssertEqual(false, Mapping["cleanup_queued"])
	AssertEqual(0, Mapping["handle"])
}
Test("crash mapping: a debt is queued once and kept until it is paid (crash-mapping-debt)",
	_CRWT_WithMappingDebtIsolated.Bind(_CWRF_Pending))

; Both launches answer with Behave; what the log says of it.
_CWRF_LaunchBody(SpawnFn, Lines) {
	AssertEqual(0, CrashReportWorker_Start("{}", (*) => 0, SpawnFn, A_ScriptFullPath))
	for Line in Lines
		AssertContains(_ENR_Logged(), "[CrashReporter] " . Line)
	AssertEqual(0, _CrashReportWorkerOwners.Count)
}
Test("crash worker: a launch that raises is logged (crash-worker-launch-raise)",
	_LEX_Isolated.Bind(_CWRF_LaunchBody.Bind(_CWRU_Throw.Bind("spawn broke"),
		["Crash-report worker launch failed: spawn broke."])))
Test("crash worker: a launch refused twice is logged (crash-worker-launch-none)",
	_LEX_Isolated.Bind(_CWRF_LaunchBody.Bind((*) => 0,
		["Primary crash-report worker could not start; trying the isolated minimal writer."])))
Test("crash worker: a start that raises is logged (crash-worker-start-raise)",
	_LEX_Isolated.Bind(_CWRF_LaunchBody.Bind((Exe, Args, Done) => _CWRU_Task(Done, _CWRU_Throw.Bind("start broke")),
		["Crash-report worker start threw: start broke."])))

_CWRF_FallbackRaises(State) {
	State.Owner["spawn_fn"] := _CWRU_Throw.Bind("second broke")
	Results := []
	State.Owner["on_done"] := (Args*) => Results.Push(Args)
	State.Tasks[1].Done.Call(9, "out", "err")
	Logged := _ENR_Logged()
	AssertContains(Logged, "Primary crash-report worker failed after launch (exit=9); trying the isolated minimal writer.")
	AssertContains(Logged, "Crash-report fallback launch threw: second broke.")
	AssertEqual(1, Results.Length, "the primary's own result is delivered")
	AssertEqual(9, Results[1][1])
	AssertEqual("err", Results[1][3])
}
Test("crash worker: a minimal writer that cannot start leaves the primary's result (crash-worker-fallback-raise)",
	_LEX_Isolated.Bind(_CWOE_With.Bind(_CWRF_FallbackRaises)))

_CWRF_StopRaises(State) {
	State.Tasks[1].StopFn := _CWRU_Throw.Bind("stop broke")
	AssertFalse(_CrashReportWorkerCancelOwner(State.Owner))
	State.Tasks[1].Released := true
	AssertContains(_ENR_Logged(), "Crash-report worker termination threw: stop broke.")
}
Test("crash worker: a stop that raises is logged (crash-worker-stop-raise)",
	_LEX_Isolated.Bind(_CWOE_With.Bind(_CWRF_StopRaises)))

_CWRF_ExpiredBody(State) {
	State.Tasks[1].StopFn := (*) => false, State.Tasks[1].Released := false
	Armed := []
	try _CrashReportWorkerDeadlineTick(State.Owner, 1, (Callback, Delay) => Armed.Push(Delay))
	finally State.Tasks[1].Released := true
	AssertEqual(-100, Armed[1], "the deadline is looked at again, once")
	Logged := _ENR_Logged()
	AssertContains(Logged, "Crash worker " . State.Owner["id"]
		. " primary exceeded 5000 ms; requesting confirmed exit before the minimal writer.")
	AssertContains(Logged, "Crash worker " . State.Owner["id"]
		. " deadline cleanup failed: Primary crash worker termination remains unconfirmed.")
	AssertEqual(true, State.Owner["deadline_expired"])
	AssertEqual(false, State.Owner["deadline_busy"])
	AssertEqual(false, State.Owner["deadline_arm_failed"])
}
Test("crash worker: an expired primary is told by its number and budget (crash-worker-expired)",
	_LEX_Isolated.Bind(_CWOE_With.Bind(_CWRF_ExpiredBody)))

_CWRF_SpawnBody() {
	Given := []
	AssertEqual("task", _LXO_With(ShellRunner_SpawnTreeOwned, (Self, Args*) => (Given := Args, "task"),
		_CrashReportWorkerSpawnOwned.Bind("exe", ["a"], "done")))
	AssertEqual("exe", Given[1])
	AssertEqual("a", Given[2][1])
	AssertEqual("done", Given[3])
	AssertFalse(Given.Has(4) || Given.Has(5))
	AssertEqual(CRASH_REPORT_WORKER_MAX_OUTPUT_BYTES, Given[6])
	AssertEqual(true, Given[7])
}
Test("crash worker: the worker is started with a bounded output (crash-worker-spawn)", _CWRF_SpawnBody)
