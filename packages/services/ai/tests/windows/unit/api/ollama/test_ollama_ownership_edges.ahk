; tests/unit/ai/api/ollama/test_ollama_ownership_edges.ahk

; ==============================================================================
; MODULE: Ollama Request Ownership Edges (Windows)
; DESCRIPTION:
; What an auxiliary Ollama request logs when its cleanup fails, what it answers
; when it lost its owner, and the state another thread may never see half
; written. The fixtures are those of test_aux_cleanup_debts.ahk and
; test_ollama_aux_requests.ahk.
;
; ROOT CAUSE ENCODED:
; A process or a private file whose release was half recorded is released twice
; or never: the child then outlives the request that started it.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Atomic Writes =======
; ================================
; ================================

_LOE_AtomicAuxiliaryRetry(World) {
	Levels := []
	Record := Map("resources", _LRL_Resources(World, Map("cancel", (*) => false)), "cancel_work", true, "running", false)
	_LSOE_WatchKeys(Record, "running", Levels)
	_LLM_AuxCleanupDebt[7] := Record
	AssertEqual(false, _LLM_AuxRetryCleanupRecord(7, Record))
	_LSOE_AssertAtomic(Levels, 2, "the turn of a retry")
}
Test("Ollama ownership edges: an auxiliary retry takes and gives its turn in one step", _LRL_With.Bind(_LOE_AtomicAuxiliaryRetry))

_LOE_AtomicFileRetry(World) {
	Levels := []
	Record := Map("kind", "paths", "paths", ["a", "b"], "delete", (Path) => Path == "a", "running", false)
	_LSOE_WatchKeys(Record, "", Levels)
	_LLM_CurlCleanupDebt[7] := Record
	AssertEqual(false, _LLM_CurlRetryCleanupRecord(7, Record))
	_LSOE_AssertAtomic(Levels, 3, "what a retry still owes")
	AssertEqual("b", _LRL_Joined(Record["paths"]))
}
Test("Ollama ownership edges: a file retry records what is left in one step", _LRL_With.Bind(_LOE_AtomicFileRetry))

_LOE_AtomicRelease(World) {
	Releases := [], Turns := []
	Owner := _LCPC_Owner()
	_LSOE_WatchKeys(Owner, "released", Releases), _LSOE_WatchKeys(Owner, "handle", Releases)
	_LSOE_WatchKeys(Owner, "releasing", Turns)
	AssertEqual(true, _LLM_CurlTryReleaseProcess(Owner, , _LCPC_Port(World)))
	_LSOE_AssertAtomic(Releases, 2, "a released process")
	_LSOE_AssertAtomic(Turns, 2, "the turn of a release")
}
Test("Ollama ownership edges: a process is released in one step", _LRL_With.Bind(_LOE_AtomicRelease))

_LOE_AtomicDelivery(World) {
	Turns := [], Deliveries := [], Heard := []
	Owner := LLM_AuxBegin("ping")
	Ticket := Map("callback", (Value) => Heard.Push(Value), "result", "answer", "schedule", 0, "running", false,
		"delivered", false, "first_error", "")
	_LSOE_WatchKeys(Ticket, "running", Turns), _LSOE_WatchKeys(Ticket, "delivered", Deliveries)
	Owner["ping_delivery"] := Ticket
	AssertEqual(true, _LLM_OllamaPingDeliver(Owner, 0, 0, true))
	AssertEqual("answer", _LRL_Joined(Heard))
	_LSOE_AssertAtomic(Turns, 2, "the turn of a delivery")
	_LSOE_AssertAtomic(Deliveries, 1, "a delivered answer")
	AssertEqual(0, World["timers"].Length, "a delivered answer is not retried")
}
Test("Ollama ownership edges: an answer is handed over in one step", _LRL_With.Bind(_LOE_AtomicDelivery))





; ================================
; ================================
; ======= 2/ Failures Told =======
; ================================
; ================================

_LOE_AssertError(World, Phrase, Reason) {
	Line := World["errors"][World["errors"].Length]
	AssertContains(Line[2], Phrase)
	AssertEqual(Reason, Line[3])
}

