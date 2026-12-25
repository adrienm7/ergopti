; tests/unit/ai/api/test_ollama_ping_delivery.ahk

; ==============================================================================
; MODULE: Ollama Ping Delivery Tests
; DESCRIPTION:
; Turning the AI on needs a health answer that arrives only once its curl has
; really ended and every cleanup is settled. These tests cover the termination
; that is asked once, the answer that waits for each open debt, and the answer
; that is dropped when its request changed hands meanwhile.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===============================================
; ===============================================
; ======= 1/ Acknowledged Termination ===========
; ===============================================
; ===============================================

_LOPD_AcknowledgedPort(World) {
	Given := Map("terminate_process", _LRL_Does(World, "terminate"), "wait_process", _LRL_Does(World, "wait", 258))
	Process := Map("handle", 9101)
	Port := _LLM_OllamaPingAcknowledgedPort(Process, Given)
	AssertEqual(2, Port.Count)
	AssertTrue(Port["wait_process"] == Given["wait_process"] && Port["terminate_process"] != Given["terminate_process"])
	AssertEqual(false, Port["terminate_process"].Call(9101), "an accepted termination is not an exit")
	AssertEqual(true, Process["termination_requested"])
	AssertEqual(false, Port["terminate_process"].Call(9101))
	Given["wait_process"] := _LRL_Does(World, "exited", 0)
	AssertEqual(true, Port["terminate_process"].Call(9101))
	AssertEqual("terminate,wait,wait,exited", _LRL_Joined(World["steps"]), "the termination is asked once")

	World["steps"] := []
	for Answer in [0, 2] {
		Process := Map("handle", 9101, "termination_requested", false)
		Given["terminate_process"] := _LRL_Does(World, "terminate", Answer)
		AssertEqual(true, _LLM_OllamaPingTerminateAcknowledged(Process, Given, 9101))
		AssertEqual(false, Process["termination_requested"], "a refused termination is asked again")
	}
	AssertEqual(1, _LLM_OllamaPingAcknowledgedPort(Process).Count, "without a port only the termination is replaced")
}
Test("Ollama ping: a termination is asked once and confirmed by the exit", _LRL_With.Bind(_LOPD_AcknowledgedPort))




; ===============================================
; ===============================================
; ======= 2/ Structured Poll ====================
; ===============================================
; ===============================================

_LOPD_Poll(World, Owner, Process, Port, Structured) {
	_LLM_Ollama_PingPoll(Process, "body", "status", "exit", _LOAR_Receive.Bind(World), A_TickCount, Owner, Port, Structured)
}

_LOPD_PollWaitsForExit(World) {
	Asked := []
	Port := Map("read_terminal", (Paths*) => (Asked.Push(Paths*), Map("complete", true, "exit", 0, "status", 200,
		"body_read", true, "body", '{"version":"1"}')))
	Owner := LLM_AuxBegin("ping"), Process := _LRL_TreeOwner(World)
	_LOPD_Poll(World, Owner, Process, Port, true)
	AssertEqual("status,exit,body", _LRL_Joined(Asked))
	AssertEqual(0, World["results"].Length, "a written answer does not prove that curl ended")
	AssertEqual(-150, World["timers"][1]["period"])
	_LLM_CurlTreeCompleted(Process, 0)
	World["timers"][1]["callback"].Call()
	AssertEqual('ok=1 status=200 body={"version":"1"}', _LRL_Joined(World["results"]))
	_LOPD_Poll(World, Owner, Process, Port, true)
	AssertEqual(6, Asked.Length, "a retired request reads nothing")

	; The plain health check answers at once and leaves the process to the ledger.
	Owner := LLM_AuxBegin("ping"), Process := _LRL_TreeOwner(World), World["results"] := []
	_LOPD_Poll(World, Owner, Process, Port, false)
	AssertEqual("1", _LRL_Joined(World["results"]))
	AssertEqual(0, World["task"].Calls)
	AssertEqual(false, Process["released"])
	AssertEqual(1, _LLM_CurlCleanupDebt.Count)
	_LLM_CurlTreeCompleted(Process, 0)
	AssertEqual(true, LLM_CurlRetryCleanupDebt())

	; A body that could not be read is a failed transfer, whatever its status.
	Port["read_terminal"] := (*) => Map("complete", true, "exit", 0, "status", 200, "body_read", false, "body", "")
	Owner := LLM_AuxBegin("ping"), Process := _LRL_TreeOwner(World), World["results"] := []
	_LLM_CurlTreeCompleted(Process, 0)
	_LOPD_Poll(World, Owner, Process, Port, true)
	AssertEqual("ok=0 status=200 body=", _LRL_Joined(World["results"]))
}
Test("Ollama ping: a structured answer waits for the end of its curl", _LRL_With.Bind(_LOPD_PollWaitsForExit))




