; tests/unit/ai/api/test_remote_request_launch.ahk

; ==============================================================================
; MODULE: Remote Prediction Launch
; DESCRIPTION:
; What LLM_RemoteGenerate_Async hands to its transport: the exact request, its
; budget, the refusals that send nothing, the correction of a refused thinking
; field, and the one callback each outcome delivers.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Prediction requests =======
; ======================================
; ======================================

_LRL_GenerateWire() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_Async, _LLM_Remote_AsyncCounter
		Before := _LLM_Remote_AsyncCounter
		Id := _LRL_Generate(Fx, _LRL_Entry(), "", 40, "launch_kind", 12345)
		AssertEqual(Before + 1, Id, "the next id")
		AssertEqual(Before + 1, _LLM_Remote_AsyncCounter, "is taken once")
		AssertEqual(1, Fx.Https.Length, "one transport")
		Http := Fx.Https[1]
		AssertEqual("routing`ndeadline 12345`nopen POST https://fx.invalid/v1/chat/completions`n"
			. "header Content-Type: application/json`nheader Authorization: Bearer fx-key`nsend`nwait 0",
			Http.Trace(), "the exact exchange with the transport")
		AssertEqual('{"model":"fx-model","messages":[{"role":"system","content":"You predict."},'
			. '{"role":"user","content":"On se voit"}],"temperature":0.25,"max_tokens":40,"stream":false,"top_k":7,"cache":true}',
			Http.Body, "the body, with the model's extras and the provider's fields")
		AssertEqual(4321, Http.ConnectTimeoutMs, "the connect cap")
		AssertEqual(false, Http.RevocationBestEffort, "revocation is strict")
		AssertEqual(0, Http.Reader, "the system's own proxy settings are read")
		Entry := _LLM_Remote_Async[Id]
		AssertEqual("managed_curl", Entry["transport"], "through the managed transport")
		AssertEqual("openai", Entry["format"], "its format")
		AssertEqual("fx-model", Entry["model_id_at_dispatch"], "its model")
		AssertEqual("launch_kind", Entry["kind"], "its kind")
		AssertEqual(12345, Entry["timeout_ms"], "its budget")
		AssertEqual(Entry["start_tick"], Http.Start, "counted from its reservation")
		AssertTrue(Entry["http"] == Http, "it can be cancelled by its transport")
		AssertEqual(0, Fx.Calls.Length, "nothing is delivered before an answer")
		_LRL_Answer(Id, Http, 200, '{"choices":[{"message":{"content":"demain"}}]}')
		_LRL_AssertSucceeded(Fx, "demain", "the answer")
		AssertFalse(_LLM_Remote_Async.Has(Id), "a delivered request is gone")
	}
}
Test("Remote launch: a prediction's exact request, then its answer once", _LRL_GenerateWire)

_LRL_GenerateTailAndDefaults() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_Async
		Id := LLM_RemoteGenerate_Async(_LRL_Entry(), "Use PREFIX and TAIL.", "before after", 0.25,
			(*) => 0, (*) => 0, "after")
		Body := JsonParse(Fx.Https[1].Body)
		AssertEqual('PREFIX: "before after"`nTAIL: "after"', Body["messages"][2]["content"], "the tail reaches the prompt")
		AssertEqual("", _LLM_Remote_Async[Id]["kind"], "an ordinary prediction has no kind")
		AssertEqual(20000, _LLM_Remote_Async[Id]["timeout_ms"], "and the shared budget")
	}
}
Test("Remote launch: the tail text and the shared budget", _LRL_GenerateTailAndDefaults)

