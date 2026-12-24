; tests/unit/ai/prediction/test_prediction_answer_sequence.ahk

; ==============================================================================
; MODULE: Answers of a Prediction Request, One After Another (Windows)
; DESCRIPTION:
; Drives the sequential and batch dispatchers with a fake backend: what the
; tooltip port receives after each answer, in which order, what a late,
; duplicate, empty, partial or failed answer changes, how a failed call is
; retried, and how the token usage of the calls is added up.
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





; ===================================
; ===================================
; ======= 4/ Streamed answers =======
; ===================================
; ===================================

_LXD_StreamedRow() {
	_LXD_Run(Map("requested", 2, "max_attempts", 4, "streaming", true), _Body)
	_Body(World, State, Calls) {
		_LLM_Engine_DispatchVariant(State)
		Calls[1]["partial"].Call("  ")
		Calls[1]["partial"].Call("<think>hmm")
		AssertEqual("", World.Order(), "what cannot be typed yet is not shown")
		Calls[1]["partial"].Call("mar <thin")
		AssertEqual("mar@1", _LXD_Paints(World), "a tag still opening is kept out of the row")
		Calls[1]["ok"].Call("marché")
		World.Clear()
		AssertFalse(State.Has("stream_painted"), "the finished answer replaced the growing one")
		Calls[2]["partial"].Call("par")
		AssertEqual("marché|par@2", _LXD_Paints(World), "the second answer grows in its own row")
		AssertEqual(40, World.Last("show")["meta"]["offer_id"])
		AssertTrue(World.Last("show")["meta"]["render_guard"].Call())
		World.Clear()
		Calls[2]["fail"].Call("boom")
		AssertEqual("marché@1 > marché|★@1", _LXD_Paints(World), "a failed stream takes its row with it")
	}
}
Test("LLM stream: an answer grows in its own row and leaves with its failure", _LXD_StreamedRow)

; With nothing else to offer, the spinner replaces the failed stream's row.
_LXD_LoneStreamFails() {
	_LXD_Run(Map("streaming", true), _Body)
	_Body(World, State, Calls) {
		_LLM_Engine_DispatchVariant(State)
		Calls[1]["partial"].Call("mar")
		Calls[1]["fail"].Call("boom")
		AssertEqual("show loading", World.Order())
		Calls[2]["fail"].Call("boom")
		AssertEqual("show loading hide", World.Order(), "the row is withdrawn once")
	}
}
Test("LLM stream: a lone failed stream gives way to the spinner", _LXD_LoneStreamFails)

; Withdrawing keeps the erasure of the rows that stay.
_LXD_WithdrawKeepsErasures() {
	Edit := Map("span", "marcher", "deleted_text", "er", "deletes", 2)
	_LXD_Run(Map("slots", ["é ce soir"], "rewrite_edits", Map("é ce soir", Edit), "stream_painted", true), _Body)
	_Body(World, State, Calls) {
		_LLM_Engine_WithdrawStream(State)
		AssertEqual("é ce soir@1", _LXD_Paints(World))
		AssertEqual(2, World.Last("show")["slots"][1].Deletes)
		AssertEqual(40, World.Last("show")["meta"]["offer_id"])
		_LLM_Engine_WithdrawStream(State)
		State["stream_painted"] := false
		_LLM_Engine_WithdrawStream(State)
		AssertEqual("show", World.Order(), "nothing painted, nothing to withdraw")
	}
}
Test("LLM stream: withdrawing a row repaints the others with their erasures", _LXD_WithdrawKeepsErasures)

; Streaming needs a backend that streams.
_LXD_StreamingNeedsATransport() {
	_LXD_Run(Map("streaming", true, "dispatch_stream_fn", ""), _Body)
	_Body(World, State, Calls) {
		_LLM_Engine_DispatchVariant(State)
		AssertFalse(Calls[1]["stream"])
	}
}
Test("LLM stream: a backend that cannot stream is asked for the whole answer", _LXD_StreamingNeedsATransport)