; ===============================================
; ===============================================
; ======= 3/ Delivery ===========================
; ===============================================
; ===============================================

_LOPD_Schedule(World, Callback, Period) {
	World["schedules"].Push(Map("callback", Callback, "period", Period))
	if World["schedule_error"] && Period
		throw World["schedule_error"]
}

_LOPD_Deliver(World, Owner, Result) {
	return _LLM_OllamaPingDeliver(Owner, _LOAR_Receive.Bind(World), Result, true, _LOPD_Schedule.Bind(World))
}

_LOPD_World(World) {
	World["schedules"] := [], World["schedule_error"] := 0
}

_LOPD_Answer() {
	return Map("ok", 1, "status", 200, "body", "x")
}

_LOPD_DeliveryWaitsForDebts(World) {
	global _LLM_AuxCleanupDebt, _LLM_CurlCleanupDebt
	_LOPD_World(World)
	Owner := LLM_AuxBegin("ping")
	Result := _LOPD_Answer()
	_LLM_AuxCleanupDebt[50] := _LRL_Record(World, false)
	AssertEqual(false, _LOPD_Deliver(World, Owner, Result), "an open request cleanup holds the answer")
	AssertEqual(-150, World["schedules"][1]["period"])
	Ticket := Owner["ping_delivery"]
	AssertEqual(false, Ticket["running"])
	AssertEqual("", Ticket["first_error"])
	AssertFalse(Owner.Has("finish_prepared"), "nothing is handed over before the ledgers are clear")
	Result["status"] := 500

	_LLM_AuxCleanupDebt.Delete(50)
	_LLM_CurlCleanupDebt[60] := Map("kind", "paths", "paths", ["busy"], "delete", (*) => false, "running", false)
	World["schedules"][1]["callback"].Call()
	AssertEqual(0, World["results"].Length, "an open curl cleanup holds it too")
	AssertTrue(Owner["ping_delivery"] == Ticket, "a retry keeps the first answer")
	Last := World["schedules"][World["schedules"].Length]
	AssertEqual(-150, Last["period"])
	_LLM_CurlCleanupDebt.Delete(60)
	Last["callback"].Call()
	AssertEqual("ok=1 status=200 body=x", _LRL_Joined(World["results"]), "later changes do not reach the answer")
	AssertEqual(true, Ticket["delivered"])
	AssertEqual(false, Ticket["running"])
	AssertEqual(0, Ticket["callback"], "a given answer releases its callback")
	AssertEqual(false, LLM_AuxIsCurrent(Owner))
	AssertEqual(false, _LOPD_Deliver(World, Owner, Result))
	AssertEqual(1, World["results"].Length)
	AssertEqual(0, A_IsCritical)
}
Test("Ollama ping delivery: the answer waits for every open cleanup", _LRL_With.Bind(_LOPD_DeliveryWaitsForDebts))

_LOPD_DeliveryIsExclusive(World) {
	global _LLM_AuxOwners
	_LOPD_World(World)
	Owner := LLM_AuxBegin("ping"), Nested := []
	Owner["finalizer"] := (*) => Nested.Push(Owner["ping_delivery"]["running"], _LOPD_Deliver(World, Owner, _LOPD_Answer()))
	AssertEqual(true, _LOPD_Deliver(World, Owner, _LOPD_Answer()))
	AssertEqual("1,0", _LRL_Joined(Nested), "a delivery that re-enters is refused")
	AssertEqual(1, World["results"].Length)
	AssertEqual(0, World["schedules"].Length, "a given answer needs no retry")

	; A ticket already marked as given stays given, even in a slot still held.
	Owner := LLM_AuxBegin("ping")
	Owner["ping_delivery"] := Map("running", false, "delivered", true)
	AssertEqual(false, _LOPD_Deliver(World, Owner, _LOPD_Answer()))
	Owner["ping_delivery"] := Map("running", true, "delivered", false)
	AssertEqual(false, _LOPD_Deliver(World, Owner, _LOPD_Answer()))
	AssertEqual(1, World["results"].Length)

	; The ticket is replaced while the cleanup of this one runs.
	Owner := LLM_AuxBegin("ping")
	Owner["finalizer"] := (*) => Owner["ping_delivery"] := Map("running", true, "delivered", false)
	AssertEqual(false, _LOPD_Deliver(World, Owner, _LOPD_Answer()))
	AssertEqual(1, World["results"].Length, "a replaced answer is dropped")
	AssertTrue(_LLM_AuxOwners.Has("ping") && _LLM_AuxOwners["ping"] == Owner, "and the slot is not consumed")
	LLM_AuxInvalidate()

	; Its cleanup leaves a locked file: the answer waits for the curl ledger.
	Owner := LLM_AuxBegin("ping"), Locked := Map("busy", true)
	Owner["finalizer"] := (*) => _LLM_OllamaAuxDeletePaths(["busy"], (*) => !Locked["busy"])
	World["schedules"] := []
	AssertEqual(false, _LOPD_Deliver(World, Owner, _LOPD_Answer()))
	AssertEqual(1, World["results"].Length)
	Locked["busy"] := false
	World["schedules"][1]["callback"].Call()
	AssertEqual(2, World["results"].Length)
}
Test("Ollama ping delivery: one answer, by one delivery, for one slot", _LRL_With.Bind(_LOPD_DeliveryIsExclusive))

