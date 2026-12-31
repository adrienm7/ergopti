; tests/unit/ai/prediction/test_concurrent_candidates.ahk

; ==============================================================================
; MODULE: Concurrent Prediction Candidates (Windows)
; DESCRIPTION:
; Drives the real concurrent dispatcher with the backend calls recorded instead
; of sent: a concurrent plan (Ollama) sends every candidate before any answers,
; each at its rung of the shared temperature ladder, each streaming into its own
; row; a failed or unusable candidate is retried within the attempt budget; a
; cancel leaves every late answer inert. The transport half admits concurrent
; candidates beside each other and its cancel retires all of them.
;
; ROOT CAUSE ENCODED:
; Every candidate waited for the previous one: three full latencies before the
; last candidate, although Ollama decodes parallel requests together on the
; shared cached prompt prefix (packages/services/ai/docs/ai-prediction-latency.md, item 3).
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Shared fixture =======
; =================================
; =================================

global LCC_CONTEXT := "Ce matin je suis allé au"
global LCC_ANSWERS := ["marché acheter du pain", "parc avec Marc", "cinéma voir un film"]

; Records what the engine paints: each Show's texts, whether it was final, and
; how often the loading surface came back.
class _LCC_Tooltip {
	__New() {
		this.Paints := []
		this.Loadings := 0
		this.Visible := false
		this.Loading := false
		this.Token := 0
	}

	SetDisplayOpts(Opts) {
	}

	Show(Slots, Active, IsFinal, Meta) {
		Texts := []
		for Slot in Slots
			Texts.Push(IsObject(Slot) ? Slot.Text : Slot)
		this.Paints.Push(Map("texts", Texts, "active", Active, "final", IsFinal ? true : false))
		this.Visible := true, this.Loading := false
		this.Token := { Slots: Slots }
		return 1
	}

	ShowLoading(Meta) {
		this.Loadings += 1
		this.Visible := true, this.Loading := true
		this.Token := { Slots: [] }
	}

	IsVisible() {
		return this.Visible
	}

	IsLoading() {
		return this.Loading
	}

	PresentedToken() {
		return this.Token
	}

	Hide(Token) {
		this.Visible := false, this.Loading := false
		return true
	}

	MarkChainStart() {
	}

	MarkChainTiming(NowTick) {
	}

	/** @returns {Array} The final paints. */
	Finals() {
		Out := []
		for Paint in this.Paints {
			if Paint["final"]
				Out.Push(Paint)
		}
		return Out
	}
}

/**
 * Runs Body(State, Calls, Tooltip) on one request of the real engine whose
 * backend calls are recorded: Calls[i] holds the temperature, the token budget,
 * whether it streams, and the callbacks the transport would invoke.
 * @param {Integer} Requested The candidates the request asks for.
 * @param {Integer} Streaming Whether the first attempts stream.
 * @param {Func} Body Receives the state, the calls and the tooltip recorder.
 */
