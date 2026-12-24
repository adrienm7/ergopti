; apps/ergoptia/src/windows/tests/unit/ai/actions/test_translate_request_outcomes.ahk

; ==============================================================================
; MODULE: Translation Request Outcomes (Windows)
; DESCRIPTION:
; Every way a translation of the selection ends (ai/engine/prediction/
; translate_action.ahk): the refusals told before anything is read, what is sent
; and offered, and what a late, superseded or failed request leaves the user.
;
; FEATURES & RATIONALE:
; 1. The fixtures of test_translate.ahk give the selection, the interface
;    language and the network; the boundary a scenario turns on is replaced for
;    that scenario alone.
; 2. A request that is no longer current tells nothing: its notice would answer
;    a question the user has already replaced.
;
; ROOT CAUSE ENCODED:
; A translation arrives seconds after it was asked. Offered then, it would be
; typed over whatever the user has selected or written since.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ The Fixture =======
; ==============================
; ==============================

; Runs Body with each [function, replacement] of Boundaries in place.
_LTRO_With(Boundaries, Body) {
	for Boundary in Boundaries
		AssertFalse(Boundary[1].HasOwnProp("Call"), "boundary " . A_Index . " must be the real one before the fixture")
	try {
		for Boundary in Boundaries
			Boundary[1].DefineProp("Call", { Call: Boundary[2] })
		Body()
	} finally {
		for Boundary in Boundaries
			if Boundary[1].HasOwnProp("Call")
				Boundary[1].DeleteProp("Call")
	}
}

; Runs Body(World) with a translation into the interface language ready to run,
; its notices recorded and every generation put back after.
_LTRO_Run(Body, Locale := "fr") {
	global LTR_SELECTION, _LLM_AuxGeneration, _KS_PhysicalInputGeneration
	Saved := { Aux: _LLM_AuxGeneration, Physical: _KS_PhysicalInputGeneration }
	Screen := _LTN_Screen(LTR_SELECTION)
	try
		_LTR_Run(_LPP_Menu(), Screen, Locale, _Inner)
	finally {
		_LLM_AuxGeneration := Saved.Aux
		_KS_PhysicalInputGeneration := Saved.Physical
	}
	_Inner(Calls, Lines, Sent) {
		global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
		; The logger drops a line equal to the one before it
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		World := { Screen: Screen, Calls: Calls, Lines: Lines, Sent: Sent, Notices: [] }
		_LTRO_With([[_LLM_Menu_ShowManualPredictionNotice, (Self, Key) => (World.Notices.Push(Key), "told")]],
			() => Body.Call(World))
	}
}

; The flow of the newest translation, as the trigger builds it.
_LTRO_Flow() {
	global _LLM_Translate_Generation
	return Map("source", Map("hwnd", 7, "control", 9), "generation", _LLM_Translate_Generation,
		"aux_generation", LLM_AuxGeneration(), "physical_generation", KS_GetPhysicalInputGeneration(),
		"locale", "fr", "language", "Français", "config", LLM_Translate_Config())
}

; Asserts that nothing was read, sent, shown or told.
_LTRO_AssertUntouched(World, Message) {
	global _Stub_LlmTooltipCalls
	AssertEqual(0, World.Calls.Length, Message . ": nothing is sent")
	AssertEqual(0, _Stub_LlmTooltipCalls.Length, Message . ": nothing is shown")
	AssertEqual(0, World.Notices.Length, Message . ": nothing is told")
}





; =====================================
; =====================================
; ======= 2/ Before Any Reading =======
; =====================================
; =====================================

