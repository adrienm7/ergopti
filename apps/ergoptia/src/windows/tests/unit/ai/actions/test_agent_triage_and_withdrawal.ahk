; tests/unit/ai/actions/test_agent_triage_and_withdrawal.ahk

; ==============================================================================
; MODULE: AI Agent Triage and Withdrawal (Windows)
; DESCRIPTION:
; Which triage wakes System 2, which tooltips its actions may replace, and what
; a pause or the AI switch withdraws. The scenarios run on the fixture of
; test_agent_automatic_admission.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ On the triage =======
; ================================
; ================================

; A flow that waits for its triage.
_LAAA_Triaged() {
	Flow := _LAFC_Flow(true, "typing")
	Flow["context"] := _LAFC_Context()
	Flow["sentence"] := LAAA_SENTENCE
	return Flow
}

_LAAA_Wakes() {
	_LAAA_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu
		At := (Intent, Probability) => Map("intent", Intent, "probability", Probability)
		Late := _LAAA_Triaged()
		_LAFC_Supersede()
		_LLM_Agent_OnTriage(Late, At("mail", 0.9))
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "triage ignored, the user kept typing"), "a late triage")
		_LAFC_Paused(() => _LLM_Agent_OnTriage(_LAAA_Triaged(), At("mail", 0.9)))
		_LLM_Menu["enabled"] := false
		_LLM_Agent_OnTriage(_LAAA_Triaged(), At("mail", 0.9))
		_LLM_Menu["enabled"] := true
		_LLM_Agent_OnTriage(_LAAA_Triaged(), "")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "the triage is unreadable"), "an unreadable one")
		_LLM_Agent_OnTriage(_LAAA_Triaged(), At("mail", 0.69))
		_LLM_Agent_OnTriage(_LAAA_Triaged(), At("none", 0.99))
		AssertEqual(2, _LPP_LinesWith(Lines, "INFO", "nothing suggested"), "one under its threshold, one of nothing")
		AssertEqual(0, Fx.Remote.Length, "none of them wakes System 2")
		Flow := _LAAA_Triaged()
		_LLM_Agent_OnTriage(Flow, At("mail", 0.7))
		AssertEqual(1, Fx.Remote.Length, "one at its threshold does")
		AssertEqual("mail", Flow["intent"], "for its intent")
		AssertEqual("SOURCE:`n" . LAAA_SENTENCE, _LAG_Request(Fx.Remote[1])["user"], "about the sentence")
		LLM_Agent_LearnOutcome("Word", "mail", false)
		_LLM_Agent_OnTriage(_LAAA_Triaged(), At("mail", 0.7))
		AssertEqual(1, Fx.Remote.Length, "a threshold learned in that application holds it back")
		_LLM_Agent_OnTriage(_LAAA_Triaged(), At("calendar", 0.7))
		AssertEqual(2, Fx.Remote.Length, "for that intent only")
	}
}
Test("LLM agent typing: a current triage at its threshold wakes System 2", _LAAA_Wakes)





; ==========================================
; ==========================================
; ======= 2/ Tooltips and withdrawal =======
; ==========================================
; ==========================================

_LAAA_AutomaticPredictions() {
	_LAAA_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Engine, _Stub_LlmTooltipVisible, _Stub_LlmPresentedRecord
		At := (OfferId) => { Lifecycle: { OfferId: OfferId } }
		_LLM_Engine["explicit_request_id"] := 5
		_LLM_Engine["request_prompt_override"] := Map("request_id", 6, "live", true)
		for Row in [[0, false], ["", false], [{}, false], [{ Lifecycle: 5 }, false], [At("agent_4"), false],
			[At(0), false], [At(-1), false], [At(1.5), false], [At(5), false], [At(6), false], [At(7), true]]
			_LAFC_Is(Row[2], _LLM_Agent_IsAutoPrediction(Row[1]), "record " . A_Index)
		_LLM_Engine.Delete("explicit_request_id")
		_LAFC_Is(true, _LLM_Agent_IsAutoPrediction(At(1)), "the first request is one, when none was asked for")
		_Stub_LlmPresentedRecord := At("vision_3")
		_LAFC_Is(false, _LLM_Agent_SurfaceIsHeld(), "a tooltip no longer visible holds nothing")
		_Stub_LlmTooltipVisible := true
		_LAFC_Is(true, _LLM_Agent_SurfaceIsHeld(), "another AI tooltip holds the surface")
		_Stub_LlmPresentedRecord := At(7)
		_LAFC_Is(false, _LLM_Agent_SurfaceIsHeld(), "an automatic prediction does not")
	}
}
Test("LLM agent typing: only an automatic prediction's tooltip can be replaced", _LAAA_AutomaticPredictions)

