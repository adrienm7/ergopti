; tests/unit/ai/actions/test_agent_settings_and_backends.ahk

; ==============================================================================
; MODULE: AI Agent Settings and Backends (Windows)
; DESCRIPTION:
; Where the agent reads its settings, why a backend is not usable, what a
; committed setting changes and withdraws, and which backend answers as Jev.
; Every request, commit and rebuild goes to the fakes of test_agent.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Shared helpers =======
; =================================
; =================================

; Runs Body(Fx, Lines, Sent) with a mode and the two systems.
_LASB_Run(Mode, System1, System2, Body) {
	_LAG_Run(_LAG_Menu(Mode, System1, System2), _LTN_Screen(""), Body)
}

; @returns {String} The message of the ValueError Fn throws, "none" without one.
_LASB_Refusal(Fn) {
	try Fn.Call()
	catch ValueError as Refusal
		return Refusal.Message
	return "none"
}

; The two revisions a withdrawn setting moves: the flow's and System 1's.
_LASB_Revisions() {
	global _LLM_Agent_Generation, _LLM_Agent_System1Revision
	return [_LLM_Agent_Generation, _LLM_Agent_System1Revision]
}





; ====================================
; ====================================
; ======= 2/ Reading a setting =======
; ====================================
; ====================================

_LASB_ReadsSettings() {
	_LASB_Run("auto", "local", "cerebras", _Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu
		Apps := ["slack.exe"]
		_LLM_Menu["agent_disabled_apps"] := Apps
		AssertEqual("local", LLM_Agent_Setting("agent_system1"))
		AssertEqual("cerebras", LLM_Agent_Setting("agent_system2"))
		AssertEqual("auto", LLM_Agent_Setting("agent_mode"))
		AssertEqual(ObjPtr(Apps), ObjPtr(LLM_Agent_Setting("agent_disabled_apps")))
		for Key in ["agent_system3", "enabled", ""]
			AssertEqual("LLM_Agent_Setting: unknown agent setting " . Key . ".",
				_LASB_Refusal(LLM_Agent_Setting.Bind(Key)), "another setting is not the agent's")
		_LLM_Menu.Delete("agent_mode")
		AssertEqual("off", LLM_Agent_Setting("agent_mode"), "a setting not restored yet has its default")
		Menu := _LLM_Menu
		try {
			_LLM_Menu := ""
			AssertEqual("off", LLM_Agent_Setting("agent_mode"), "as before any menu exists")
		} finally {
			_LLM_Menu := Menu
		}
	}
}
Test("LLM agent settings: the menu's value, else the default, of the agent's own keys", _LASB_ReadsSettings)

; Asserts why a system's setting is not usable.
_LASB_Unusable(Key, Value, Expected) {
	global _LLM_Menu
	_LLM_Menu[Key] := Value
	Reason := "left over"
	AssertEqual("", LLM_Agent_Backend(Key, &Reason), Key . " = " . Value)
	AssertEqual(Expected, Reason, Key . " = " . Value)
}

_LASB_UnusableBackends() {
	_LASB_Run("action", "", "", _Body)
	_Body(Fx, Lines, Sent) {
		for Key in ["agent_system1", "agent_system2"] {
			_LASB_Unusable(Key, "", "off")
			_LASB_Unusable(Key, "Not a backend", "invalid backend id")
			_LASB_Unusable(Key, "openai_compat", "no model for 'openai_compat'")
			_LASB_Unusable(Key, "nope", "no model for 'nope'")
			_LASB_Unusable(Key, "nope|m", "'nope' is not an API provider")
			_LASB_Unusable(Key, "anthropic", "no API entry is configured for 'anthropic'")
		}
		_LASB_Unusable("agent_system2", "typesafe",
			"'typesafe' answers typed questions only, it cannot write actions")
	}
}
Test("LLM agent backends: an unusable setting gives its reason", _LASB_UnusableBackends)

_LASB_UsableBackends() {
	_LASB_Run("action", "", "", _Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu
		Server := t("llm.vision.local_backend")
		; The setting, its value, then the backend, the model and the label it runs
		for Row in [["agent_system2", "local", "local", "qwen2.5:7b", Server],
			["agent_system1", "local|qwen3:14b", "local", "qwen3:14b", Server],
			["agent_system2", "cerebras|m", "cerebras", "m", "Cerebras"],
			["agent_system1", "typesafe", "typesafe", "jev-latest", "TypeSafe (Jev)"]] {
			_LLM_Menu[Row[1]] := Row[2]
			Reason := "left over"
			AssertEqual("", _LVS_DeepEqual(Map("backend", Row[3], "model", Row[4], "label", Row[5]),
				LLM_Agent_Backend(Row[1], &Reason)), Row[1] . " = " . Row[2])
			AssertEqual("", Reason, "a usable backend has no reason")
		}
	}
}
Test("LLM agent backends: a usable setting names its backend, model and label", _LASB_UsableBackends)