_LTRO_Refusals() {
	for Row in [
		{ Paused: true, Enabled: true, Ready: true, Reason: "paused" },
		{ Paused: false, Enabled: false, Ready: true, Reason: "disabled", Probes: 0 },
		{ Paused: false, Enabled: "absent", Ready: true, Reason: "disabled", Probes: 0 },
		{ Paused: false, Enabled: true, Ready: false, Reason: "backend_not_ready", Probes: 1 },
	]
		_LTRO_Run(_Body.Bind(Row))
	_Body(Row, World) {
		global _LLM_Menu
		if (Row.Enabled == "absent")
			_LLM_Menu.Delete("enabled")
		else
			_LLM_Menu["enabled"] := Row.Enabled
		Shown := []
		State := { Probes: 0 }
		Suspended := A_IsSuspended
		try {
			Suspend(Row.Paused)
			_LTRO_With([
				[_LLM_Menu_ShowManualPredictionRefusal, (Self, Args*) => Shown.Push(Args)],
				[_LLM_Menu_BackendIsReadyForUse, (Self, Args*) => (State.Probes += 1, Row.Ready)],
			], () => AssertEqual(false, LLM_Translate_Trigger("ui"), Row.Reason . ": refused"))
		} finally Suspend(Suspended)
		AssertEqual(1, Shown.Length, Row.Reason . ": the user is told once")
		AssertEqual(Row.Reason, Shown[1][1], Row.Reason . ": why")
		AssertEqual(0, Shown[1][2], Row.Reason . ": no selection was read")
		AssertEqual(0, World.Screen.Reads, Row.Reason . ": nor will be")
		if Row.HasOwnProp("Probes")
			AssertEqual(Row.Probes, State.Probes, Row.Reason . ": the backend is asked only when the AI is on")
	}
}
Test("LLM translate outcome: a refusal says why and reads nothing", _LTRO_Refusals)

_LTRO_NoLanguage() {
	_LTRO_Run(_Invalid)
	_LTRO_Run(_Unnamed, "zz")
	_Invalid(World) {
		AssertEqual(false, LLM_Translate_Trigger("a|b"), "a language outside the syntax")
		AssertEqual(1, _LPP_LinesWith(World.Lines, "WARNING", "language parameter is invalid"), "is logged")
		AssertEqual(0, World.Screen.Reads, "reads nothing")
		_LTRO_AssertUntouched(World, "an invalid language")
	}
	_Unnamed(World) {
		AssertEqual(false, LLM_Translate_Trigger("ui"), "an interface language without a name")
		AssertEqual(1, _LPP_LinesWith(World.Lines, "ERROR", "the locale 'zz' has no name"), "is logged")
		AssertEqual(1, World.Notices.Length, "the user is told once")
		AssertEqual("llm.translate.failed", World.Notices[1], "that the translation failed")
		AssertEqual(0, World.Screen.Reads, "and nothing is read")
	}
}
Test("LLM translate outcome: without a language to name nothing is read", _LTRO_NoLanguage)

_LTRO_ExcludedApp() {
	_LTRO_Run(_Body)
	_Body(World) {
		_LTRO_With([[_LLM_Engine_ShouldSuppressForDisabledApps, (Self, Args*) => true]],
			() => AssertEqual(false, LLM_Translate_Trigger("ui"), "an app excluded from the AI"))
		AssertEqual(0, World.Screen.Reads, "keeps its selection")
		AssertEqual(1, _LPP_LinesWith(World.Lines, "INFO", "the focused app is excluded from the AI"), "and it is logged")
		_LTRO_AssertUntouched(World, "an excluded app")
	}
}
Test("LLM translate outcome: an excluded app keeps its selection", _LTRO_ExcludedApp)

