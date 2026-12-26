; tests/unit/ai/actions/test_agent_flow_custody.ahk

; ==============================================================================
; MODULE: AI Agent Flow Custody (Windows)
; DESCRIPTION:
; A flow of the agent belongs to the action that began it: what refuses it
; before anything is read, what withdraws it at each step before its request
; leaves, and which guards decide that it is still the current one. Dialogs,
; selections, requests and notices go to the fakes of test_agent.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Shared helpers =======
; =================================
; =================================

; Runs Body(Fx, Lines, Sent) on action, with System 2 on Cerebras.
_LAFC_Run(Body, Selection := "") {
	_LAG_Run(_LAG_Menu("action", "", "cerebras"), _LTN_Screen(Selection), _Ready)
	_Ready(Fx, Lines, Sent) {
		global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		TooltipHide("AgentTest", true)
		Body.Call(Fx, Lines, Sent)
	}
}

; A flow of the current generation, as an action or the automatic mode makes it.
_LAFC_Flow(Auto := false, Source := "selection") {
	global _LLM_Agent_Generation
	return Map("generation", _LLM_Agent_Generation, "source", Source, "auto", Auto,
		"backend", Map("backend", "cerebras", "model", "m", "label", "Cerebras"))
}

; Runs Body with the driver paused.
_LAFC_Paused(Body) {
	Suspend(true)
	try return Body.Call()
	finally Suspend(false)
}

; Moves the agent to a newer flow; true, like a guard that lets through.
_LAFC_Supersede(*) {
	global _LLM_Agent_Generation
	_LLM_Agent_Generation += 1
	return true
}

; Asserts that a condition is the Boolean itself, as the tooltip's guard wants.
_LAFC_Is(Expected, Actual, Message) {
	AssertTrue((Actual is Integer) && Actual == Expected, Message)
}





; =======================================
; =======================================
; ======= 2/ Before anything runs =======
; =======================================
; =======================================

_LAFC_ManualRefusals() {
	_LAFC_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu, _LLM_Engine
		AssertTrue(_LLM_Agent_ManualRefusal() is Map, "precondition: nothing refuses")
		_LLM_Menu["enabled"] := false
		AssertEqual("", _LLM_Agent_ManualRefusal(), "the AI is off")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "refused (disabled): backend 'api', 0 context character(s)"),
			"which is told without a context, since the agent brings its own")
		_LLM_Menu["enabled"] := true
		TooltipHide("AgentTest", true)
		AssertEqual("", _LAFC_Paused(_LLM_Agent_ManualRefusal), "paused")
		AssertEqual("", _LPP_PendingNotice(), "no tooltip while paused")
		_LLM_Menu["agent_mode"] := "off"
		AssertEqual("", _LLM_Agent_ManualRefusal(), "the agent is off")
		AssertEqual(t("llm.agent.off_notice"), _LPP_PendingNotice())
		_LLM_Menu["agent_mode"] := "action"
		_LLM_Menu["agent_system2"] := ""
		AssertEqual("", _LLM_Agent_ManualRefusal(), "no System 2")
		AssertEqual(t("llm.agent.no_system2"), _LPP_PendingNotice())
		_LLM_Menu["agent_system2"] := "cerebras"
		TooltipHide("AgentTest", true)
		Fx.Secure := true
		AssertEqual("", _LLM_Agent_ManualRefusal(), "a secure field")
		Fx.Secure := false
		; An unreadable exclusion list excludes every application
		_LLM_Engine["disabled_apps"] := [""]
		AssertEqual("", _LLM_Agent_ManualRefusal(), "an excluded application")
		AssertEqual("", _LPP_PendingNotice(), "neither shows a notice over the field")
		_LLM_Engine["disabled_apps"] := []
		AssertTrue(_LLM_Agent_ManualRefusal() is Map, "and nothing refuses any more")
	}
}
Test("LLM agent flow: each refusal stops the action with its own notice", _LAFC_ManualRefusals)