; The rows before the streaming one are always there, even if empty.
_LXD_PartialPosition() {
	for Index, Row in [[["un"], 2, "un|mar@2"], [["un"], 3, "un||mar@3"], [[], 1, "mar@1"], [[], 3, "||mar@3"]]
		_LXD_Run(Map("requested", 3, "slots", Row[1]), _LXD_AssertPosition.Bind(Index, Row))
}
_LXD_AssertPosition(Index, Row, World, State, Calls) {
	_LLM_Engine_OnStreamPartial(State, Row[2], "mar")
	AssertEqual(Row[3], _LXD_Paints(World), "position " . Index)
	AssertEqual(1, State["stream_painted"])
}
Test("LLM stream: a partial is shown at the row of its candidate", _LXD_PartialPosition)

; A streamed correction erases too; a finished row keeps the erasure it had.
_LXD_PartialErasures() {
	Text := "Je vais au marcher"
	Partial := "TAIL_CORRECTED: Je vais au marché`nNEXT_WORDS: ce soir"
	Older := Map("span", "marcher", "deleted_text", "marcher", "deletes", 7)
	for Index, Row in [[Map(), 2], [Map("é ce soir", Older), 7]]
		_LXD_Run(Map("ctx", Text, "ctx_tail", Text, "rewrite_edits", Row[1]), _LXD_AssertPartialErasure.Bind(Index, Partial, Row[2]))
	_LXD_Run(Map("ctx", Text, "ctx_tail", Text, "slots", ["fini"], "rewrite_edits", Map("fini", Older)), _Beside)
	_Beside(World, State, Calls) {
		_LLM_Engine_OnStreamPartial(State, 2, Partial)
		Slots := World.Last("show")["slots"]
		AssertEqual("7 2", Slots[1].Deletes . " " . Slots[2].Deletes)
		State.Delete("rewrite_edits")
		_LLM_Engine_OnStreamPartial(State, 2, Partial)
		AssertEqual(2, World.Last("show")["slots"][2].Deletes, "with no finished erasure recorded")
	}
}
_LXD_AssertPartialErasure(Index, Partial, Deletes, World, State, Calls) {
	_LLM_Engine_OnStreamPartial(State, 1, Partial)
	AssertEqual("é ce soir@1", _LXD_Paints(World))
	AssertEqual(Deletes, World.Last("show")["slots"][1].Deletes, "erasure " . Index)
	AssertEqual(Index - 1, State["rewrite_edits"].Count, "a partial records nothing for later")
}
Test("LLM stream: a partial correction carries the erasure it needs", _LXD_PartialErasures)

; Reading a partial can log, and a keystroke may come in meanwhile.
_LXD_SupersededWhileReading() {
	_LXD_Run(Map("requested", 2, "is_batch", true, "ctx_tail", "ailleurs"), _Body)
	_Body(World, State, Calls) {
		Partial := "REWRITE: Ailleurs.`n===`nmarché"
		_LLM_Engine_OnStreamPartial(State, 1, Partial)
		AssertEqual("marché@1", Trim(StrReplace(_LXD_Paints(World), " ", "")), "precondition: the partial is readable")
		AssertEqual(1, World.Logged("Rewrite refused"), "precondition: reading it logs a refusal")
		World.Clear()
		World.DuringLog := (Line) => _LXD_Supersede()
		_LLM_Engine_OnStreamPartial(State, 1, Partial)
		AssertEqual("", World.Order())
	}
}
Test("LLM stream: a partial superseded while it is read is not shown", _LXD_SupersededWhileReading)

