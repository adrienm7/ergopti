; tests/unit/ai/prediction/flow/test_prediction_concurrent_rows.ahk

; ==============================================================================
; MODULE: Rows of Candidates Answered Together (Windows)
; DESCRIPTION:
; The concurrent dispatcher beyond its nominal flow, which
; test_concurrent_candidates.ahk covers: the active row after each answer, a
; second answer of the same candidate, the attempt budget several failures
; share, launches that fail at once, and a request superseded half way.
;
; FEATURES & RATIONALE:
; 1. The fixtures are those of test_prediction_request_admission.ahk and
;    test_prediction_answer_sequence.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Rows on screen =======
; =================================
; =================================

; Three streaming candidates of request 40, already sent.
_LXG_Three(Extra, Body) {
	Settings := Map("requested", 3, "max_attempts", 6, "streaming", true)
	for Key, Value in Extra
		Settings[Key] := Value
	_LXD_Run(Settings, _Inner)
	_Inner(World, State, Calls) {
		_LLM_Engine_DispatchConcurrent(State)
		Body(World, State, Calls)
	}
}

; "temperature tokens" of a recorded call.
_LXG_Sent(Call) {
	return Call["temp"] . " " . Call["tokens"]
}

_LXG_Launch() {
	_LXG_Three(Map(), _Body)
	_Body(World, State, Calls) {
		AssertEqual(3, Calls.Length)
		AssertEqual("0.40 0.52 0.64", Calls[1]["temp"] . " " . Calls[2]["temp"] . " " . Calls[3]["temp"])
		AssertTrue(Calls[1]["stream"] && Calls[3]["stream"])
		AssertEqual(3, State["in_flight"])
		AssertEqual(4, State["attempt_index"])
		AssertEqual("", World.Order(), "the spinner stays until a first row")
	}
	for Extra in [Map("streaming", false), Map("dispatch_stream_fn", "")]
		_LXG_Three(Extra, _Buffered)
	_Buffered(World, State, Calls) {
		AssertFalse(Calls[1]["stream"] || Calls[2]["stream"] || Calls[3]["stream"])
		AssertEqual("0.40 0.52 0.64", Calls[1]["temp"] . " " . Calls[2]["temp"] . " " . Calls[3]["temp"])
		AssertEqual("planned", Calls[3]["tokens"])
	}
}
Test("LLM together: the candidates leave on the ladder, streaming when they can", _LXG_Launch)

_LXG_ActiveRows() {
	_LXG_Three(Map(), _Body)
	_Body(World, State, Calls) {
		Calls[2]["partial"].Call("par")
		Calls[3]["partial"].Call("ciné")
		Calls[2]["partial"].Call("parc")
		AssertEqual("par@1 > par|ciné@2 > parc|ciné@1", _LXD_Paints(World), "the row that grows is active")
		World.Clear()
		Calls[2]["ok"].Call("parc")
		Calls[1]["partial"].Call("mar")
		AssertEqual("parc|ciné@1 > parc|mar|ciné@2", _LXD_Paints(World), "finished rows first, then in the order sent")
		World.Clear()
		Calls[1]["ok"].Call("marché")
		AssertEqual("parc|marché|ciné@2", _LXD_Paints(World), "the last finished row is active")
		World.Clear()
		Calls[3]["ok"].Call("cinéma")
		AssertEqual("parc|marché|cinéma@1 > parc|marché|cinéma@1!", _LXD_Paints(World), "complete, the first one is")
		AssertEqual(3, Calls.Length)
		Meta := World.Last("show")["meta"]
		AssertEqual(40, Meta["offer_id"])
		AssertTrue(Meta["render_guard"].Call())
	}
}
Test("LLM together: rows keep their order and the newest is active", _LXG_ActiveRows)

; An answer or a failure beside the first candidate's growing row does not
; make that row the active one.
_LXG_FirstRowStillGrowing() {
	_LXG_Three(Map(), _Body)
	_Body(World, State, Calls) {
		Calls[1]["partial"].Call("mar")
		Calls[2]["ok"].Call("parc")
		AssertEqual("mar@1 > parc|mar@1", _LXD_Paints(World))
		Calls[3]["partial"].Call("ciné")
		World.Clear()
		Calls[3]["fail"].Call("boom")
		AssertEqual("parc|mar@1", _LXD_Paints(World))
	}
}
Test("LLM together: a finished row stays active beside one that still grows", _LXG_FirstRowStillGrowing)

