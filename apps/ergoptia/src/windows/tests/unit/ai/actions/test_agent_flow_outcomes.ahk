; tests/unit/ai/actions/test_agent_flow_outcomes.ahk

; ==============================================================================
; MODULE: AI Agent Flow Outcomes (Windows)
; DESCRIPTION:
; What the user sees once System 2 answered or failed: the candidates and
; what their tooltip carries, the notice of each outcome, the spinner that
; goes, and what accepting a candidate runs, learns and reports. Requests,
; connectors and tooltips are the fakes of test_agent.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Shared helpers =======
; =================================
; =================================

; A flow whose request left, ready for its answer.
_LAFO_Asked(Auto := false) {
	Flow := _LAFC_Flow(Auto, Auto ? "typing" : "selection")
	Flow["config"] := LLM_Agent_Config()
	Flow["tools"] := ["Mode focus"]
	Flow["context"] := _LAFC_Context()
	Flow["intent"] := "mail"
	return Flow
}

; A raw System 2 answer holding these actions, as JSON.
_LAFO_Answer(Actions) {
	return "ACTIONS: [" . Actions . "]"
}

global LAFO_REMINDER := '{"type":"reminder","title":"Garage"}'
global LAFO_FOCUS := '{"type":"shortcut","name":"Mode focus"}'
global LAFO_MAIL := '{"type":"mail","body":"Bonjour"}'





; ===================================
; ===================================
; ======= 2/ The answer comes =======
; ===================================
; ===================================

_LAFO_Offers() {
	_LAFC_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_Auto, _LLM_Agent_Generation
		Flow := _LAFO_Asked()
		_LLM_Agent_OnActions(Flow, _LAFO_Answer(LAFO_REMINDER . "," . LAFO_FOCUS . "," . LAFO_MAIL))
		Final := _LPP_LastFinalRender()
		Texts := []
		for Slot in Final.slots
			Texts.Push(Slot.Text)
		AssertEqual("", _LVS_DeepEqual(["⏰ Garage", "⚡ Mode focus", "✉️ Bonjour"], Texts), "one candidate per action")
		AssertEqual(1, Final.active, "the likeliest is selected")
		AssertTrue(Final.is_final, "nothing more will come")
		Meta := Final.meta
		AssertEqual("agent_" . _LLM_Agent_Generation, Meta["offer_id"], "the flow's own tooltip")
		AssertEqual("", _LVS_DeepEqual(Map("hwnd", 7, "control", 9), Meta["accept_source"]), "for the focused control")
		AssertTrue(Meta.Has("app_name"), "of its application")
		_LAFC_Is(true, Meta["is_final"], "final for the tooltip too")
		_LAFC_Is(true, Meta["render_guard"].Call(), "which may paint")
		AssertEqual(1, _LPP_LinesWith(Lines, "SUCCESS", "3 action(s) offered (reminder, shortcut, mail)"),
			"logged by type")
		AssertEqual("", _LLM_Agent_Auto["offer"], "a manual flow teaches nothing")
		_LAFC_Supersede()
		_LAFC_Is(false, Meta["render_guard"].Call(), "until a newer flow begins")
	}
}
Test("LLM agent outcome: the actions are offered in the flow's own tooltip", _LAFO_Offers)

_LAFO_AutomaticOffer() {
	_LAFC_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_Auto, _LLM_Agent_Generation
		Retired := []
		_AAG_WithFn(_LLM_Agent_RetirePrediction, (Self, Flow) => Retired.Push(Flow["generation"]),
			() => _LLM_Agent_OnActions(_LAFO_Asked(true), _LAFO_Answer(LAFO_REMINDER)))
		AssertEqual("", _LVS_DeepEqual([_LLM_Agent_Generation], Retired), "the prediction shown meanwhile gives way")
		AssertEqual("", _LVS_DeepEqual(Map("app", "Word", "intent", "mail", "generation", _LLM_Agent_Generation),
			_LLM_Agent_Auto["offer"]), "the suggestion waits for the user's verdict")
		Slot := _LPP_LastFinalRender().slots[1]
		_LAFC_Is(true, Slot.OnAccept.Call(), "accepted")
		AssertEqual(0.65, LLM_Agent_Threshold("Word", "mail"), "it lowers the threshold of its intent")
		Retired := []
		_AAG_WithFn(_LLM_Agent_RetirePrediction, (Self, Flow) => Retired.Push(1),
			() => _LLM_Agent_OnActions(_LAFO_Asked(), _LAFO_Answer(LAFO_REMINDER)))
		AssertEqual(0, Retired.Length, "a manual flow already cancelled the prediction")
	}
}
Test("LLM agent outcome: an automatic offer takes the prediction's place and is learned from", _LAFO_AutomaticOffer)

