; apps/ergoptia/src/windows/tests/unit/ai/actions/test_tone_answer_outcomes.ahk

; ==============================================================================
; MODULE: Tone Answer Outcomes (Windows)
; DESCRIPTION:
; What the answer of a tone step leaves (ai/engine/prediction/tone_action.ahk):
; what is typed and remembered when it arrives in time, late, in another control
; or not at all. The fixture is the one of test_tone_step_outcomes.ahk.
;
; ROOT CAUSE ENCODED:
; The rewrite is typed without asking. A step that outlives its selection, its
; window or its backend would type over text the user never selected.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ The Answer =======
; =============================
; =============================

_LTSO_AnswerOutput() {
	_LTSO_Run(_Body)
	_Body(Screen, Calls, Lines, Sent) {
		global _LLM_Tone_Generation, LTSO_REWRITE
		Outputs := []
		_LLM_Tone_OnAnswer(_LLM_Tone_Generation, _LTSO_Plan(), "window-1", "REWRITE: " . LTSO_REWRITE, "",
			(Args*) => Outputs.Push(Args))
		AssertEqual(1, Outputs.Length, "the rewrite is handed to the sender once")
		AssertEqual(LTSO_REWRITE, Outputs[1][1], "alone")
		Opts := Outputs[1][2]
		AssertEqual(3, Opts.Count, "with three options")
		AssertEqual("auto", Opts["mode"], "typed or pasted, as the application needs")
		AssertEqual(true, Opts["atomic_input"], "in one piece")
		AssertTrue(Opts["admission"].Call(), "admitted while the same control is focused")
		Screen.Focus := "window-2"
		AssertFalse(Opts["admission"].Call(), "and no longer once it is not")
		Screen.Focus := "window-1"
		AssertEqual("Tone output requires a callable sender.", _LTSO_TypeRefusal(_LLM_Tone_OnAnswer.Bind(
			_LLM_Tone_Generation, _LTSO_Plan(), "window-1", "REWRITE: a", "", 5)), "a sender that is no function")
	}
}
Test("LLM tone outcome: the rewrite is typed in one piece in the asking control", _LTSO_AnswerOutput)

; Raw answer, what the log says, whatever the user sees: nothing is typed.
_LTSO_DroppedAnswers() {
	_LTSO_Run(_Body)
	_Body(Screen, Calls, Lines, Sent) {
		global _LLM_Tone_Generation, _LLM_Tone_Memory
		Outputs := []
		Sender := (Args*) => Outputs.Push(Args)
		_LLM_Tone_OnAnswer(_LLM_Tone_Generation, _LTSO_Plan(), "window-1", "abc", "", Sender)
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "holds no rewrite (3 character(s))"), "an answer without a tag")
		_LLM_Tone_OnAnswer(_LLM_Tone_Generation, _LTSO_Plan(), "window-1", Map(), "", Sender)
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "holds no rewrite (0 character(s))"), "an answer that is no text")
		_LLM_Tone_OnAnswer(_LLM_Tone_Generation - 1, _LTSO_Plan(), "window-1", "REWRITE: a", "", Sender)
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "Tone answer ignored: a newer step superseded it"), "a late answer")
		_LLM_Tone_OnAnswer(_LLM_Tone_Generation, _LTSO_Plan(), "window-0", "REWRITE: a", "", Sender)
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "Tone answer dropped: its original step or input changed"),
			"an answer for another control")
		AssertEqual(0, Outputs.Length, "none of them is typed")
		AssertEqual("", _LLM_Tone_Memory, "none is remembered")
	}
}
Test("LLM tone outcome: an answer without a rewrite, late or misplaced types nothing", _LTSO_DroppedAnswers)

_LTSO_Completion() {
	_LTSO_Run(_Body)
	_Body(Screen, Calls, Lines, Sent) {
		global _LLM_Tone_Generation, _LLM_Tone_Memory, LTSO_SELECTION, LTSO_REWRITE
		Done := _LLM_Tone_OnTyped.Bind(_LLM_Tone_Generation, _LTSO_Plan(), "window-1", LTSO_REWRITE)
		Done.Call(false, "the clipboard is busy")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "Tone rewrite not typed: the clipboard is busy."), "a refused output")
		AssertEqual("", _LLM_Tone_Memory, "is not remembered")
		AssertEqual("Tone completion requires a callable selection sender.",
			_LTSO_TypeRefusal(() => Done.Call(true, "", 5)), "a selection sender that is no function")
		AssertEqual("", _LLM_Tone_Memory, "remembers nothing either")
		Counts := []
		Done.Call(true, "", (Count) => (Counts.Push(Count), false))
		AssertEqual(22, Counts[1], "exactly the typed text is selected again")
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "typed but not selected again"), "a selection that failed is logged")
		AssertEqual(LTSO_REWRITE, _LLM_Tone_Memory["output"], "the typed rewrite is remembered all the same")
		AssertEqual(LTSO_SELECTION, _LLM_Tone_Memory["source"], "with its original")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "Tone rewrite applied with 'tone_formal' (22 character(s))."), "logged")
		Done.Call(true, "", (Count) => true)
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "typed but not selected again"), "a selection that worked is not")
	}
}
Test("LLM tone outcome: the typed rewrite is remembered, a refused one is not", _LTSO_Completion)