; A correction erases typed text on every row that offers it.
_LXG_RowErasures() {
	Text := "Je vais au marcher"
	Answer := "TAIL_CORRECTED: Je vais au marché`nNEXT_WORDS: "
	_LXG_Three(Map("ctx", Text, "ctx_tail", Text), _Body)
	_Body(World, State, Calls) {
		Calls[1]["partial"].Call(Answer . "ce soir")
		AssertEqual(2, World.Last("show")["slots"][1].Deletes)
		Calls[1]["ok"].Call(Answer . "ce soir")
		Calls[2]["partial"].Call(Answer . "demain")
		Slots := World.Last("show")["slots"]
		AssertEqual("é ce soir|é demain", World.Last("show")["texts"])
		AssertEqual("2 2", Slots[1].Deletes . " " . Slots[2].Deletes)
		State["rewrite_edits"]["é ce soir"] := Map("span", "marcher", "deleted_text", "marcher", "deletes", 7)
		Calls[3]["partial"].Call(Answer . "ce soir")
		AssertEqual(7, World.Last("show")["slots"][1].Deletes, "the finished row's erasure is not replaced")
		State.Delete("rewrite_edits")
		Calls[2]["partial"].Call(Answer . "demain")
		AssertEqual(2, World.Last("show")["slots"][2].Deletes, "with no finished erasure recorded")
	}
}
Test("LLM together: each row carries the erasure it needs", _LXG_RowErasures)

_LXG_AllAtOnce() {
	_LXG_Three(Map("show_all_at_once", true), _Body)
	_Body(World, State, Calls) {
		Calls[1]["partial"].Call("mar")
		AssertEqual(0, State["partials"].Count, "a growing row nobody sees is not kept")
		for Position, Answer in ["marché", "parc", "cinéma"]
			Calls[Position]["ok"].Call(Answer)
		AssertEqual("marché|parc|cinéma@1!", _LXD_Paints(World))
	}
	_LXG_Three(Map(), _Silent)
	_Silent(World, State, Calls) {
		State.Delete("show_all_at_once")
		Calls[1]["partial"].Call("mar")
		AssertEqual("mar@1", _LXD_Paints(World), "a state that does not say shows each row")
	}
}
Test("LLM together: all at once shows the final set only", _LXG_AllAtOnce)

; What cannot be read yet keeps the rows already shown.
_LXG_UnreadablePartial() {
	_LXG_Three(Map(), _Body)
	_Body(World, State, Calls) {
		Calls[1]["partial"].Call("<think>hmm")
		AssertEqual("", World.Order())
		Calls[1]["partial"].Call("mar")
		Calls[1]["partial"].Call("  ")
		AssertEqual("mar@1", _LXD_Paints(World))
	}
}
Test("LLM together: a partial that cannot be read changes nothing", _LXG_UnreadablePartial)





; ====================================
; ====================================
; ======= 2/ Failures together =======
; ====================================
; ====================================

; One failed stream: its row leaves, the others stay, and no retry streams.
_LXG_FailedRow() {
	_LXG_Three(Map(), _Body)
	_Body(World, State, Calls) {
		Calls[1]["partial"].Call("mar")
		World.Clear()
		Calls[1]["fail"].Call("boom")
		AssertEqual("loading", World.Order(), "the only row leaves, the spinner comes back")
		AssertEqual(1, World.Logged("Candidate 1/6 failed (model model-a): boom."))
		AssertEqual(1, World.Logged("Streaming failed — retrying without streaming."))
		AssertEqual(1, World.Logged("Candidate 4/6 retries with 45 tokens at temperature 0.58."))
		AssertFalse(State["streaming"])
		AssertFalse(Calls[4]["stream"])
		AssertEqual("0.58 45", _LXG_Sent(Calls[4]))
		AssertEqual(3, State["in_flight"])
		World.Clear()
		Calls[2]["partial"].Call("par")
		Calls[3]["partial"].Call("ciné")
		Calls[2]["fail"].Call(Map("message", "cut"))
		AssertEqual("par@1 > par|ciné@2 > ciné@1", _LXD_Paints(World), "a sibling's row stays")
		AssertEqual(1, World.Logged("Candidate 2/6 failed (model model-a): cut."))
		AssertEqual(0, World.Logged("Streaming failed"), "said once for the request")
		AssertEqual("0.70 45", _LXG_Sent(Calls[5]), "from its own rung of the ladder")
		World.Clear()
		Calls[5]["fail"].Call()
		AssertEqual(1, World.Logged("Candidate 5/6 failed (model model-a): ."), "a failure without a reason has none")
		AssertEqual("0.88 50", _LXG_Sent(Calls[6]), "a retry is retried from where it was")
		AssertEqual("", World.Order(), "a buffered call had no row to take away")
		Calls[6]["fail"].Call(Map("status", 500))
		AssertEqual(1, World.Logged("Candidate 6/6 failed (model model-a): ."))
		AssertEqual(6, Calls.Length, "the budget is shared")
		Calls[4]["ok"].Call("marché")
		AssertEqual("marché|ciné@1", _LXD_Paints(World))
		Calls[3]["ok"].Call("cinéma")
		AssertEqual("marché|cinéma", World.Last("final")["texts"], "what was answered is shown")
		AssertEqual(0, State["in_flight"])
	}
}
Test("LLM together: a failed row leaves and is asked again within the shared budget", _LXG_FailedRow)

