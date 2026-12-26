; tests/unit/ai/prediction/flow/test_prediction_answer_sequence.ahk

; ==============================================================================
; MODULE: Answers of a Prediction Request, One After Another (Windows)
; DESCRIPTION:
; Drives the sequential dispatcher with a fake backend: what the tooltip port
; receives after each answer, in which order, what a late, duplicate, empty or
; failed answer changes, and how a failed call is retried.
;
; FEATURES & RATIONALE:
; 1. The fixture is that of test_prediction_request_admission.ahk. A scenario
;    owns the request state and answers the recorded calls itself.
; 2. Its context ends with a space, so a "basic" answer is typed as it is.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Shared fixture =======
; =================================
; =================================

; The text request 40 completes.
global LXD_CONTEXT := "Je vais au "

/**
 * Runs Body(World, State, Calls) on request 40, whose calls are recorded.
 * @param {Map} Extra State keys laid over one buffered prediction.
 * @param {Func} Body The scenario.
 */
_LXD_Run(Extra, Body) {
	_LXA_Run(Map("active_request_signature", "current", "request_accept_source",
		Map("request_id", 40, "hwnd", A_ScriptHwnd, "control", 7, "app_name", "editor.exe")), _Inner)
	_Inner(World) {
		Calls := []
		Plain(Temp, OnSuccess, OnFail, Tokens := "planned") {
			Calls.Push(Map("temp", Format("{:.2f}", Temp), "tokens", Tokens, "stream", false,
				"ok", OnSuccess, "fail", OnFail))
		}
		Streamed(Temp, OnPartial, OnSuccess, OnFail) {
			Calls.Push(Map("temp", Format("{:.2f}", Temp), "tokens", "planned", "stream", true,
				"partial", OnPartial, "ok", OnSuccess, "fail", OnFail))
		}
		State := Map("request_id", 40, "semantic_signature", "current", "backend", "api", "model", "model-a",
			"provider", "openai", "system_prompt", "Go on", "slots", [], "requested", 1, "attempt_index", 1,
			"max_attempts", 2, "base_temp", 0.9, "user_temp", 0.4, "auto_raise", true,
			"ctx", LXD_CONTEXT, "ctx_tail", LXD_CONTEXT, "min_words", 1, "max_words", 5, "is_batch", false,
			"dedup_stats", LLM_ApiCommon_NewDedupStats(), "rewrite_edits", Map(),
			"dispatch_fn", Plain, "dispatch_stream_fn", Streamed, "streaming", false,
			"call_tokens", 40, "show_all_at_once", false, "request_start", A_TickCount)
		for Key, Value in Extra
			State[Key] := Value
		Body(World, State, Calls)
	}
}

; The paints so far, one "texts@active" each; a final one ends with "!".
_LXD_Paints(World) {
	Text := ""
	for Entry in World.Journal {
		if (Entry["kind"] == "show" || Entry["kind"] == "final")
			Text .= (Text == "" ? "" : " > ") . Entry["texts"] . "@" . Entry["active"] . (Entry["kind"] == "final" ? "!" : "")
	}
	return Text
}

; A newer request takes over.
_LXD_Supersede() {
	global _LLM_Engine
	_LLM_Engine["request_id"] := 41
}

; Runs Body with the retry policy of inference.json changed.
_LXD_WithMultiplier(Multiplier, Body) {
	global _LLM_COMMON_INFERENCE
	Shipped := _LLM_Common_GetInference()
	Changed := Shipped.Clone(), Changed["retry"] := Shipped["retry"].Clone()
	Changed["retry"]["max_multiplier"] := Multiplier
	try {
		_LLM_COMMON_INFERENCE := Changed
		Body()
	} finally {
		_LLM_COMMON_INFERENCE := Shipped
	}
}





; ==============================================
; ==============================================
; ======= 2/ One candidate after another =======
; ==============================================
; ==============================================

_LXD_ThreeAnswers() {
	_LXD_Run(Map("requested", 3, "max_attempts", 6), _Body)
	_Body(World, State, Calls) {
		_LLM_Engine_DispatchVariant(State)
		AssertEqual("", World.Order(), "nothing replaces the spinner before an answer")
		AssertEqual(1, Calls.Length)
		Calls[1]["ok"].Call("marché")
		AssertEqual("marché@1 > marché|★@1", _LXD_Paints(World), "the next row waits for its answer")
		AssertEqual(2, Calls.Length)
		Meta := World.Last("show")["meta"]
		AssertEqual(40, Meta["offer_id"])
		AssertTrue(Meta["render_guard"].Call())
		World.Clear()
		Calls[2]["ok"].Call("parc")
		AssertEqual("marché|parc@2 > marché|parc|★@1", _LXD_Paints(World), "the row that just arrived is active")
		World.Clear()
		Calls[3]["ok"].Call("cinéma")
		AssertEqual("marché|parc|cinéma@1 > marché|parc|cinéma@1!", _LXD_Paints(World), "complete, the first row is active")
		AssertEqual(3, Calls.Length)
		AssertEqual("0.40 0.52 0.64", Calls[1]["temp"] . " " . Calls[2]["temp"] . " " . Calls[3]["temp"])
		for Call in Calls
			AssertEqual("planned", Call["tokens"], "a first attempt keeps the planned budget")
		AssertEqual(1, World.Logged("Prediction summary [sequential]: requested=3, "))
	}
}
Test("LLM sequence: each answer is painted, then the next is asked", _LXD_ThreeAnswers)