_LTRO_Trigger() {
	_LTRO_Run(_Unreadable)
	_LTRO_Run(_Withdrawn)
	_LTRO_Run(_Started)
	_Unreadable(World) {
		global _LLM_Tone_ReadSelection, _LLM_Translate_Generation
		_LLM_Translate_Generation := 5
		_LLM_Tone_ReadSelection := (OnReady) => 0
		AssertEqual(false, LLM_Translate_Trigger("ui"), "a selection that cannot be read")
		AssertEqual(1, _LPP_LinesWith(World.Lines, "INFO", "Translation #6 skipped: the selection could not be read"),
			"is logged")
		_LTRO_AssertUntouched(World, "an unreadable selection")
	}
	_Withdrawn(World) {
		global _LLM_Translate_SourceProbe
		_LLM_Translate_SourceProbe := _WithdrawBackend
		AssertEqual(false, LLM_Translate_Trigger("ui"), "a backend withdrawn while the control was looked for")
		AssertEqual(0, World.Screen.Reads, "reads nothing")
		_LTRO_AssertUntouched(World, "a withdrawn backend")
	}
	_WithdrawBackend() {
		global _LLM_AuxGeneration
		_LLM_AuxGeneration += 1
		return Map("hwnd", 7, "control", 9)
	}
	_Started(World) {
		global _LLM_Tone_ReadSelection, _LLM_Translate_Generation, _LLM_Translate_SourceProbe
		_LLM_Translate_Generation := 5
		_LLM_Translate_SourceProbe := 0
		Pending := []
		_LLM_Tone_ReadSelection := (OnReady) => (Pending.Push(OnReady), true)
		_LTRO_With([[_LLM_Engine_CaptureAcceptSource, (Self) => Map("hwnd", 31, "control", 32)]],
			() => AssertEqual(true, LLM_Translate_Trigger("ui"), "a readable selection starts the translation"))
		AssertEqual(6, _LLM_Translate_Generation, "under the next generation")
		_LTRO_AssertUntouched(World, "until the selection is read")
		Pending[1].Call(LTR_SELECTION)
		_LPP_Answer(World.Calls[1], "TRANSLATION: " . LTR_TRANSLATION)
		Final := _LPP_LastFinalRender()
		AssertEqual(31, Final.meta["accept_source"]["hwnd"], "the offer belongs to the window focused at the trigger")
		AssertEqual(32, Final.meta["accept_source"]["control"], "and to its control")
	}
}
Test("LLM translate outcome: the trigger binds the translation to the focused control", _LTRO_Trigger)





; ================================
; ================================
; ======= 3/ The Selection =======
; ================================
; ================================

_LTRO_Selections() {
	for Text in ["", " ", " `t`r`n`v`f", 0]
		_LTRO_Run(_Blank.Bind(Text))
	_LTRO_Run(_Padded)
	_LTRO_Run(_Late)
	_LTRO_Run(_NoEntry)
	_Blank(Text, World) {
		_LLM_Translate_OnSelection(_LTRO_Flow(), Text)
		AssertEqual(0, World.Calls.Length, "a blank selection sends nothing")
		AssertEqual(1, World.Notices.Length, "the user is told once")
		AssertEqual("llm.translate.no_selection", World.Notices[1], "to select some text")
		AssertEqual(1, _LPP_LinesWith(World.Lines, "INFO", "nothing is selected"), "and it is logged")
	}
	_Padded(World) {
		_LLM_Translate_OnSelection(_LTRO_Flow(), " a`n")
		AssertEqual("TEXT:`n a`n", World.Calls[1]["ctx"], "the selection is sent as it is")
		AssertEqual(800, World.Calls[1]["max_tokens"], "with the translation budget")
		AssertTrue(World.Calls[1]["requester_current"].Call(), "admitted while current")
		AssertEqual(0, World.Notices.Length, "without a notice")
		AssertEqual(1, _LPP_LinesWith(World.Lines, "START", ": 3 character(s) into 'fr'."), "its size is logged")
	}
	_Late(World) {
		Flow := _LTRO_Flow()
		Flow["generation"] -= 1
		_LLM_Translate_OnSelection(Flow, LTR_SELECTION)
		Flow["generation"] -= 1
		_LLM_Translate_OnSelection(Flow, "")
		_LTRO_AssertUntouched(World, "a selection read for an older trigger")
		AssertEqual(2, _LPP_LinesWith(World.Lines, "INFO", "ended before the selection arrived"), "is logged")
	}
	_NoEntry(World) {
		_LTRO_With([[_LLM_Engine_GetActiveApiEntry, (Self) => ""]],
			() => _LLM_Translate_OnSelection(_LTRO_Flow(), LTR_SELECTION))
		AssertEqual(0, World.Calls.Length, "an API without an entry sends nothing")
		AssertEqual("llm.translate.failed", World.Notices[1], "the user is told")
		AssertEqual(1, _LPP_LinesWith(World.Lines, "WARNING", "the API backend has no entry configured"), "and it is logged")
	}
}
Test("LLM translate outcome: a selection is sent whole, or the user is told why not", _LTRO_Selections)