; Request budget, shared budget, budget sent. Backboard hands its budget to
; the body port as it is, so one millisecond is checked without a clock.
_LRL_GenerateBudgets() {
	for Row in [[0, 0, 30000], [0, 1, 1], [0, 777, 777], [1, 777, 1], [900, 777, 900]]
		_LRL_Run(_Body.Bind(Row))
	_Body(Row, Fx) {
		global LLM_REMOTE_TIMEOUT_MS, _LLM_Remote_PostBodyFn
		LLM_REMOTE_TIMEOUT_MS := Row[2]
		_LLM_Remote_PostBodyFn := _LRL_Post.Bind(Fx)
		_LRL_Generate(Fx, _LRL_Entry("fx_backboard", "openai/m"), "", "", "", Row[1])
		AssertEqual(1, Fx.Posts.Length, "one body")
		AssertEqual(Row[3], Fx.Posts[1].TimeoutMs, "request " . Row[1] . ", shared " . Row[2])
	}
}
Test("Remote launch: a prediction's own budget wins over the shared one", _LRL_GenerateBudgets)

_LRL_GenerateRefusals() {
	_LRL_Run(_Unresolved)
	_LRL_Run(_NotChat)
	_LRL_Run(_Paused)
	_LRL_Run(_Withdrawn)
	_Unresolved(Fx) {
		global _LLM_Remote_Async, _LLM_Remote_AsyncCounter
		Id := _LRL_Generate(Fx, _LRL_Entry("nowhere"))
		AssertEqual(_LLM_Remote_AsyncCounter, Id, "a refused request keeps its id")
		_LRL_AssertFailed(Fx, "dispatch", "unknown provider")
		AssertEqual(0, Fx.Https.Length, "nothing is sent")
		AssertEqual(0, _LLM_Remote_Async.Count, "nothing stays reserved")
	}
	_NotChat(Fx) {
		global _LLM_Remote_Async, _LLM_Remote_AsyncCounter
		Id := _LRL_Generate(Fx, _LRL_Entry("fx_decisions"))
		AssertEqual(_LLM_Remote_AsyncCounter, Id, "a refused request keeps its id")
		_LRL_AssertFailed(Fx, "not_chat", "typed questions only")
		AssertEqual(1, _LRL_Logged(Fx, "WARNING",
			"Remote generation refused: 'fx_decisions' answers typed questions only, it is not a chat model."), "said once")
		AssertEqual(0, Fx.Https.Length, "nothing is sent")
		AssertEqual(0, _LLM_Remote_Async.Count, "nothing stays reserved")
	}
	_Paused(Fx) {
		global _LLM_Remote_Async, _LLM_Remote_AsyncCounter
		Suspend(true)
		try Id := _LRL_Generate(Fx, _LRL_Entry())
		finally Suspend(false)
		AssertEqual(_LLM_Remote_AsyncCounter, Id, "a refused request keeps its id")
		_LRL_AssertFailed(Fx, "dispatch", "paused driver")
		AssertEqual(1, _LRL_Logged(Fx, "ERROR",
			"Remote generation refused because the managed non-blocking transport is unavailable."), "said once")
		AssertEqual(0, Fx.Https.Length, "nothing is sent")
		AssertEqual(0, _LLM_Remote_Async.Count, "nothing stays reserved")
	}
	_Withdrawn(Fx) {
		global _LLM_Remote_Async, _LLM_Remote_AsyncCounter
		Before := _LLM_Remote_AsyncCounter
		AssertEqual(0, _LRL_Generate(Fx, _LRL_Entry(), "", "", "", 0, () => false), "no request for a withdrawn owner")
		AssertEqual(Before, _LLM_Remote_AsyncCounter, "not even an id")
		AssertEqual(0, Fx.Calls.Length + Fx.Https.Length + _LLM_Remote_Async.Count, "no callback, no transport")
	}
}
Test("Remote launch: a prediction that cannot be sent says why, once", _LRL_GenerateRefusals)

