; packages/services/ai/tests/windows/unit/prediction/flow/test_prediction_request_journal.ahk

; ==============================================================================
; MODULE: What a Prediction Request Leaves Behind (Windows)
; DESCRIPTION:
; The lines, the record and the calls of a prediction request where a step is
; skipped, fails or is told nothing: the journal still names what happened, and
; a request that is over leaves no trace.
;
; FEATURES & RATIONALE:
; 1. The fixtures are those of test_prediction_request_admission.ahk,
;    test_prediction_answer_sequence.ahk, test_prediction_fire_flow.ahk and
;    test_prediction_cache_and_floor.ahk.
;
; ROOT CAUSE ENCODED:
; An event lost because the focused window could not be read, or a local request
; that goes on after its answer came from the cache, is seen by nobody.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ The dispatch =======
; ===============================
; ===============================

_LXJ_Prepared() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		_LXF_Fire()
		AssertEqual(1, World.Logged("Prediction request #41 prepared — "), "the request says it is ready")
		AssertEqual(0, World.Logged(LXF_BUFFER), "without the text it was typed from")
	}
}
Test("LLM journal: a request says how much text it takes, never which", _LXJ_Prepared)

_LXJ_Postponed() {
	_LXA_Run(Map("request_plan", _LXF_Plan(Map("action", "defer", "delay_ms", 250))), _Body)
	_Body(World) {
		_LXF_Fire()
		AssertEqual(1, World.Logged("Prediction request #41 rate-floor deferred: remaining=250 ms."))
	}
}
Test("LLM journal: a request held by the floor says for how long", _LXJ_Postponed)

; An answer from the cache ends the local requests as it ends the remote ones.
_LXJ_CacheEndsLocalRequests() {
	for Row in [["the same text", LXF_BUFFER, " acheter du pain"], ["typed further", "Demain je vais", " au marché acheter"]]
		_LXA_Run(Map("min_request_interval_ms", 0), _Body.Bind(Row))
	_Body(Row, World) {
		_LXH_Remember(World, Row[2], [Row[3]])
		Ended := 0
		_AAG_WithFn(LLM_OllamaCancelAllAsync, (Self) => Ended += 1, () => _LXF_Fire())
		AssertEqual("http_cancel chain_timing final", World.Order(), Row[1] . ": precondition, the cache answers")
		AssertEqual(1, Ended, Row[1] . ": the local requests are ended too")
	}
}
Test("LLM journal: an answer from the cache ends the local requests", _LXJ_CacheEndsLocalRequests)

; Predictions switched off arm no timer, whatever the input.
_LXJ_OffArmsNothing() {
	for Enabled in [false, true]
		_LXA_Run(Map("enabled", Enabled, "debounce_ms", 300), _Body.Bind(Enabled))
	_Body(Enabled, World) {
		Decision := _LLM_Engine_PlanInput(Map("cause", "typing", "ends_word", true))
		AssertEqual(Enabled ? "arm" : "skip", Decision["action"], Enabled ? "switched on" : "switched off")
	}
}
Test("LLM journal: typing plans no request while predictions are off", _LXJ_OffArmsNothing)