; =============================
; =============================
; ======= 4/ The Answer =======
; =============================
; =============================

_LTRO_Answers() {
	_LTRO_Run(_Offered)
	_LTRO_Run(_Empty.Bind("TRANSLATION: ", 13))
	_LTRO_Run(_Empty.Bind("Bonjour", 7))
	_LTRO_Run(_Empty.Bind(Map(), 0))
	_LTRO_Run(_Late)
	_LTRO_Run(_WithdrawnWhileShown)
	_Offered(World) {
		global _Stub_LlmTooltipCalls, _LLM_Translate_Generation
		_LLM_Translate_Generation := 5
		_LTRO_With([[_LLM_Engine_AppNameForAcceptSource, (Self, Source) => "app" . Source["hwnd"]]],
			() => _LLM_Translate_OnAnswer(_LTRO_Flow(), "TRANSLATION: Salut"))
		AssertEqual(1, _Stub_LlmTooltipCalls.Length, "the translation is offered once")
		Shown := _Stub_LlmTooltipCalls[1]
		AssertEqual(1, Shown.slots.Length, "as one candidate")
		AssertEqual("Salut", Shown.slots[1].Text, "the translation")
		AssertEqual(true, Shown.slots[1].SelectAfterAccept, "selected again once accepted")
		AssertEqual(1, Shown.active, "the one candidate is the active one")
		AssertEqual(true, Shown.is_final, "nothing more will come")
		AssertEqual("translate_5", Shown.meta["offer_id"], "under its own offer id")
		AssertEqual("app7", Shown.meta["app_name"], "for its application")
		AssertEqual(true, Shown.meta["is_final"], "final")
		AssertEqual(7, Shown.meta["accept_source"]["hwnd"], "in its window")
		AssertEqual(true, Shown.meta["render_guard"].Call(), "painted while current")
		_LLM_Translate_Generation += 1
		AssertEqual(false, Shown.meta["render_guard"].Call(), "and never after a newer one")
		AssertEqual(1, _LPP_LinesWith(World.Lines, "SUCCESS", "Translation #5: offered (5 character(s))."), "its size is logged")
		AssertEqual(0, World.Notices.Length, "without a notice")
	}
	_Empty(Raw, Size, World) {
		global _Stub_LlmTooltipCalls
		_LLM_Translate_OnAnswer(_LTRO_Flow(), Raw)
		AssertEqual(0, _Stub_LlmTooltipCalls.Length, "an answer without a translation is not offered")
		AssertEqual(1, World.Notices.Length, "the user is told once")
		AssertEqual("llm.translate.failed", World.Notices[1], "that it failed")
		AssertEqual(1, _LPP_LinesWith(World.Lines, "WARNING", "holds no translation (" . Size . " character(s))"), "logged")
	}
	_Late(World) {
		Flow := _LTRO_Flow()
		Flow["generation"] -= 1
		_LLM_Translate_OnAnswer(Flow, "TRANSLATION: Salut")
		Flow["generation"] -= 1
		_LLM_Translate_OnAnswer(Flow, "Salut")
		_LTRO_AssertUntouched(World, "a late answer")
		AssertEqual(2, _LPP_LinesWith(World.Lines, "INFO", "answer ignored"), "is logged")
	}
	; Looking for the application's name may let a newer event in
	_WithdrawnWhileShown(World) {
		_LTRO_With([[_LLM_Engine_AppNameForAcceptSource, _TypeMeanwhile]],
			() => _LLM_Translate_OnAnswer(_LTRO_Flow(), "TRANSLATION: Salut"))
		_LTRO_AssertUntouched(World, "an answer overtaken by a key")
		AssertEqual(1, _LPP_LinesWith(World.Lines, "INFO", "dropped before publication"), "is logged")
	}
	_TypeMeanwhile(Self, Source) {
		global _KS_PhysicalInputGeneration
		_KS_PhysicalInputGeneration += 1
		return "app"
	}
}
Test("LLM translate outcome: an answer is offered once, or the user is told", _LTRO_Answers)

