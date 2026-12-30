; tests/unit/diagnostics/adapters/crash_report/test_crash_worker_rules.ahk

; ==============================================================================
; MODULE: Crash Worker Rules Tests
; DESCRIPTION:
; The edges of the worker owner: a partial mapping, a nested drain, a timer or
; task that refuses, a failure reported once, and the diagnostics of last resort.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 1/ Fakes =======
; ========================
; ========================

; A task whose start or termination runs the case's own script.
class _CWRU_Task {
	__New(Done, StartFn := 0, StopFn := 0) {
		this.Done := Done, this.StartFn := StartFn, this.StopFn := StopFn, this.Released := false
	}
	start() {
		return this.StartFn ? this.StartFn.Call(this) : true
	}
	terminate() {
		return (this.StopFn && !this.Released) ? this.StopFn.Call(this) : true
	}
	requestTerminate() {
		return this.terminate()
	}
}

_CWRU_Throw(Message, *) {
	throw Error(Message)
}

; Records the spawned tasks; the first one gets the case's behaviour.
_CWRU_Spawn(State, Executable, Args, Done) {
	First := State.Tasks.Length = 0
	if First && State.OnSpawn
		State.OnSpawn.Call()
	Task := _CWRU_Task(Done, First ? State.StartFn : 0, First ? State.StopFn : 0)
	State.Tasks.Push(Task)
	return Task
}

; Starts a worker with that behaviour and releases whatever the case retained.
_CWRU_With(Body, StartFn := 0, StopFn := 0, OnSpawn := 0) {
	global _CrashReportWorkerOwners
	State := { Tasks: [], StartFn: StartFn, StopFn: StopFn, OnSpawn: OnSpawn, Owner: 0 }
	try {
		State.Owner := CrashReportWorker_Start("{}", (*) => 0, _CWRU_Spawn.Bind(State), A_ScriptFullPath)
		Body.Call(State)
	} finally {
		for Task in State.Tasks
			Task.Released := true
		if State.Owner is Map
			_CrashReportWorkerCancelOwner(State.Owner)
	}
}





; =============================
; =============================
; ======= 2/ Mappings =========
; =============================
; =============================

_CWRU_NoView() {
	AssertEqual(true, _CrashReportWorkerMappingRelease(Map()), "nothing mapped, nothing to unmap")
}
Test("crash worker: a mapping without a view releases cleanly (crash-worker-no-view)", _CWRU_NoView)

class _CWRU_NestedDrain {
	__New() {
		this.Accept := false, this.Nested := "", this.Critical := ""
	}
	UnmapView(View) {
		return true
	}
	CloseHandle(Handle) {
		if this.Accept {
			Before := A_IsCritical
			this.Nested := _CrashReportWorkerDrainMappingDebt(this)
			this.Critical := A_IsCritical = Before
		}
		return this.Accept
	}
}

_CWRU_Nested() {
	Native := _CWRU_NestedDrain()
	PreviousCritical := Critical("Off")
	try {
		AssertFalse(_CrashReportWorkerCloseMapping(_CRWT_TestMapping(0), Native))
		Native.Accept := true
		AssertTrue(_CrashReportWorkerDrainMappingDebt(Native))
		AssertEqual(false, Native.Nested, "a drain inside a drain is refused")
		AssertEqual(true, Native.Critical, "the refused drain leaves the thread as interruptible as before")
	} finally {
		Native.Accept := true
		_CrashReportWorkerDrainMappingDebt(Native)
		Critical(PreviousCritical)
	}
}
Test("crash mapping: a refused nested drain restores interruptibility (crash-mapping-nested-drain)",
	_CRWT_WithMappingDebtIsolated.Bind(_CWRU_Nested))





; =============================
; =============================
; ======= 3/ Deadline =========
; =============================
; =============================

_CWRU_DisarmBody() {
	_CrashReportWorkerDisarmDeadline(Map("id", 7, "deadline_callback", {}))
	AssertContains(_ENR_Logged(), "Crash worker 7 deadline cancellation failed: ")
}
Test("crash worker: a timer that cannot be cancelled is logged with its worker (crash-worker-disarm)",
	_LEX_Isolated.Bind(_CWRU_DisarmBody))

_CWRU_SuspendedBody(State) {
	PreviousSuspend := A_IsSuspended
	try {
		Suspend(true)
		_CrashReportWorkerDeadlineTick(State.Owner, 1, (*) => 0)
		AssertFalse(InStr(_ENR_Logged(), "deadline cleanup failed"), "a suspended tick touches no task")
		AssertFalse(State.Owner.Has("deadline_error"))
	} finally Suspend(PreviousSuspend)
}
Test("crash worker: a suspended deadline only re-arms (crash-worker-suspended-tick)",
	_LEX_Isolated.Bind(_CWRU_With.Bind(_CWRU_SuspendedBody)))