; What each way of asking hands to the calls that answer it.
_LXJ_RequestRecord() {
	for Row in [["batch_advanced", _LLM_Engine_DispatchBatch, true], ["advanced", _LLM_Engine_DispatchVariant, false]]
		_LXA_Run(Map(), _Body.Bind(Row))
	_Body(Row, World) {
		Given := [], Text := "Bonjour à tous. " . LXF_BUFFER
		_AAG_WithFn(Row[2], (Self, State) => Given.Push(State),
			() => _LXF_Fire(Text, Map("profile_id", Row[1], "num_predictions", 2)))
		AssertEqual(1, Given.Length, Row[1])
		State := Given[1]
		AssertEqual(Text, State["ctx"])
		AssertEqual(LXF_BUFFER, State["ctx_tail"], "the last words are told apart")
		AssertEqual(Row[3], State["is_batch"], Row[1])
		AssertEqual(0, State["rewrite_edits"].Count, "nothing is erased yet")
		AssertEqual(0, State["dedup_stats"]["candidates"], "nothing is counted yet")
		AssertTrue(State["base_temp"] is Number)
	}
	; One prediction of a batch prompt still comes in the batch format.
	_LXA_Run(Map(), _Single)
	_Single(World) {
		Given := []
		_AAG_WithFn(_LLM_Engine_DispatchVariant, (Self, State) => Given.Push(State),
			() => _LXF_Fire(, Map("profile_id", "batch_advanced", "num_predictions", 1)))
		AssertTrue(Given[1]["is_batch"] == true, "its answer is read as a batch")
	}
}
Test("LLM journal: a request carries what its answers are read with", _LXJ_RequestRecord)

; The provider names a remote service: a local request has none.
_LXJ_LocalRequestHasNoProvider() {
	_LXA_Run(Map("backend", "ollama", "model", "qwen2.5:3b"), _Body)
	_Body(World) {
		Given := []
		_AAG_WithFn(_LLM_Engine_DispatchVariant, (Self, State) => Given.Push(State), () => _LXF_Fire())
		AssertEqual(1, Given.Length)
		AssertEqual("", Given[1]["provider"])
	}
}
Test("LLM journal: a local request names no provider", _LXJ_LocalRequestHasNoProvider)





; ==============================
; ==============================
; ======= 2/ The answers =======
; ==============================
; ==============================

; A transport may only know that its call failed.
_LXJ_FailureWithoutAReason() {
	for Streaming in [false, true]
		_LXD_Run(Map("streaming", Streaming), _Body)
	_Body(World, State, Calls) {
		_LLM_Engine_DispatchVariant(State)
		Calls[1]["fail"].Call()
		AssertEqual(1, World.Logged("Variant 1/2 failed (model model-a): ."), "no reason is made up")
		Calls[2]["fail"].Call()
		AssertEqual(1, World.Logged("Variant 2/2 failed (model model-a): ."), "nor for its retry")
	}
	_LXD_Run(Map(), _Direct)
	_Direct(World, State, Calls) {
		State["attempt_index"] := 2
		_LLM_Engine_OnVariantFail(State)
		AssertEqual(1, World.Logged("Variant 1/2 failed (model model-a): ."))
		World.Clear()
		State["in_flight"] := 1, State["partials"] := Map(), State["launching"] := true
		Cand := Map("id", 1, "settled", false, "streams", false, "temp", 0.4, "tokens", 40)
		_LLM_Engine_OnCandidateFail(State, Cand)
		AssertEqual(1, World.Logged("Candidate 1/2 failed (model model-a): ."))
	}
}
Test("LLM journal: a failure told without a reason is logged without one", _LXJ_FailureWithoutAReason)

; A partial of a request or a candidate that is over is not even read.
_LXJ_LatePartialsAreNotRead() {
	_LXD_Run(Map(), _Body)
	_Body(World, State, Calls) {
		State["partials"] := Map()
		Read := 0
		_AAG_WithFn(_LLM_Engine_ParsePartialRow, (Self, *) => (Read += 1, ""), _Play)
		AssertEqual(2, Read, "only the two partials still awaited are read")
		AssertEqual("", World.Order())
		_Play() {
			_LLM_Engine_OnStreamPartial(State, 1, "marché")
			_LLM_Engine_OnCandidatePartial(State, Map("id", 1, "settled", false), "marché")
			_LLM_Engine_OnCandidatePartial(State, Map("id", 1, "settled", true), "marché")
			_LXD_Supersede()
			_LLM_Engine_OnStreamPartial(State, 1, "marché")
			_LLM_Engine_OnCandidatePartial(State, Map("id", 1, "settled", false), "marché")
		}
	}
}
Test("LLM journal: a partial that comes too late is not read", _LXJ_LatePartialsAreNotRead)

