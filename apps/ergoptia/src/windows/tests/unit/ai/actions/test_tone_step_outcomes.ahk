; apps/ergoptia/src/windows/tests/unit/ai/actions/test_tone_step_outcomes.ahk

; ==============================================================================
; MODULE: Tone Step Outcomes (Windows)
; DESCRIPTION:
; Every way one step of the tone ladder ends (ai/engine/prediction/
; tone_action.ahk): what the user is told, what leaves for the model, what is
; typed and what is remembered, when the step runs, is refused, comes back late
; or finds another control focused.
;
; FEATURES & RATIONALE:
; 1. The fixtures of test_tone.ahk and test_prompt_prediction.ahk give the
;    selection, the focus, the network and the keyboard; the boundary a scenario
;    turns on is replaced for that scenario alone.
; 2. An answer that arrives late must leave nothing behind: no typed text, no
;    memory, and a log line that says why.
;
; ROOT CAUSE ENCODED:
; The rewrite is typed without asking. A step that outlives its selection, its
; window or its backend would type over text the user never selected.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ The Fixture =======
; ==============================
; ==============================

global LTSO_SELECTION := "merci pour ton aide"
global LTSO_REWRITE := "Merci pour votre aide."

; Runs Body with each [function, replacement] of Boundaries in place.
_LTSO_With(Boundaries, Body) {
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

; Runs Body(Screen, Calls, Lines, Sent) with a formal step ready to run.
_LTSO_Run(Body, Enabled := true) {
	global LTSO_SELECTION
	Screen := _LTN_Screen(LTSO_SELECTION)
	_LTN_Run(_LPP_Menu(Enabled), Screen, _Inner)
	_Inner(Calls, Lines, Sent) {
		global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
		; The logger drops a line equal to the one before it
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		Body.Call(Screen, Calls, Lines, Sent)
	}
}

; The plan of a formal step on the selection, as the selection handler stores it.
_LTSO_Plan(ProfileId := "tone_formal") {
	global LTSO_SELECTION
	return Map("source", LTSO_SELECTION, "level", 3, "profile_id", ProfileId,
		"aux_generation", LLM_AuxGeneration(), "physical_generation", KS_GetPhysicalInputGeneration())
}

; @returns {String} The message of the TypeError Callback raises.
_LTSO_TypeRefusal(Callback) {
	Refusal := ""
	try
		Callback()
	catch TypeError as Err
		Refusal := Err.Message
	return Refusal
}





; =====================================
; =====================================
; ======= 2/ Before the Request =======
; =====================================
; =====================================

_LTSO_Trigger() {
	_LTSO_Run(_Body)
	_Body(Screen, Calls, Lines, Sent) {
		global _LLM_Tone_ReadSelection, _LLM_Tone_Generation
		_LLM_Tone_Generation := 5
		Pending := []
		_LLM_Tone_ReadSelection := (OnReady) => (Pending.Push(OnReady), true)
		AssertEqual(true, LLM_Tone_Trigger(1, false), "the capture started")
		AssertEqual(6, _LLM_Tone_Generation, "a step takes the next generation")
		AssertEqual(0, Calls.Length, "nothing is sent before the selection is read")
		_LLM_Tone_ReadSelection := (OnReady) => 0
		AssertEqual(false, LLM_Tone_Trigger(1, false), "a selection that cannot be read")
		AssertEqual(7, _LLM_Tone_Generation, "supersedes the step that waited all the same")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "Tone step skipped: the selection could not be read"),
			"and is logged")
		Pending[1].Call(Screen.Selection)
		AssertEqual(0, Calls.Length, "the superseded capture sends nothing")
	}
}
Test("LLM tone outcome: a capture starts one step and retires the one before", _LTSO_Trigger)

_LTSO_DefaultReader() {
	global _LLM_Tone_ReadSelection
	Saved := _LLM_Tone_ReadSelection
	try {
		_LLM_Tone_ReadSelection := 0
		AssertTrue(LLM_SelectionReader() == GetSelectionAsync, "the clipboard capture is the default")
		Reader := (OnReady) => true
		_LLM_Tone_ReadSelection := Reader
		AssertTrue(LLM_SelectionReader() == Reader, "an installed reader replaces it")
	} finally _LLM_Tone_ReadSelection := Saved
}
Test("LLM tone outcome: the selection is read from the clipboard by default", _LTSO_DefaultReader)

; The end of the ladder is told before the AI's own refusals: it needs no AI.
_LTSO_EndsOfTheLadder() {
	for Row in [[1, 4, "llm.tone.most_formal", "(most formal)"], [-1, 1, "llm.tone.most_familiar", "(most familiar)"]]
		_LTSO_Run(_Body.Bind(Row))
	_Body(Row, Screen, Calls, Lines, Sent) {
		global _LLM_Tone_Memory, LTSO_SELECTION
		_LLM_Tone_Memory := Map("source", "origine", "output", LTSO_SELECTION, "level", Row[2])
		LLM_Tone_Trigger(Row[1], false)
		AssertEqual(0, Calls.Length, Row[4] . ": nothing is sent")
		AssertEqual(t(Row[3]), _LPP_PendingNotice(), Row[4] . ": the user is told which end")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "at the end of the ladder " . Row[4]), Row[4] . ": logged")
	}
}
Test("LLM tone outcome: each end of the ladder has its own notice", _LTSO_EndsOfTheLadder)