_LOE_CleanupFailures(World) {
	for Row in [["timer_cancel", "Auxiliary timer cleanup failed"], ["cancel", "Auxiliary work cancellation failed"],
			["finalizer", "Auxiliary resource finalization failed"]] {
		Broken := (*) => _NFS_Throw("broken")
		AssertEqual(false, _LLM_AuxAttemptCleanup(_LRL_Resources(World, Map(Row[1], Broken))))
		AssertEqual(A_Index, World["errors"].Length)
		_LOE_AssertError(World, Row[2], "broken")
	}
	World["timer_error"] := Error("no timer")
	AssertEqual(false, _LLM_AuxAttemptCleanup(Map("timer", (*) => 0)))
	AssertEqual(4, World["errors"].Length)
	_LOE_AssertError(World, "Auxiliary timer cleanup failed", "no timer")
}
Test("Ollama ownership edges: each failed cleanup says which part failed", _LRL_With.Bind(_LOE_CleanupFailures))

_LOE_RetryTimerRefused(World) {
	global _LLM_CurlCleanupRetryTimer
	World["timer_error"] := Error("no timer")
	AssertEqual(false, _LLM_CurlScheduleCleanupRetry())
	AssertEqual(0, _LLM_CurlCleanupRetryTimer, "a refused timer is not waited for")
	_LOE_AssertError(World, "Could not schedule curl cleanup retry", "no timer")
	World["timer_error"] := 0
	AssertEqual(true, _LLM_CurlScheduleCleanupRetry(), "the next retry may arm one")
	AssertTrue(HasMethod(_LLM_CurlCleanupRetryTimer, "Call"))
}
Test("Ollama ownership edges: a refused retry timer leaves room for the next", _LRL_With.Bind(_LOE_RetryTimerRefused))

_LOE_DeletionTimesOut(World) {
	Owner := LLM_AuxBegin("delete")
	World["expired"] := true
	Port := Map("read_terminal", (*) => Map("complete", false, "exit", -1, "status", 0, "body_read", false, "body", ""))
	_LLM_Ollama_DeletePoll(0, "p", "b", "s", "e", "model-a", _LOAR_Receive.Bind(World), 0, Owner, Port)
	AssertEqual("0", _LRL_Joined(World["results"]))
	AssertEqual(1, World["warnings"].Length)
	AssertContains(World["warnings"][1][2], "timed out")
	AssertEqual("model-a", World["warnings"][1][3])
}
Test("Ollama ownership edges: a deletion without an answer names its model", _LOAR_With.Bind(_LOE_DeletionTimesOut))

_LOE_PortSaved(World) {
	global LLM_OLLAMA_PORT, LLM_OLLAMA_BASE_URL
	AssertEqual(true, LLM_Ollama_SetPort("18555"))
	AssertEqual("Integer", Type(LLM_OLLAMA_PORT), "a port typed as text is kept as a number")
	AssertEqual("http://localhost:18555", World["debugs"][1][3], "the new address is logged")
	Seen := 0
	LLM_AuxInvalidate(, (Reason) => Seen := [Reason])
	AssertEqual("", Seen[1], "a transition without a reason gives none")
}
Test("Ollama ownership edges: a new port is a number and is logged", _LRL_With.Bind(_LOE_PortSaved))

; Read at load, before a warmup can change it.
global _LOE_FIRST_RETRY_MS := _LLM_Ollama_WarmupRetryIntervalMs
_LOE_FirstRetry() {
	global _LOE_FIRST_RETRY_MS
	AssertEqual(5000, _LOE_FIRST_RETRY_MS, "the first warmup retry comes after five seconds")
}
Test("Ollama ownership edges: the first warmup retry waits five seconds", _LOE_FirstRetry)





; ==============================
; ==============================
; ======= 3/ Lost Owners =======
; ==============================
; ==============================

_LOE_ReleaseGently(World) {
	; Without being asked to, a release never ends a running process.
	Port := _LCPC_Port(World), Ended := 0
	Port["terminate_process"] := (*) => (Ended += 1, true)
	AssertEqual(true, _LLM_CurlTryReleaseProcess(_LCPC_Owner(), , Port))
	AssertEqual(true, _LLM_CurlReleaseEntryProcess(Map("process_owner", _LCPC_Owner()), , Port))
	AssertEqual(0, Ended)
}
Test("Ollama ownership edges: a release ends a process only when asked", _LRL_With.Bind(_LOE_ReleaseGently))

