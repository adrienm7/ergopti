; tests/unit/ai/prediction/flow/test_prediction_stream_and_batch.ahk

; ==============================================================================
; MODULE: Streamed Answers, Batch Answers and Their Usage (Windows)
; DESCRIPTION:
; A streamed answer grows in its own row and leaves with its failure; a batch
; answer is cut into its predictions, or reported with the words of the
; provider; the token usage of the calls is added up field by field.
;
; FEATURES & RATIONALE:
; 1. The fixtures are those of test_prediction_request_admission.ahk and
;    test_prediction_answer_sequence.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Streamed answers =======
; ===================================
; ===================================

_LXB_StreamedRow() {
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
Test("LLM stream: an answer grows in its own row and leaves with its failure", _LXB_StreamedRow)

; With nothing else to offer, the spinner replaces the failed stream's row.
_LXB_LoneStreamFails() {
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
Test("LLM stream: a lone failed stream gives way to the spinner", _LXB_LoneStreamFails)

; Withdrawing keeps the erasure of the rows that stay.
_LXB_WithdrawKeepsErasures() {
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
Test("LLM stream: withdrawing a row repaints the others with their erasures", _LXB_WithdrawKeepsErasures)

; Streaming needs a backend that streams.
_LXB_StreamingNeedsATransport() {
	_LXD_Run(Map("streaming", true, "dispatch_stream_fn", ""), _Body)
	_Body(World, State, Calls) {
		_LLM_Engine_DispatchVariant(State)
		AssertFalse(Calls[1]["stream"])
	}
}
Test("LLM stream: a backend that cannot stream is asked for the whole answer", _LXB_StreamingNeedsATransport)

; The rows before the streaming one are always there, even if empty.
_LXB_PartialPosition() {
	for Index, Row in [[["un"], 2, "un|mar@2"], [["un"], 3, "un||mar@3"], [[], 1, "mar@1"], [[], 3, "||mar@3"]]
		_LXD_Run(Map("requested", 3, "slots", Row[1]), _LXB_AssertPosition.Bind(Index, Row))
}
_LXB_AssertPosition(Index, Row, World, State, Calls) {
	_LLM_Engine_OnStreamPartial(State, Row[2], "mar")
	AssertEqual(Row[3], _LXD_Paints(World), "position " . Index)
	AssertEqual(1, State["stream_painted"])
}
Test("LLM stream: a partial is shown at the row of its candidate", _LXB_PartialPosition)

; A streamed correction erases too; a finished row keeps the erasure it had.
_LXB_PartialErasures() {
	Text := "Je vais au marcher"
	Partial := "TAIL_CORRECTED: Je vais au marché`nNEXT_WORDS: ce soir"
	Older := Map("span", "marcher", "deleted_text", "marcher", "deletes", 7)
	for Index, Row in [[Map(), 2], [Map("é ce soir", Older), 7]]
		_LXD_Run(Map("ctx", Text, "ctx_tail", Text, "rewrite_edits", Row[1]), _LXB_AssertPartialErasure.Bind(Index, Partial, Row[2]))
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
_LXB_AssertPartialErasure(Index, Partial, Deletes, World, State, Calls) {
	_LLM_Engine_OnStreamPartial(State, 1, Partial)
	AssertEqual("é ce soir@1", _LXD_Paints(World))
	AssertEqual(Deletes, World.Last("show")["slots"][1].Deletes, "erasure " . Index)
	AssertEqual(Index - 1, State["rewrite_edits"].Count, "a partial records nothing for later")
}
Test("LLM stream: a partial correction carries the erasure it needs", _LXB_PartialErasures)

; Reading a partial can log, and a keystroke may come in meanwhile.
_LXB_SupersededWhileReading() {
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
Test("LLM stream: a partial superseded while it is read is not shown", _LXB_SupersededWhileReading)

_LXB_PartialReading() {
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
	AssertEqual("marché", _LLM_Engine_ParsePartialRow(Map("ctx", LXD_CONTEXT, "ctx_tail", "au", "requested", 1), "marché")["text"])
	; Only a batch holds several predictions; the last one is growing.
	Several := "marché`n===`nparc`n===`ncinéma"
	AssertEqual("parc", _LLM_Engine_ParsePartialRow(Map("ctx", LXD_CONTEXT, "requested", 2, "is_batch", true), Several)["text"])
	AssertEqual("marché", _LLM_Engine_ParsePartialRow(Map("ctx", LXD_CONTEXT, "requested", 2, "is_batch", false), Several)["text"])
	AssertEqual("marché", _LLM_Engine_ParsePartialRow(Map("ctx", LXD_CONTEXT, "requested", 2), Several)["text"])
	AssertEqual(0, _LLM_Engine_ParsePartialRow(Bare, "marché")["edits"].Count, "a continuation erases nothing")
}
Test("LLM stream: a partial is read as the final answer would be", _LXB_PartialReading)





; ================================
; ================================
; ======= 2/ Batch answers =======
; ================================
; ================================

_LXB_BatchAnswer() {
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
Test("LLM batch: the distinct predictions of one answer are shown together", _LXB_BatchAnswer)

; The provider's verdict reaches the log when it says something.
_LXB_BatchFailures() {
	for Index, Row in [
			[Map("message", "quota", "status", 402, "reason", "http_402"), "(reason=http_402, status=402): quota."],
			[Map("message", "quota"), "(reason=request_failed, status=0): quota."],
			[Map("status", 1), "(reason=request_failed, status=1): ."],
			[Map("status", 402.0, "message", 5, "reason", 5), "(reason=request_failed, status=402): ."],
			[Map("status", 0, "message", ""), ""], [Map("status", "402"), ""], [Map("message", 5), ""],
			[Map(), ""], ["boom", ""]]
		_LXD_Run(Map("requested", 2, "is_batch", true, "slots", ["older"],
			"dedup_stats", Map("candidates", 4, "duplicates", 1, "kept", 3)), _LXB_AssertBatchFailure.Bind(Index, Row))
}
_LXB_AssertBatchFailure(Index, Row, World, State, Calls) {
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
Test("LLM batch: a failure is reported with the provider's words and not retried", _LXB_BatchFailures)

_LXB_BatchBlocks() {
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
Test("LLM batch: the answer is cut at its separators", _LXB_BatchBlocks)





; ==============================
; ==============================
; ======= 3/ Token usage =======
; ==============================
; ==============================

; "prompt completion total cost" of a state.
_LXB_Usage(State) {
	return State["prompt_tokens"] . " " . State["completion_tokens"] . " " . State["total_tokens"]
		. " " . Format("{:.2f}", State["est_cost_usd"])
}

_LXB_UsageAddsUp() {
	State := Map()
	_LLM_Engine_AccumulateUsage(State, "")
	AssertEqual(0, State.Count, "a backend that reports nothing adds nothing")
	_LLM_Engine_AccumulateUsage(State, Map())
	AssertEqual("0 0 0 0.00", _LXB_Usage(State), "what a report leaves out counts for nothing")
	_LLM_Engine_AccumulateUsage(State, Map("prompt_tokens", 7, "completion_tokens", 3, "total_tokens", 10, "est_cost_usd", 0.5))
	_LLM_Engine_AccumulateUsage(State, Map("prompt_tokens", 5, "completion_tokens", 2, "total_tokens", 7, "est_cost_usd", 0.25))
	AssertEqual("12 5 17 0.75", _LXB_Usage(State))
}
Test("LLM usage: the calls of a request are added up", _LXB_UsageAddsUp)

; A sum no integer holds is unknown for the rest of the request, alone.
_LXB_UsageOverflow() {
	Largest := 0x7FFFFFFFFFFFFFFF
	State := Map("prompt_tokens", Largest - 5, "est_cost_usd", 1.0)
	_LLM_Engine_AccumulateUsage(State, Map("prompt_tokens", 5, "total_tokens", 1))
	AssertEqual(Largest, State["prompt_tokens"], "the largest count is still a count")
	_LLM_Engine_AccumulateUsage(State, Map("prompt_tokens", 1, "total_tokens", 1))
	AssertEqual(0, State["prompt_tokens"])
	_LLM_Engine_AccumulateUsage(State, Map("prompt_tokens", 3, "total_tokens", 1))
	AssertEqual("0 0 3 1.00", _LXB_Usage(State), "unknown once is unknown to the end, the other fields go on")
}
Test("LLM usage: a total that cannot be represented stays unknown", _LXB_UsageOverflow)

_LXB_CostRefusals() {
	for Index, Row in [[0.5, "0.25"], [0.5, -1], ["0.5", 0.25], [-1, 0.25], [1.7e308, 1.7e308]] {
		State := Map("est_cost_usd", Row[1])
		_LLM_Engine_AccumulateUsage(State, Map("est_cost_usd", Row[2], "total_tokens", 4))
		AssertEqual("0 0 4 0.00", _LXB_Usage(State), "cost " . Index)
		_LLM_Engine_AccumulateUsage(State, Map("est_cost_usd", 0.25, "total_tokens", 4))
		AssertEqual("0 0 8 0.00", _LXB_Usage(State), "after cost " . Index)
	}
}
Test("LLM usage: a cost that is not a price makes the total unknown", _LXB_CostRefusals)
