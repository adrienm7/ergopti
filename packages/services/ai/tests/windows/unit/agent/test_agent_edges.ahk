; tests/unit/ai/agent/test_agent_edges.ahk

; ==============================================================================
; MODULE: Agent And Screen Edges (Windows)
; DESCRIPTION:
; What the agent keeps of the keystroke that woke it, the answers it cannot
; read, and what its requests assume when their caller says nothing.
;
; ROOT CAUSE ENCODED:
; A flow that forgets its keystroke's guard offers an action for a sentence the
; user has already changed.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ The Keystroke =======
; ================================
; ================================

_LAGE_KeepsItsKeystroke() {
	_LAAZ_Run(_Body)
	_Body(Fx, Lines, Sent) {
		Flows := [], Guard := (*) => true, Probe := (*) => true
		_AAG_WithFn(LLM_Agent_System1Request, (Self, System1, Sentence, Ctx, OnTriage, Current) => (Flows.Push(OnTriage), true),
			() => _LAAZ_Pause(LAAA_SENTENCE, Guard, Probe))
		AssertEqual(1, Flows.Length)
		Asked := []
		_AAG_WithFn(LLM_Agent_Ask, (Self, Flow, Text) => Asked.Push(Flow),
			() => Flows[1].Call(Map("intent", "mail", "probability", 0.9)))
		AssertEqual(1, Asked.Length, "the triage wakes System 2")
		AssertEqual(ObjPtr(Guard), ObjPtr(Asked[1]["typing_guard"]), "with the guard of its keystroke")
		AssertEqual(ObjPtr(Probe), ObjPtr(Asked[1]["typing_probe"]), "and its origin probe")
	}
}
Test("LLM agent edges: System 2 keeps the guard and the probe of the keystroke", _LAGE_KeepsItsKeystroke)

_LAGE_GuardAskedLast() {
	_LAFC_Run(_Body)
	_Body(Fx, Lines, Sent) {
		global _LLM_Agent_System1Revision
		Asked := 0
		Flow := _LAFC_Flow(true, "typing")
		Flow["typing_guard"] := (*) => (Asked += 1, true)
		Flow["system1_revision"] := _LLM_Agent_System1Revision - 1
		AssertFalse(_LLM_Agent_IsCurrent(Flow), "a flow of a withdrawn System 1")
		AssertEqual(0, Asked, "does not ask about the keystroke")
		Flow["system1_revision"] := _LLM_Agent_System1Revision
		AssertTrue(_LLM_Agent_IsCurrent(Flow))
		AssertEqual(1, Asked)
	}
}
Test("LLM agent edges: a withdrawn System 1 asks nothing of the keystroke", _LAGE_GuardAskedLast)





; =============================
; =============================
; ======= 2/ The Answer =======
; =============================
; =============================

_LAGE_Unreadable() {
	Config := LLM_Agent_Config(), Tag := Config["system2"]["tag"]
	List := '[{"type":"reminder","title":"x"}]'
	for Raw in [Map("a", 1), [], 5, List, "Here is what I would do: " . List, Tag . "none", Tag . "][", Tag . " [1", Tag . " 1]", Tag . ' {"a":1}', Tag . " [oops]"]
		AssertEqual("", LLM_Agent_ParseActions(Config, Raw, []), "answer " . A_Index)
	Read := LLM_Agent_ParseActions(Config, Tag . " " . List . " done", [], &Rejected)
	AssertEqual(1, Read.Length, "a list after its tag is read")
	AssertEqual("x", Read[1]["title"])
	AssertEqual(0, Rejected.Length)
}
Test("LLM agent edges: an answer without a tagged list holds no action", _LAGE_Unreadable)

_LAGE_PlainTexts() {
	AssertEqual("plain", _LLM_Agent_Fill("plain", Map()), "a text without a place to fill")
	AssertEqual("", _LLM_Agent_Fill("", Map()))
	AssertEqual("", _LLM_Agent_Join([], ","), "nothing to join")
	Label := ""
	_AAG_WithFn(t, (*) => "plain", () => Label := _LLM_Agent_Format("key", ["unused"]))
	AssertEqual("plain", Label, "a label without a place to fill")
	High := Chr(0xD83D)
	AssertEqual("a" . High, _LLM_Agent_CodepointPrefix("a" . High, 2), "half a character at the end stays whole")
}
Test("LLM agent edges: a text without a place to fill is kept", _LAGE_PlainTexts)





