; tests/unit/ai/prediction/test_engine_timer_limits.ahk

; ==============================================================================
; MODULE: Prediction Timer Limits And Rewrite Span (Windows)
; DESCRIPTION:
; What the prediction timer refuses without touching what already waits, what
; live mode starts from, and the sentence a rewrite takes.
;
; ROOT CAUSE ENCODED:
; A refused request that still withdraws the waiting prediction makes the
; tooltip vanish for nothing, and a refusal that names the wrong function
; sends its reader to the wrong place.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ The Waiting Timer =======
; ====================================
; ====================================

_LETL_RefusedChain() {
	for Row in [["a disabled engine", false, "mot "], ["no text", true, ""]]
		_LEKT_Run(_Body.Bind(Row))
	_Body(Row, World) {
		global _LLM_Engine
		Waiting := () => 0
		_LLM_Engine["pending_timer"] := Waiting
		_LLM_Engine["timer_active"] := true
		_LLM_Engine["enabled"] := Row[2]
		_LLM_Engine["last_buffer"] := ""
		Guard := _LEKT_Guard(9)
		AssertEqual(false, LLM_Engine_StartTimer("", Row[3], Guard.Fn), Row[1] . ": refused")
		AssertEqual(0, Guard.State.Calls, Row[1] . ": before its caller is asked")
		AssertEqual(0, World.CancelledTimers.Length, Row[1] . ": the armed timer is left alone")
		AssertTrue(_LLM_Engine["pending_timer"] == Waiting, Row[1] . ": and still held")
	}
}
Test("LLM engine chain: a chain that cannot start leaves the armed timer", _LETL_RefusedChain)

; "Never" arms nothing, but the text the armed prediction waited on has changed.
_LETL_NeverTrigger() {
	_LEKT_Run(_Body)
	_Body(World) {
		global _LLM_Engine
		Waiting := () => 0
		_LLM_Engine["pending_timer"] := Waiting, _LLM_Engine["timer_active"] := true
		_LLM_Engine["debounce_ms"] := -1
		AssertEqual(false, LLM_Engine_StartTimer("", "mot ", _LEKT_Guard(9).Fn), "nothing is armed")
		AssertEqual(1, World.CancelledTimers.Length, "the prediction of the older text is withdrawn")
		AssertEqual("", _LLM_Engine["pending_timer"], "and forgotten")
		AssertEqual(false, _LLM_Engine["timer_active"])
	}
}
Test("LLM engine chain: a chain that arms nothing still withdraws the older prediction", _LETL_NeverTrigger)

_LETL_ActiveWindow() {
	_LEKT_Run(_Body)
	_Body(World) {
		Asked := []
		WinGetID.DefineProp("Call", { Call: (Self, Args*) => (Asked.Push(Args), 11) })
		_LLM_Engine_CaptureAcceptSource()
		AssertEqual(1, Asked.Length, "the window is read once")
		AssertEqual("A", Asked[1][1], "and it is the active one")
	}
}
Test("LLM engine typing: the captured window is the active one", _LETL_ActiveWindow)

_LETL_ArmPeriods() {
	Override := LLMRequestPlan.REASON["override"]
	for Row in [[Override, 0, -1], [Override, 90000, -90000], ["debounce", 0, -1], ["debounce", 250, -250]]
		AssertEqual(Row[3], _LLM_Engine_ArmPeriod(Map("why", Row[1], "delay_ms", Row[2])), Row[1] . " " . Row[2])
	AssertEqual("Invalid LLM debounce delay.", _LNQF_Refusal(_LLM_Engine_ArmPeriod.Bind(Map("why", "debounce", "delay_ms", -5))),
		"a setting the debounce does not accept arms nothing")
}
Test("LLM engine typing: the timer's period is the delay, once", _LETL_ArmPeriods)

; The function an error names is the one its reader opens.
_LETL_RefusalsNameTheirFunction() {
	Unknown := "Unknown prediction engine port."
	for Row in [
		[_LLM_Engine_ArmTimer.Bind(() => 0, -5, 1), "_LLM_Engine_ArmTimer", "A debounce scheduler must be callable, or 0 for the engine's timer port."],
		[LLM_Engine_CheckPort.Bind("mail", {}), "LLM_Engine_CheckPort", Unknown],
		[LLM_Engine_CheckPort.Bind("timer", 1), "LLM_Engine_CheckPort", "TimerScheduler must be an object."],
		[LLM_Engine_CheckPort.Bind("timer", {}), "LLM_Engine_CheckPort", "TimerScheduler lacks: After, Cancel"],
		[LLM_Engine_SetPort.Bind("mail", 0), "LLM_Engine_SetPort", Unknown],
	] {
		Raised := _LEPC_ErrorOf(Row[1])
		AssertEqual(Row[3], Raised.Message, "refusal " . A_Index)
		AssertEqual(Row[2], Raised.What, "refusal " . A_Index . " names its function")
	}
}
Test("LLM engine ports: a refusal names the function that refused", _LETL_RefusalsNameTheirFunction)

; The runner loads no prediction tooltip: the renderer's chain start answers here.
LLM_Tooltip_SetChainStart() {
	return "started"
}

_LETL_ChainAnswers() {
	Owner := LLM_ENGINE_DEFAULT_PORTS["tooltip"], Answers := []
	_LEPC_AssertArgs([], _LEPC_Recorded(LLM_Tooltip_SetChainStart, 5, () => Answers.Push(Owner.MarkChainStart())), "MarkChainStart")
	_LEPC_AssertArgs([700], _LEPC_Recorded(LLM_Tooltip_MarkChainTimingOnly, 6, () => Answers.Push(Owner.MarkChainTiming(700))), "MarkChainTiming")
	AssertEqual(5, Answers[1], "the start's answer is handed back")
	AssertEqual(6, Answers[2], "and the timing's")
}
Test("LLM engine ports: the default renderer times the chain", _LETL_ChainAnswers)





; ============================
; ============================
; ======= 2/ Live Mode =======
; ============================
; ============================

Test("LLM live mode: live.json is checked at its first use, then kept",
	_LOCH_Verdict.Bind("reads", "LLM_Live_Config", "live_config_body.ahk"))
Test("LLM live mode: it is off in a driver that just started",
	_LOCH_Verdict.Bind("rest", "LLM_Live_Config", "live_config_body.ahk"))

_LETL_LiveAtRest() {
	global _LLM_Live
	AssertFalse(_LLM_Live["active"], "live mode is off until it is asked for")
	AssertEqual("", _LLM_Live["profile_id"], "it holds no prompt")
	AssertEqual(0, _LLM_Live["num_predictions"], "and no count")
	Decision := LLM_Live_Decide(Map("min_words", 3), Map("profile_id", "translate_en"), 4, Map())
	AssertEqual(4, Decision["num_predictions"], "a prompt without a count of its own takes the menu's")
}
Test("LLM live mode: it starts with no prompt, and the menu's count", _LETL_LiveAtRest)





; =========================================
; =========================================
; ======= 3/ The Rewritten Sentence =======
; =========================================
; =========================================

_LETL_Spans() {
	for Row in [["...", ""], ["!", ""], [" ?! ", ""], ["a", "a"], ["a.", "a."], [". a", "a"], ["Un. Deux.", "Deux."]]
		AssertEqual(Row[2], LLM_Rewrite_SentenceSpan(Row[1]), "the sentence of <" . Row[1] . ">")
	AssertEqual(LLM_Rewrite_MaxTokens(""), LLM_Rewrite_MaxTokens(0), "what is no text counts no character")
}
Test("LLM rewrite: marks alone are no sentence", _LETL_Spans)