; A first token is often a line break: with nothing to read, nothing is refused,
; however long the text before it.
_LXJ_BlankPartial() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		Long := ""
		Loop 2100
			Long .= "é"
		for Partial in ["`n", "`r`n", " `n `t"]
			AssertEqual("", _LLM_Engine_ParsePartialRow(Map("ctx", Long, "requested", 1), Partial))
		AssertEqual(0, World.Logged("] [LLM"), "a partial without a letter is no refused answer")
	}
}
Test("LLM journal: a partial made of line breaks is not told as a refusal", _LXJ_BlankPartial)

; Any word can be an answer.
_LXJ_AnyWord() {
	AssertEqual("mutated", _LLM_Engine_ParsePartialRow(Map("ctx", LXD_CONTEXT, "requested", 1), "mutated")["text"])
	AssertEqual("mutated", _LLM_Engine_SplitBatchBlocks("mutated")[1])
	AssertEqual("mutated", _LLM_Engine_TrimProfileLabel("mutated"))
	_LXA_Run(_LXC_Settings(), _Body)
	_Body(World) {
		AssertEqual("mutated", _LLM_Engine_ProfileLabel("", "mutated"), "a prompt the menu does not know goes by its id")
		Edit := Map("deletes", 2, "deleted_text", "au", "span", "vais au", "rewrite", true)
		_LXC_Paint(["mutated"], , , Map("mutated", Edit))
		AssertEqual(2, World.Last("show")["slots"][1].Deletes, "and its erasure goes with it")
	}
}
Test("LLM journal: no word is special in an answer or a name", _LXJ_AnyWord)

; Candidates that all fail at once: the request ends after the last was sent.
_LXJ_EndsAfterTheLastLaunch() {
	_LXD_Run(Map("requested", 2, "max_attempts", 2), _Body)
	_Body(World, State, Calls) {
		Steps := ""
		State["dispatch_fn"] := (Temp, OnSuccess, OnFail, Tokens := 0) => (Steps .= "sent ", OnFail.Call("refused"))
		_AAG_WithFn(_LLM_Engine_FinalizeRequest, (Self, *) => Steps .= "end ", () => _LLM_Engine_DispatchConcurrent(State))
		AssertEqual(1, StrSplit(Steps, "end").Length - 1, "the request ends once: " . Steps)
		AssertEqual("end ", SubStr(Steps, -4), "and after everything it sent: " . Steps)
		AssertEqual(1, World.Logged("Request #40: 2 candidates sent at once."))
	}
}
Test("LLM journal: a request whose candidates fail at once ends after the last one left", _LXJ_EndsAfterTheLastLaunch)





; ==========================
; ==========================
; ======= 3/ The end =======
; ==========================
; ==========================

; A request that is over writes nothing: no line, no event, no paint.
_LXJ_OverIsSilent() {
	for Slots in [["marché"], []]
		_LXD_Run(Map("slots", Slots), _Body)
	_Body(World, State, Calls) {
		global _Stub_LlmLogCalls, _Stub_LlmLogFailedCalls
		_LXD_Supersede()
		_LLM_Engine_FinalizeRequest(State)
		AssertEqual(0, World.Logged("] [LLM"), "a late end writes no line")
		AssertEqual(0, _Stub_LlmLogCalls.Length + _Stub_LlmLogFailedCalls.Length, "and no event")
		AssertEqual("", World.Order())
	}
}
Test("LLM journal: the late end of an older request is silent", _LXJ_OverIsSilent)