_LOE_LaunchWithoutPid(World) {
	; A launcher that names no process: what it started is ended, whatever its number.
	for Number in [1, 4242] {
		Owner := _LCPC_Owner(), Owner["pid"] := Number, Ended := 0
		Port := _LCPC_Port(World)
		Port["terminate_process"] := (*) => (Ended += 1, true)
		Launch(Command, Directory, Options, &Pid, &Process) {
			Process := Owner
		}
		Err := _LRL_Thrown(() => _LLM_CurlRunOwned(Launch, "c", "", "", &Pid, Port))
		AssertEqual("Curl launcher returned mismatched process ownership.", Err.Message)
		AssertEqual(1, Ended, "process " . Number)
		AssertEqual(true, Owner["released"])
	}
}
Test("Ollama ownership edges: a process nobody named is ended", _LRL_With.Bind(_LOE_LaunchWithoutPid))

_LOE_BodyReader() {
	Dir := A_Temp . "\loe-" . DllCall("GetCurrentProcessId") . "-" . A_TickCount
	DirCreate(Dir)
	try {
		FileAppend("200", Dir . "\status"), FileAppend("0", Dir . "\exit"), FileAppend("{}", Dir . "\body")
		Read(Path, Options := "") => InStr(Path, "\body") ? "text" : FileRead(Path, Options)
		Result := _LLM_CurlReadTerminal(Dir . "\status", Dir . "\exit", Dir . "\body", 0, Read)
		AssertEqual(false, Result["body_read"], "a body that is no bytes is not read")
		AssertEqual("", Result["body"])
	} finally DirDelete(Dir, true)
}
Test("Ollama ownership edges: a body reader must return bytes", _LOE_BodyReader)

_LOE_OwnerReturned(World) {
	; The slot is lost once the process exists: the caller still gets its owner.
	Bind(Self, Owner, Resources) => !Resources.Has("cancel")
	_LRL_Patch(World, LLM_AuxBindResources, Bind)
	for Kind in _LOAR_KINDS {
		Owner := _LOAR_Start(World, Kind)
		AssertTrue(Owner is Map, Kind)
		AssertEqual(1, World["runs"].Length, Kind)
		AssertEqual(0, World["timers"].Length, Kind . " that lost its slot is not polled")
		_LOAR_DeleteFiles(World)
		World["runs"] := []
	}
}
Test("Ollama ownership edges: a request that lost its slot still returns its owner", _LOAR_With.Bind(_LOE_OwnerReturned))

_LOE_DeletionReturned(World) {
	Port := _LODR_DeletePort(World)
	Port["write"] := (*) => (LLM_AuxInvalidate(), true)
	AssertTrue(_LOAR_Start(World, "delete", 0, Port) is Map, "nor does one stopped before its launch lose it")
}
Test("Ollama ownership edges: a stopped deletion still returns its owner", _LOAR_With.Bind(_LOE_DeletionReturned))

_LOE_StalePolls(World) {
	Reads := 0
	Port := Map("read_terminal", (*) => (Reads += 1, Map("complete", true, "exit", 0, "status", 200, "body_read", true, "body", "{}")))
	Stale := LLM_AuxBegin("stale")
	LLM_AuxInvalidate()
	Receive := _LOAR_Receive.Bind(World)
	_LLM_Ollama_TagsPoll(0, "o", "s", "e", Receive, 0, Stale, Port)
	_LLM_Ollama_DeletePoll(0, "p", "o", "s", "e", "m", Receive, 0, Stale, Port)
	AssertEqual(0, Reads, "a retired request reads no answer")
	Owner := LLM_AuxBegin("ping")
	_LLM_Ollama_PingPoll(0, "o", "s", "e", Receive, 0, Owner, Port)
	AssertEqual("0", _LRL_Joined(World["results"]), "a poll that asks for no receipt answers yes or no")
}
Test("Ollama ownership edges: a retired request reads nothing", _LOAR_With.Bind(_LOE_StalePolls))