_LCC_WithRequest(Requested, Streaming, Body) {
	global _LLM_Engine, LCC_CONTEXT
	Saved := _LLM_Engine
	_LLM_Engine := Saved.Clone()
	Tooltip := _LCC_Tooltip()
	Previous := LLM_Engine_SetPort("tooltip", Tooltip)
	try {
		_LLM_Engine["request_id"] := 7701
		_LLM_Engine["active_request_signature"] := "concurrent-candidates"
		_LLM_Engine[ConfigLeaf.INLINE_AUTOTYPE] := false
		Calls := []
		Plain(Temp, OnSuccess, OnFail, Tokens := 0) {
			Calls.Push(Map("temp", Temp, "tokens", Tokens, "stream", false,
				"ok", OnSuccess, "fail", OnFail))
		}
		Streamed(Temp, OnPartial, OnSuccess, OnFail) {
			Calls.Push(Map("temp", Temp, "tokens", 0, "stream", true,
				"partial", OnPartial, "ok", OnSuccess, "fail", OnFail))
		}
		State := Map("request_id", 7701, "semantic_signature", "concurrent-candidates",
			"backend", "ollama", "model", "fixture", "provider", "", "system_prompt", "",
			"streaming", Streaming ? true : false, "attempt_index", 1,
			"max_attempts", _LLM_Engine_MaxAttempts(Requested), "slots", [], "requested", Requested,
			"dispatch_fn", Plain, "dispatch_stream_fn", Streaming ? Streamed : "",
			"call_tokens", 40, "base_temp", 0.1, "user_temp", 0.1, "auto_raise", true,
			"ctx", LCC_CONTEXT, "ctx_tail", LCC_CONTEXT,
			ConfigLeaf.MIN_WORDS, 1, ConfigLeaf.MAX_WORDS, 15, "is_batch", false,
			"dedup_stats", LLM_ApiCommon_NewDedupStats(), "rewrite_edits", Map(),
			"show_all_at_once", false, "request_start", 0)
		Body(State, Calls, Tooltip)
	} finally {
		LLM_Engine_SetPort("tooltip", Previous)
		_LLM_Engine := Saved
	}
}

; The slot the real parser makes of an answer, read on a copy of the state.
_LCC_Slot(State, Answer) {
	Parsed := _LLM_Engine_ParseSlots(Answer, State.Clone())
	AssertEqual(1, Parsed.Length, "the fixture answer parses into one prediction")
	return Parsed[1]
}





; ======================================
; ======================================
; ======= 2/ Candidates at once ========
; ======================================
; ======================================

; Three candidates are sent before any answers, each at its own rung of the
; ladder, and the request finishes only when the last one settled.
_LCC_AllCandidatesLeaveAtOnce() {
	_LCC_WithRequest(3, false, _Body)
	_Body(State, Calls, Tooltip) {
		global LCC_ANSWERS
		_LLM_Engine_DispatchConcurrent(State)
		AssertEqual(3, Calls.Length, "every candidate is sent before any answers")
		for Index, Call in Calls {
			AssertEqual(Round(LLM_ApiCommon_CandidateTemp(0.1, Index, true), 6), Round(Call["temp"], 6),
				"candidate " . Index . " runs at its rung of the shared ladder")
			AssertEqual(0, Call["tokens"], "a first attempt keeps the planned budget")
		}
		AssertFalse(Calls[1]["temp"] == Calls[2]["temp"] || Calls[2]["temp"] == Calls[3]["temp"],
			"the rungs differ, so the candidates do not collapse to one answer")
		Calls[3]["ok"].Call(LCC_ANSWERS[3])
		Calls[1]["ok"].Call(LCC_ANSWERS[1])
		AssertEqual(0, Tooltip.Finals().Length, "the request waits for its last candidate")
		Calls[2]["ok"].Call(LCC_ANSWERS[2])
		AssertEqual(3, Calls.Length, "three usable answers ask for nothing more")
		Finals := Tooltip.Finals()
		AssertEqual(1, Finals.Length, "the request finalizes once, when every candidate settled")
		AssertEqual(3, Finals[1]["texts"].Length, "with the three predictions")
		AssertEqual(_LCC_Slot(State, LCC_ANSWERS[3]), Finals[1]["texts"][1], "in the order they arrived")
	}
}
Test("LLM concurrent candidates: three requests leave before any answers, each at its ladder temperature",
	_LCC_AllCandidatesLeaveAtOnce)

