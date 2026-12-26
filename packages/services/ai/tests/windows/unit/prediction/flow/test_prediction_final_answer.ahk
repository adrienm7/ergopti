; tests/unit/ai/prediction/flow/test_prediction_final_answer.ahk

; ==============================================================================
; MODULE: The End of a Prediction Request (Windows)
; DESCRIPTION:
; What the end of a request leaves behind: the event written to the statistics,
; the latency line, the answer kept for the same text, the final paint, or the
; removal of what a failed request showed. Every step may be interrupted by a
; keystroke, and the older request must then leave no trace.
;
; FEATURES & RATIONALE:
; 1. The fixtures are those of test_prediction_request_admission.ahk and
;    test_prediction_answer_sequence.ahk.
; 2. A keystroke in the middle of the end is played from the log sink or from
;    the tooltip port, where the real one can interrupt.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ A request answered =======
; =====================================
; =====================================

; The statistics event holds what was asked, of whom, and what came back.
_LXE_AnswerEvent() {
	_LXD_Run(Map("slots", ["marché", "parc"], "requested", 2, "prompt_tokens", 1, "completion_tokens", 1,
		"total_tokens", 2, "est_cost_usd", 0.5), _Body)
	_Body(World, State, Calls) {
		global _Stub_LlmLogCalls, _LLM_Ollama_IsReady
		_LLM_Ollama_IsReady := false
		_LLM_Engine_FinalizeRequest(State)
		AssertEqual(1, _Stub_LlmLogCalls.Length)
		AssertEqual("generation", _Stub_LlmLogCalls[1].event_type)
		Event := _Stub_LlmLogCalls[1].evt
		for Key, Expected in Map("context", LXD_CONTEXT, "tag", "<llm_generated></llm_generated>", "backend", "api",
				"model", "model-a", "system_prompt", "Go on", "user_prompt", LXD_CONTEXT, "prompt_tokens", 1,
				"completion_tokens", 1, "total_tokens", 2, "est_cost_usd", 0.5)
			AssertEqual(Expected, Event[Key], Key)
		AssertEqual(2, Event["predictions"].Length)
		AssertEqual("parc", Event["predictions"][2])
		AssertTrue(Event.Has("app") && Event.Has("elapsed_ms"))
		AssertEqual(13, Event.Count, "and nothing else")
		AssertEqual(1, World.Logged("Prediction request #40 received — 2 suggestion(s), generation_chain="))
		AssertEqual(0, World.Logged("generation_chain=unknown"))
		AssertEqual(1, World.Logged("LLM request: kind=remote provider=openai family=model-a outcome=ok"))
		AssertFalse(_LLM_Ollama_IsReady, "an API answer says nothing about the local server")
		State["backend"] := "ollama"
		_LLM_Engine_FinalizeRequest(State)
		AssertTrue(_LLM_Ollama_IsReady == true, "an Ollama answer proves that its model is loaded")
	}
}
Test("LLM end: the statistics event tells the whole request", _LXE_AnswerEvent)

; Counts that are zero or missing, and an unknown start, are left out.
_LXE_UnknownFigures() {
	for Remove in [false, true]
		_LXD_Run(Map("slots", ["marché"], "prompt_tokens", 0, "completion_tokens", 0, "total_tokens", 0,
			"est_cost_usd", 0.0, "request_start", 0), _LXE_AssertUnknownFigures.Bind(Remove))
}
_LXE_AssertUnknownFigures(Remove, World, State, Calls) {
	global _Stub_LlmLogCalls
	Figures := ["prompt_tokens", "completion_tokens", "total_tokens", "est_cost_usd"]
	if Remove {
		for Key in Figures
			State.Delete(Key)
		State.Delete("request_start"), State.Delete("is_batch")
	}
	_LLM_Engine_FinalizeRequest(State)
	Event := _Stub_LlmLogCalls[1].evt
	for Key in Figures
		AssertFalse(Event.Has(Key), Key . " is not reported")
	AssertFalse(Event.Has("elapsed_ms"))
	AssertEqual(1, World.Logged("1 suggestion(s), generation_chain=unknown ms."))
	AssertEqual(0, World.Logged("LLM request:"), "a duration nobody measured is not judged")
	AssertEqual(1, World.Logged("Prediction summary [sequential]"))
	AssertEqual("chain_timing final", World.Order())
}
Test("LLM end: figures nobody knows are left out", _LXE_UnknownFigures)

