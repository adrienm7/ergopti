; tests/unit/ai/actions/tone/test_tone_step_edges.ahk

; ==============================================================================
; MODULE: Tone Step Edges (Windows)
; DESCRIPTION:
; What a tone step does when its selection comes late or empty, what it asks
; of the prompt and of the backend, and when it looks at the focused window.
; The fixture is the one of test_tone_step_outcomes.ahk.
;
; ROOT CAUSE ENCODED:
; A step dropped for the wrong reason, or told as the end of the ladder when
; nothing was selected, sends its reader looking in the wrong place.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body as _LTSO_Run does, with the DEBUG lines and no notice on screen.
_LTSE_Run(Body) {
	global _LOGGER_DEBUG_ENABLED
	Saved := _LOGGER_DEBUG_ENABLED
	try {
		_LOGGER_DEBUG_ENABLED := true
		_LTSO_Run(_Quiet)
	} finally _LOGGER_DEBUG_ENABLED := Saved
	_Quiet(Screen, Calls, Lines, Sent) {
		Notices := []
		_LTSO_With([[_LLM_Menu_ShowManualPredictionNotice, (Self, Args*) => Notices.Push(Args[1])]],
			() => Body.Call(Screen, Lines, Notices))
		AssertEqual(0, Calls.Length, "nothing is sent")
	}
}

_LTSE_LateSelection() {
	_LTSE_Run(_Body)
	_Body(Screen, Lines, Notices) {
		global _LLM_Tone_ReadSelection
		Pending := []
		_LLM_Tone_ReadSelection := (OnReady) => (Pending.Push(OnReady), true)
		LLM_Tone_Trigger(1, false)
		LLM_Tone_Trigger(1, false)
		Pending[1].Call(Screen.Selection)
		AssertEqual(1, _LPP_LinesWith(Lines, "DEBUG", "its request lifecycle ended before the selection arrived"),
			"a step replaced while it waited says so")
		AssertEqual(0, _LPP_LinesWith(Lines, "DEBUG", "changed while planning"), "and is not planned")
	}
}
Test("LLM tone edge: a selection that arrives after the next step is dropped before planning", _LTSE_LateSelection)

_LTSE_RetiredWhileSelecting() {
	_LTSO_Run(_Body)
	_Body(Screen, Calls, Lines, Sent) {
		global _LLM_Tone_Generation, _LLM_Tone_Memory, LTSO_REWRITE
		_LLM_Tone_OnTyped(_LLM_Tone_Generation, _LTSO_Plan(), "window-1", LTSO_REWRITE, true, "", _NextStep)
		AssertEqual("", _LLM_Tone_Memory, "an older step remembers nothing")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "its output owner was retired during selection"))
	}
	_NextStep(Count) {
		global _LLM_Tone_Generation
		_LLM_Tone_Generation += 1
		return true
	}
}
Test("LLM tone edge: a step retired while its rewrite is selected remembers nothing", _LTSE_RetiredWhileSelecting)

_LTSE_NothingSelected() {
	_LTSE_Run(_Body)
	_Body(Screen, Lines, Notices) {
		Screen.Selection := ""
		LLM_Tone_Trigger(1, false)
		AssertEqual(1, _LPP_LinesWith(Lines, "DEBUG", "Tone step skipped: nothing is selected."))
		AssertEqual(0, Notices.Length, "nothing selected is not the end of the ladder")
	}
}
Test("LLM tone edge: a step without a selection shows no notice", _LTSE_NothingSelected)

; The local backend needs no remote entry, and a rewrite is one answer.
_LTSE_LocalRequest() {
	_LTSO_Run(_Body)
	_Body(Screen, Calls, Lines, Sent) {
		global _LLM_Engine, _LLM_Tone_Generation
		_LLM_Engine["backend"] := "ollama"
		Prompts := [], Requests := []
		_LTSO_With([
			[_LLM_Engine_GetActiveApiEntry, (Self) => ""],
			[LLM_ResolveSystemPrompt, (Self, Args*) => (Prompts.Push(Args), "the prompt")],
			[LLM_OllamaGenerate_Async, (Self, Args*) => Requests.Push(Args)],
		], () => AssertEqual(true, _LLM_Tone_Dispatch(_LLM_Tone_Generation, _LTSO_Plan(), "window-1"), "sent without an entry"))
		AssertEqual(1, Requests.Length)
		AssertEqual("the prompt", Requests[1][2], "with the prompt of its level")
		AssertEqual(1, Prompts[1][2], "written for one answer")
	}
}
Test("LLM tone edge: the local backend needs no remote entry", _LTSE_LocalRequest)

_LTSE_Focus() {
	_LTSO_Run(_Body)
	_Body(Screen, Calls, Lines, Sent) {
		global _LLM_Tone_FocusProbe, _LLM_Tone_Generation
		State := { Looks: 0, Asked: [] }
		_LLM_Tone_FocusProbe := () => (State.Looks += 1, "window-1")
		Aux := LLM_AuxGeneration(), Physical := KS_GetPhysicalInputGeneration()
		_LLM_Tone_OutputCurrent(_LLM_Tone_Generation - 1, "window-1", Aux, Physical)
		AssertEqual(0, State.Looks, "a replaced step does not look at the window")
		_LLM_Tone_OutputCurrent(_LLM_Tone_Generation, "window-1", Aux, Physical)
		AssertEqual(1, State.Looks, "the current one looks once")
		_LLM_Tone_FocusProbe := 0
		_LTSO_With([[WinExist, (Self, Args*) => (State.Asked.Push(Args[1]), 5)], [WIGetFocusedControlToken, (Self) => 6]],
			_LLM_Tone_CurrentFocus)
		AssertEqual("A", State.Asked[1], "the window asked for is the active one")
	}
}
Test("LLM tone edge: only the current step looks at the active window", _LTSE_Focus)