; The usage of every call is billed to the request, its rejected answers too.
_LXD_SequenceUsage() {
	_LXD_Run(Map("requested", 2, "max_attempts", 4), _Body)
	_Body(World, State, Calls) {
		global _Stub_LlmLogCalls
		_LLM_Engine_DispatchVariant(State)
		Calls[1]["ok"].Call("marché", Map("total_tokens", 5))
		Calls[2]["ok"].Call("", Map("total_tokens", 2))
		Calls[3]["ok"].Call("parc", Map("total_tokens", 4))
		AssertEqual(11, _Stub_LlmLogCalls[1].evt["total_tokens"])
	}
}
Test("LLM sequence: the usage of each call reaches the statistics", _LXD_SequenceUsage)

; Two predictions that differ by case are two; the same one is asked again.
_LXD_DuplicateAnswers() {
	_LXD_Run(Map("requested", 3, "max_attempts", 6), _Body)
	_Body(World, State, Calls) {
		_LLM_Engine_DispatchVariant(State)
		for Position, Answer in ["Paris", "Paris", "paris"]
			Calls[Position]["ok"].Call(Answer)
		AssertEqual("Paris|paris|★@1", World.Last("show")["texts"] . "@" . World.Last("show")["active"],
			"never more rows than were asked for")
		AssertEqual("planned", Calls[3]["tokens"], "a duplicate is no failure: the ladder goes on")
		AssertEqual("0.64", Calls[3]["temp"])
		Calls[4]["ok"].Call("Rome")
		AssertEqual("Paris|paris|Rome", World.Last("final")["texts"])
		AssertEqual(1, World.Logged(", kept=3."))
	}
}
Test("LLM sequence: a repeated answer takes no row and another is asked", _LXD_DuplicateAnswers)

_LXD_SlotKeeping() {
	State := Map("slots", ["Paris"], "dedup_stats", LLM_ApiCommon_NewDedupStats())
	AssertTrue(_LLM_Engine_KeepSlot(State, "paris") == true)
	AssertTrue(_LLM_Engine_KeepSlot(State, "Paris") == false)
	AssertTrue(_LLM_Engine_KeepSlot(State, "Rome") == true)
	AssertEqual(3, State["slots"].Length)
	Stats := State["dedup_stats"]
	AssertEqual("3 1 2", Stats["candidates"] . " " . Stats["duplicates"] . " " . Stats["kept"])
}
Test("LLM sequence: duplicates are counted, and case makes a difference", _LXD_SlotKeeping)

; Rows without text do not count as an answer worth replacing the spinner.
_LXD_PreviewOfEmptyRows() {
	for Index, Row in [[[""], ""], [["★"], ""], [["", "parc"], "|parc|★@2"], [["★", "parc"], "★|parc|★@2"], [["parc", ""], "parc||★@1"]]
		_LXD_Run(Map("requested", 3, "max_attempts", 6, "attempt_index", 3, "slots", Row[1]), _LXD_AssertPreview.Bind(Index, Row[2]))
}
_LXD_AssertPreview(Index, Expected, World, State, Calls) {
	_LLM_Engine_DispatchVariant(State)
	AssertEqual(Expected, _LXD_Paints(World), "preview " . Index)
	AssertEqual(1, Calls.Length)
}
Test("LLM sequence: the preview points at the first row that has text", _LXD_PreviewOfEmptyRows)

_LXD_AllAtOnce() {
	_LXD_Run(Map("requested", 2, "max_attempts", 4, "show_all_at_once", true, "streaming", true), _Body)
	_Body(World, State, Calls) {
		_LLM_Engine_DispatchVariant(State)
		Calls[1]["partial"].Call("marché")
		Calls[1]["ok"].Call("marché")
		AssertEqual("", World.Order(), "nothing is shown before the last answer")
		Calls[2]["ok"].Call("parc")
		AssertEqual("chain_timing final", World.Order())
	}
	; A state that says nothing about it shows each answer.
	_LXD_Run(Map("requested", 2, "max_attempts", 4, "streaming", true), _Progressive)
	_Progressive(World, State, Calls) {
		State.Delete("show_all_at_once")
		_LLM_Engine_DispatchVariant(State)
		Calls[1]["partial"].Call("mar")
		Calls[1]["ok"].Call("marché")
		AssertEqual("mar@1 > marché@1 > marché|★@1", _LXD_Paints(World))
	}
}
Test("LLM sequence: all at once shows the final set only", _LXD_AllAtOnce)

