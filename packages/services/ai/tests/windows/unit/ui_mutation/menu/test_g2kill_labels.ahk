; tests/unit/ai/ui_mutation/menu/test_g2kill_labels.ahk

; ==============================================================================
; MODULE: AI Model Label Mutation Tests: Absent Fields
; DESCRIPTION:
; An entry or a menu state that lacks a field must never match another one by
; what stands for the absence.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Absent Fields =======
; ================================
; ================================

_G2KL_Without(Entry, Field) {
	Entry.Delete(Field)
	return Entry
}

_G2KL_DisplayNames() {
	Listed := _PNL_Entry("mutated", "one", "listed-model")
	Anonymous := _G2KL_Without(_PNL_Entry("x", "one", "anonymous-model"), "Id")
	_PNL_WithMenu(_PNL_ApiState([Listed], ""), () => AssertEqual(
		_LLM_Menu_ApiEntryNameList([Anonymous])[1], _LLM_Menu_ApiEntryDisplayName(Anonymous),
		"an entry without an id borrows no name"))
	Both := [Anonymous, Listed]
	_PNL_WithMenu(_PNL_ApiState(Both, ""), () => AssertEqual(
		_LLM_Menu_ApiEntryNameList(Both)[2], _LLM_Menu_ApiEntryDisplayName(Listed),
		"a listed entry without an id is not the one named"))
}
Test("[g2kill-labels] an entry without an id is never matched by id", _G2KL_DisplayNames)

_G2KL_Texts(State, Text, Caption) {
	_PNL_WithMenu(State, _Body)
	_Body() {
		AssertEqual(Text, _LLM_Menu_ModelDisplayText())
		AssertEqual(Caption, _LLM_Menu_ModelCaptionText())
	}
}

_G2KL_ActiveEntry() {
	Named := _PNL_Entry("mutated", "one", "picked")
	Anonymous := _G2KL_Without(_PNL_Entry("x", "one", "nameless"), "Id")
	NoActive := Map("backend", "api", "model", "stale", "api_entries", [Named])
	_G2KL_Texts(NoActive, "", "")
	_G2KL_Texts(_PNL_ApiState([Anonymous], "mutated"), "", "")
	_PNL_WithMenu(_PNL_ApiState([Named], "mutated"),
		() => AssertEqual("One Cloud/picked", _LLM_Menu_ModelCaptionText()))
}
Test("[g2kill-labels] no id on either side ever selects an entry", _G2KL_ActiveEntry)

_G2KL_AbsentProviderAndModel() {
	NoModel := _G2KL_Without(_PNL_Entry("a", "one"), "Model")
	_PNL_WithMenu(_PNL_ApiState([NoModel], "a"),
		() => AssertEqual("One Cloud/one-default", _LLM_Menu_ModelCaptionText(),
			"an entry without a model names the provider's default"))
	NoProvider := _G2KL_Without(_PNL_Entry("a", "one", "m"), "Provider")
	_PNL_WithMenu(_PNL_ApiState([NoProvider], "a"), _Body)
	_Body() {
		global LLM_API_PROVIDERS
		LLM_API_PROVIDERS["mutated"] := Map("Label", "Stranger", "DefaultModel", "s")
		AssertEqual("", _LLM_Menu_ModelCaptionText(), "an entry without a provider names none")
	}
}
Test("[g2kill-labels] an absent model or provider is not replaced by a text", _G2KL_AbsentProviderAndModel)