; Each candidate streams into its own row, so the first one shows at once.
_LCC_EachCandidateStreamsIntoItsRow() {
	_LCC_WithRequest(3, true, _Body)
	_Body(State, Calls, Tooltip) {
		global LCC_ANSWERS
		_LLM_Engine_DispatchConcurrent(State)
		AssertEqual(3, Calls.Length, "the three streams leave at once")
		for Call in Calls
			AssertTrue(Call["stream"], "a first attempt streams")
		Calls[2]["partial"].Call(LCC_ANSWERS[2])
		AssertEqual(1, Tooltip.Paints.Length, "the first candidate that streams is shown at once")
		AssertEqual(1, Tooltip.Paints[1]["texts"].Length)
		AssertEqual(_LCC_Slot(State, LCC_ANSWERS[2]), Tooltip.Paints[1]["texts"][1],
			"its row is what accepting it types")
		Calls[1]["partial"].Call(LCC_ANSWERS[1])
		Last := Tooltip.Paints[Tooltip.Paints.Length]
		AssertEqual(2, Last["texts"].Length, "a second stream takes a row of its own")
		AssertEqual(_LCC_Slot(State, LCC_ANSWERS[1]), Last["texts"][1], "rows keep the send order")
		AssertEqual(1, Last["active"], "the row that just streamed is the active one")
		Calls[2]["ok"].Call(LCC_ANSWERS[2])
		Last := Tooltip.Paints[Tooltip.Paints.Length]
		AssertEqual(2, Last["texts"].Length, "a finished candidate keeps the streaming one beside it")
		AssertEqual(_LCC_Slot(State, LCC_ANSWERS[2]), Last["texts"][1], "the finished slot comes first")
		AssertEqual(_LCC_Slot(State, LCC_ANSWERS[1]), Last["texts"][2])
	}
}
Test("LLM concurrent candidates: each candidate streams into its own row", _LCC_EachCandidateStreamsIntoItsRow)

; A failed candidate is retried at once with the policy's room and step, never
; streamed; an unusable or duplicate answer takes another attempt too.
_LCC_FailedCandidateIsRetried() {
	_LCC_WithRequest(3, true, _Body)
	_Body(State, Calls, Tooltip) {
		global LCC_ANSWERS
		Policy := LLM_ApiCommon_GetRetryPolicy()
		_LLM_Engine_DispatchConcurrent(State)
		Calls[2]["fail"].Call("http 500")
		AssertEqual(4, Calls.Length, "the failed candidate is retried while its siblings run")
		Retry := Calls[4]
		AssertFalse(Retry["stream"], "a retry never streams")
		AssertEqual(40 + Policy[3], Retry["tokens"], "the failed call's budget plus the policy's room")
		AssertEqual(Round(Min(_LLM_Common_Cfg("diversity_temperature", "max_temperature"),
			Calls[2]["temp"] + Policy[2]), 6), Round(Retry["temp"], 6),
			"the failed call's temperature plus the policy's step")
		Calls[1]["ok"].Call(LCC_ANSWERS[1])
		Calls[3]["ok"].Call(LCC_ANSWERS[1])
		AssertEqual(5, Calls.Length, "a duplicate answer takes another attempt")
		AssertEqual(0, Calls[5]["tokens"], "on the next rung of the ladder, not a retry budget")
		AssertEqual(Round(LLM_ApiCommon_CandidateTemp(0.1, 5, true), 6), Round(Calls[5]["temp"], 6))
		Calls[4]["ok"].Call(LCC_ANSWERS[2])
		Calls[5]["ok"].Call(LCC_ANSWERS[3])
		Finals := Tooltip.Finals()
		AssertEqual(1, Finals.Length, "the request finalizes once every candidate settled")
		AssertEqual(3, Finals[1]["texts"].Length, "with three distinct predictions")
	}
}
Test("LLM concurrent candidates: a failed or duplicate candidate takes another attempt",
	_LCC_FailedCandidateIsRetried)

; The attempt budget bounds the retries: a server that fails every call ends
; the request after max_attempts calls, with nothing in flight.
_LCC_BudgetEndsTheRequest() {
	_LCC_WithRequest(3, false, _Body)
	_Body(State, Calls, Tooltip) {
		_LLM_Engine_DispatchConcurrent(State)
		Answered := 0
		while Answered < Calls.Length {
			Answered += 1
			Calls[Answered]["fail"].Call("http 500")
		}
		AssertEqual(State["max_attempts"], Calls.Length, "the shared budget caps every attempt")
		AssertEqual(0, State["in_flight"], "and nothing is left in flight")
		AssertEqual(0, Tooltip.Finals().Length, "no prediction is painted for a request that failed")
	}
}
Test("LLM concurrent candidates: the attempt budget ends a request that keeps failing",
	_LCC_BudgetEndsTheRequest)