; The answer of an older request changes nothing.
_LXD_LateAnswers() {
	_LXD_Run(Map("requested", 2, "max_attempts", 4, "streaming", true), _Body)
	_Body(World, State, Calls) {
		_LLM_Engine_DispatchVariant(State)
		_LXD_Supersede()
		Usage := Map("prompt_tokens", 5)
		Calls[1]["partial"].Call("marché")
		Calls[1]["ok"].Call("marché", Usage)
		Calls[1]["fail"].Call("http 500")
		_LLM_Engine_DispatchVariant(State)
		_LLM_Engine_DispatchBatch(State)
		_LLM_Engine_OnBatchSuccess(State, "marché", Usage)
		_LLM_Engine_OnBatchFail(State, Map("message", "quota"))
		_LLM_Engine_FinalizeRequest(State)
		AssertEqual("", World.Order(), "no paint, no spinner, nothing hidden")
		AssertEqual(1, Calls.Length, "and no further call")
		AssertEqual(0, State["slots"].Length)
		AssertFalse(State.Has("prompt_tokens"), "its usage is not billed to a request")
		AssertTrue(State["streaming"])
		AssertEqual(1, World.Logged("Variant success ignored — superseded by newer typing."))
		AssertEqual(1, World.Logged("Variant failure ignored — superseded by newer typing."))
		AssertEqual(2, World.Lines.Length, "nothing else is reported")
	}
}
Test("LLM sequence: late answers of an older request are ignored", _LXD_LateAnswers)

; A correction is acceptable at every stage, so each paint carries its erasure.
_LXD_CorrectionsKeepTheirErasure() {
	_LXD_Run(Map("requested", 2, "max_attempts", 4, "ctx", "Je vais au marcher", "ctx_tail", "Je vais au marcher"), _Body)
	_Body(World, State, Calls) {
		global _LLM_Engine
		_LLM_Engine["last_ctx"] := "older", _LLM_Engine["last_results"] := ["older"]
		_LLM_Engine["last_result"] := "older", _LLM_Engine["last_semantic_signature"] := "older"
		_LLM_Engine_DispatchVariant(State)
		Calls[1]["ok"].Call("TAIL_CORRECTED: Je vais au marché`nNEXT_WORDS: ce soir")
		AssertEqual("é ce soir@1 > é ce soir|★@1", _LXD_Paints(World))
		for Entry in World.Journal {
			if (Entry["kind"] == "show")
				AssertEqual(2, Entry["slots"][1].Deletes, "the two letters it replaces")
		}
		Calls[2]["ok"].Call("TAIL_CORRECTED: Je vais au marcher`nNEXT_WORDS: demain")
		AssertEqual(2, World.Last("final")["slots"][1].Deletes)
		AssertEqual("", _LLM_Engine["last_ctx"], "an answer that erases text is not kept for later")
		AssertEqual(0, _LLM_Engine["last_results"].Length)
		AssertEqual("", _LLM_Engine["last_result"])
		AssertEqual("", _LLM_Engine["last_semantic_signature"])
	}
}
Test("LLM sequence: a correction carries its erasure on every paint and is not cached", _LXD_CorrectionsKeepTheirErasure)





; =======================================
; =======================================
; ======= 3/ Failures and retries =======
; =======================================
; =======================================

; Each retry is longer and warmer than the call it replaces.
_LXD_RetriesUntilTheBudgetEnds() {
	_LXD_Run(Map("max_attempts", 3, "streaming", true), _Body)
	_Body(World, State, Calls) {
		global _Stub_LlmLogFailedCalls
		_LLM_Engine_DispatchVariant(State)
		World.Tooltip.ShowLoading(Map())
		World.Clear()
		AssertTrue(Calls[1]["stream"])
		Calls[1]["fail"].Call("boom")
		AssertFalse(State["streaming"], "the request streams no more")
		AssertFalse(Calls[2]["stream"], "a retry never streams")
		AssertEqual(45, Calls[2]["tokens"])
		AssertEqual("0.58", Calls[2]["temp"])
		AssertEqual(1, World.Logged("Streaming failed — retrying without streaming."))
		AssertEqual(1, World.Logged("Variant 1/3 failed (model model-a): boom."))
		AssertEqual(1, World.Logged("Variant 2/3 retries with 45 tokens at temperature 0.58."))
		Calls[2]["ok"].Call("")
		AssertEqual(50, Calls[3]["tokens"], "an empty answer is retried like a failure")
		AssertEqual("0.76", Calls[3]["temp"])
		AssertEqual("@1", _LXD_Paints(World), "an empty answer leaves no row to accept")
		World.Clear()
		Calls[3]["fail"].Call()
		AssertEqual(1, World.Logged("Variant 3/3 failed (model model-a): ."), "a failure without a reason has none")
		AssertEqual(3, Calls.Length, "the budget is spent")
		AssertEqual("hide", World.Order(), "and what was shown goes")
		AssertEqual(1, _Stub_LlmLogFailedCalls.Length)
	}
}
Test("LLM retry: a failed call is asked again, longer and warmer, until the budget ends", _LXD_RetriesUntilTheBudgetEnds)