_LAFO_NothingToOffer() {
	_LAFC_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _Stub_LlmPresentedRecord
		; The answer, whether the flow is automatic, the notice and the log line
		for Row in [["ACTIONS: []", false, t("llm.agent.no_action"), "SUCCESS", "no action to suggest"],
			["ACTIONS: []", true, "", "SUCCESS", "no action to suggest"],
			["Désolé", false, t("llm.agent.failed"), "WARNING", "holds no action list (6 character(s))"],
			["Désolé", true, "", "WARNING", "holds no action list (6 character(s))"],
			[5, false, t("llm.agent.failed"), "WARNING", "holds no action list (0 character(s))"]] {
			TooltipHide("AgentTest", true)
			Flow := _LAFO_Asked(Row[2])
			_LLM_Agent_ShowLoading(Flow)
			Before := _LPP_LinesWith(Lines, Row[4], Row[5])
			_LLM_Agent_OnActions(Flow, Row[1])
			AssertEqual(Row[3], _LPP_PendingNotice(), "the notice of case " . A_Index)
			AssertFalse(IsObject(_Stub_LlmPresentedRecord), "the spinner of case " . A_Index . " goes")
			AssertEqual(Before + 1, _LPP_LinesWith(Lines, Row[4], Row[5]), "the log of case " . A_Index)
			_LAFC_Supersede()
		}
		AssertEqual("", _LPP_LastFinalRender(), "nothing is offered")
	}
}
Test("LLM agent outcome: an empty or unreadable answer is told to a manual flow only", _LAFO_NothingToOffer)

_LAFO_LateAnswers() {
	_LAFC_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _Stub_LlmTooltipCalls
		Flow := _LAFO_Asked()
		_LAFC_Paused(() => _LLM_Agent_OnActions(Flow, _LAFO_Answer(LAFO_REMINDER)))
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "dropped: the driver is paused"), "during a pause")
		_LAFC_Paused(() => _LLM_Agent_Notify(Flow, "llm.agent.failed"))
		_LAFC_Supersede()
		_LLM_Agent_OnActions(Flow, _LAFO_Answer(LAFO_REMINDER))
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "answer ignored, a newer flow superseded it"), "after another")
		_LLM_Agent_OnActionsFail(Flow, Map("reason", "timeout"))
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "failure ignored, a newer flow superseded it"), "a failure too")
		_LLM_Agent_Notify(Flow, "llm.agent.failed")
		AssertEqual(0, _Stub_LlmTooltipCalls.Length, "no tooltip moves")
		AssertEqual("", _LPP_PendingNotice(), "and no notice shows")
	}
}
Test("LLM agent outcome: an answer that comes too late shows nothing", _LAFO_LateAnswers)