; A refused credential is refused again: no retry, the siblings still finish.
_LCC_RefusedKeyIsNeverRetried() {
	_LCC_WithRequest(3, false, _Body)
	_Body(State, Calls, Tooltip) {
		global LCC_ANSWERS
		_LLM_Engine_DispatchConcurrent(State)
		Calls[1]["fail"].Call(Map("reason", "http_401", "status", 401, "message", ""))
		AssertEqual(3, Calls.Length, "an authentication failure sends no retry")
		Calls[2]["ok"].Call(LCC_ANSWERS[2])
		Calls[3]["ok"].Call(LCC_ANSWERS[3])
		Finals := Tooltip.Finals()
		AssertEqual(1, Finals.Length, "the siblings still finish the request")
		AssertEqual(2, Finals[1]["texts"].Length)
	}
}
Test("LLM concurrent candidates: a refused credential is never retried", _LCC_RefusedKeyIsNeverRetried)

; A spawn that is refused fails before the launch of the next candidate: the budget
; and a refused key hold there too.
_LCC_FailuresDuringTheLaunch() {
	Refused := Map("reason", "http_401", "status", 401, "message", "")
	_LCC_WithRequest(3, false, Failing.Bind("http 500", 6, "the retries of the first one spend the whole budget"))
	_LCC_WithRequest(3, false, Failing.Bind(Refused, 1, "no other candidate is sent with a refused key"))
	_LCC_WithRequest(3, false, FirstOnly)
	Failing(Failure, Expected, Label, State, Calls, Tooltip) {
		State["dispatch_fn"] := (Temp, OnSuccess, OnFail, Tokens := 0) => (Calls.Push(Tokens), OnFail.Call(Failure))
		_LLM_Engine_DispatchConcurrent(State)
		AssertEqual(6, State["max_attempts"], "setup: two attempts for each of three candidates")
		AssertEqual(Expected, Calls.Length, Label)
		AssertEqual(0, State["in_flight"])
		AssertTrue(State["concurrent_done"], "and the request ends")
		AssertEqual(0, Tooltip.Finals().Length)
	}
	FirstOnly(State, Calls, Tooltip) {
		Send := State["dispatch_fn"]
		State["dispatch_fn"] := Once
		_LLM_Engine_DispatchConcurrent(State)
		AssertEqual(4, Calls.Length, "one refused at once is replaced")
		AssertEqual(3, State["in_flight"], "beside its two siblings")
		Once(Temp, OnSuccess, OnFail, Tokens := 0) {
			Send.Call(Temp, OnSuccess, OnFail, Tokens)
			if Calls.Length == 1
				OnFail.Call("http 500")
		}
	}
}
Test("LLM concurrent candidates: a failure during the launch keeps the budget", _LCC_FailuresDuringTheLaunch)





; =========================================
; =========================================
; ======= 3/ Cancellation and plans =======
; =========================================
; =========================================

; A keystroke cancels the request: every late answer of its candidates stays
; inert, painting nothing and asking nothing more.
_LCC_CancelledCandidatesNeverPaint() {
	_LCC_WithRequest(3, true, _Body)
	_Body(State, Calls, Tooltip) {
		global LCC_ANSWERS
		_LLM_Engine_DispatchConcurrent(State)
		Calls[1]["partial"].Call(LCC_ANSWERS[1])
		Painted := Tooltip.Paints.Length
		AssertEqual(1, Painted, "precondition: a candidate was streaming")
		LLM_Engine_CancelInflight()
		Calls[2]["partial"].Call(LCC_ANSWERS[2])
		Calls[1]["ok"].Call(LCC_ANSWERS[1])
		Calls[2]["fail"].Call("http 500")
		Calls[3]["ok"].Call(LCC_ANSWERS[3])
		AssertEqual(Painted, Tooltip.Paints.Length, "a late chunk or answer of a canceled candidate never paints")
		AssertEqual(3, Calls.Length, "and a late failure asks for no retry")
	}
}
Test("LLM concurrent candidates: a late answer of a canceled candidate never paints",
	_LCC_CancelledCandidatesNeverPaint)