_LXD_PartialReading() {
	Bare := Map("ctx", LXD_CONTEXT, "requested", 1)
	for Index, Row in [["", ""], ["   `n", ""], ["<think>plan", ""], ["...", ""], ["marché", "marché"], ["marché <thi", "marché"]] {
		Read := _LLM_Engine_ParsePartialRow(Bare, Row[1])
		AssertEqual(Row[2], (Read is Map) ? Read["text"] : Read, "partial " . Index)
	}
	; Fifteen words at most when the state sets no limit.
	Long := "a b c d e f g h i j k l m n o p q"
	AssertEqual("a b c d e f g h i j k l m n o", _LLM_Engine_ParsePartialRow(Bare, Long)["text"])
	Limited := Map("ctx", LXD_CONTEXT, "requested", 1, "max_words", 2, "min_words", 2)
	AssertEqual("a b", _LLM_Engine_ParsePartialRow(Limited, Long)["text"])
	AssertEqual("", _LLM_Engine_ParsePartialRow(Limited, "marché"), "below the word floor")
	; The tail decides the leading space; without one the context does.
	AssertEqual(" marché", _LLM_Engine_ParsePartialRow(Map("ctx", LXD_CONTEXT, "ctx_tail", "au", "requested", 1), "marché")["text"])
	; Only a batch holds several predictions; the last one is growing.
	Several := "marché`n===`nparc`n===`ncinéma"
	AssertEqual("parc", _LLM_Engine_ParsePartialRow(Map("ctx", LXD_CONTEXT, "requested", 2, "is_batch", true), Several)["text"])
	AssertEqual("marché", _LLM_Engine_ParsePartialRow(Map("ctx", LXD_CONTEXT, "requested", 2, "is_batch", false), Several)["text"])
	AssertEqual("marché", _LLM_Engine_ParsePartialRow(Map("ctx", LXD_CONTEXT, "requested", 2), Several)["text"])
	AssertEqual(0, _LLM_Engine_ParsePartialRow(Bare, "marché")["edits"].Count, "a continuation erases nothing")
}
Test("LLM stream: a partial is read as the final answer would be", _LXD_PartialReading)





; ================================
; ================================
; ======= 5/ Batch answers =======
; ================================
; ================================

_LXD_BatchAnswer() {
	_LXD_Run(Map("requested", 3, "is_batch", true), _Body)
	_Body(World, State, Calls) {
		global _Stub_LlmLogCalls
		_LLM_Engine_DispatchBatch(State)
		AssertEqual("0.90", Calls[1]["temp"], "a batch runs at the request's own temperature")
		AssertEqual("", World.Order(), "the spinner stays until the answer")
		Calls[1]["ok"].Call("marché`n===`nmarché`n===`nparc", Map("total_tokens", 9))
		AssertEqual("marché|parc@1!", _LXD_Paints(World))
		AssertEqual(1, World.Logged("Prediction summary [batch]: requested=3, candidates=3, duplicates=1, kept=2."))
		AssertEqual(9, _Stub_LlmLogCalls[1].evt["total_tokens"])
		AssertEqual(1, Calls.Length, "a short batch is not completed by another call")
	}
}
Test("LLM batch: the distinct predictions of one answer are shown together", _LXD_BatchAnswer)

; The provider's verdict reaches the log when it says something.
_LXD_BatchFailures() {
	for Index, Row in [
			[Map("message", "quota", "status", 402, "reason", "http_402"), "(reason=http_402, status=402): quota."],
			[Map("message", "quota"), "(reason=request_failed, status=0): quota."],
			[Map("status", 1), "(reason=request_failed, status=1): ."],
			[Map("status", 402.0, "message", 5, "reason", 5), "(reason=request_failed, status=402): ."],
			[Map("status", 0, "message", ""), ""], [Map("status", "402"), ""], [Map("message", 5), ""],
			[Map(), ""], ["boom", ""]]
		_LXD_Run(Map("requested", 2, "is_batch", true, "slots", ["older"],
			"dedup_stats", Map("candidates", 4, "duplicates", 1, "kept", 3)), _LXD_AssertBatchFailure.Bind(Index, Row))
}
_LXD_AssertBatchFailure(Index, Row, World, State, Calls) {
	global _Stub_LlmLogFailedCalls
	_LLM_Engine_DispatchBatch(State)
	World.Tooltip.ShowLoading(Map())
	Calls[1]["fail"].Call(Row[1])
	AssertEqual(Row[2] == "" ? 0 : 1, World.Logged("Batch prediction failed"), "report of failure " . Index)
	if (Row[2] != "")
		AssertEqual(1, World.Logged("Batch prediction failed " . Row[2]), "wording of failure " . Index)
	AssertEqual("loading hide", World.Order())
	AssertEqual(1, Calls.Length, "a failed batch is not asked again")
	AssertEqual(0, State["slots"].Length)
	AssertEqual(0, State["dedup_stats"]["candidates"] + State["dedup_stats"]["kept"])
	AssertEqual(1, _Stub_LlmLogFailedCalls.Length)
}
Test("LLM batch: a failure is reported with the provider's words and not retried", _LXD_BatchFailures)