_LAFC_SecureField() {
	global _LLM_Agent_SecureFieldFn
	Saved := _LLM_Agent_SecureFieldFn
	try {
		for Row in [[(*) => true, true], [(*) => false, false], [(*) => "yes", true], [_LAFC_Fail, true]] {
			_LLM_Agent_SecureFieldFn := Row[1]
			_LAFC_Is(Row[2], _LLM_Agent_FieldIsSecure(), "probe " . A_Index)
		}
	} finally {
		_LLM_Agent_SecureFieldFn := Saved
	}
}
; A probe that cannot tell.
_LAFC_Fail(*) {
	throw Error("the focus moved")
}
Test("LLM agent flow: a field nobody can identify counts as secure", _LAFC_SecureField)

_LAFC_SelectionSteps() {
	_LAFC_Run(_Body, LAG_SELECTION)
	_Body(Fx, Lines, Sent) {
		global _LLM_Tone_ReadSelection, _LLM_Agent_Generation, _LLM_Menu
		Before := _LLM_Agent_Generation
		_LLM_Menu["agent_mode"] := "off"
		_LAFC_Is(false, LLM_Agent_TriggerSelection(), "a refused action")
		AssertEqual(Before, _LLM_Agent_Generation, "retires no flow")
		_LLM_Menu["agent_mode"] := "action"
		_LAFC_Is(true, LLM_Agent_TriggerSelection(), "a selection being read")
		AssertEqual(Before + 1, _LLM_Agent_Generation, "is the next flow")
		AssertEqual(1, Fx.Remote.Length, "whose text is sent")
		_LLM_Tone_ReadSelection := (OnReady) => false
		_LAFC_Is(false, LLM_Agent_TriggerSelection(), "a clipboard that is busy")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "the selection could not be read"), "is logged")
		AssertEqual(1, Fx.Remote.Length, "and nothing more is sent")
	}
}
Test("LLM agent flow: a selection starts the next flow, unless it cannot be read", _LAFC_SelectionSteps)

_LAFC_SelectionArrives() {
	_LAFC_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_Generation, _Stub_LlmTooltipCalls
		Backend := _LAFC_Flow()["backend"]
		_LLM_Agent_OnSelection(_LLM_Agent_Generation - 1, Backend, "texte")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "superseded it before the selection arrived"), "a late one")
		_LAFC_Paused(() => _LLM_Agent_OnSelection(_LLM_Agent_Generation, Backend, "texte"))
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "dropped: the driver is paused"), "one during a pause")
		AssertEqual("", _LPP_PendingNotice(), "are dropped without a notice")
		for Text in ["", " `t`r`n" . Chr(11) . Chr(12), 5] {
			TooltipHide("AgentTest", true)
			_LLM_Agent_OnSelection(_LLM_Agent_Generation, Backend, Text)
			AssertEqual(t("llm.agent.no_selection"), _LPP_PendingNotice(), "nothing selected " . A_Index)
		}
		AssertEqual(0, Fx.Remote.Length, "none of them is sent")
		_LLM_Agent_OnSelection(_LLM_Agent_Generation, Backend, " texte ")
		AssertEqual("SOURCE:`n texte ", _LAG_Request(Fx.Remote[1])["user"], "a text is sent as it is")
		AssertEqual(_LAG_System2Prompt("selection"), _LAG_Request(Fx.Remote[1])["system"], "as a selection")
		AssertTrue(_Stub_LlmTooltipCalls[1].HasOwnProp("loading"), "with its spinner, since the user waits for it")
	}
}
Test("LLM agent flow: a selection that arrives late, paused or blank is not sent", _LAFC_SelectionArrives)