_LASB_Choices() {
	global LLM_API_PROVIDER_ORDER, LLM_API_PROVIDERS
	Server := t("llm.vision.local_backend")
	AssertTrue(Server != "" && Server != "llm.vision.local_backend", "the local server has a label")
	All := [Map("value", "local", "label", Server)]
	Chat := [Map("value", "local", "label", Server)]
	for Id in LLM_API_PROVIDER_ORDER {
		Choice := Map("value", Id, "label", LLM_API_PROVIDERS[Id]["Label"])
		All.Push(Choice)
		if (Id != "typesafe" && Id != "openrouter_jev")
			Chat.Push(Choice)
	}
	AssertEqual("", _LVS_DeepEqual(All, LLM_Agent_BackendChoices("agent_system1")), "System 1 takes them all")
	AssertEqual("", _LVS_DeepEqual(Chat, LLM_Agent_BackendChoices("agent_system2")), "System 2 those that chat")
	AssertEqual("LLM_Agent_BackendChoices: unknown system agent_mode.",
		_LASB_Refusal(LLM_Agent_BackendChoices.Bind("agent_mode")), "a mode has no backend")
	for Row in [["local", Server], ["cerebras", "Cerebras"], ["typesafe", "TypeSafe (Jev)"], ["gone", "gone"]]
		AssertEqual(Row[2], LLM_Agent_BackendLabel(Row[1]), "the label of " . Row[1])
}
Test("LLM agent backends: the choices of each system, in the providers' order", _LASB_Choices)

_LASB_Jev() {
	for Row in [["typesafe", "jev-latest", true], ["typesafe", "other", true],
		["backboard", "typesafe/jev-latest", true], ["backboard", "typesafe", false],
		["backboard", "xtypesafe/jev", false], ["backboard", "openai/gpt-4o-mini", false],
		["cerebras", "typesafe/jev-latest", false], ["local", "typesafe/jev-latest", false]]
		AssertTrue(_LLM_Agent_IsJev(Map("backend", Row[1], "model", Row[2])) == Row[3], Row[1] . "|" . Row[2])
}
Test("LLM agent backends: Jev is a decisions provider or Backboard's typesafe models", _LASB_Jev)





; =======================================
; =======================================
; ======= 3/ Committing a setting =======
; =======================================
; =======================================

_LASB_Commits() {
	_LASB_Run("action", "", "cerebras", _Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu, _LLM_Agent_CommitFn
		AssertTrue(LLM_Agent_CommitSetting("agent_system2", "local") == true, "a durable change")
		AssertEqual("local", _LLM_Menu["agent_system2"], "is live")
		AssertEqual("", _LVS_DeepEqual(["the AI agent 'agent_system2' setting"], Fx.Commits), "named to its commit")
		AssertEqual(1, Fx.Rebuilds, "and redraws the tray")
		AssertEqual("LLM_Agent_CommitSetting: invalid value for agent_mode.",
			_LASB_Refusal(LLM_Agent_CommitSetting.Bind("agent_mode", "sometimes")), "an unknown mode")
		for Answer in [false, 0, 2, 1.0, "1", ""] {
			_LLM_Agent_CommitFn := _LASB_Answer.Bind(Answer)
			AssertTrue(LLM_Agent_CommitSetting("agent_system2", "cerebras") == false, "not acknowledged " . A_Index)
		}
		AssertEqual(1, Fx.Rebuilds, "a refused change redraws nothing")
		AssertEqual(1, Fx.Commits.Length, "nor is another one made")
	}
}
; A transaction that answers what it is given to answer.
_LASB_Answer(Answer, Context, MutateFn, ApplyFn) {
	return Answer
}
Test("LLM agent settings: only an acknowledged transaction changes and redraws", _LASB_Commits)

_LASB_Withdrawals() {
	_LASB_Run("action", "", "cerebras", _Body)
	_Body(Fx, Lines, Sent) {
		; The setting, its previous and next value, then how far the flow and System 1 move
		for Row in [["agent_system2", "cerebras", "local", 1, 0], ["agent_system2", "local", "local", 0, 0],
			["agent_mode", "action", "off", 1, 0], ["agent_mode", "off", "off", 0, 0],
			["agent_system1", "", "local", 0, 1], ["agent_system1", "local", "local", 0, 0],
			["agent_disabled_apps", "a", "b", 0, 0]] {
			Before := _LASB_Revisions()
			AssertTrue(_LLM_Agent_ApplyCommitted(Row[1], Row[2], Map(Row[1], Row[3])) == true, "the tail succeeds")
			After := _LASB_Revisions()
			AssertEqual(Row[4], After[1] - Before[1], Row[1] . " " . Row[2] . " to " . Row[3] . ": the flow")
			AssertEqual(Row[5], After[2] - Before[2], Row[1] . " " . Row[2] . " to " . Row[3] . ": System 1")
		}
		Candidate := Map("agent_mode", "off")
		AssertTrue(_LLM_Agent_SetCandidate("agent_mode", "auto", Candidate) == true, "a menu state takes the value")
		AssertEqual("auto", Candidate["agent_mode"], "as given")
		AssertTrue(_LLM_Agent_SetCandidate("agent_mode", "auto", "") == false, "anything else is refused")
	}
}
Test("LLM agent settings: a changed mode or System 2 retires the flow, a changed System 1 its triage",
	_LASB_Withdrawals)