; The durations, read within one tick of the clock so that they are exact.
_LXE_ElapsedTime() {
	_LXD_Run(Map("slots", ["marché"]), _Body)
	_Body(World, State, Calls) {
		global _Stub_LlmLogCalls
		Loop 200 {
			_Stub_LlmLogCalls := []
			World.Clear()
			Before := A_TickCount
			State["request_start"] := Before - 1234
			_LLM_Engine_FinalizeRequest(State)
			After := A_TickCount
			if (After == Before)
				break
		}
		AssertEqual(Before, After, "precondition: one end fits in a clock tick")
		AssertEqual(1234, _Stub_LlmLogCalls[1].evt["elapsed_ms"])
		AssertEqual(1, World.Logged("generation_chain=1234 ms."))
		State["request_start"] := 1
		_Stub_LlmLogCalls := []
		World.Clear()
		_LLM_Engine_FinalizeRequest(State)
		AssertTrue(_Stub_LlmLogCalls[1].evt["elapsed_ms"] > 0, "a start at the first tick counts")
		AssertEqual(0, World.Logged("generation_chain=unknown"))
		AssertEqual(1, World.Logged("LLM request:"))
	}
}
Test("LLM end: the elapsed time runs from the first call to the last answer", _LXE_ElapsedTime)

; The answer is painted, and kept for the same text and settings.
_LXE_AnswerIsKept() {
	_LXD_Run(Map("slots", ["marché", "parc"], "requested", 2), _Body)
	_Body(World, State, Calls) {
		global _LLM_Engine
		_LLM_Engine_FinalizeRequest(State)
		AssertEqual("marché|parc@1!", _LXD_Paints(World))
		Meta := World.Last("final")["meta"]
		AssertEqual(40, Meta["offer_id"])
		AssertTrue(Meta["render_guard"].Call())
		AssertEqual(LXD_CONTEXT, _LLM_Engine["last_ctx"])
		AssertEqual(2, _LLM_Engine["last_results"].Length)
		AssertEqual("marché", _LLM_Engine["last_result"])
		AssertEqual("current", _LLM_Engine["last_semantic_signature"])
	}
}
Test("LLM end: the answer is painted and kept for the same text", _LXE_AnswerIsKept)

; A keystroke while the end is being written: neither painted nor kept.
_LXE_SupersededBeforeThePaint() {
	_LXD_Run(Map("slots", ["marché"]), _Body)
	_Body(World, State, Calls) {
		global _LLM_Engine, _Stub_LlmLogCalls
		_LLM_Engine["last_ctx"] := "older"
		World.DuringLog := (Line) => InStr(Line, "Prediction summary") ? _LXD_Supersede() : 0
		_LLM_Engine_FinalizeRequest(State)
		AssertEqual("", World.Order())
		AssertEqual("older", _LLM_Engine["last_ctx"], "the newer request does not inherit it")
		AssertEqual(1, World.Logged("Prediction superseded before render — discarding request #40."))
		AssertEqual(1, _Stub_LlmLogCalls.Length, "the generation itself did happen")
	}
}
Test("LLM end: an answer superseded at the last moment is discarded", _LXE_SupersededBeforeThePaint)





; ===================================
; ===================================
; ======= 2/ A request failed =======
; ===================================
; ===================================

