; tests/unit/ai/ui_mutation/api_entries/test_entry_id_case.ahk

; ==============================================================================
; MODULE: API Entry Ids by Case
; DESCRIPTION:
; An api_entries.json may hold two entries whose ids differ only by their case:
; the loader takes them as two entries, and so must every action on one of them.
; ==============================================================================

#Requires AutoHotkey v2.0


; Runs Body with « a », then « A », the active entry.
_EIC_WithTwins(Body) {
	AP2_Run(Wired)
	Wired(World) {
		global _LLM_Menu
		_LLM_Menu["api_entries"] := [AP2_Entry("a"), AP2_Entry("A")]
		_LLM_Menu["api_entry_id"] := "A"
		AssertEqual(true, _LLM_Menu_ApiEntryIdsAreUnique(_LLM_Menu["api_entries"]), "the loader takes both entries")
		Body.Call(_LLM_Menu)
	}
}

_EIC_ModelGoesToTheChosenEntry(State) {
	AssertEqual(true, _LLM_Menu_SetApiEntryModelCandidate(State, "A", "chosen-model"))
	AssertEqual("model-a", State["api_entries"][1]["Model"], "the other entry keeps its model")
	AssertEqual("chosen-model", State["api_entries"][2]["Model"], "the chosen entry takes the new one")
}
Test("api entry case: a model goes to the entry it was chosen for", _EIC_WithTwins.Bind(_EIC_ModelGoesToTheChosenEntry))

_EIC_SavedEntryIsRecognized(State) {
	Owner := LLM_AuxBegin("api_validation:A")
	AssertEqual(true, _LLM_Menu_SavedApiEntryCurrent(Owner, State, State["api_entries"][2], LLM_AuxGeneration()),
		"a saved entry is found whatever stands beside it")
}
Test("api entry case: a saved entry is found beside its twin", _EIC_WithTwins.Bind(_EIC_SavedEntryIsRecognized))

_EIC_ActionOfTheOtherEntry(State) {
	Calls := []
	AssertEqual(false, _LLM_Menu_ApiActiveEntryAction("a", (*) => Calls.Push("ran")))
	AssertEqual(0, Calls.Length, "an action drawn for one entry never runs on the other")
}
Test("api entry case: an action never runs on the twin of its entry", _EIC_WithTwins.Bind(_EIC_ActionOfTheOtherEntry))

_EIC_RenamedOntoTheOther(State) {
	AssertEqual(false, _LLM_Menu_UpsertApiEntryCandidate(State, AP2_Entry("a"), "A"),
		"an edit cannot give an entry the id of another one")
	AssertEqual(true, _LLM_Menu_ApiEntryIdsAreUnique(State["api_entries"]))
}
Test("api entry case: an edit never takes the twin's id", _EIC_WithTwins.Bind(_EIC_RenamedOntoTheOther))

_EIC_CaptionNamesTheActiveEntry(State) {
	global LLM_API_PROVIDERS
	LLM_API_PROVIDERS["openai"]["Label"] := "OpenAI"
	Caption := _LLM_Menu_ModelCaptionText()
	AssertTrue(Caption == "OpenAI/model-A", "the button shows the model in use, not « " . Caption . " »")
}
Test("api entry case: the model button names the active entry", _EIC_WithTwins.Bind(_EIC_CaptionNamesTheActiveEntry))

; A decisions entry never replaces the active chat entry, whatever its id.
_EIC_DecisionsEntryLeavesTheActiveOne(World) {
	for Id in ["mutated", "1", "A"] {
		State := Map("api_entries", [AP2_Entry(Id)], "api_entry_id", Id)
		AssertEqual(true, _LLM_Menu_UpsertApiEntryCandidate(State, AP2_Entry("jev", Map("Provider", "typesafe")), ""))
		AssertEqual(Id, State["api_entry_id"], "the active entry stays")
	}
}
Test("api entry case: a decisions entry leaves an active entry of any id in place",
	(*) => AP2_Run(_EIC_DecisionsEntryLeavesTheActiveOne))