_LAFO_Failures() {
	_LAFC_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _Stub_LlmPresentedRecord, LLM_OLLAMA_BASE_URL
		Flow := _LAFO_Asked()
		_LLM_Agent_ShowLoading(Flow)
		_LLM_Agent_OnActionsFail(Flow, Map("reason", "timeout"))
		AssertEqual(t("llm.agent.failed"), _LPP_PendingNotice(), "a failed request is told")
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "the System 2 request failed (timeout)"), "with its reason")
		AssertFalse(IsObject(_Stub_LlmPresentedRecord), "and its spinner goes")
		Missing := LLM_LocalModelFailure("qwen2.5:7b", LLM_OLLAMA_BASE_URL)
		for Auto in [false, true] {
			TooltipHide("AgentTest", true)
			Flow := _LAFO_Asked(Auto)
			_LLM_Agent_ShowLoading(Flow)
			Offers := []
			_AAG_WithFn(LLM_LocalModelOffer, Offer, () => _LLM_Agent_OnActionsFail(Flow, Missing))
			AssertEqual(1, Offers.Length, "a missing local model is offered once")
			AssertEqual(ObjPtr(Missing), ObjPtr(Offers[1]["failure"]), "for that failure")
			_LAFC_Is(Auto, Offers[1]["automatic"], "without a dialog when the user asked nothing")
			_LAFC_Is(true, Offers[1]["current"].Call(), "while the flow is current")
			AssertFalse(Offers[1]["spinner"], "once its spinner is gone")
			AssertEqual("", _LPP_PendingNotice(), "in place of the failure notice")
			_LAFC_Supersede()
			_LAFC_Is(false, Offers[1]["current"].Call(), "and no longer")
		}
		Offer(Self, Failure, Automatic, CurrentFn) {
			Offers.Push(Map("failure", Failure, "automatic", Automatic, "current", CurrentFn,
				"spinner", IsObject(_Stub_LlmPresentedRecord)))
		}
	}
}
Test("LLM agent outcome: a failure is told, a missing local model offered instead", _LAFO_Failures)





; ==============================
; ==============================
; ======= 3/ Its tooltip =======
; ==============================
; ==============================

_LAFO_Spinner() {
	_LAFC_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _Stub_LlmTooltipCalls, _Stub_LlmPresentedRecord, _LLM_Agent_SourceProbe
		Focus := [Map("hwnd", 7, "control", 9), Map("hwnd", 8, "control", 1)]
		_LLM_Agent_SourceProbe := () => Focus.RemoveAt(1)
		Flow := _LAFO_Asked()
		_LLM_Agent_ShowLoading(Flow)
		Meta := _Stub_LlmTooltipCalls[1].meta
		AssertEqual("agent_" . Flow["generation"], Meta["offer_id"], "the spinner is the flow's")
		AssertEqual(7, Meta["accept_source"]["hwnd"], "for the control focused then")
		AssertTrue(Meta.Has("app_name"), "of its application")
		_LAFC_Is(true, Meta["render_guard"].Call(), "while it is current")
		_LLM_Agent_OnActions(Flow, _LAFO_Answer(LAFO_REMINDER))
		AssertEqual(7, _LPP_LastFinalRender().meta["accept_source"]["hwnd"], "the actions keep that control")
		AssertEqual(1, Focus.Length, "asked for once")
		Shown := _Stub_LlmPresentedRecord
		_LLM_Agent_HideOwnTooltip(Map("generation", Flow["generation"] + 1))
		AssertEqual(ObjPtr(Shown), ObjPtr(_Stub_LlmPresentedRecord), "another flow never hides it")
		_LLM_Agent_HideOwnTooltip(Flow)
		AssertFalse(IsObject(_Stub_LlmPresentedRecord), "its own does")
		Calls := _Stub_LlmTooltipCalls.Length
		_LLM_Agent_HideOwnTooltip(Flow)
		AssertEqual(Calls, _Stub_LlmTooltipCalls.Length, "and there is nothing left to hide")
	}
}
Test("LLM agent outcome: a flow keeps its first focus and hides only its own tooltip", _LAFO_Spinner)

_LAFO_Labels() {
	global _I18nLocale
	Saved := _I18nLocale
	try {
		_I18nLocale := "fr"
		for Row in [["llm.agent.label.mail_to", ["Devis", "a@b.fr"], "✉️ Devis → a@b.fr"],
			["llm.agent.label.mail_to", ["{2}", "{1}"], "✉️ {2} → {1}"],
			["llm.agent.label.mail_to", ["Devis"], "✉️ Devis → {2}"],
			["llm.agent.label.mail_to", [], "✉️ {1} → {2}"],
			["llm.agent.label.mail", ["Devis", "de trop"], "✉️ Devis"]]
			AssertEqual(Row[3], _LLM_Agent_Format(Row[1], Row[2]), "label " . A_Index)
	} finally {
		_I18nLocale := Saved
	}
}
Test("LLM agent outcome: a label takes its arguments literally, in one pass", _LAFO_Labels)