_LXE_FailureEvent() {
	_LXD_Run(Map(), _Body)
	_Body(World, State, Calls) {
		global _LLM_Engine, _Stub_LlmLogFailedCalls, _Stub_LlmLogCalls
		_LLM_Engine["last_ctx"] := "older"
		World.Tooltip.ShowLoading(Map())
		Shown := World.Tooltip.Token
		_LLM_Engine_FinalizeRequest(State)
		AssertEqual("loading hide", World.Order())
		AssertTrue(World.Last("hide")["token"] == Shown, "the very paint this request left")
		AssertEqual(0, _Stub_LlmLogCalls.Length)
		Event := _Stub_LlmLogFailedCalls[1].evt
		for Key, Expected in Map("context", LXD_CONTEXT, "tag", "<llm_failed/>", "backend", "api", "model", "model-a",
				"system_prompt", "Go on", "user_prompt", LXD_CONTEXT, "failure_reason", "all_variants_failed")
			AssertEqual(Expected, Event[Key], Key)
		AssertTrue(Event.Has("app"))
		AssertEqual(8, Event.Count)
		AssertEqual(1, World.Logged("All variants failed for model model-a — no tooltip rendered."))
		AssertEqual(1, World.Logged("LLM request: kind=remote provider=openai family=model-a outcome=failed"))
		AssertEqual("older", _LLM_Engine["last_ctx"], "a failure leaves the kept answer alone")
	}
}
Test("LLM end: a failed request removes what it showed and says so", _LXE_FailureEvent)

_LXE_FailureLatency() {
	for Row in [[1, 1], [0, 0], ["", 0]]
		_LXD_Run(Map(), _LXE_AssertFailureLatency.Bind(Row[1], Row[2]))
}
_LXE_AssertFailureLatency(Start, Expected, World, State, Calls) {
	State.Delete("provider")
	if (Start == "")
		State.Delete("request_start")
	else
		State["request_start"] := Start
	_LLM_Engine_FinalizeRequest(State)
	AssertEqual(Expected, World.Logged("LLM request: kind=remote provider=other family=model-a outcome=failed"),
		"start <" . Start . ">")
	AssertEqual("", World.Order(), "with nothing on screen there is nothing to hide")
}
Test("LLM end: a failure is timed only when its start is known", _LXE_FailureLatency)

; An answered request without a provider is reported as another one.
_LXE_UnnamedProvider() {
	_LXD_Run(Map("slots", ["marché"]), _Body)
	_Body(World, State, Calls) {
		State.Delete("provider")
		_LLM_Engine_FinalizeRequest(State)
		AssertEqual(1, World.Logged("LLM request: kind=remote provider=other family=model-a outcome=ok"))
	}
}
Test("LLM end: an answer without a provider is reported as such", _LXE_UnnamedProvider)

; The newer request's paint is not the failed one's to hide.
_LXE_FailureSuperseded() {
	_LXD_Run(Map(), _Asked)
	_Asked(World, State, Calls) {
		global _Stub_LlmLogFailedCalls
		World.Tooltip.ShowLoading(Map())
		World.Tooltip.DuringPresentedToken := _LXD_Supersede
		_LLM_Engine_FinalizeRequest(State)
		AssertEqual("loading", World.Order())
		AssertEqual(0, World.Lines.Length + _Stub_LlmLogFailedCalls.Length, "superseded first, it reports nothing")
	}
	_LXD_Run(Map(), _Reported)
	_Reported(World, State, Calls) {
		global _Stub_LlmLogFailedCalls
		World.Tooltip.ShowLoading(Map())
		World.DuringLog := (Line) => _LXD_Supersede()
		_LLM_Engine_FinalizeRequest(State)
		AssertEqual("loading", World.Order(), "superseded while it reports, it hides nothing")
		AssertEqual(1, _Stub_LlmLogFailedCalls.Length)
	}
}
Test("LLM end: a superseded failure leaves the newer paint alone", _LXE_FailureSuperseded)

; Both events name the application in front.
_LXE_EventApplication() {
	_LXA_WithFocusedField("", _Focused)
	_Focused(Window, Field) {
		_LXD_Run(Map("slots", ["marché"]), _Answered)
		_LXD_Run(Map(), _Failed)
	}
	_Answered(World, State, Calls) {
		global _Stub_LlmLogCalls
		_LLM_Engine_FinalizeRequest(State)
		AssertEqual(StrLower(_LXA_OwnProgram()), StrLower(_Stub_LlmLogCalls[1].evt["app"]))
	}
	_Failed(World, State, Calls) {
		global _Stub_LlmLogFailedCalls
		_LLM_Engine_FinalizeRequest(State)
		AssertEqual(StrLower(_LXA_OwnProgram()), StrLower(_Stub_LlmLogFailedCalls[1].evt["app"]))
	}
}
Test("LLM end: both events name the focused application", _LXE_EventApplication)





