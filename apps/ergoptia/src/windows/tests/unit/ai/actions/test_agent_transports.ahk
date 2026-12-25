; tests/unit/ai/actions/test_agent_transports.ahk

; ==============================================================================
; MODULE: AI Agent Transports (Windows)
; DESCRIPTION:
; What the agent hands to the transport of each kind of backend, and what it
; does when its requester is withdrawn between two steps, when no backend is
; reachable and when a triage fails. The last step before the network is
; replaced by a recorder: nothing is sent.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Shared helpers =======
; =================================
; =================================

; A requester that stays current for its first Allowed checks.
_LATR_Current(Allowed) {
	Left := Allowed
	return (*) => (Left -= 1) >= 0
}

; Runs Body(Fx, Lines, Sent) in the automatic mode.
_LATR_Run(Body) {
	_LAG_Run(_LAG_Menu("auto", "cerebras", "cerebras"), _LTN_Screen(""), _Ready)
	_Ready(Fx, Lines, Sent) {
		global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		TooltipHide("AgentTest", true)
		Body.Call(Fx, Lines, Sent)
	}
}

; The payload of every chat scenario.
_LATR_Payload() {
	return Map("system", "S", "user", "U", "max_tokens", 9)
}

; How many requests of any kind left.
_LATR_Sent(Fx) {
	return Fx.Remote.Length + Fx.Ollama.Length + Fx.Posts.Length
}

; Replaces Fn by a recorder of its arguments while Body runs.
; @returns {Array} The arguments of each call.
_LATR_Record(Fn, Body, Result := "") {
	Calls := []
	_AAG_WithFn(Fn, (Self, Args*) => (Calls.Push(Args), Result), Body)
	return Calls
}





; ==============================
; ==============================
; ======= 2/ Chat models =======
; ==============================
; ==============================

_LATR_ChatCustody() {
	_LATR_Run(_Body)
	_Body(Fx, Lines, Sent) {
		Done := (*) => 0
		; The backend, then how many checks its request takes before it leaves
		for Row in [["cerebras", 4], ["local", 4], ["backboard", 3]] {
			Backend := Map("backend", Row[1], "model", Row[1] == "backboard" ? "openai/x" : "m")
			loop Row[2] {
				_LAFC_Is(false, _LLM_Agent_Chat(Backend, _LATR_Payload(), Done, Done, false,
					_LATR_Current(A_Index - 1)), Row[1] . " withdrawn at check " . A_Index)
				AssertEqual(0, _LATR_Sent(Fx), Row[1] . ": nothing is sent")
			}
		}
		_LAFC_Is(false, _LLM_Agent_Chat(Map("backend", "anthropic", "model", "m"), _LATR_Payload(), Done, Done),
			"a provider without an entry")
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "AI agent refused: no API entry is configured for 'anthropic'"),
			"is logged as the agent's")
		Refusal := "none"
		try _LLM_Agent_Chat(Map("backend", "typesafe", "model", "m"), _LATR_Payload(), Done, Done)
		catch ValueError as Refused
			Refusal := Refused.Message
		AssertEqual("The AI agent cannot chat with 'typesafe': it answers typed questions only.", Refusal,
			"a decisions provider is no chat")
		AssertEqual(0, _LATR_Sent(Fx), "neither sends anything")
	}
}
Test("LLM agent transport: a chat withdrawn at any check, or without a backend, sends nothing", _LATR_ChatCustody)

_LATR_ChatRemote() {
	_LATR_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Engine
		_LLM_Engine["temperature"] := 0.3
		Done := (*) => 0
		Resolved := Map("Format", "openai", "Model", "m", "Extras", Map("top_k", 5), "RequestFields", Map("seed", 7))
		Target := Map("format", "openai", "resolved", Resolved, "url", "https://x.invalid")
		Bodies := []
		_AAG_WithFn(_LLM_Vision_ResolveTarget, (*) => Target, _Send)
		AssertEqual(1, Bodies.Length, "one request")
		Body := JsonParse(Bodies[1])
		AssertEqual("m", Body["model"])
		AssertEqual("S", Body["messages"][1]["content"], "the system prompt")
		AssertEqual("U", Body["messages"][2]["content"], "the user's turn")
		AssertEqual(9, Body["max_tokens"], "the budget")
		AssertEqual(0.3, Body["temperature"], "the engine's temperature")
		AssertEqual(5, Body["top_k"], "the model's own fields")
		AssertEqual(7, Body["seed"], "and its provider's")
		_Send() {
			Calls := _LATR_Record(_LLM_Vision_Send, () => _LAFC_Is(true,
				_LLM_Agent_Chat(Map("backend", "x", "model", "m"), _LATR_Payload(), Done, Done), "sent"))
			for Args in Calls
				Bodies.Push(Args[2])
		}
	}
}
Test("LLM agent transport: a provider's chat holds the prompt and every field of its model", _LATR_ChatRemote)