_LAAA_RetiresPrediction() {
	_LAAA_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Engine, _Stub_LlmPresentedRecord
		_LLM_Engine["explicit_request_id"] := 0
		Flow := _LAFC_Flow(true)
		for Row in [[7, false, 1], ["vision_3", true, 1]] {
			Record := { Lifecycle: { OfferId: Row[1] } }
			_Stub_LlmPresentedRecord := Record
			_LLM_Engine["timer_active"] := true
			Request := _LLM_Engine.Get("request_id", 0)
			_LLM_Agent_RetirePrediction(Flow)
			AssertFalse(_LLM_Engine["timer_active"], "the pending prediction is cancelled")
			AssertEqual(Request + 1, _LLM_Engine["request_id"], "the one in flight too")
			AssertEqual(Row[2], IsObject(_Stub_LlmPresentedRecord), "only its own tooltip goes")
			AssertEqual(Row[3], _LPP_LinesWith(Lines, "INFO", "replace the prediction tooltip"), "which is logged")
		}
	}
}
Test("LLM agent typing: the actions retire the prediction and its tooltip, no other", _LAAA_RetiresPrediction)

_LAAA_Withdrawals() {
	for Row in [["paused", "was paused"], ["off", "the AI was switched off"]]
		_LAAA_Run(_Body.Bind(Row))
	_Body(Row, Fx, Lines, Sent) {
		global _LLM_Agent_Generation, _LLM_Agent_Auto
		LLM_Agent_OnTyping("Bonjour")
		_LLM_Agent_Auto["offer"] := Map("app", "Word", "intent", "mail", "generation", 1)
		Before := _LLM_Agent_Generation
		Resets := []
		_AAG_WithFn(LLM_Bridge_ResetAgentFeed, (Self, Why) => Resets.Push(Why), _Withdraw)
		AssertEqual(Before + 1, _LLM_Agent_Generation, "the flow in flight is retired")
		AssertEqual(0, Fx.Scheduled[2]["period"], "the pause is cancelled")
		AssertEqual(2, Fx.Scheduled.Length, "and nothing is learned from the suggestion")
		AssertEqual("", _LLM_Agent_Auto["offer"], "which is dropped")
		AssertEqual(1, Resets.Length, "the typing feed stops")
		AssertContains(Resets[1], Row[2], "for its reason")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "flow in flight retired (" . Resets[1] . ")"), "which is logged")
		_Withdraw() {
			if (Row[1] == "paused")
				_LAFC_Is(true, LLM_Agent_OnSuspend(), "the pause step succeeds")
			else
				LLM_Agent_OnAiSwitchedOff()
		}
	}
}
Test("LLM agent typing: a pause and the AI switch withdraw everything, unlearned", _LAAA_Withdrawals)

_LAAA_SwitchedOffTooltip() {
	_LAAA_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _Stub_LlmPresentedRecord
		At := (OfferId) => { Lifecycle: { OfferId: OfferId } }
		for Row in [[0, 0], [{}, 0], [{ Lifecycle: 5 }, 0], [At(7), 0], [At("vision_3"), 0], [At("agent"), 0],
			[At("xagent_4"), 0], [At("agent_4"), 1]] {
			_Stub_LlmPresentedRecord := Row[1]
			Hidden := []
			_AAG_WithFn(LLM_Tooltip_HideExact, (Self, Record) => Hidden.Push(Record), LLM_Agent_OnAiSwitchedOff)
			AssertEqual(Row[2], Hidden.Length, "record " . A_Index)
			if Row[2]
				AssertEqual(ObjPtr(Row[1]), ObjPtr(Hidden[1]), "the agent's own")
		}
	}
}
Test("LLM agent typing: the AI switch hides the agent's tooltip and no other", _LAAA_SwitchedOffTooltip)