_CWRU_StopRefusedBody(Message, State) {
	loop 2
		_CrashReportWorkerDeadlineTick(State.Owner, 1, (*) => 0)
	Line := "deadline cleanup failed: " . Message . "."
	AssertEqual(1, _ENR_Count(_ENR_Logged(), Line), "one line per distinct failure")
}
for Message in ["mutated", ""]
	Test("crash worker: a refused stop is logged once, message '" . Message . "' (crash-worker-stop-log)",
		_LEX_Isolated.Bind(_CWRU_With.Bind(_CWRU_StopRefusedBody.Bind(Message), , _CWRU_Throw.Bind(Message))))

_CWRU_ArmRefusedBody(Message, State) {
	loop 2
		_CrashReportWorkerDeadlineTick(State.Owner, 1, _CWRU_Throw.Bind(Message))
	AssertEqual(1, _ENR_Count(_ENR_Logged(), "deadline retry was not armed: " . Message . "."),
		"one line per distinct failure")
}
for Message in ["mutated", ""]
	Test("crash worker: a refused re-arm is logged once, message '" . Message . "' (crash-worker-arm-log)",
		_LEX_Isolated.Bind(_CWRU_With.Bind(_CWRU_ArmRefusedBody.Bind(Message))))





; =============================
; =============================
; ======= 4/ Refusals =========
; =============================
; =============================

_CWRU_CancelDuringSpawn() {
	global _CrashReportWorkerOwners
	for _, Owner in _CrashReportWorkerOwners
		_CrashReportWorkerCancelOwner(Owner)
}

_CWRU_UnpublishedBody(State) {
	global _CrashReportWorkerOwners
	AssertEqual(0, State.Owner)
	AssertEqual(2, State.Tasks.Length, "a task that refuses to die does not end the launch early")
	AssertFalse(InStr(_ENR_Logged(), "Crash-report worker launch failed"), "its refusal is not an error")
	AssertEqual(0, _CrashReportWorkerOwners.Count)
}
Test("crash worker: a cancelled spawn whose task throws on stop is absorbed (crash-worker-unpublished)",
	_LEX_Isolated.Bind(_CWRU_With.Bind(_CWRU_UnpublishedBody, , _CWRU_Throw.Bind("stop broke"),
		_CWRU_CancelDuringSpawn)))

; The primary reports its own failure from inside start(), then answers false.
_CWRU_FailedDuringStart(Task) {
	Task.Done.Call(1, "", "")
	return false
}

_CWRU_SupersededBody(State) {
	AssertEqual(2, State.Tasks.Length, "the refused primary must not free its successor's slot")
}
Test("crash worker: a start refused after its successor began leaves it in place (crash-worker-superseded)",
	_LEX_Isolated.Bind(_CWRU_With.Bind(_CWRU_SupersededBody, _CWRU_FailedDuringStart)))





; =================================
; =================================
; ======= 5/ Last Resort ==========
; =================================
; =================================

; Returns what this process sends to OutputDebug while Body runs, through the
; shared DBWIN objects a debug viewer reads.
_CWRU_DebugOutput(Body) {
	Ready := DllCall("CreateEventW", "Ptr", 0, "Int", 0, "Int", 0, "Str", "DBWIN_BUFFER_READY", "Ptr")
	Data := DllCall("CreateEventW", "Ptr", 0, "Int", 0, "Int", 0, "Str", "DBWIN_DATA_READY", "Ptr")
	Section := DllCall("CreateFileMappingW", "Ptr", -1, "Ptr", 0, "UInt", 4, "UInt", 0, "UInt", 4096,
		"Str", "DBWIN_BUFFER", "Ptr")
	View := DllCall("MapViewOfFile", "Ptr", Section, "UInt", 4, "UInt", 0, "UInt", 0, "UPtr", 0, "Ptr")
	try {
		DllCall("SetEvent", "Ptr", Ready)
		Body.Call()
		if DllCall("WaitForSingleObject", "Ptr", Data, "UInt", 0, "UInt") != 0
			return ""
		return StrGet(View + 4, "CP0")
	} finally {
		DllCall("UnmapViewOfFile", "Ptr", View)
		for Handle in [Section, Data, Ready]
			DllCall("CloseHandle", "Ptr", Handle)
	}
}

_CWRU_BrokenLogger() {
	global _LOGGER_ERROR_ENABLED, _LOGGER_VOLUME
	Enabled := _LOGGER_ERROR_ENABLED, Volume := _LOGGER_VOLUME
	try {
		; A dropped line counted into a non-Map makes the central logger throw.
		_LOGGER_ERROR_ENABLED := false, _LOGGER_VOLUME := 0
		Sent := _CWRU_DebugOutput(() => _CrashReportWorkerLogError("worker {1} broke", 7))
	} finally {
		_LOGGER_ERROR_ENABLED := Enabled, _LOGGER_VOLUME := Volume
	}
	AssertEqual("[CrashReporter] worker 7 broke", RTrim(Sent, "`r`n"))
}
Test("crash worker: a broken logger still leaves a debug line (crash-worker-last-resort)", _CWRU_BrokenLogger)
