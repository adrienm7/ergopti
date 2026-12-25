; tests/unit/ai/ui_mutation/menu/test_agentinit_blank_values.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: blank and absent values
; DESCRIPTION:
; What the agent submenu and the API admission do with a blank backend, a
; picker receipt that asks for no durable save, and a missing entry id.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Agent submenu =======
; ================================
; ================================

_MNUB_BlankBackendIsOff() {
	_MNU_Run(_MNUB_BlankBackendBody)
}

_MNUB_BlankBackendBody(Scope) {
	Backend := ""
	Scope.Stub(LLM_Agent_Setting, (Key) => "setting:" . Key)
	Scope.Stub(LLM_Vision_Parse, (Value, Rest*) => Map("backend", Backend))
	AssertTrue(_LLM_Agent_MenuSystemIsOff("agent_system1"), "a blank backend selects nothing")
	Backend := "ollama"
	AssertFalse(_LLM_Agent_MenuSystemIsOff("agent_system1"))
}

_MNUB_PlainReceiptStartsNoDurableSave() {
	_MNU_Run(_MNUB_PlainReceiptBody)
}

_MNUB_PlainReceiptBody(Scope) {
	global _LLM_Agent_CommitFn
	Saved := _LLM_Agent_CommitFn
	Commits := []
	Scope.Stub(LLM_Agent_Setting, (Key) => [])
	Scope.Record(AppPicker_BeginDurableSave, "durable", Map())
	_LLM_Agent_CommitFn := (Args*) => (Commits.Push(Args), 0)
	try {
		for Receipt in [0, Map(), Map("durable_mode", false)]
			AssertFalse(LLM_Agent_OnAppPickerSave([], Receipt), "a refused commit saves nothing")
		AssertEqual(3, Commits.Length, "each selection still reaches the transaction")
		AssertEqual("", Scope.Names(), "only a durable receipt opens a durable save")
	} finally
		_LLM_Agent_CommitFn := Saved
}

Test("menu blank values: a system without a backend is off", _MNUB_BlankBackendIsOff)
Test("menu blank values: a plain picker receipt starts no durable save", _MNUB_PlainReceiptStartsNoDurableSave)





; ================================
; ================================
; ======= 2/ API admission =======
; ================================
; ================================

_MNUB_MissingIdNeverSelects() {
	_MNU_Run(_MNUB_MissingIdBody)
}

_MNUB_MissingIdBody(Scope) {
	global _LLM_Menu
	Scope.Stub(_LLMRemoteResolveEntry, (Entry) => Map("Format", "openai"))
	Scope.Stub(LLM_RemoteFormatServes, (Format, Use) => true)
	_LLM_Menu := Map("api_entry_id", "kept", "api_entries", [Map("Id", "kept")])
	AssertTrue(_LLM_Menu_SelectedApiEntryIsUsable(), "the selected entry is admitted")
	for Id in ["", "mutated"] {
		_LLM_Menu := Map("api_entries", [Map("Id", Id)])
		AssertFalse(_LLM_Menu_SelectedApiEntryIsUsable(), "no selection admits no entry")
		_LLM_Menu := Map("api_entry_id", "mutated", "api_entries", [Map("Name", Id)])
		AssertFalse(_LLM_Menu_SelectedApiEntryIsUsable(), "an entry without an id is not the selected one")
	}
}

Test("menu blank values: a missing id admits no API entry", _MNUB_MissingIdNeverSelects)
