; tests/unit/ai/api/test_request_edge_cases.ahk

; ==============================================================================
; MODULE: Requests at Their Edges (Windows)
; DESCRIPTION:
; What a request does with what its caller leaves out, and with an answer or an
; exchange that changes state while it is being handled. The fixtures are those
; of test_remote_fixtures.ahk, test_backboard_exchange_ownership.ahk and
; test_ollama_ping_delivery.ahk.
;
; ROOT CAUSE ENCODED:
; Something left out must stay out: a tail nobody gave is an empty one in the
; prompt, a budget nobody gave is the shared one. An exchange its user canceled
; sends nothing more, and a file unlocked at the second try delays no answer.
; ==============================================================================

#Requires AutoHotkey v2.0

_LRUA_NoTail() {
	_LRL_Run(_Body)
	_Body(Fx) {
		LLM_RemoteGenerate_Async(_LRL_Entry(), "Use PREFIX and TAIL.", "before after", 0.25, (*) => 0, (*) => 0)
		AssertEqual(1, Fx.Https.Length, "one request")
		AssertEqual('PREFIX: "before after"`nTAIL: ""', JsonParse(Fx.Https[1].Body)["messages"][2]["content"])
	}
}
Test("Remote launch: a prediction without a tail sends an empty one", _LRUA_NoTail)

_LRUA_SharedBudget() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global LLM_REMOTE_TIMEOUT_MS, _LLM_Remote_Async
		LLM_REMOTE_TIMEOUT_MS := 7777
		Id := _LRL_PostBody(Fx, _LRL_Resolved())
		AssertEqual(1, Fx.Https.Length, "the body is sent")
		AssertEqual(0, Fx.Calls.Length, "and still awaited")
		AssertEqual(7777, _LLM_Remote_Async[Id]["timeout_ms"], "it may take the shared time")
		AssertEqual(1, Fx.Https[1].Count("deadline 7777"), "and its transport is told so")
	}
}
Test("Remote launch: a prebuilt body without a budget has the shared one", _LRUA_SharedBudget)

; A cancel can run right after the admission: the exchange is over before its
; request becomes a stage.
_LRUA_CanceledBeforeItsStage() {
	_LBBO_Run(_Body)
	_Body() {
		global _LLM_Remote_PostBodyFn
		Sent := []
		_LLM_Remote_PostBodyFn := (Args*) => (Sent.Push(Args), 9900)
		Owner := _LBBO_Owner()
		AdmittedThenCanceled(Self, Exchange) => (_LLMRemote_BackboardRetire(Exchange, true), true)
		_LTSO_With([[_LLMRemote_BackboardRequireAdmission, AdmittedThenCanceled]],
			() => AssertEqual(Owner["id"], _LBBA_Post(Owner), "its caller still gets the exchange's handle"))
		AssertEqual(0, Sent.Length, "nothing is sent for a canceled exchange")
		AssertEqual(0, Owner["stage"], "and no stage is left on it")
	}
}
Test("Backboard ownership: an exchange canceled as its request starts sends nothing", _LRUA_CanceledBeforeItsStage)

; The file of the answer is still locked at the first deletion, free at the next.
_LRUA_UnlockedAtOnce(World) {
	global _LLM_CurlCleanupDebt
	_LOPD_World(World)
	Owner := LLM_AuxBegin("ping"), Tries := 0
	Owner["finalizer"] := (*) => _LLM_OllamaAuxDeletePaths(["busy"], (*) => (Tries += 1) > 1)
	AssertEqual(true, _LOPD_Deliver(World, Owner, _LOPD_Answer()), "the answer is handed over at once")
	AssertEqual("ok=1 status=200 body=x", _LRL_Joined(World["results"]))
	AssertEqual(2, Tries, "the file is tried again before giving up")
	AssertEqual(0, _LLM_CurlCleanupDebt.Count, "no file is left")
	AssertEqual(0, World["schedules"].Length, "and no later delivery is planned")
}
Test("Ollama ping delivery: a file unlocked at the second try delays no answer", _LRL_With.Bind(_LRUA_UnlockedAtOnce))