; The focused window may be gone: the event is still written, without a name.
_LXJ_EventWithoutAWindow() {
	for Slots in [["marché"], []]
		_LXD_Run(Map("slots", Slots, "total_tokens", 1), _Body)
	_Body(World, State, Calls) {
		global _Stub_LlmLogCalls, _Stub_LlmLogFailedCalls
		_AAG_WithFn(WIGetFocused, _LXJ_NoWindow, () => _LLM_Engine_FinalizeRequest(State))
		if State["slots"].Length {
			AssertEqual(1, _Stub_LlmLogCalls.Length)
			AssertEqual("", _Stub_LlmLogCalls[1].evt["app"])
			AssertEqual(1, _Stub_LlmLogCalls[1].evt["total_tokens"], "a single token counts")
		} else {
			AssertEqual(1, _Stub_LlmLogFailedCalls.Length)
			AssertEqual("", _Stub_LlmLogFailedCalls[1].evt["app"])
		}
	}
}
_LXJ_NoWindow(*) {
	throw TargetError("no window has the focus")
}
Test("LLM journal: an event is written even when no window has the focus", _LXJ_EventWithoutAWindow)

_LXJ_PromptWithoutAWindow() {
	_LXA_Run(Map("app_profile_overrides", Map("mutated", "translate", "slack", "rewrite")), _Body)
	_Body(World) {
		Named := ""
		_AAG_WithFn(WIGetFocused, _LXJ_NoWindow, () => Named := _LLM_Engine_ResolveProfileIdForApp("basic"))
		AssertEqual("basic", Named)
	}
}
Test("LLM journal: without a focused window the global prompt answers", _LXJ_PromptWithoutAWindow)

_LXJ_ChosenEntry() {
	Entries := [Map("Id", "first"), Map("Id", "mutated")]
	_LXA_Run(Map("api_entries", Entries), _Body)
	_Body(World) {
		global _LLM_Engine
		_LLM_Engine["api_entry_id"] := "mutated"
		AssertEqual("mutated", _LLM_Engine_GetActiveApiEntry()["Id"], "the account that was chosen")
		_LLM_Engine.Delete("api_entry_id")
		AssertEqual("first", _LLM_Engine_GetActiveApiEntry()["Id"], "the first one while none is chosen")
	}
}
Test("LLM journal: the chosen account answers, else the first", _LXJ_ChosenEntry)





; ============================
; ============================
; ======= 4/ The paint =======
; ============================
; ============================

; A caller that says nothing more paints the first of its slots at once.
_LXJ_BarePaint() {
	_LXA_Run(Map("active_request_signature", ""), _Body)
	_Body(World) {
		LLM_Engine_OnResults(["un", "deux"], LXD_CONTEXT)
		AssertEqual("un|deux", World.Last("show")["texts"], "no request is needed to paint")
		AssertEqual(1, World.Last("show")["active"])
		World.Clear()
		LLM_Engine_OnResults(["un"], LXD_CONTEXT, , , 40)
		AssertEqual("un", World.Last("show")["texts"], "nor a signature when the engine has none")
	}
	AssertEqual("m", _LXJ_Joined(_LLM_Engine_InfoBarParts("m")), "a bar told only the model shows only it")
}
_LXJ_Joined(Parts) {
	return _LLM_Engine_JoinInfoBarParts(Parts)
}
Test("LLM journal: a paint told only its slots shows them", _LXJ_BarePaint)

; An erasure that does not say what it is replaces the sentence.
_LXJ_UnnamedErasure() {
	_LXA_Run(_LXC_Settings(), _Body)
	_Body(World) {
		_LLM_Engine_RememberSlotDisplays("Je vais au ", Map("parc", Map("chunks", [], "nw", "read", "has_corrections", true)))
		for Row in [[Map(), ""], [Map("rewrite", true), ""], [Map("rewrite", false), "read"]] {
			Edit := Map("deletes", 2, "deleted_text", "au", "span", "vais au")
			for Key, Value in Row[1]
				Edit[Key] := Value
			_LXC_Paint(["parc"], , , Map("parc", Edit))
			AssertEqual(Row[2], World.Last("show")["slots"][1].NextWords, "erasure " . A_Index)
		}
	}
}
Test("LLM journal: an erasure is a rewrite unless it says otherwise", _LXJ_UnnamedErasure)