_LATR_ChatLocal() {
	_LATR_Run(_Body)
	_Body(Fx, Lines, Sent) {
		Done := (*) => 0
		_LAFC_Is(true, _LLM_Agent_Chat(Map("backend", "local", "model", "qwen3:14b"), _LATR_Payload(), Done, Done,
			false), "sent to the local server")
		AssertEqual(1, Fx.Ollama.Length, "once")
		Body := JsonParse(Fx.Ollama[1]["body"])
		AssertEqual("qwen3:14b", Body["model"])
		AssertEqual("S", Body["messages"][1]["content"], "the system prompt")
		AssertEqual("U", Body["messages"][2]["content"], "the user's turn")
		AssertEqual(9, Body["options"]["num_predict"], "the budget")
		AssertTrue(Body.Has("think"), "and whether the model thinks")
	}
}
Test("LLM agent transport: a local chat holds the prompt and its budget", _LATR_ChatLocal)

_LATR_ChatBackboard() {
	_LATR_Run(_Body)
	_Body(Fx, Lines, Sent) {
		Done := (*) => 0, Failed := (*) => 1, Current := (*) => true
		Backend := Map("backend", "backboard", "model", "openai/x")
		for Asked in [true, false] {
			Manual := Asked, Calls := 0
			Cancels := _LATR_Record(_LLM_Vision_CancelEngine, _Send)
			AssertEqual(Manual ? 1 : 0, Cancels.Length, "a prediction gives way to a manual flow only")
			AssertEqual(1, Calls.Length, "one exchange")
			Args := Calls[1]
			AssertEqual("openai/x", Args[1]["Model"], "for the model")
			AssertEqual("", _LVS_DeepEqual(["S", "U"], [Args[2], Args[3]]), "with the prompt and the user's turn")
			AssertEqual(ObjPtr(Done), ObjPtr(Args[4]), "and its callbacks")
			AssertEqual(ObjPtr(Failed), ObjPtr(Args[5]))
			AssertEqual("", _LVS_DeepEqual(["", 0], [Args[6], Args[7]]), "no kind and the usual deadline")
			AssertEqual(ObjPtr(Current), ObjPtr(Args[8]), "for its requester")
		}
		_Send() {
			Calls := _LATR_Record(LLM_RemoteBackboardChat_Async, () => _LAFC_Is(true,
				_LLM_Agent_Chat(Backend, _LATR_Payload(), Done, Failed, Manual, Current), "sent"))
		}
	}
}
Test("LLM agent transport: a Backboard chat is handed over whole", _LATR_ChatBackboard)





; =======================================
; =======================================
; ======= 3/ The triage's request =======
; =======================================
; =======================================

_LATR_TriageByChat() {
	_LATR_Run(_Body)
	_Body(Fx, Lines, Sent) {
		Read := []
		Heard := (Triage) => Read.Push(Triage)
		Backend := Map("backend", "cerebras", "model", "m"), Ctx := Map("app", "Word", "tools", [])
		_LAFC_Is(false, LLM_Agent_System1Request(Backend, "phrase", Ctx, Heard, _LATR_Current(0)), "withdrawn")
		AssertEqual(0, _LATR_Sent(Fx), "nothing is sent")
		Cancels := _LATR_Record(_LLM_Vision_CancelEngine, () => _LAFC_Is(true,
			LLM_Agent_System1Request(Backend, "phrase", Ctx, Heard, (*) => true), "current"))
		AssertEqual(0, Cancels.Length, "a triage leaves the prediction alone")
		Request := _LAG_Request(Fx.Remote[1])
		AssertEqual(LLM_Agent_System1Prompt(LLM_Agent_Config(), Ctx), Request["system"], "the triage prompt")
		AssertEqual("phrase", Request["user"], "about the sentence")
		AssertEqual(24, Request["max_tokens"], "with a short budget")
		Fx.Remote[1]["on_success"].Call("INTENT: mail`nPROBABILITY: 0.5")
		Fx.Remote[1]["on_success"].Call("bonjour")
		AssertEqual("", _LVS_DeepEqual([Map("intent", "mail", "probability", 0.5), ""], Read), "as it was read")
	}
}
Test("LLM agent transport: a chat model triages the sentence", _LATR_TriageByChat)