; The ceiling of the ladder holds for a retry: 1.3.
_LXG_RetryCeiling() {
	_LXG_Three(Map("user_temp", 1.25, "auto_raise", false, "streaming", false), _Body)
	_Body(World, State, Calls) {
		AssertEqual("1.25", Calls[3]["temp"])
		Calls[3]["fail"].Call("boom")
		AssertEqual("1.30", Calls[4]["temp"])
		AssertEqual(0, World.Logged("Streaming failed"), "a buffered call has no stream to give up")
	}
}
Test("LLM together: a retry never passes the ladder's ceiling", _LXG_RetryCeiling)

; An empty answer is retried like a failure, a repeated one takes a new rung.
_LXG_UnusableAnswers() {
	_LXG_Three(Map(), _Body)
	_Body(World, State, Calls) {
		Calls[1]["ok"].Call("")
		AssertEqual("0.58 45", _LXG_Sent(Calls[4]))
		AssertEqual("", World.Order(), "nothing shown, nothing to take away")
		Calls[2]["ok"].Call("parc", Map("prompt_tokens", 3))
		Calls[3]["ok"].Call("parc", Map("prompt_tokens", 4))
		AssertEqual("0.88 planned", _LXG_Sent(Calls[5]))
		AssertEqual(5, Calls.Length)
		AssertEqual(7, State["prompt_tokens"], "every answer is billed, repeated or not")
		Calls[4]["ok"].Call("marché")
		Calls[5]["ok"].Call("cinéma")
		AssertEqual("parc|marché|cinéma", World.Last("final")["texts"])
	}
}
Test("LLM together: empty and repeated answers are replaced", _LXG_UnusableAnswers)

; With the budget spent, the request ends on what it has.
_LXG_SpentBudget() {
	_LXG_Three(Map("max_attempts", 3), _Body)
	_Body(World, State, Calls) {
		Calls[1]["ok"].Call("marché")
		Calls[2]["ok"].Call("marché")
		Calls[3]["fail"].Call("boom")
		AssertEqual(3, Calls.Length)
		AssertEqual("marché", World.Last("final")["texts"])
	}
	_LXG_Three(Map("max_attempts", 4), _OneMore)
	_OneMore(World, State, Calls) {
		Calls[1]["fail"].Call("boom")
		AssertEqual(4, Calls.Length, "the last attempt of the budget is used")
		Calls[2]["fail"].Call("boom")
		AssertEqual(4, Calls.Length)
	}
}
Test("LLM together: the attempts stop at the budget", _LXG_SpentBudget)

_LXG_RefusedCredential() {
	_LXG_Three(Map(), _Body)
	_Body(World, State, Calls) {
		Calls[1]["ok"].Call("marché")
		Calls[2]["ok"].Call("parc")
		World.Clear()
		Calls[3]["fail"].Call(Map("status", 401))
		AssertEqual(3, Calls.Length)
		AssertEqual(7, State["attempt_index"])
		AssertEqual(1, World.Logged("Prediction stopped: the credential was refused (no retry)."))
		AssertEqual("chain_timing final", World.Order(), "the last to settle ends the request")
	}
}
Test("LLM together: a refused credential ends the request on what it has", _LXG_RefusedCredential)

; Every launch is refused at once: the request still ends once, after the last.
_LXG_ImmediateFailures() {
	_LXD_Run(Map("requested", 3, "max_attempts", 6), _Refused)
	_Refused(World, State, Calls) {
		global _Stub_LlmLogFailedCalls
		Temps := []
		State["dispatch_fn"] := (Temp, OnSuccess, OnFail, Tokens := 0) => (Temps.Push(Temp), OnFail("spawn refused"))
		_LLM_Engine_DispatchConcurrent(State)
		AssertTrue(Temps.Length >= 3 && State["attempt_index"] == Temps.Length + 1, "each launch is counted once")
		AssertEqual(1, _Stub_LlmLogFailedCalls.Length, "one end for the request")
		AssertEqual(0, State["in_flight"])
		AssertTrue(State["launching"] == false)
	}
}
Test("LLM together: launches refused at once end the request once", _LXG_ImmediateFailures)