_LOPD_DeliveryRefusals(World) {
	_LOPD_World(World)
	Stale := LLM_AuxBegin("ping")
	LLM_AuxInvalidate()
	AssertEqual(false, _LOPD_Deliver(World, Stale, _LOPD_Answer()))
	AssertFalse(Stale.Has("ping_delivery"))
	AssertEqual(0, World["schedules"].Length)

	Claimed := LLM_AuxBegin("ping")
	Claimed["cleanup_claimed"] := true
	AssertEqual(false, _LOPD_Deliver(World, Claimed, _LOPD_Answer()), "a cleanup in progress keeps the answer")
	AssertEqual(1, World["schedules"].Length)
	Claimed["cleanup_claimed"] := false

	World["schedule_error"] := Error("controlled timer refusal")
	Claimed["cancel"] := _LRL_Does(World, "cancel")
	_LLM_AuxCleanupDebt[70] := _LRL_Record(World, false)
	for Attempt in [1, 2] {
		AssertEqual(false, _LOPD_Deliver(World, Claimed, _LOPD_Answer()))
		AssertEqual(true, LLM_AuxIsCurrent(Claimed), "an answer that cannot be scheduled keeps its slot")
	}
	AssertEqual("delivery_schedule_refused", Claimed["ping_delivery"]["first_error"])
	AssertEqual(1, World["errors"].Length, "the refusal is reported once")
	World["schedule_error"] := 0
	_LLM_AuxCleanupDebt.Delete(70)

	Failure := (*) => _LRL_Step(World, "callback", Error("controlled callback failure"))
	Owner := LLM_AuxBegin("ping")
	AssertEqual(true, _LLM_OllamaPingDeliver(Owner, Failure, 1, true))
	AssertEqual("on_result", World["errors"][2][3], "a failed callback is named in the log")
	Owner := LLM_AuxBegin("ping")
	AssertEqual(true, _LLM_OllamaPingDeliver(Owner, _LOAR_Receive.Bind(World), true, false))
	AssertEqual("1", _LRL_Joined(World["results"]), "a plain health answer is given at once")
	AssertEqual(false, _LLM_OllamaPingDeliver(Owner, _LOAR_Receive.Bind(World), true, false))
}
Test("Ollama ping delivery: a refused delivery keeps or drops its answer", _LRL_With.Bind(_LOPD_DeliveryRefusals))

_LOPD_SetupLog(World) {
	Owner := Map("token", 7, "backend_generation", 41)
	_LLM_OllamaLogSetupFailure("tags", "command_build", Owner, OSError(32))
	_LLM_OllamaLogSetupFailure("ping", "process_launch", Owner, ValueError("private text"))
	AssertEqual("tags,command_build,7,41,OSError,32", _LRL_Joined([World["errors"][1][3], World["errors"][1][4],
		World["errors"][1][5], World["errors"][1][6], World["errors"][1][7], World["errors"][1][8]]))
	AssertEqual("ValueError", World["errors"][2][7])
	AssertEqual(0, World["errors"][2][8])
	AssertEqual(8, World["errors"][2].Length, "the error's own text is never logged")
}
Test("Ollama requests: a setup failure is logged without its text", _LRL_With.Bind(_LOPD_SetupLog))