; ===============================
; ===============================
; ======= 4/ The mode set =======
; ===============================
; ===============================

_LASB_ModeRefusals() {
	_LASB_Run("action", "", "cerebras", _Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu, _LLM_Agent_CommitFn
		AssertEqual("LLM_Agent_SetMode: unknown mode sometimes.", _LASB_Refusal(LLM_Agent_SetMode.Bind("sometimes")))
		AssertTrue(LLM_Agent_SetMode("auto") == false, "no System 1")
		AssertEqual(t("llm.agent.no_system1"), _LPP_PendingNotice(), "is told")
		_LLM_Menu["agent_system1"] := "cerebras"
		_LLM_Menu["agent_system2"] := ""
		AssertTrue(LLM_Agent_SetMode("auto") == false, "no System 2")
		AssertEqual(t("llm.agent.no_system2"), _LPP_PendingNotice(), "is told")
		AssertEqual("action", _LLM_Menu["agent_mode"], "the mode stays")
		AssertTrue(LLM_Agent_SetMode("action") == false, "the current mode is no change")
		AssertEqual(0, Fx.Commits.Length, "so nothing is written")
		_LLM_Menu["agent_system2"] := "cerebras"
		_LLM_Menu["agent_mode"] := "auto"
		_LLM_Agent_CommitFn := (*) => false
		AssertTrue(LLM_Agent_SetMode("off") == false, "a refused write")
		AssertEqual(0, _LPP_LinesWith(Lines, "INFO", "automatic mode stopped"), "leaves the automatic mode running")
		TooltipHide("AgentTest", true)
		AssertTrue(LLM_Agent_ToggleAuto() == false, "and the toggle")
		AssertEqual("", _LPP_PendingNotice(), "says nothing")
	}
}
Test("LLM agent mode: a refused mode changes nothing and says why", _LASB_ModeRefusals)

_LASB_ModeChanges() {
	_LASB_Run("action", "cerebras", "cerebras", _Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu, _LLM_Agent_Auto, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		_LLM_Agent_RememberTriaged("une phrase")
		AssertTrue(LLM_Agent_ToggleAuto() == true, "on")
		AssertEqual("auto", _LLM_Menu["agent_mode"])
		AssertEqual(t("llm.agent.auto_on"), _LPP_PendingNotice())
		AssertTrue(_LLM_Agent_Auto["triaged"].Has("une phrase"), "turning it on forgets nothing")
		AssertEqual(0, _LPP_LinesWith(Lines, "INFO", "automatic mode stopped"), "nor stops anything")
		AssertTrue(LLM_Agent_ToggleAuto() == true, "and off")
		AssertEqual("action", _LLM_Menu["agent_mode"], "back to on action")
		AssertEqual(t("llm.agent.auto_off"), _LPP_PendingNotice())
		_LLM_Menu["agent_mode"] := "auto"
		Lines.Length := 0
		Timer := (*) => 0
		_LLM_Agent_Auto["timer"] := Timer
		_LLM_Agent_Auto["offer"] := Map("app", "Word", "intent", "mail", "generation", 1)
		Resets := []
		_AAG_WithFn(LLM_Bridge_ResetAgentFeed, (Self, Why) => Resets.Push(Why),
			() => AssertTrue(LLM_Agent_SetMode("off") == true, "off"))
		AssertEqual("", _LVS_DeepEqual(["the automatic mode was turned off"], Resets), "the typing feed stops, once")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "automatic mode stopped (the automatic mode was turned off)"))
		AssertEqual(ObjPtr(Timer), ObjPtr(Fx.Scheduled[1]["fn"]), "the armed pause")
		AssertEqual(0, Fx.Scheduled[1]["period"], "is cancelled")
		AssertEqual(0.75, LLM_Agent_Threshold("Word", "mail"), "the suggestion on screen counts as dismissed")
		AssertEqual("", _LVS_DeepEqual(Map("timer", 0, "offer", "", "triaged", Map(), "order", []), _LLM_Agent_Auto),
			"and nothing of the automatic mode is left")
	}
}
Test("LLM agent mode: leaving the automatic mode leaves nothing behind", _LASB_ModeChanges)