_LTRO_Failures() {
	_LTRO_Run(_Current)
	_LTRO_Run(_Late)
	_Current(World) {
		_LLM_Translate_OnFail(_LTRO_Flow(), Map("reason", "timeout"))
		AssertEqual(1, World.Notices.Length, "the user is told once")
		AssertEqual("llm.translate.failed", World.Notices[1], "that it failed")
		AssertEqual(1, _LPP_LinesWith(World.Lines, "WARNING", "the request failed (timeout)"), "logged with its reason")
		_LLM_Translate_OnFail(_LTRO_Flow())
		AssertEqual(1, _LPP_LinesWith(World.Lines, "WARNING", "the request failed (unknown)"), "or without one")
	}
	_Late(World) {
		Flow := _LTRO_Flow()
		Flow["generation"] -= 1
		_LLM_Translate_OnFail(Flow, Map("reason", "timeout"))
		_LTRO_AssertUntouched(World, "a late failure")
		AssertEqual(1, _LPP_LinesWith(World.Lines, "INFO", "failure ignored"), "is logged")
	}
}
Test("LLM translate outcome: a failure is told unless the user has moved on", _LTRO_Failures)





; =======================================
; =======================================
; ======= 5/ Who Is Still Current =======
; =======================================
; =======================================

_LTRO_Current() {
	_LTRO_Run(_Body)
	_Body(World) {
		global _LLM_Translate_Generation, _LLM_Menu
		G := _LLM_Translate_Generation
		A := LLM_AuxGeneration()
		P := KS_GetPhysicalInputGeneration()
		for Row in [
			[G, A, P, true, "the newest translation"],
			[G - 1, A, P, false, "an older translation"],
			[G, A - 1, P, false, "an older backend"],
			[G, A, P - 1, false, "an older input"],
			[G, A, String(P), false, "an input that is no ticket"],
		]
			AssertEqual(Row[4], _LLM_Translate_RenderIsCurrent(Row[1], Row[2], Row[3]), Row[5])
		Flow := _LTRO_Flow()
		AssertEqual("told", _LLM_Translate_NotifyCurrent(Flow, "key"), "a current translation tells the user")
		AssertEqual("key", World.Notices[1], "what it was given")
		Suspended := A_IsSuspended
		try {
			Suspend(true)
			AssertEqual(false, _LLM_Translate_RenderIsCurrent(G, A, P), "a paused driver")
		} finally Suspend(Suspended)
		for Enabled in [false, 2] {
			_LLM_Menu["enabled"] := Enabled
			AssertEqual(false, _LLM_Translate_RenderIsCurrent(G, A, P), "an AI <" . Enabled . "> that is not plainly on")
		}
		AssertEqual(false, _LLM_Translate_NotifyCurrent(Flow, "key"), "a retired translation tells nothing")
		AssertEqual(1, World.Notices.Length, "indeed")
		_LLM_Menu.Delete("enabled")
		AssertEqual(false, _LLM_Translate_RenderIsCurrent(G, A, P), "a menu that says nothing")
		_LLM_Menu := 0
		AssertEqual(false, _LLM_Translate_RenderIsCurrent(G, A, P), "no menu")
	}
}
Test("LLM translate outcome: a translation is current by its trigger, backend, input and switch", _LTRO_Current)