; Paused, AI on, backend ready: the refusal, and whether the backend was asked.
_LTSO_Refusals() {
	for Row in [
		{ Paused: true, Enabled: true, Ready: true, Reason: "paused" },
		{ Paused: false, Enabled: false, Ready: true, Reason: "disabled", Probes: 0 },
		{ Paused: false, Enabled: "absent", Ready: true, Reason: "disabled", Probes: 0 },
		{ Paused: false, Enabled: true, Ready: false, Reason: "backend_not_ready", Probes: 1 },
	]
		_LTSO_Run(_Body.Bind(Row))
	_Body(Row, Screen, Calls, Lines, Sent) {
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
			_LTSO_With([
				[_LLM_Menu_ShowManualPredictionRefusal, (Self, Args*) => Shown.Push(Args)],
				[_LLM_Menu_BackendIsReadyForUse, (Self, Args*) => (State.Probes += 1, Row.Ready)],
			], () => LLM_Tone_Trigger(1, false))
		} finally Suspend(Suspended)
		AssertEqual(1, Shown.Length, Row.Reason . ": the user is told once")
		AssertEqual(Row.Reason, Shown[1][1], Row.Reason . ": why")
		AssertEqual(19, Shown[1][2], Row.Reason . ": for a selection of 19 characters")
		if Row.HasOwnProp("Probes")
			AssertEqual(Row.Probes, State.Probes, Row.Reason . ": the backend is asked only when the AI is on")
		AssertEqual(0, Calls.Length, Row.Reason . ": nothing is sent")
	}
}
Test("LLM tone outcome: a refused step says why and sends nothing", _LTSO_Refusals)

_LTSO_ExcludedApp() {
	_LTSO_Run(_Body)
	_Body(Screen, Calls, Lines, Sent) {
		_LTSO_With([[_LLM_Engine_ShouldSuppressForDisabledApps, (Self, Args*) => true]],
			() => LLM_Tone_Trigger(1, false))
		AssertEqual(0, Calls.Length, "a selection never leaves an app excluded from the AI")
	}
}
Test("LLM tone outcome: an excluded app sends no selection", _LTSO_ExcludedApp)

; A key typed while the step was being planned changed the selection.
_LTSO_InputWhilePlanning() {
	_LTSO_Run(_Body)
	_Body(Screen, Calls, Lines, Sent) {
		global _KS_PhysicalInputGeneration
		Saved := _KS_PhysicalInputGeneration
		try {
			_LTSO_With([[LLM_Tone_Plan, _TypeMeanwhile]], () => LLM_Tone_Trigger(1, false))
			AssertEqual("", _LPP_PendingNotice(), "a step of a changed selection tells nothing")
		} finally _KS_PhysicalInputGeneration := Saved
		AssertEqual(0, Calls.Length, "and sends nothing")
	}
	_TypeMeanwhile(Self, Selection, Memory, Direction, Cycle, &Reason) {
		global _KS_PhysicalInputGeneration
		_KS_PhysicalInputGeneration += 1
		Reason := "end_of_ladder"
		return ""
	}
}
Test("LLM tone outcome: typing during the planning drops the step silently", _LTSO_InputWhilePlanning)





; ==============================
; ==============================
; ======= 3/ The Request =======
; ==============================
; ==============================

; An HttpClient port recording the whole argument list of each request.
class _LTSO_Http {
	__New(Posts) {
		this.Posts := Posts
	}

	Post(Args*) {
		this.Posts.Push(Args)
		return 1
	}

	Cancel(SpareKind := "") {
		return true
	}
}

_LTSO_RemoteRequest() {
	_LTSO_Run(_Body)
	_Body(Screen, Calls, Lines, Sent) {
		global _LLM_Engine, _LLM_Tone_Generation, LTSO_SELECTION
		Posts := []
		Cancelled := { Timers: 0, Requests: 0 }
		_LLM_Engine["temperature"] := "0.30"
		Previous := LLM_Engine_SetPort("http", _LTSO_Http(Posts))
		try {
			_LTSO_With([
				[LLM_Engine_CancelTimer, (Self) => Cancelled.Timers += 1],
				[LLM_Engine_CancelInflight, (Self, Args*) => Cancelled.Requests += 1],
			], () => AssertEqual(true, _LLM_Tone_Dispatch(_LLM_Tone_Generation, _LTSO_Plan(), "window-1"), "sent"))
		} finally LLM_Engine_SetPort("http", Previous)
		AssertEqual(1, Posts.Length, "one request leaves")
		Args := Posts[1]
		AssertEqual(11, Args.Length, "with every argument of the client's contract")
		AssertEqual("remote-a", Args[1]["Id"], "to the selected entry")
		AssertEqual(LTSO_SELECTION, Args[3], "the text as PREFIX")
		AssertTrue(Args[4] is Float, "the temperature as a number")
		AssertEqual(0.3, Args[4], "the user's own")
		AssertEqual(LTSO_SELECTION, Args[7], "the text as TAIL")
		AssertEqual(64, Args[8], "the rewrite budget")
		AssertEqual("", Args[9], "no kind of its own")
		AssertEqual(0, Args[10], "the client's own timeout")
		AssertTrue(Args[11].Call(), "admitted while the same control is focused")
		Screen.Focus := "window-2"
		AssertFalse(Args[11].Call(), "and no longer once it is not")
		AssertEqual(1, Cancelled.Timers, "the automatic prediction that waited is cancelled")
		AssertEqual(1, Cancelled.Requests, "so is the one in flight")
		AssertTrue(_LLM_Engine_Plan().LastSentMs is Integer, "the request counts for the rate floor")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "Tone step requested with 'tone_formal' (19 character(s))."),
			"the size is logged")
		AssertEqual(0, _LVS_LinesMentioning(Lines, "merci"), "never the text")
	}
}
Test("LLM tone outcome: the request carries the selection to the selected entry", _LTSO_RemoteRequest)