; ===========================================
; ===========================================
; ======= 3/ Is it still the request? =======
; ===========================================
; ===========================================

_LXE_CurrentRequest() {
	_LXA_Run(Map("active_request_signature", "current"), _Body)
	_Body(World) {
		global _LLM_Engine
		for Index, Row in [[Map("request_id", 40, "semantic_signature", "current"), true],
				[Map("request_id", 39, "semantic_signature", "current"), false],
				[Map("request_id", 40, "semantic_signature", "Current"), false],
				[Map("request_id", 40), false], [Map("semantic_signature", "current"), false], ["", false], [40, false]]
			AssertTrue(_LLM_Engine_IsCurrent(Row[1]) == Row[2], "identity " . Index)
		_LLM_Engine.Delete("request_id"), _LLM_Engine.Delete("active_request_signature")
		AssertTrue(_LLM_Engine_IsCurrent(Map("request_id", 0, "semantic_signature", "")), "before any request")
		AssertFalse(_LLM_Engine_IsCurrent(Map("request_id", 1, "semantic_signature", "")))
	}
}
Test("LLM identity: a request is current by its number and its settings", _LXE_CurrentRequest)

; An engine that notes whether it is read without interruption.
class _LXE_WatchedEngine extends Map {
	static Modes := []

	Get(Key, Default := "") {
		_LXE_WatchedEngine.Modes.Push(A_IsCritical)
		return super.Get(Key, Default)
	}
}

_LXE_TransportGuard() {
	_LXA_Run(Map("active_request_signature", "current", "disabled_apps", ["notepad"]), _Body)
	_Body(World) {
		global _LLM_Engine
		Guard := _LLM_Engine_RequestSourceIsCurrent
		AssertTrue(Guard(40, "current", "word.exe"))
		AssertFalse(Guard(39, "current", "word.exe"), "another request")
		AssertFalse(Guard(40, "older", "word.exe"), "other settings")
		AssertFalse(Guard(40, "current", "notepad.exe"), "an excluded application")
		AssertFalse(Guard(40, "current", ""), "an unknown application under a policy")
		_LLM_Engine["disabled_apps"] := []
		AssertTrue(Guard(40, "current", ""), "without a policy any application may")
		_LLM_Engine["disabled_apps"] := "notepad"
		AssertFalse(Guard(40, "current", "word.exe"), "a broken policy refuses")
		_LLM_Engine.Delete("disabled_apps")
		AssertTrue(Guard(40, "current", "word.exe"))
		_LLM_Engine["enabled"] := false
		AssertFalse(Guard(40, "current", "word.exe"), "the AI was turned off")
		_LLM_Engine.Delete("enabled")
		AssertFalse(Guard(40, "current", "word.exe"), "an engine that does not say it is on is off")
		_LLM_Engine["enabled"] := true
		Suspend(true)
		try
			Paused := Guard(40, "current", "word.exe")
		finally
			Suspend(false)
		AssertFalse(Paused, "the driver is paused")
		_LLM_Engine := 0
		AssertFalse(Guard(40, "current", "word.exe"), "no engine, no request")
		AssertTrue(_LLM_Engine_SourceAppAllowed("word.exe") == false, "and no application allowed")
	}
}
Test("LLM identity: the transport is told when its request may no longer leave", _LXE_TransportGuard)