; Only a backend of candidates.concurrent_backends overlaps the calls, and
; llm.generation.sequential_mode keeps them apart there too.
_LCC_PlanOverlapsOllamaOnly() {
	AssertTrue(LLM_RequestPlanBackendOverlaps(_LLM_Engine_BackendKind("ollama")), "Ollama overlaps its calls")
	AssertFalse(LLM_RequestPlanBackendOverlaps(_LLM_Engine_BackendKind("api")), "a remote provider does not")
	for Kind, Concurrent in Map("ollama", true, "api", false) {
		Overlaps := LLM_RequestPlanBackendOverlaps(_LLM_Engine_BackendKind(Kind))
		AssertEqual(Concurrent, LLM_RequestPlanBatching(false, 3, false, Overlaps)["concurrent"],
			Kind . ": three candidates of a plain profile")
		AssertFalse(LLM_RequestPlanBatching(false, 3, true, Overlaps)["concurrent"],
			Kind . ": sequential_mode keeps them one after another")
	}
}
Test("LLM concurrent candidates: only Ollama overlaps, and sequential_mode keeps the candidates apart",
	_LCC_PlanOverlapsOllamaOnly)

; The sequential path is unchanged: one call, and the next only once it answered.
_LCC_SequentialPathSendsOneAtATime() {
	_LCC_WithRequest(3, false, _Body)
	_Body(State, Calls, Tooltip) {
		global LCC_ANSWERS
		_LLM_Engine_DispatchVariant(State)
		AssertEqual(1, Calls.Length, "a sequential plan sends one candidate")
		Calls[1]["ok"].Call(LCC_ANSWERS[1])
		AssertEqual(2, Calls.Length, "and the next once it answered")
	}
}
Test("LLM concurrent candidates: a sequential plan still sends one candidate at a time",
	_LCC_SequentialPathSendsOneAtATime)





; ======================================
; ======================================
; ======= 4/ Ollama multi-flight =======
; ======================================
; ======================================

/**
 * Admits three Ollama requests on the real transport and stops at its private
 * preparation: no payload is written and no curl is launched (Critical keeps
 * the deferred spawns from running before the cancel that retires them).
 * @param {Integer} Concurrent The admission the engine passes.
 * @param {Func} Body Receives the request ids and the failure count.
 */