; ==============================
; ==============================
; ======= 3/ The Request =======
; ==============================
; ==============================

; A caller that says nothing asks for the user: the prediction gives way.
_LAGE_AsksForTheUser() {
	_LATR_Run(_Body)
	_Body(Fx, Lines, Sent) {
		Done := (*) => 0, Backend := Map("backend", "cerebras", "model", "m")
		_LVRQ_ArmEngine()
		_LAFC_Is(true, LLM_Agent_System2Request(Backend, _LATR_Payload(), Done, Done), "System 2")
		_LVRQ_AssertEngine(true, "System 2")
		_LVRQ_ArmEngine()
		_LAFC_Is(true, _LLM_Agent_Chat(Backend, _LATR_Payload(), Done, Done), "a chat")
		_LVRQ_AssertEngine(true, "a chat")
		_LVRQ_ArmEngine()
		_LLM_Vision_Send(Map("format", "ollama"), "{}", Done, Done)
		_LVRQ_AssertEngine(true, "a screen request")
		AssertEqual(3, _LATR_Sent(Fx), "all of them left")
	}
}
Test("LLM agent edges: a request is the user's own unless its caller says otherwise", _LAGE_AsksForTheUser)

_LAGE_SentAnswer() {
	_LATR_Run(_Body)
	_Body(Fx, Lines, Sent) {
		Done := (*) => 0, Backend := Map("backend", "cerebras", "model", "m")
		for Row in [["", true], [true, true], [5, true], ["0", true], [false, false]]
			_LAFC_Is(Row[2], _Ask(Row[1]), "transport answer " . A_Index)
		_Ask(Answer) {
			Told := ""
			_AAG_WithFn(_LLM_Vision_Send, (*) => Answer, () => Told := _LLM_Agent_Chat(Backend, _LATR_Payload(), Done, Done))
			return Told
		}
	}
}
Test("LLM agent edges: only a refusal says a chat did not leave", _LAGE_SentAnswer)

_LAGE_TextToTheServer() {
	_LVCP_Run(_Body)
	_Body(Calls, Lines, Fx) {
		global _LLM_Engine
		_LLM_Engine["backend"] := "ollama", _LLM_Engine["model"] := "vendor/custom:1b"
		Targets := []
		_AAG_WithFn(_LLM_Vision_Send, (Self, Target, *) => Targets.Push(Target),
			() => _LAFC_Is(true, LLM_Vision_SendText("S", "U", 64, (*) => 0, (*) => 0), "without a requester"))
		AssertEqual(1, Targets.Length)
		AssertEqual("ollama", Targets[1]["format"], "the target names its dialect")
	}
}
Test("LLM screen edges: a text for the local server names its dialect", _LAGE_TextToTheServer)

_LAGE_EntryIdentity() {
	_LVRQ_WithEntries([_LVRQ_Entry("id-7", "openai", "key")], "", _Body)
	_Body(Fx, Lines) {
		Seen := []
		_AAG_WithFn(_LLMRemoteResolveEntry, (Self, Candidate) => (Seen.Push(Candidate), ""),
			() => _LLM_Vision_TryResolveTarget("openai", "m", &Reason))
		AssertEqual("id-7", Seen[1]["Id"], "the lent key keeps the entry it belongs to")
	}
}
Test("LLM screen edges: a lent key keeps its entry", _LAGE_EntryIdentity)

; Without the lifecycle it belongs to, a reading never paints.
_LAGE_UnknownLife() {
	_LVCP_Run(_Body)
	_Body(Calls, Lines, Fx) {
		global _LLM_Vision_Generation
		_AAG_WithFn(LLM_AuxGeneration, (*) => 1, _Ask)
		_Ask() {
			_LAFC_Is(true, _LLM_Vision_RenderIsCurrent(_LLM_Vision_Generation, 1), "of this life")
			_LAFC_Is(false, _LLM_Vision_RenderIsCurrent(_LLM_Vision_Generation), "of none")
		}
	}
}
Test("LLM screen edges: a reading of no known life paints nothing", _LAGE_UnknownLife)