; After a retry that worked, the ladder goes on with the planned budget, and
; without streaming.
_LXD_LadderResumesAfterARetry() {
	_LXD_Run(Map("requested", 2, "max_attempts", 4, "streaming", true), _Body)
	_Body(World, State, Calls) {
		_LLM_Engine_DispatchVariant(State)
		Calls[1]["fail"].Call(Map("message", "cut"))
		AssertEqual(1, World.Logged("Variant 1/4 failed (model model-a): cut."))
		Calls[2]["ok"].Call("marché")
		AssertEqual("0.64", Calls[3]["temp"])
		AssertEqual("planned", Calls[3]["tokens"])
		AssertFalse(Calls[3]["stream"])
		Calls[3]["fail"].Call(Map("status", 500))
		AssertEqual(1, World.Logged("Variant 3/4 failed (model model-a): ."))
		AssertEqual(1, World.Logged("Streaming failed"), "said once")
		AssertEqual(45, Calls[4]["tokens"])
		AssertEqual("0.82", Calls[4]["temp"], "warmer than the call it replaces")
		Calls[4]["ok"].Call("parc")
		AssertEqual("marché|parc", World.Last("final")["texts"])
	}
}
Test("LLM retry: the ladder resumes where it was after a retry", _LXD_LadderResumesAfterARetry)

; One answer out of two is still an answer.
_LXD_PartialSuccess() {
	_LXD_Run(Map("requested", 2, "max_attempts", 2), _Body)
	_Body(World, State, Calls) {
		_LLM_Engine_DispatchVariant(State)
		Calls[1]["ok"].Call("marché")
		Calls[2]["fail"].Call("boom")
		AssertEqual("marché", World.Last("final")["texts"])
		AssertEqual(2, Calls.Length)
	}
}
Test("LLM retry: what was answered is shown when the budget ends", _LXD_PartialSuccess)

_LXD_RefusedCredential() {
	_LXD_Run(Map("requested", 2, "max_attempts", 4), _Body)
	_Body(World, State, Calls) {
		_LLM_Engine_DispatchVariant(State)
		Calls[1]["ok"].Call("marché")
		Calls[2]["fail"].Call(Map("status", 401, "message", "no"))
		AssertEqual(2, Calls.Length, "a refused key is not tried again")
		AssertEqual("marché", World.Last("final")["texts"], "what was answered before is kept")
		AssertEqual(1, World.Logged("Prediction stopped: the credential was refused (no retry)."))
		AssertEqual(5, State["attempt_index"])
	}
}
Test("LLM retry: a refused credential ends the request", _LXD_RefusedCredential)

; A state that records no budget is retried as it was planned.
_LXD_RetryWithoutABudget() {
	_LXD_Run(Map(), _Body)
	_Body(World, State, Calls) {
		State.Delete("call_tokens")
		_LLM_Engine_DispatchVariant(State)
		AssertFalse(State.Has("sent_tokens"))
		Calls[1]["fail"].Call("boom")
		AssertEqual("planned", Calls[2]["tokens"])
		AssertEqual("0.52", Calls[2]["temp"])
	}
}
Test("LLM retry: without a recorded budget the ladder simply goes on", _LXD_RetryWithoutABudget)

; inference.json allows two attempts per prediction.
_LXD_AttemptBudget() {
	AssertEqual(2, _LLM_Engine_MaxAttempts(1))
	AssertEqual(6, _LLM_Engine_MaxAttempts(3))
	_LXD_WithMultiplier(1, () => AssertEqual(3, _LLM_Engine_MaxAttempts(3)))
	_LXD_WithMultiplier(0, () => AssertEqual(3, _LLM_Engine_MaxAttempts(3), "each prediction is asked at least once"))
	_LXD_WithMultiplier(5, () => AssertEqual(10, _LLM_Engine_MaxAttempts(2)))
}
Test("LLM retry: the policy multiplies the attempts, never below one each", _LXD_AttemptBudget)
