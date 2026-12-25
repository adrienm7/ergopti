; tests/unit/ai/actions/tone/test_tone_step_outcomes.ahk

; ==============================================================================
; MODULE: Tone Step Outcomes (Windows)
; DESCRIPTION:
; How one step of the tone ladder starts (ai/engine/prediction/
; tone_action.ahk): what the user is told when it is refused, and what leaves
; for the model when it is not. test_tone_answer_outcomes.ahk covers the answer.
;
; FEATURES & RATIONALE:
; 1. The fixtures of test_tone.ahk and test_prompt_prediction.ahk give the
;    selection, the focus, the network and the keyboard; the boundary a scenario
;    turns on is replaced for that scenario alone.
; 2. The replaced boundaries and the refusals are shared with the translation
;    of the selection, whose trigger is refused the same way.
;
; ROOT CAUSE ENCODED:
; A step that is refused in silence reads as a broken shortcut, and one planned
; on a selection that changed since would send text the user did not choose.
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
_LTSO_RefusalRows() {
	return [
		{ Paused: true, Enabled: true, Ready: true, Reason: "paused" },
		{ Paused: false, Enabled: false, Ready: true, Reason: "disabled", Probes: 0 },
		{ Paused: false, Enabled: "absent", Ready: true, Reason: "disabled", Probes: 0 },
		{ Paused: false, Enabled: true, Ready: false, Reason: "backend_not_ready", Probes: 1 },
	]
}

; Runs Action in the state of Row and asserts the one refusal it tells.
; @returns {Integer} The size of the text it was told with.
_LTSO_AssertRefused(Row, Action) {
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
		], Action)
	} finally Suspend(Suspended)
	AssertEqual(1, Shown.Length, Row.Reason . ": the user is told once")
	AssertEqual(Row.Reason, Shown[1][1], Row.Reason . ": why")
	if Row.HasOwnProp("Probes")
		AssertEqual(Row.Probes, State.Probes, Row.Reason . ": the backend is asked only when the AI is on")
	return Shown[1][2]
}

_LTSO_Refusals() {
	for Row in _LTSO_RefusalRows()
		_LTSO_Run(_Body.Bind(Row))
	_Body(Row, Screen, Calls, Lines, Sent) {
		AssertEqual(19, _LTSO_AssertRefused(Row, () => LLM_Tone_Trigger(1, false)),
			Row.Reason . ": for a selection of 19 characters")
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
			AssertEqual(1, _LPP_LinesWith(Lines, "DEBUG", "its selected input changed while planning"), "but to the journal")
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
				Logged := ["WARNING", "the focused window cannot be identified"]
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