_LRL_GenerateBackboard() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_Async, _LLM_Remote_BackboardExchanges, _LLM_Remote_PostBodyFn, _LLM_Remote_AsyncCounter
		_LLM_Remote_PostBodyFn := _LRL_Post.Bind(Fx)
		Owner := { Live: true }
		Before := _LLM_Remote_AsyncCounter
		Id := _LRL_Generate(Fx, _LRL_Entry("fx_backboard", "openai/m"), "", "", "bb_kind", 0, () => Owner.Live)
		AssertEqual(Before + 2, Id, "the exchange's own id is returned")
		AssertTrue(_LLM_Remote_BackboardExchanges.Has(Id), "and can be cancelled")
		AssertEqual(0, _LLM_Remote_Async.Count, "the prediction's reservation is handed over")
		AssertEqual("bb_kind", Fx.Posts[1].Kind, "with its kind")
		Fx.Posts[1].OnSuccess.Call('{"assistant_id":"a1"}')
		Message := JsonParse(Fx.Posts[2].Payload)
		AssertEqual("You predict.", Message["system_prompt"], "the system prompt")
		AssertEqual("On se voit", Message["content"], "the text")
		Owner.Live := false
		Fx.Posts[2].OnSuccess.Call('{"content":"demain"}')
		AssertEqual(0, Fx.Calls.Length, "the original owner still decides who hears the answer")
	}
}
Test("Remote launch: a Backboard prediction hands its reservation to the exchange", _LRL_GenerateBackboard)

; The provider refuses the thinking field once: the same request goes again
; without it, under the caller's budget, kind and owner.
_LRL_RefuseThinking(Fx, Id, Http, Text := "Unknown parameter: reasoning_effort") {
	_LRL_Answer(Id, Http, 400, '{"error":{"message":"' . Text . '"}}')
}

_LRL_GenerateRetries() {
	_LRL_WithoutStoredRefusal(_LRL_Run.Bind(_Success))
	_LRL_WithoutStoredRefusal(_LRL_Run.Bind(_Twice))
	_LRL_WithoutStoredRefusal(_LRL_Run.Bind(_Cancelled))
	_LRL_WithoutStoredRefusal(_LRL_Run.Bind(_Other))
	_Start(Fx, Args*) {
		Id := _LRL_Generate(Fx, _LRL_Entry("fx", "gpt-oss-20b"), Args*)
		AssertEqual("low", JsonParse(Fx.Https[1].Body)["reasoning_effort"], "the first request sends the field")
		return Id
	}
	_Success(Fx) {
		global _LLM_Remote_Async
		Current := () => true
		Id := _Start(Fx, "", 40, "retry_kind", 7654, Current)
		_LRL_RefuseThinking(Fx, Id, Fx.Https[1])
		AssertEqual(2, Fx.Https.Length, "the request is sent once more")
		AssertEqual(0, Fx.Calls.Length, "a correction is not a failure")
		Second := Fx.Https[2]
		AssertFalse(JsonParse(Second.Body).Has("reasoning_effort"), "without the refused field")
		AssertEqual("On se voit", JsonParse(Second.Body)["messages"][2]["content"], "the same text")
		AssertEqual("https://fx.invalid/v1/chat/completions", Second.Url, "the same address")
		Entry := _LLM_Remote_Async[Id + 1]
		AssertEqual("retry_kind", Entry["kind"], "the same kind")
		AssertEqual(7654, Entry["timeout_ms"], "the same budget")
		AssertTrue(Entry["requester_current"] == Current, "the same owner")
		_LRL_Answer(Id + 1, Second, 200, '{"choices":[{"message":{"content":"demain"}}]}')
		_LRL_AssertSucceeded(Fx, "demain", "the corrected request")
	}
	_Twice(Fx) {
		Id := _Start(Fx)
		_LRL_RefuseThinking(Fx, Id, Fx.Https[1])
		_LRL_RefuseThinking(Fx, Id + 1, Fx.Https[2])
		AssertEqual(2, Fx.Https.Length, "one correction only")
		_LRL_AssertFailed(Fx, "provider_error", "the second refusal", 400, "Unknown parameter: reasoning_effort")
	}
	_Cancelled(Fx) {
		global _LLM_Remote_Async
		Id := _Start(Fx)
		_LRL_RefuseThinking(Fx, Id, Fx.Https[1])
		LLM_RemoteCancelAsync(Id)
		AssertTrue(_LLM_Remote_Async[Id + 1]["cancelled"], "cancelling the prediction cancels the corrected request")
	}
	_Other(Fx) {
		Id := _Start(Fx)
		_LRL_RefuseThinking(Fx, Id, Fx.Https[1], "model not found")
		AssertEqual(1, Fx.Https.Length, "another refusal is not corrected")
		_LRL_AssertFailed(Fx, "provider_error", "another refusal", 400, "model not found")
	}
}
; The refusal is remembered in the test store: it is emptied afterwards.
_LRL_WithoutStoredRefusal(Body) {
	try Body.Call()
	finally ST_Set(LLM_THINKING_REFUSED_KEY, Map())
}
Test("Remote launch: a refused thinking field is corrected once, for the same owner", _LRL_GenerateRetries)