_LATR_TriageByJev() {
	_LATR_Run(_Body)
	_Body(Fx, Lines, Sent) {
		Config := LLM_Agent_Config(), Heard := (*) => 0, Current := (*) => true
		Questions := LLM_Agent_JevQuestions(Config)
		Ask := (Backend, Ctx) => LLM_Agent_System1Request(Backend, "phrase", Ctx, Heard, Current)
		Jev := Map("backend", "typesafe", "model", "jev-latest")
		Calls := _LATR_Record(LLM_RemoteDecisions_Async,
			() => (_LAFC_Is(true, Ask(Jev, Map("app", "Word")), "asked"), Ask(Jev, Map())))
		AssertEqual(2, Calls.Length, "TypeSafe is asked")
		Args := Calls[1]
		AssertEqual("jev-latest", Args[1]["Model"])
		AssertEqual("App: Word`nText: phrase", Args[2], "about the application and the sentence")
		AssertEqual("App: `nText: phrase", Calls[2][2], "an unknown application is left empty")
		AssertEqual("", _LVS_DeepEqual(Questions, Args[3]), "the triage question")
		AssertEqual("", _LVS_DeepEqual(["", 0], [Args[6], Args[7]]), "no kind and the usual deadline")
		AssertEqual(ObjPtr(Current), ObjPtr(Args[8]), "for its requester")
		Calls := _LATR_Record(LLM_RemoteBackboard_Async, () => _LAFC_Is(true,
			Ask(Map("backend", "backboard", "model", "typesafe/jev"), Map("app", "Word")), "asked"))
		Args := Calls[1]
		AssertEqual("backboard", Args[1]["Format"], "Backboard is asked")
		AssertEqual("", _LVS_DeepEqual(Map("model", "typesafe/jev", "system", "", "text", "App: Word`nText: phrase",
			"questions", Questions), Args[2]), "the same question, without a system prompt")
		AssertEqual("", _LVS_DeepEqual(["", 0], [Args[5], Args[6]]), "no kind and the usual deadline")
		AssertEqual(ObjPtr(Current), ObjPtr(Args[7]), "for its requester")
	}
}
Test("LLM agent transport: Jev is asked the triage as a question", _LATR_TriageByJev)

_LATR_JevCustody() {
	_LATR_Run(_Body)
	_Body(Fx, Lines, Sent) {
		Config := LLM_Agent_Config(), Heard := (*) => 0
		for Backend in [Map("backend", "typesafe", "model", "j"), Map("backend", "backboard", "model", "typesafe/j")] {
			loop 3 {
				_LAFC_Is(false, _LLM_Agent_Decide(Backend, "state", Config, Heard, _LATR_Current(A_Index - 1)),
					Backend["backend"] . " withdrawn at check " . A_Index)
				AssertEqual(0, _LATR_Sent(Fx), "nothing is sent")
			}
		}
		_LAFC_Is(false, _LLM_Agent_Decide(Map("backend", "openrouter_jev", "model", "j"), "state", Config, Heard,
			(*) => true), "a provider without an entry")
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "AI agent refused: no API entry is configured"), "is logged")
	}
}
Test("LLM agent transport: a question withdrawn at any check is not asked", _LATR_JevCustody)





; ======================================
; ======================================
; ======= 4/ The triage's answer =======
; ======================================
; ======================================

_LATR_JevAnswers() {
	_LATR_Run(_Body)
	_Body(Fx, Lines, Sent) {
		Config := LLM_Agent_Config(), Read := []
		Heard := (Triage) => Read.Push(Triage)
		Answers := JsonParse(_LAG_JevAnswers("calendar"))
		Expected := Map("intent", "calendar", "probability", 0.9)
		_LLM_Agent_OnJevAnswers(Config, Heard, Answers)
		_LLM_Agent_OnBackboardJev(Config, Heard, Map("answers", Answers))
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "read from Backboard's 'answers'"), "where they were is logged")
		_LLM_Agent_OnBackboardJev(Config, Heard, Map("status", "ok", "content", "Bonjour Paul"))
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "no Jev answers (top-level keys: content, status)"),
			"a miss names what came instead")
		AssertEqual(0, _LVS_LinesMentioning(Lines, "Paul"), "never what it said")
		AssertEqual("", _LVS_DeepEqual([Expected, Expected, ""], Read), "each answer is handed on once")
	}
}
Test("LLM agent transport: Jev's answers are read wherever they come", _LATR_JevAnswers)

_LATR_TriageFails() {
	_LATR_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Menu, LLM_OLLAMA_BASE_URL
		Read := [], Current := (*) => true
		Heard := (Triage) => Read.Push(Triage)
		Missing := LLM_LocalModelFailure("qwen2.5:7b", LLM_OLLAMA_BASE_URL)
		Fail := (Requester, Failure) => _LATR_Record(LLM_LocalModelOffer,
			() => _LLM_Agent_OnSystem1Fail(Heard, Requester, Failure))
		AssertEqual(0, Fail((*) => false, Missing).Length, "a withdrawn triage offers nothing")
		AssertEqual(0, Read.Length, "nor is it told")
		AssertEqual(0, _LPP_LinesWith(Lines, "WARNING", "System 1 request failed"), "or logged")
		AssertEqual(0, Fail(Current, Map("reason", "timeout")).Length, "an ordinary failure offers nothing")
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "the System 1 request failed (timeout)"), "but is logged")
		Offers := Fail(Current, Missing)
		AssertEqual(1, Offers.Length, "a missing model is offered")
		AssertEqual(ObjPtr(Missing), ObjPtr(Offers[1][1]), "for that failure")
		_LAFC_Is(true, Offers[1][2], "without a dialog: the user is typing")
		AssertEqual(ObjPtr(Current), ObjPtr(Offers[1][3]), "for its requester")
		_LLM_Menu["agent_mode"] := "action"
		AssertEqual(0, Fail(Current, Missing).Length, "not once the automatic mode was left")
		AssertEqual("", _LVS_DeepEqual(["", "", ""], Read), "each failure is a triage that says nothing")
	}
}
Test("LLM agent transport: a failed triage says nothing and may offer the missing model", _LATR_TriageFails)