; Both decisions are one step for the keyboard, and give its mode back.
_LXE_UninterruptedDecisions() {
	_LXA_Run(Map("active_request_signature", "current"), _Body)
	_Body(World) {
		global _LLM_Engine
		Watched := _LXE_WatchedEngine()
		for Key, Value in _LLM_Engine
			Watched[Key] := Value
		_LLM_Engine := Watched
		State := Map("request_id", 40, "semantic_signature", "current", "ctx", LXD_CONTEXT, "requested", 1)
		for Decision in [() => _LLM_Engine_RequestSourceIsCurrent(40, "current", "word.exe"),
				() => _LLM_Engine_ParseSlots("marché", State)] {
			_LXE_WatchedEngine.Modes := []
			Critical("Off")
			try {
				Decision()
				After := A_IsCritical
			} finally
				Critical("On")
			AssertTrue(_LXE_WatchedEngine.Modes.Length > 0, "the engine was read")
			for Mode in _LXE_WatchedEngine.Modes
				AssertTrue(Mode > 0, "read " . A_Index . " cannot be interrupted")
			AssertEqual(0, After, "the caller's mode is given back")
		}
	}
}
Test("LLM identity: the decision and what it publishes cannot be interrupted", _LXE_UninterruptedDecisions)





; ====================================
; ====================================
; ======= 4/ Reading an answer =======
; ====================================
; ====================================

; The slots of an answer on one line.
_LXE_Read(State, Raw) {
	Text := ""
	for Index, Slot in _LLM_Engine_ParseSlots(Raw, State)
		Text .= (Index == 1 ? "" : "|") . Slot
	return Text
}

_LXE_ReadingDefaults() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		Bare := Map("ctx", LXD_CONTEXT, "requested", 2)
		AssertEqual("marché", _LXE_Read(Bare, "marché`n===`nparc"), "one prediction unless the state is a batch")
		AssertEqual(0, Bare["dedup_stats"]["kept"], "the counters are created, for the slot step to fill")
		AssertEqual(0, Bare["rewrite_edits"].Count)
		AssertEqual("a b c d e f g h i j k l m n o", _LXE_Read(Bare, "a b c d e f g h i j k l m n o p"),
			"fifteen words by default")
		AssertEqual("", _LXE_Read(Bare, ""))
		AssertEqual("marché", _LXE_Read(Map("ctx", LXD_CONTEXT, "requested", 2, "is_batch", false), "marché`n===`nparc"))
		AssertEqual("marché|parc", _LXE_Read(Map("ctx", LXD_CONTEXT, "requested", 2, "is_batch", true),
			"marché`n===`nparc`n===`nRome"))
		AssertEqual("marché", _LXE_Read(Map("ctx", LXD_CONTEXT, "ctx_tail", "au", "requested", 1), "marché"),
			"the context already ends with the space")
		Limited := Map("ctx", LXD_CONTEXT, "requested", 1, "min_words", 2, "max_words", 2)
		AssertEqual("", _LXE_Read(Limited, "marché"))
		AssertEqual("a b", _LXE_Read(Limited, "a b c"))
	}
}
Test("LLM reading: a state that sets no limit gets the usual ones", _LXE_ReadingDefaults)

; What a correction reads and erases is recorded with the answer.
_LXE_ReadingRecordsCorrections() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		Text := "Je vais au marcher", Answer := "TAIL_CORRECTED: Je vais au marché`nNEXT_WORDS: ce soir"
		State := Map("ctx", Text, "ctx_tail", Text, "requested", 1)
		AssertEqual("é ce soir", _LXE_Read(State, Answer))
		AssertEqual(2, State["rewrite_edits"]["é ce soir"]["deletes"])
		AssertEqual(" ce soir", _LLM_Engine_DisplaySlot("é ce soir", Text).NextWords)
		State["rewrite_edits"] := Map("é ce soir", Map("span", "marcher", "deleted_text", "marcher", "deletes", 7))
		_LXE_Read(State, Answer)
		AssertEqual(7, State["rewrite_edits"]["é ce soir"]["deletes"], "the first erasure of a text stays")
	}
}
Test("LLM reading: a correction is recorded with its line and its erasure", _LXE_ReadingRecordsCorrections)