_LXD_BatchBlocks() {
	for Index, Row in [["", 0, ""], ["a", 0, "a"], ["ab===cd", 0, "ab|cd"], [" a `n===`t b `r`n===", 0, "a|b"],
			["a===b===c", 2, "a|b"], ["a===b===c", 1, "a"], ["a===b===c", 3, "a|b|c"], ["a======b", 0, "a|b"],
			["un`ndeux===trois", 0, "un`ndeux|trois"], ["===", 0, "==="]] {
		Text := ""
		for Position, Block in _LLM_Engine_SplitBatchBlocks(Row[1], Row[2])
			Text .= (Position == 1 ? "" : "|") . Block
		AssertEqual(Row[3], Text, "batch text " . Index)
	}
	AssertEqual(0, _LLM_Engine_SplitBatchBlocks("").Length)
	AssertEqual("", _LLM_Engine_SplitBatchBlocks(" `t`r`n")[1], "a blank answer is one blank block")
}
Test("LLM batch: the answer is cut at its separators", _LXD_BatchBlocks)





; ==============================
; ==============================
; ======= 6/ Token usage =======
; ==============================
; ==============================

; "prompt completion total cost" of a state.
_LXD_Usage(State) {
	return State["prompt_tokens"] . " " . State["completion_tokens"] . " " . State["total_tokens"]
		. " " . Format("{:.2f}", State["est_cost_usd"])
}

_LXD_UsageAddsUp() {
	State := Map()
	_LLM_Engine_AccumulateUsage(State, "")
	AssertEqual(0, State.Count, "a backend that reports nothing adds nothing")
	_LLM_Engine_AccumulateUsage(State, Map())
	AssertEqual("0 0 0 0.00", _LXD_Usage(State), "what a report leaves out counts for nothing")
	_LLM_Engine_AccumulateUsage(State, Map("prompt_tokens", 7, "completion_tokens", 3, "total_tokens", 10, "est_cost_usd", 0.5))
	_LLM_Engine_AccumulateUsage(State, Map("prompt_tokens", 5, "completion_tokens", 2, "total_tokens", 7, "est_cost_usd", 0.25))
	AssertEqual("12 5 17 0.75", _LXD_Usage(State))
}
Test("LLM usage: the calls of a request are added up", _LXD_UsageAddsUp)

; A sum no integer holds is unknown for the rest of the request, alone.
_LXD_UsageOverflow() {
	Largest := 0x7FFFFFFFFFFFFFFF
	State := Map("prompt_tokens", Largest - 5, "est_cost_usd", 1.0)
	_LLM_Engine_AccumulateUsage(State, Map("prompt_tokens", 5, "total_tokens", 1))
	AssertEqual(Largest, State["prompt_tokens"], "the largest count is still a count")
	_LLM_Engine_AccumulateUsage(State, Map("prompt_tokens", 1, "total_tokens", 1))
	AssertEqual(0, State["prompt_tokens"])
	_LLM_Engine_AccumulateUsage(State, Map("prompt_tokens", 3, "total_tokens", 1))
	AssertEqual("0 0 3 1.00", _LXD_Usage(State), "unknown once is unknown to the end, the other fields go on")
}
Test("LLM usage: a total that cannot be represented stays unknown", _LXD_UsageOverflow)

_LXD_CostRefusals() {
	for Index, Row in [[0.5, "0.25"], [0.5, -1], ["0.5", 0.25], [-1, 0.25], [1.7e308, 1.7e308]] {
		State := Map("est_cost_usd", Row[1])
		_LLM_Engine_AccumulateUsage(State, Map("est_cost_usd", Row[2], "total_tokens", 4))
		AssertEqual("0 0 4 0.00", _LXD_Usage(State), "cost " . Index)
		_LLM_Engine_AccumulateUsage(State, Map("est_cost_usd", 0.25, "total_tokens", 4))
		AssertEqual("0 0 8 0.00", _LXD_Usage(State), "after cost " . Index)
	}
}
Test("LLM usage: a cost that is not a price makes the total unknown", _LXD_CostRefusals)