; =================================
; =================================
; ======= 4/ It is accepted =======
; =================================
; =================================

_LAFO_Accepts() {
	_LAFC_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_Auto
		Flow := _LAFO_Asked()
		_LLM_Agent_Auto["offer"] := Map("app", "Word", "intent", "mail", "generation", 1)
		for Row in [[Map("type", "calendar", "title", "Devis"),
				StrReplace(t("llm.agent.done_calendar"), "{1}", "Devis")],
			[Map("type", "reminder", "title", "Garage"), StrReplace(t("llm.agent.done_reminder"), "{1}", "Garage")],
			[Map("type", "mail", "body", "b"), t("llm.agent.done_mail")],
			[Map("type", "shortcut", "name", "Mode focus"),
				StrReplace(t("llm.agent.done_shortcut"), "{1}", "Mode focus")]] {
			TooltipHide("AgentTest", true)
			_LAFC_Is(true, _LLM_Agent_Accept(Flow, Row[1]), Row[1]["type"] . " is carried out")
			AssertEqual(ObjPtr(Row[1]), ObjPtr(Fx.Connector[A_Index]), "by its connector")
			AssertEqual(Row[2], _LPP_PendingNotice(), "which is told")
			AssertTrue(InStr(Row[2], "llm.agent.") == 0 && InStr(Row[2], "{1}") == 0, "in the user's words")
		}
		AssertTrue(_LLM_Agent_Auto["offer"] is Map, "a manual flow settles no automatic suggestion")
		Fx.ConnectorResult := Map("ok", true)
		_LLM_Agent_Accept(Flow, Map("type", "mail", "body", "b"))
		AssertEqual(1, _LPP_LinesWith(Lines, "SUCCESS", "the mail connector succeeded (direct)"), "a path is optional")
		AssertEqual(1, _LPP_LinesWith(Lines, "SUCCESS", "the reminder connector succeeded (fake)"), "and logged")
	}
}
Test("LLM agent outcome: an accepted action runs its connector and says what was done", _LAFO_Accepts)

_LAFO_ConnectorFails() {
	_LAFC_Run(_Body)
	_Body(Fx, Lines, Sent) {
		Flow := _LAFO_Asked()
		for Row in [[Map("ok", false, "reason", "disque plein"), "disque plein"], [Map("ok", false), "unknown"],
			[Map(), "unknown"], ["", "no result"]] {
			TooltipHide("AgentTest", true)
			Fx.ConnectorResult := Row[1]
			_LAFC_Is(false, _LLM_Agent_Accept(Flow, Map("type", "mail", "body", "b")), "result " . A_Index)
			AssertEqual(t("llm.agent.connector_failed"), _LPP_PendingNotice(), "is told as a failure")
			AssertTrue(_LPP_LinesWith(Lines, "ERROR", "the mail connector failed: " . Row[2]) > 0, "with its reason")
		}
	}
}
Test("LLM agent outcome: a connector that does not confirm has failed", _LAFO_ConnectorFails)

_LAFO_AcceptedTooLate() {
	_LAFC_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu, _LLM_Agent_Auto
		Flow := _LAFO_Asked(true)
		Offer := Map("app", "Word", "intent", "mail", "generation", 1)
		_LLM_Agent_Auto["offer"] := Offer
		Mail := Map("type", "mail", "body", "b")
		_LAFC_Is(false, _LAFC_Paused(() => _LLM_Agent_Accept(Flow, Mail)), "paused")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "the accepted mail connector was not run (paused)"))
		_LLM_Menu["enabled"] := false
		_LAFC_Is(false, _LLM_Agent_Accept(Flow, Mail), "the AI off")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "the accepted mail connector was not run (AI off)"))
		AssertEqual(0, Fx.Connector.Length, "nothing runs")
		AssertEqual(ObjPtr(Offer), ObjPtr(_LLM_Agent_Auto["offer"]), "nor is anything learned")
	}
}
Test("LLM agent outcome: a pause or the AI switch between Tab and the connector stops it", _LAFO_AcceptedTooLate)
