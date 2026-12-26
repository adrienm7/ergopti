; tests/unit/ai/ui_mutation/test_g4kill_prompts.ahk

; ==============================================================================
; MODULE: AI Settings Prompt Window Mutation Tests
; DESCRIPTION:
; The dialog size of the modifier prompts and the temperature refusal handed to
; the shared value schema presenter.
; ==============================================================================

#Requires AutoHotkey v2.0


_G4K_ModifierBoxes() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		Boxes := []
		_SET_Stubs([Ui_InputBox, _SET_Box.Bind(Boxes, { Result: "Cancel", Value: "" })], _Check)
		_Check() {
			LLM_Menu_PromptNavModifiers()
			LLM_Menu_PromptValModifiers()
			AssertEqual(2, Boxes.Length)
			AssertEqual("w400 h120", Boxes[1].Options)
			AssertEqual("w400 h120", Boxes[2].Options)
		}
	}
}
Test("g4kill prompts: the modifier dialogs have the settings dialog size", _G4K_ModifierBoxes)

; The presenter is the seam the shared refusal offers: it receives the same
; refusal Map as ValueCheckParseEntry() returns.
_G4K_TemperatureRefusal() {
	Saved := ValueCheckSetRefusalPresenter()
	Seen := []
	try {
		ValueCheckSetRefusalPresenter((Key, Result) => Seen.Push({ Key: Key, Result: Result }))
		_SET_WithLog(_Body)
	} finally ValueCheckSetRefusalPresenter(Saved)
	_Body(Lines) {
		Value := 5
		AssertFalse(_LLM_Menu_TryNormalizeTemperaturePrompt("OK", "99", &Value))
		AssertEqual(1, Seen.Length)
		AssertEqual(ConfigKey.LLM_GENERATION_TEMPERATURE, Seen[1].Key)
		Result := Seen[1].Result
		AssertEqual(false, Result["ok"], "a refusal is not ok")
		AssertEqual("wrong_type", Result["reason"])
		Entry := ValueCheckEntryFor(ConfigKey.LLM_GENERATION_TEMPERATURE)
		AssertEqual(Entry["min"], Result["min"])
		AssertEqual(Entry["max"], Result["max"])
		AssertEqual(1, _SET_Lines(Lines, "refused (wrong_type)"), "the refusal is logged with its reason")
	}
}
Test("g4kill prompts: a refused temperature reaches the presenter as a refusal", _G4K_TemperatureRefusal)
