; tests/unit/ai/ui_mutation/test_g4kill_predict.ahk

; ==============================================================================
; MODULE: AI Settings Prediction Default Mutation Tests
; DESCRIPTION:
; The omitted counts, the switch default, the test prediction and the refusal
; table of ai/ui/menu/settings.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0


; The counter's value as the driver loads it, read before any test runs.
global _G4K_LOADED_TEST_GENERATION := _LLM_Menu_TestPredictionGeneration

_G4K_FirstTestNumber() {
	_SET_WithRequests(_Body)
	_Body(Fx, Lines) {
		global _LLM_Menu_TestPredictionGeneration, _G4K_LOADED_TEST_GENERATION
		_LLM_Menu_TestPredictionGeneration := _G4K_LOADED_TEST_GENERATION
		AssertEqual(true, LLM_Menu_TestPrediction((*) => 0))
		AssertEqual(1, _SET_Lines(Lines, "Test prediction #1 sent"), "the first test of a session is number one")
	}
}
Test("g4kill predict: the first test prediction of a session is number one", _G4K_FirstTestNumber)

_G4K_OmittedCounts() {
	_SET_WithRequests(_Body)
	_Body(Fx, Lines) {
		AssertEqual(true, LLM_Menu_ToggleLiveMode("mine"))
		AssertEqual(0, Fx.Events[1][2], "a toggle without a count uses the menu's")
		Fx.Events.Length := 0
		AssertEqual(true, LLM_Menu_StartLiveMode("mine"))
		AssertEqual(0, Fx.Events[1][2], "a start without a count uses the menu's")
	}
}
Test("g4kill predict: live mode without a count hands the engine none", _G4K_OmittedCounts)

_G4K_PromptRequest() {
	_SET_WithRequests(_Body)
	_Body(Fx, Lines) {
		Fired := []
		Fire := (Context, Override) => Fired.Push(Override)
		AssertEqual(true, LLM_Menu_TriggerPredictionWith("mine", 1, Fire))
		AssertEqual(1, _SET_Lines(Lines, "'mine' (1 prediction(s)"), "a single-suggestion binding is logged as one")
		Fx.Menu.Delete("enabled")
		AssertEqual(false, LLM_Menu_TriggerPredictionWith("mine", 0, Fire), "no switch means off")
		AssertEqual(t("llm.manual_prediction.disabled"), _SET_LastNotice(Fx))
		AssertEqual(1, Fired.Length)
	}
}
Test("g4kill predict: a prompt request logs its own count and needs the switch", _G4K_PromptRequest)

; A test prediction asks for one answer, whatever the prompt's multi text says.
_G4K_SingleSystemPrompt() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		global _LLM_Engine
		SavedEngine := _LLM_Engine
		try {
			Menu_["backend"] := "api"
			Menu_["user_profiles"] := [Map("id", "mine", "label", "Mine", "system_single", "Give one answer",
				"system_multi_template", "Give {n} answers", "batch", true)]
			_LLM_Engine := Map("min_words", 4, "max_words", 20, "language", "fr")
			Posts := []
			Port := { Post: (Self, Args*) => Posts.Push(Args) }
			_SET_Stubs([_LLM_Engine_GetActiveApiEntry, (*) => Map("Id", "e"),
				_LLM_Engine_Port, (*) => Port], () => _LLM_Menu_TestPredictionSend("sample", (*) => 0, (*) => 0, (*) => 1))
			Profile := LLM_FindProfile("mine", Menu_["user_profiles"])
			Single := LLM_ResolveSystemPrompt(Profile, 1, 4, 20, "fr")
			Assert(Single != LLM_ResolveSystemPrompt(Profile, 2, 4, 20, "fr"), "the two prompts differ")
			AssertEqual(1, Posts.Length)
			AssertEqual(Single, Posts[1][2])
		} finally _LLM_Engine := SavedEngine
	}
}
Test("g4kill predict: a test prediction sends the single-answer prompt", _G4K_SingleSystemPrompt)

_G4K_LongAnswer() {
	_SET_WithRequests(_Body)
	_Body(Fx, Lines) {
		global LLM_TEST_PREDICTION_EXCERPT_CHARS
		Sent := []
		AssertEqual(true, LLM_Menu_TestPrediction((Sample, Ok, Fail, Current) => Sent.Push(Ok)))
		Kept := "A"
		Loop LLM_TEST_PREDICTION_EXCERPT_CHARS - 1
			Kept .= "b"
		_SET_Stubs([TickElapsed, (*) => 250, LLM_Menu_TestPredictionDuration, (*) => "<d>"],
			() => Sent[1].Call(Kept . "c"))
		AssertEqual(StrReplace(StrReplace(t("llm.test_prediction.result"), "{2}", "<d>"), "{1}", Kept . "…"),
			_SET_LastNotice(Fx), "a long answer is cut after its first characters")
	}
}
Test("g4kill predict: a long test answer keeps its beginning", _G4K_LongAnswer)

; LLM_Menu_ManualPredictionRefusal promises a key of the refusal table.
_G4K_RefusalsAreKeys() {
	global LLM_MANUAL_PREDICTION_REFUSALS
	for Vector in [[true, true, true, "a"], [false, false, true, "a"], [false, true, false, "a"], [false, true, true, ""]] {
		Reason := LLM_Menu_ManualPredictionRefusal(Vector[1], Vector[2], Vector[3], Vector[4])
		AssertTrue(LLM_MANUAL_PREDICTION_REFUSALS.Has(Reason), "'" . Reason . "' has a notice of its own")
		AssertEqual("llm.manual_prediction." . Reason, LLM_MANUAL_PREDICTION_REFUSALS[Reason])
	}
}
Test("g4kill predict: every refusal reason has its notice", _G4K_RefusalsAreKeys)