; A provider whose key is exchanged for an access token: the request waits.
_LRL_WithExchange(Body) {
	_LRL_Run(_Inner)
	_Inner(Fx) {
		global LLM_API_PROVIDERS, _LLM_TokenExchange_PostFn
		Saved := _LLM_TokenExchange_PostFn
		Fx.Exchanges := []
		LLM_API_PROVIDERS["fx"]["Auth"] := Map("kind", "token_exchange", "token_url", "https://token.invalid/t",
			"body", Map("apikey", "{key}"), "token_field", "access_token", "expires_field", "expires_in",
			"default_expires_seconds", 3600, "refresh_margin_seconds", 300)
		_LLM_TokenExchange_ResetForTest()
		try {
			_LLM_TokenExchange_PostFn := (Request, OnAnswer) => Fx.Exchanges.Push(OnAnswer)
			Body.Call(Fx)
		} finally {
			_LLM_TokenExchange_PostFn := Saved
			_LLM_TokenExchange_ResetForTest()
		}
	}
}

_LRL_WaitsForAccess() {
	_LRL_WithExchange(_Generated)
	_LRL_WithExchange(_Posted)
	_Settle(Fx, Id) {
		global _LLM_Remote_Async
		AssertTrue(_LLM_Remote_Async.Has(Id), "the request keeps its reservation")
		AssertEqual(0, Fx.Https.Length, "nothing is sent without the access token")
		TestTimerTurn()
		AssertEqual(1, Fx.Exchanges.Length, "one exchange")
		Fx.Exchanges[1].Call(Map("status", 200, "body", '{"access_token":"access-1","expires_in":3600}'))
		AssertEqual(1, Fx.Https.Length, "the request goes once the token is there")
		AssertContains(Fx.Https[1].Trace(), "header Authorization: Bearer access-1", "with the token, never the key")
	}
	_Generated(Fx) {
		Id := _LRL_Generate(Fx, _LRL_Entry("fx", "fx-model", "stored-key"), "", 40)
		_Settle(Fx, Id)
		AssertContains(Fx.Https[1].Body, '"max_tokens":40', "the body built before the wait")
		_LRL_Answer(Id, Fx.Https[1], 200, '{"choices":[{"message":{"content":"demain"}}]}')
		_LRL_AssertSucceeded(Fx, "demain", "after the wait")
		Again := _LRL_Generate(Fx, _LRL_Entry("fx", "fx-model", "stored-key"))
		AssertEqual(2, Fx.Https.Length, "a fresh token is used at once")
	}
	_Posted(Fx) {
		Resolved := _LLMRemoteResolveEntry(_LRL_Entry("fx", "fx-model", "stored-key"))
		Id := _LRL_PostBody(Fx, Resolved, 5000)
		_Settle(Fx, Id)
		AssertEqual('{"raw":1}', Fx.Https[1].Body, "the caller's body")
		_LRL_Answer(Id, Fx.Https[1], 200, '{"choices":[{"message":{"content":"demain"}}]}')
		_LRL_AssertSucceeded(Fx, "demain", "after the wait")
		_LRL_PostBody(Fx, Resolved, 5000)
		AssertEqual(2, Fx.Https.Length, "a fresh token is used at once")
	}
}
Test("Remote launch: a request waits for the access token of its key", _LRL_WaitsForAccess)