; An engine that names no backend runs Ollama.
_LTSO_OllamaRequest() {
	for Backend in ["ollama", "absent"]
		_LTSO_Run(_Body.Bind(Backend))
	_Body(Backend, Screen, Calls, Lines, Sent) {
		global _LLM_Engine, _LLM_Tone_Generation, LTSO_SELECTION, LTSO_REWRITE
		Requests := []
		if (Backend == "absent")
			_LLM_Engine.Delete("backend")
		else
			_LLM_Engine["backend"] := Backend
		_LTSO_With([
			[LLM_ResolveOllamaTag, (Self, Model) => "tag:1b"],
			[LLM_OllamaGenerate_Async, (Self, Args*) => Requests.Push(Args)],
		], () => AssertEqual(true, _LLM_Tone_Dispatch(_LLM_Tone_Generation, _LTSO_Plan(), "window-1"), "sent"))
		AssertEqual(0, Calls.Length, Backend . ": nothing goes to the remote client")
		AssertEqual(1, Requests.Length, Backend . ": one local request")
		Args := Requests[1]
		AssertEqual("tag:1b", Args[1], Backend . ": the model's tag")
		AssertEqual(LTSO_SELECTION, Args[3], Backend . ": the text as PREFIX")
		AssertEqual("", Args[7], Backend . ": no stop sequence")
		AssertEqual(64, Args[8], Backend . ": the rewrite budget")
		AssertEqual(false, Args[9], Backend . ": one answer")
		AssertEqual(LTSO_SELECTION, Args[10], Backend . ": the text as TAIL")
		AssertEqual("", Args[11], Backend . ": no payload of its own")
		AssertTrue(Args[12].Call(), Backend . ": admitted while current")
		Args[5].Call("REWRITE: " . LTSO_REWRITE)
		AssertEqual("{Text}" . LTSO_REWRITE, Sent[1], Backend . ": its answer replaces the selection")
	}
}
Test("LLM tone outcome: the local backend rewrites the selection too", _LTSO_OllamaRequest)

_LTSO_DispatchRefusals() {
	for Name in ["focus", "unknown focus", "profile", "entry", "superseded"]
		_LTSO_Run(_Body.Bind(Name))
	_Body(Name, Screen, Calls, Lines, Sent) {
		global _LLM_Tone_Generation
		Boundaries := []
		Focus := "window-1"
		ProfileId := "tone_formal"
		Logged := ""
		Cancelled := { Timers: 0 }
		Boundaries.Push([LLM_Engine_CancelTimer, (Self) => Cancelled.Timers += 1])
		switch Name {
			case "focus":
				Focus := "window-0"
			case "unknown focus":
				Focus := ""
				Screen.Focus := ""
			case "profile":
				ProfileId := "tone_absent"
				Logged := ["ERROR", "the built-in prompt 'tone_absent' is missing"]
			case "entry":
				Boundaries.Push([_LLM_Engine_GetActiveApiEntry, (Self) => ""])
				Logged := ["WARNING", "the API backend has no entry configured"]
			case "superseded":
				Boundaries.Push([LLM_Engine_CancelInflight, (Self, Args*) => _LLM_Tone_Generation += 1])
		}
		_LTSO_With(Boundaries, () => AssertEqual(false,
			_LLM_Tone_Dispatch(_LLM_Tone_Generation, _LTSO_Plan(ProfileId), Focus), Name . ": refused"))
		AssertEqual(0, Calls.Length, Name . ": nothing is sent")
		AssertEqual(Name == "superseded" ? 1 : 0, Cancelled.Timers,
			Name . ": a refused step leaves the automatic prediction alone")
		if IsObject(Logged)
			AssertEqual(1, _LPP_LinesWith(Lines, Logged[1], Logged[2]), Name . ": logged")
	}
}
Test("LLM tone outcome: a step that cannot be sent leaves the prediction alone", _LTSO_DispatchRefusals)





; =============================
; =============================
; ======= 4/ The Answer =======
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
; ======= 5/ Who Is Still Current =======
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
