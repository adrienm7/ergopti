; tests/unit/ai/ui_mutation/menu/test_g2kill_models.ahk

; ==============================================================================
; MODULE: AI Model Transaction Mutation Tests: Defaults And Ports
; DESCRIPTION:
; The pull without its optional arguments, the hint's placeholder, and the
; delete request's identity before the question is asked.
; ==============================================================================

#Requires AutoHotkey v2.0





; =======================
; =======================
; ======= 1/ Pull =======
; =======================
; =======================

_G2KM_PullByCatalogueName(State) {
	global _LLM_ManagedBootstrap
	Name := ""
	for Candidate in LLM_GetAllModelNames()
		if LLM_ResolveOllamaTag(Candidate) != Candidate {
			Name := Candidate
			break
		}
	AssertTrue(Name != "", "the catalogue has a model whose tag differs from its name")
	Flow := _PNL_Flow(true)
	_LLM_ManagedBootstrap := Flow
	_LLM_Menu_PullModel(Name)
	AssertEqual(1, Flow.Pulls.Length)
	AssertEqual(LLM_ResolveOllamaTag(Name), Flow.Pulls[1][1], "a name alone is a catalogue name")
}
Test("[g2kill-models] a pull reads its argument as a catalogue name by default",
	_PNL_WithPull.Bind(_G2KM_PullByCatalogueName))

; Without a launcher the pull uses AutoHotkey's Run, replaced here by a recorder.
_G2KM_PullRunsTheCommand(State) {
	Seen := []
	Scope := _APDL_SetPort(Run, (This, Args*) => Seen.Push(Args))
	try Answer := _LLM_Menu_PullModel("q:1", true, "", 0, State.Schedule)
	finally _APDL_RestorePort(Scope)
	AssertEqual(true, Answer)
	AssertEqual(1, Seen.Length)
	AssertEqual(_PNL_PullCommand("q:1"), Seen[1][1])
	AssertFalse(Seen[1].Has(2))
	AssertEqual("", Seen[1][3], "the command keeps the driver's working directory")
	AssertEqual(1, State.Schedules.Length)
}
Test("[g2kill-models] a pull without a launcher runs the exact command",
	_PNL_WithPull.Bind(_G2KM_PullRunsTheCommand))

; No shipped translation has a placeholder today; one that does takes the name.
_G2KM_HintTakesTheName(State) {
	Boxes := []
	Resolve := _APDL_SetPort(LLM_ResolveOllamaTag, (This, Name) => "")
	Translate := _APDL_SetPort(t, (This, Key) => Key == "menu.llm.ollama_model_hint"
		? "Unknown: %s." : "Title")
	TestMsgBoxResponder((Text, Title, Options) => (Boxes.Push(Text), "OK"))
	try AssertFalse(_LLM_Menu_PullModel("mystery", false, "", State.Run, State.Schedule))
	finally {
		TestMsgBoxResponder("")
		_APDL_RestorePort(Translate)
		_APDL_RestorePort(Resolve)
	}
	AssertEqual(1, Boxes.Length)
	AssertEqual("Unknown: mystery.", Boxes[1])
}
Test("[g2kill-models] the missing-tag hint fills the model name where the translation asks",
	_PNL_WithPull.Bind(_G2KM_HintTakesTheName))





; =========================
; =========================
; ======= 2/ Delete =======
; =========================
; =========================

_G2KM_DeleteSupersedesItsModel() {
	Context := Map("backend", "ollama", "endpoint", "http://localhost:12434", "identity", "q:1")
	Same := LLM_AuxBegin("menu_delete:q:1", Context)
	Other := LLM_AuxBegin("menu_delete:q:2", Context)
	AssertFalse(_LLM_Menu_PromptDeleteCachedModel("q:1", (*) => "No"))
	AssertFalse(LLM_AuxIsCurrent(Same), "a new delete question replaces the one for that model")
	AssertTrue(LLM_AuxIsCurrent(Other), "another model's request is untouched")
}
Test("[g2kill-models] a delete request is owned per model", _PNL_WithDelete.Bind(_G2KM_DeleteSupersedesItsModel))

; A lifecycle callback can interrupt between the request and the question: here
; it lands while the question's title is read.
_G2KM_StaleRequestAsksNothing() {
	Asked := []
	Translate := _APDL_SetPort(t, _Title)
	try Answer := _LLM_Menu_PromptDeleteCachedModel("q:1", (*) => (Asked.Push(1), "Yes"))
	finally _APDL_RestorePort(Translate)
	AssertEqual(false, Answer)
	AssertEqual(0, Asked.Length, "a retired request puts no question on screen")

	_Title(This, Key) {
		if Key == "menu.llm.delete_model_title"
			LLM_AuxInvalidate("g2kill_interrupt")
		return "%s"
	}
}
Test("[g2kill-models] a request retired before the question asks nothing",
	_PNL_WithDelete.Bind(_G2KM_StaleRequestAsksNothing))