_LAFC_CommandSteps() {
	_LAFC_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_PromptFn, _LLM_Agent_Generation, _LLM_Menu, _Stub_LlmTooltipCalls
		Before := _LLM_Agent_Generation
		_LLM_Menu["agent_mode"] := "off"
		_LAFC_Is(false, LLM_Agent_TriggerCommand(), "a refused action")
		AssertEqual(0, Fx.Prompts.Length, "opens no dialog")
		_LLM_Menu["agent_mode"] := "action"
		Fx.PromptAnswers.Push(Map("ok", false, "value", "réunion demain"), Map("ok", true, "value", "`t`n"))
		_LAFC_Is(false, LLM_Agent_TriggerCommand(), "a dialog closed on a text")
		_LAFC_Is(false, LLM_Agent_TriggerCommand(), "a blank command")
		AssertEqual("", _LVS_DeepEqual(Map("title", t("dialog.agent.command_title"), "text",
			t("dialog.agent.command_prompt"), "default", ""), Fx.Prompts[1]), "the dialog asks for a command, empty")
		Dialog := _LLM_Agent_PromptFn
		try {
			_LLM_Agent_PromptFn := (*) => (Suspend(true), Map("ok", true, "value", "réunion demain"))
			_LAFC_Is(false, LLM_Agent_TriggerCommand(), "a pause while the dialog was open")
		} finally {
			Suspend(false)
		}
		_LLM_Agent_PromptFn := (*) => (_LAFC_Supersede(), Map("ok", true, "value", "réunion demain"))
		_LAFC_Is(false, LLM_Agent_TriggerCommand(), "a newer flow while it was open")
		AssertEqual(Before + 1, _LLM_Agent_Generation, "none of these began a flow of its own")
		AssertEqual(0, Fx.Remote.Length + _Stub_LlmTooltipCalls.Length, "nor sent or showed anything")
		_LLM_Agent_PromptFn := Dialog
		Fx.PromptAnswers.Push(Map("ok", true, "value", "réunion demain"))
		_LAFC_Is(true, LLM_Agent_TriggerCommand(), "a command")
		AssertEqual(Before + 2, _LLM_Agent_Generation, "is the next flow")
		AssertEqual("SOURCE:`nréunion demain", _LAG_Request(Fx.Remote[1])["user"], "and is sent")
		AssertTrue(_Stub_LlmTooltipCalls[1].HasOwnProp("loading"), "with its spinner, since the user waits for it")
	}
}
Test("LLM agent flow: a command is sent only when its dialog is confirmed and still current", _LAFC_CommandSteps)

_LAFC_NativeDialog() {
	Shown := []
	for Row in [["OK", "texte", true], ["Cancel", "brouillon", false], ["Timeout", "", false]] {
		Answer := _LAFC_AskNatively(Row[1], Row[2], Shown)
		AssertEqual("", _LVS_DeepEqual(Map("ok", Row[3], "value", Row[2]), Answer), "the dialog answered " . Row[1])
		AssertEqual("", _LVS_DeepEqual(["Question", "Titre", "w560 h160", "Défaut"], Shown[A_Index]), "as it was asked")
	}
}
; Opens the agent's native dialog, replaced by one that answers at once.
_LAFC_AskNatively(Result, Value, Shown) {
	Answer := 0
	_AAG_WithFn(Ui_InputBox, (Self, Args*) => (Shown.Push(Args), { Result: Result, Value: Value }), _Ask)
	return Answer
	_Ask() {
		Answer := _LLM_Agent_NativePrompt("Titre", "Question", "Défaut")
	}
}
Test("LLM agent flow: only OK confirms the native dialog", _LAFC_NativeDialog)





; ===========================================
; ===========================================
; ======= 3/ Until the request leaves =======
; ===========================================
; ===========================================