; Reading a batch may log a refusal, and a newer request may start there.
_LXE_SupersededWhileReading() {
	_LXA_Run(Map("active_request_signature", "current"), _Body)
	_Body(World) {
		Answer := "REWRITE: Ailleurs.`n===`nmarché"
		State := Map("request_id", 40, "semantic_signature", "current", "ctx", LXD_CONTEXT, "ctx_tail", "ailleurs",
			"requested", 2, "is_batch", true)
		AssertEqual("marché", _LXE_Read(State, Answer), "precondition: one block is refused, the other read")
		AssertEqual(1, World.Logged("Rewrite refused"))
		_LLM_Engine_ForgetSlotDisplays()
		for Key in ["request_id", "semantic_signature"] {
			Half := Map("ctx", LXD_CONTEXT, "requested", 1, Key, State[Key])
			AssertEqual("", _LXE_Read(Half, "marché"), "half an identity is not one: " . Key)
		}
		World.Clear()
		World.DuringLog := (Line) => _LXD_Supersede()
		AssertEqual("", _LXE_Read(State, Answer))
		AssertEqual(0, _LLM_Engine_SlotDisplayStore().ByText.Count, "the newer request keeps its own lines")
	}
}
Test("LLM reading: an answer superseded while it is read gives nothing", _LXE_SupersededWhileReading)





; ============================================
; ============================================
; ======= 5/ Which entry, which prompt =======
; ============================================
; ============================================

_LXE_ActiveEntry() {
	A := Map("Id", "a"), B := { Id: "b" }
	for Index, Row in [[[A, B], "a", A], [[A, B], "b", B], [[A, B], "", A], [[A, B], "c", A], [[B, A], "", B], [[A], "a", A],
			[[], "a", ""], [A, "a", ""], ["a", "a", ""],
			[[A, "b"], "a", ""], [[A, Map("Id", "a")], "a", ""], [[A, Map("Id", " ")], "a", ""], [[A, Map("Id", 5)], "a", ""],
			[[A, Map()], "a", ""], [[A, {}], "a", ""]]
		_LXA_Run(Map("api_entries", Row[1], "api_entry_id", Row[2]), _LXE_AssertEntry.Bind(Index, Row[3]))
	_LXA_Run(Map("api_entries", [B, A]), _Unset)
	_Unset(World) {
		global _LLM_Engine
		_LLM_Engine.Delete("api_entry_id")
		_LXE_AssertEntry("without a choice", B, World)
		_LLM_Engine.Delete("api_entries")
		_LXE_AssertEntry("without entries", "", World)
	}
}
_LXE_AssertEntry(Index, Expected, World) {
	AssertTrue(_LLM_Engine_GetActiveApiEntry() == Expected, "entry case " . Index)
}
Test("LLM API entry: the chosen one, else the first, and none from a broken list", _LXE_ActiveEntry)

_LXE_PromptPerApplication() {
	Overrides := Map("slack", "casual", "empty", "", "number", 5, "", "nameless")
	for Index, Row in [["Slack.EXE", "casual"], ["slack", "casual"], ["word.exe", "basic"], ["empty.exe", "basic"],
			["number.exe", "basic"], ["", "basic"]]
		AssertEqual(Row[2], LLM_AppProfile_Resolve(Overrides, Row[1], "basic"), "application " . Index)
	_LXA_WithFocusedField("", _Focused)
	_Focused(Window, Field) {
		Own := RegExReplace(StrLower(_LXA_OwnProgram()), "\.exe$", "")
		for Index, Row in [[Map(Own, "casual"), "casual"], [Map("other", "casual"), "basic"], [Map(), "basic"], ["casual", "basic"]]
			_LXA_Run(Map("app_profile_overrides", Row[1]), _LXE_AssertPrompt.Bind(Index, Row[2]))
	}
	_LXA_Run(Map(), _None)
	_None(World) {
		global _LLM_Engine
		_LLM_Engine.Delete("app_profile_overrides")
		_LXE_AssertPrompt("without the option", "basic", World)
	}
}
_LXE_AssertPrompt(Index, Expected, World) {
	AssertEqual(Expected, _LLM_Engine_ResolveProfileIdForApp("basic"), "focused application " . Index)
}
Test("LLM prompt per application: the focused program's own prompt, else the default", _LXE_PromptPerApplication)