_LCC_WithOllamaAdmissions(Concurrent, Body) {
	global _LLM_Ollama_Async, _LLM_Ollama_Pending, _LLM_Ollama_ActiveStreams, _LLM_Ollama_LastSweepTick
	global _LLM_AuxGeneration, _LLM_AuxOwners, _LLM_AuxCleanupDebt, _LLM_ManagedBootstrap
	global LLM_Defaults, LLM_OLLAMA_PORT, LLM_OLLAMA_BASE_URL, LLM_OLLAMA_KEEP_ALIVE
	Saved := Map("async", _LLM_Ollama_Async, "pending", _LLM_Ollama_Pending,
		"streams", _LLM_Ollama_ActiveStreams, "sweep_tick", _LLM_Ollama_LastSweepTick,
		"generation", _LLM_AuxGeneration, "owners", _LLM_AuxOwners, "debt", _LLM_AuxCleanupDebt,
		"bootstrap", _LLM_ManagedBootstrap, "server_port", LLM_OLLAMA_PORT,
		"origin", LLM_OLLAMA_BASE_URL, "keep_alive", LLM_OLLAMA_KEEP_ALIVE)
	HadDefaults := IsSet(LLM_Defaults)
	if HadDefaults
		SavedDefaults := LLM_Defaults
	PreviousCritical := Critical("On")
	try {
		SetTimer(_LLM_Ollama_StreamCleanupOrphans, 0)
		_LLM_Ollama_LastSweepTick := A_TickCount
		_LLM_Ollama_Async := Map(), _LLM_Ollama_Pending := "", _LLM_Ollama_ActiveStreams := []
		_LLM_AuxOwners := Map(), _LLM_AuxCleanupDebt := Map(), _LLM_ManagedBootstrap := 0
		LLM_Defaults_Load()
		AssertTrue(LLM_Ollama_LoadDefaults(), "the canonical boot owner supplies an admitted server origin")
		Failures := { Count: 0 }
		Ids := []
		Loop 3
			Ids.Push(LLM_OllamaGenerate_Async("qwen2.5", "", "synthetic candidate", 0.1 * A_Index,
				(*) => 0, (*) => Failures.Count += 1, "", 8, false, "", "", 0, Concurrent))
		Body(Ids, Failures)
	} finally {
		; Retire every reservation before restoring: a deferred spawn that fires
		; later finds no owner and returns without writing or launching.
		for RequestId, Entry in _LLM_Ollama_Async.Clone() {
			Entry["cancelled"] := true
			_LLM_Ollama_CleanupCurlFiles(Entry)
			_LLM_Ollama_DeleteAsyncOwned(RequestId, Entry)
		}
		_LLM_Ollama_Async := Saved["async"], _LLM_Ollama_Pending := Saved["pending"]
		_LLM_Ollama_ActiveStreams := Saved["streams"], _LLM_Ollama_LastSweepTick := Saved["sweep_tick"]
		_LLM_AuxGeneration := Saved["generation"], _LLM_AuxOwners := Saved["owners"]
		_LLM_AuxCleanupDebt := Saved["debt"], _LLM_ManagedBootstrap := Saved["bootstrap"]
		LLM_OLLAMA_PORT := Saved["server_port"], LLM_OLLAMA_BASE_URL := Saved["origin"]
		LLM_OLLAMA_KEEP_ALIVE := Saved["keep_alive"]
		LLM_Defaults := HadDefaults ? SavedDefaults : unset
		Critical(PreviousCritical)
	}
}

; Concurrent candidates each take a slot of their own, and one cancel retires
; every one of them (each curl process the poll would otherwise keep).
_LCC_OllamaAdmitsCandidatesTogether() {
	_LCC_WithOllamaAdmissions(true, _Body)
	_Body(Ids, Failures) {
		global _LLM_Ollama_Async, _LLM_Ollama_Pending
		AssertEqual(3, _LLM_Ollama_Async.Count, "three concurrent candidates hold three slots at once")
		AssertEqual("", _LLM_Ollama_Pending, "none of them waits behind its siblings")
		AssertEqual(0, Failures.Count, "and none displaces another")
		for Id in Ids
			AssertTrue(_LLM_Ollama_Async.Has(Id), "each request owns its own slot")
		LLM_OllamaCancelAllAsync()
		for Id in Ids
			AssertTrue(_LLM_Ollama_Async[Id]["cancelled"], "one cancel retires every candidate")
	}
}
Test("Ollama multi-flight: concurrent candidates take their own slots and one cancel retires all",
	_LCC_OllamaAdmitsCandidatesTogether)

; The control: without the concurrent admission the transport stays single
; flight, so the same three requests coalesce behind the first.
_LCC_OllamaSingleFlightCoalesces() {
	_LCC_WithOllamaAdmissions(false, _Body)
	_Body(Ids, Failures) {
		global _LLM_Ollama_Async, _LLM_Ollama_Pending
		AssertEqual(1, _LLM_Ollama_Async.Count, "a buffered request keeps the single slot")
		AssertTrue(_LLM_Ollama_Pending is Map, "the newest waits behind it")
		AssertEqual(1, Failures.Count, "the displaced middle request fails once")
	}
}
Test("Ollama multi-flight: a request without the concurrent admission still coalesces",
	_LCC_OllamaSingleFlightCoalesces)