_LAFC_AskCustody() {
	_LAFC_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_ContextProbe
		Contexts := 0
		_LLM_Agent_ContextProbe := (*) => (Contexts += 1, _LAG_Context(Fx))
		Flow := _LAFC_Flow()
		_LAFC_Supersede()
		_LAFC_Is(false, LLM_Agent_Ask(Flow, "texte"), "a flow already superseded")
		AssertEqual(0, Contexts, "reads no context")
		Flow := _LAFC_Flow()
		_LLM_Agent_ContextProbe := (*) => (_LAFC_Supersede(), _LAG_Context(Fx))
		_LAFC_Is(false, LLM_Agent_Ask(Flow, "texte"), "a flow superseded while its context was read")
		AssertFalse(Flow.Has("config"), "goes no further")
		Known := _LAFC_Flow()
		Known["context"] := _LAFC_Context()
		Known["typing_probe"] := (*) => false
		_LAFC_Is(false, LLM_Agent_Ask(Known, "texte"), "a typing origin that changed")
		Known := _LAFC_Flow()
		Known["context"] := _LAFC_Context()
		Known["typing_probe"] := _LAFC_Supersede
		_LAFC_Is(false, LLM_Agent_Ask(Known, "texte"), "a newer flow during that check")
		AssertEqual(0, Fx.Remote.Length, "sends nothing")
		Known := _LAFC_Flow()
		Known["context"] := _LAFC_Context()
		Known["typing_probe"] := (*) => true
		_LAFC_Is(true, LLM_Agent_Ask(Known, "texte"), "a current flow")
		AssertContains(_LAG_Request(Fx.Remote[1])["system"], "selected in Word (window: Lettre)",
			"is sent with the context it already had")
		AssertFalse(Known["context"].Has("source"), "which it leaves as it was")
		Fx.Remote[1]["on_success"].Call('ACTIONS: [{"type":"shortcut","name":"Mode focus"}]')
		AssertEqual(1, _LPP_LastFinalRender().slots.Length, "and its answer is held to the tools of that context")
	}
}
; A context read earlier, unlike the one the probe gives.
_LAFC_Context() {
	return Map("app", "Word", "window", "Lettre", "now", "2027-01-10T09:00", "weekday", "Sunday",
		"timezone", "UTC", "language", "fr", "tools", ["Mode focus"])
}
Test("LLM agent flow: a withdrawal at any step before the request sends nothing", _LAFC_AskCustody)

_LAFC_AskWithoutBackend() {
	_LAFC_Run(_Body)
	_Body(Fx, Lines, Sent) {
		_AAG_WithFn(_LLM_Vision_ResolveTarget, (*) => "", () => _LAFC_Is(false,
			LLM_Agent_Ask(_LAFC_Flow(), "texte"), "a System 2 that went away"))
		AssertEqual(t("llm.agent.failed"), _LPP_PendingNotice(), "is told to the user who waits")
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "System 2 'cerebras' has no API entry with a key"),
			"and logged")
		TooltipHide("AgentTest", true)
		_AAG_WithFn(_LLM_Vision_ResolveTarget, (*) => (_LAFC_Supersede(), ""), () => _LAFC_Is(false,
			LLM_Agent_Ask(_LAFC_Flow(), "texte"), "one that went away with its flow"))
		AssertEqual("", _LPP_PendingNotice(), "is not")
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "has no API entry with a key"), "nor logged as a failure")
	}
}
Test("LLM agent flow: a System 2 lost on the way is told only to the flow it fails", _LAFC_AskWithoutBackend)

_LAFC_PredictionGivesWay() {
	_LAFC_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _Stub_LlmTooltipCalls
		for Row in [[false, 1], [true, 0]] {
			Flow := _LAFC_Flow(Row[1])
			Cancels := [], _Stub_LlmTooltipCalls := []
			_AAG_WithFn(_LLM_Vision_CancelEngine, (*) => Cancels.Push(1), () => LLM_Agent_Ask(Flow, "texte"))
			AssertEqual(Row[2], Cancels.Length, Row[1] ? "an automatic flow leaves it" : "a manual flow cancels it")
			AssertEqual(Row[2], _Stub_LlmTooltipCalls.Length, "and only a manual flow shows a spinner")
		}
		AssertEqual(2, Fx.Remote.Length, "both are sent")
	}
}
Test("LLM agent flow: a prediction gives way only to a flow the user asked for", _LAFC_PredictionGivesWay)





; =======================================
; =======================================
; ======= 4/ Which one is current =======
; =======================================
; =======================================