; ===============================
; ===============================
; ======= 3/ Late answers =======
; ===============================
; ===============================

; A candidate settles once, whatever its transport still delivers.
_LXG_SecondAnswer() {
	_LXG_Three(Map(), _Body)
	_Body(World, State, Calls) {
		Calls[1]["ok"].Call("marché")
		World.Clear()
		Calls[1]["ok"].Call("musée")
		Calls[1]["fail"].Call("boom")
		Calls[1]["partial"].Call("mus")
		AssertEqual("", World.Order())
		AssertEqual(2, State["in_flight"])
		AssertEqual(3, Calls.Length)
		AssertEqual(1, World.Logged("Candidate success ignored — superseded by newer typing."))
		AssertEqual(1, World.Logged("Candidate failure ignored — superseded by newer typing."))
		AssertEqual(2, World.Lines.Length)
	}
}
Test("LLM together: a candidate that settled is not heard again", _LXG_SecondAnswer)

_LXG_SupersededRequest() {
	_LXG_Three(Map(), _Body)
	_Body(World, State, Calls) {
		_LXD_Supersede()
		Calls[1]["partial"].Call("mar")
		Calls[2]["ok"].Call("parc", Map("prompt_tokens", 3))
		Calls[3]["fail"].Call("boom")
		_LLM_Engine_ContinueConcurrent(State, 0)
		State["in_flight"] := 0
		_LLM_Engine_ContinueConcurrent(State, 0)
		_LLM_Engine_SettleConcurrent(State)
		AssertEqual("", World.Order())
		AssertEqual(3, Calls.Length)
		AssertFalse(State.Has("prompt_tokens") || State.Has("concurrent_done"))
		State["in_flight"] := 3
		_LLM_Engine_DispatchConcurrent(State)
		AssertEqual(3, State["in_flight"], "a stale dispatch resets nothing")
	}
	; Superseded while the candidates are being sent: the rest stays here.
	_LXD_Run(Map("requested", 3, "max_attempts", 6), _HalfWay)
	_HalfWay(World, State, Calls) {
		Sent := []
		State["dispatch_fn"] := (Temp, OnSuccess, OnFail, Tokens := 0) => (Sent.Push(Temp), _LXD_Supersede())
		_LLM_Engine_DispatchConcurrent(State)
		AssertEqual(1, Sent.Length)
	}
}
Test("LLM together: a superseded request neither paints nor asks", _LXG_SupersededRequest)

; Reading a partial can log; a keystroke, or its own end, may come in there.
_LXG_InterruptedReading() {
	for Newer in [true, false]
		_LXG_Three(Map("is_batch", true, "ctx_tail", "ailleurs"), _LXG_AssertInterrupted.Bind(Newer))
}
_LXG_AssertInterrupted(Newer, World, State, Calls) {
	Partial := "REWRITE: Ailleurs.`n===`nmarché"
	Calls[1]["partial"].Call(Partial)
	AssertEqual("marché@1", _LXD_Paints(World), "precondition: the partial is readable")
	Calls[1]["fail"].Call("boom")
	World.Clear()
	Settle := (Line) => (World.DuringLog := 0, Calls[2]["ok"].Call("parc"))
	World.DuringLog := Newer ? (Line) => _LXD_Supersede() : Settle
	Calls[2]["partial"].Call(Partial)
	AssertEqual(Newer ? "" : "parc@1", _LXD_Paints(World), "the partial comes too late")
	AssertEqual(0, State["partials"].Count)
}
Test("LLM together: a partial overtaken while it is read is dropped", _LXG_InterruptedReading)

; The request ends once, even if it is settled again.
_LXG_SingleEnd() {
	_LXG_Three(Map(), _Body)
	_Body(World, State, Calls) {
		for Position, Answer in ["marché", "parc", "cinéma"]
			Calls[Position]["ok"].Call(Answer)
		AssertTrue(State["concurrent_done"] == true)
		World.Clear()
		_LLM_Engine_SettleConcurrent(State)
		AssertEqual("", World.Order())
	}
	; Nothing ends while a candidate is out or still being sent.
	_LXD_Run(Map("slots", ["marché"]), _Waiting)
	_Waiting(World, State, Calls) {
		for Index, Row in [[true, 0, ""], [false, 1, ""], [true, 1, ""], [false, 0, "chain_timing final"]] {
			State["launching"] := Row[1], State["in_flight"] := Row[2]
			_LLM_Engine_SettleConcurrent(State)
			AssertEqual(Row[3], World.Order(), "settling case " . Index)
		}
	}
}
Test("LLM together: the request ends once, when nothing is out", _LXG_SingleEnd)