_LTSO_Failures() {
	_LTSO_Run(_Body)
	_Body(Screen, Calls, Lines, Sent) {
		global _LLM_Tone_Generation, _LLM_Menu, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
		Aux := LLM_AuxGeneration()
		Physical := KS_GetPhysicalInputGeneration()
		Fail := _LLM_Tone_OnFail.Bind(_LLM_Tone_Generation, Aux, Physical, "tone_formal")
		Fail.Call(Map("reason", "timeout"))
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "Tone step with 'tone_formal' failed (timeout)."), "with its reason")
		Fail.Call(Map())
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		Fail.Call()
		AssertEqual(2, _LPP_LinesWith(Lines, "WARNING", "Tone step with 'tone_formal' failed."), "or without one")
		Before := Lines.Length
		_LLM_Tone_OnFail(_LLM_Tone_Generation - 1, Aux, Physical, "tone_formal", Map("reason", "timeout"))
		_LLM_Menu["enabled"] := false
		Fail.Call(Map("reason", "timeout"))
		AssertEqual(Before, Lines.Length, "a failure of a superseded or disabled step is no news")
		AssertEqual(0, Sent.Length, "and nothing is ever typed")
	}
}
Test("LLM tone outcome: a failed request is logged with its reason", _LTSO_Failures)





; =======================================
; =======================================
; ======= 2/ Who Is Still Current =======
; =======================================
; =======================================

_LTSO_CurrentStep() {
	_LTSO_Run(_Body)
	_Body(Screen, Calls, Lines, Sent) {
		global _LLM_Tone_Generation, _LLM_Menu
		G := _LLM_Tone_Generation
		A := LLM_AuxGeneration()
		P := KS_GetPhysicalInputGeneration()
		Suspended := A_IsSuspended
		for Row in [
			[G, A, P, true, "the newest step"],
			[G - 1, A, P, false, "an older step"],
			[G, A - 1, P, false, "an older backend"],
			[G, A, P - 1, false, "an older input"],
			[G, A, String(P), false, "an input that is no ticket"],
		] {
			AssertEqual(Row[4], _LLM_Tone_GenerationCurrent(Row[1], Row[2], Row[3]) ? true : false, Row[5])
			AssertEqual(Row[4], _LLM_Tone_RequestCurrent(Row[1], Row[2], Row[3]) ? true : false, Row[5] . ": request")
			AssertEqual(Row[4], _LLM_Tone_OutputCurrent(Row[1], "window-1", Row[2], Row[3]) ? true : false, Row[5] . ": output")
		}
		AssertFalse(_LLM_Tone_OutputCurrent(G, "window-0", A, P), "another control")
		try {
			Suspend(true)
			AssertTrue(_LLM_Tone_GenerationCurrent(G, A, P), "a pause does not change the step")
			AssertFalse(_LLM_Tone_RequestCurrent(G, A, P), "but its request is no longer wanted")
		} finally Suspend(Suspended)
		for Enabled in [false, 2] {
			_LLM_Menu["enabled"] := Enabled
			AssertFalse(_LLM_Tone_RequestCurrent(G, A, P), "an AI <" . Enabled . "> that is not plainly on")
		}
		_LLM_Menu.Delete("enabled")
		AssertFalse(_LLM_Tone_RequestCurrent(G, A, P), "a menu that says nothing")
		_LLM_Menu := 0
		AssertFalse(_LLM_Tone_RequestCurrent(G, A, P), "no menu")
	}
}
Test("LLM tone outcome: a step is current by its selection, backend, input and switch", _LTSO_CurrentStep)

_LTSO_Focus() {
	global _LLM_Tone_FocusProbe
	Saved := _LLM_Tone_FocusProbe
	Screen := { Hwnd: 5 }
	try {
		_LLM_Tone_FocusProbe := 0
		_LTSO_With([[WinExist, (Self, Args*) => Screen.Hwnd], [WIGetFocusedControlToken, (Self) => 6]], _Native)
		_LLM_Tone_FocusProbe := () => "a"
		AssertEqual(true, _LLM_Tone_FocusUnchanged("a"), "the same identity")
		AssertEqual(false, _LLM_Tone_FocusUnchanged("A"), "another one")
		_LLM_Tone_FocusProbe := () => ""
		AssertEqual(false, _LLM_Tone_FocusUnchanged(""), "two unknown controls are not the same")
	} finally _LLM_Tone_FocusProbe := Saved
	_Native() {
		AssertEqual("5:6", _LLM_Tone_CurrentFocus(), "a window and its control")
		Screen.Hwnd := 0
		AssertEqual("", _LLM_Tone_CurrentFocus(), "no window is no identity")
	}
}
Test("LLM tone outcome: the focus is a window and its control", _LTSO_Focus)