_LAFC_CurrentFlow() {
	_LAFC_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_System1Revision, _LLM_Agent_Generation, _LLM_Menu
		Flow := _LAFC_Flow()
		AssertTrue(_LLM_Agent_IsCurrent(Flow), "a flow of the newest generation")
		_LAFC_Is(true, _LLM_Agent_FlowRenderIsCurrent(Flow), "may paint")
		_LAFC_Is(false, _LAFC_Paused(() => _LLM_Agent_FlowRenderIsCurrent(Flow)), "but not during a pause")
		Flow["system1_revision"] := _LLM_Agent_System1Revision
		AssertTrue(_LLM_Agent_IsCurrent(Flow), "with System 1's current source")
		Flow["system1_revision"] := _LLM_Agent_System1Revision - 1
		AssertFalse(_LLM_Agent_IsCurrent(Flow), "not once it changed")
		_LAFC_Is(false, _LLM_Agent_FlowRenderIsCurrent(Flow), "nor may it paint")
		Flow["system1_revision"] := _LLM_Agent_System1Revision
		Flow["typing_guard"] := (*) => true
		AssertTrue(_LLM_Agent_IsCurrent(Flow), "with a typing guard that lets it through")
		Flow["typing_guard"] := (*) => false
		AssertFalse(_LLM_Agent_IsCurrent(Flow), "not once the guard refuses")
		Flow["typing_guard"] := _LAFC_MoveSystem1
		AssertFalse(_LLM_Agent_IsCurrent(Flow), "nor when System 1 changes during the guard")
		Flow["system1_revision"] := _LLM_Agent_System1Revision
		Flow["typing_guard"] := _LAFC_Supersede
		AssertFalse(_LLM_Agent_IsCurrent(Flow), "nor when a newer flow begins during it")
		AssertFalse(_LLM_Agent_IsCurrent(Map("generation", _LLM_Agent_Generation - 1)), "an older generation")
	}
}
; Changes System 1's source while a guard runs; true, as one that lets through.
_LAFC_MoveSystem1(*) {
	global _LLM_Agent_System1Revision
	_LLM_Agent_System1Revision += 1
	return true
}
Test("LLM agent flow: a flow is current by its generation, its System 1 and its guard", _LAFC_CurrentFlow)

_LAFC_CurrentTriage() {
	_LAFC_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_System1Revision, _LLM_Agent_Generation, _LLM_Menu
		Flow := _LLM_Agent_Generation, Source := _LLM_Agent_System1Revision
		_LAFC_Is(true, _LLM_Agent_RenderIsCurrent(Flow), "the newest generation may paint")
		_LAFC_Is(false, _LLM_Agent_RenderIsCurrent(Flow - 1), "an older one may not")
		_LAFC_Is(false, _LAFC_Paused(() => _LLM_Agent_RenderIsCurrent(Flow)), "nor any during a pause")
		_LAFC_Is(true, _LLM_Agent_TriageIsCurrent(Flow, Source), "a triage of both")
		_LAFC_Is(false, _LLM_Agent_TriageIsCurrent(Flow - 1, Source), "an older flow's")
		_LAFC_Is(false, _LLM_Agent_TriageIsCurrent(Flow, Source - 1), "an older System 1's")
		_LLM_Menu["enabled"] := false
		_LAFC_Is(false, _LLM_Agent_TriageIsCurrent(Flow, Source), "with the AI off")
		_LLM_Menu["enabled"] := true
		AssertTrue(_LLM_Agent_TypingTriageCurrent(Flow, Source, (*) => true), "a guard that lets it through")
		AssertFalse(_LLM_Agent_TypingTriageCurrent(Flow, Source, (*) => false), "one that refuses")
		AssertFalse(_LLM_Agent_TypingTriageCurrent(Flow, Source - 1, (*) => true), "an older System 1 again")
		AssertFalse(_LLM_Agent_TypingTriageCurrent(Flow, Source, _LAFC_Supersede), "a newer flow during the guard")
	}
}
Test("LLM agent flow: a triage is current by its flow, its System 1 and the AI switch", _LAFC_CurrentTriage)
