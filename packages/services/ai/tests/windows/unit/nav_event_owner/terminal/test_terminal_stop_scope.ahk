; tests/unit/ai/nav_event_owner/terminal/test_terminal_stop_scope.ahk

; ==============================================================================
; MODULE: Terminal Stop Scope
; DESCRIPTION:
; The one scope a stop is issued, the boundary it selects and which registered
; state it retires once the stop is acknowledged. No export is resolved.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Issuance =======
; ===========================
; ===========================
; Opens the stop scope of ``Snapshot``, runs ``Body(Scope)`` and closes it.
_LNQT_InStop(Snapshot, Body) {
	global _LLM_NavEventOwnerStopping
	PreviousCritical := Critical("On")
	try _LNQF_With(&_LLM_NavEventOwnerStopping, true, Open)
	finally Critical(PreviousCritical)
	Open() {
		Scope := _LNQF_Loader("begin_stop", Snapshot)
		try Body.Call(Scope)
		finally _LNQF_Loader("close_scope", Scope)
	}
}

_LNQT_IssuanceCase() {
	global _LLM_NavEventOwnerStopping, _LLM_NavEventOwnerStarting, _LLM_NavEventOwnerTerminalRouteRefreshing
	global _LLM_NavEventOwnerRuntimeEpoch
	Refused := "The native stop scope cannot be issued."
	Begin := _LNQF_Loader.Bind("begin_stop", 0)
	_LNQT_InStop(0, Issued)
	Issued(Scope) {
		AssertEqual(7, Scope.Count)
		AssertEqual(1, _LNQF_Loader("owns_scope", Scope))
		AssertEqual(0, _LNQF_Loader("allows_native_admission"), "nothing starts during a stop")
		_LNQF_AssertRefused(Refused, Begin, "one stop at a time")
		_LNQF_With(&_LLM_NavEventOwnerTerminalRouteRefreshing, true, () => _LNQF_With(&_LLM_NavEventOwnerStopping, false,
			() => _LNQF_AssertRefused("The native registration scope cannot be issued.", _LNQF_Loader.Bind("begin_frame"))))
		_LNQF_Loader("close_scope", Scope)
		AssertEqual(1, _LNQF_Loader("allows_native_admission"), "a closed stop admits again")
		for Row in [[&_LLM_NavEventOwnerStopping, false, "no stop"], [&_LLM_NavEventOwnerStarting, true, "a start"],
				[&_LLM_NavEventOwnerTerminalRouteRefreshing, true, "a refresh"], [&_LLM_NavEventOwnerRuntimeEpoch, -1, "no lifetime"],
				[&_LLM_NavEventOwnerRuntimeEpoch, "0", "a malformed lifetime"]]
			_LNQF_With(Row[1], Row[2], _LNQF_AssertRefused.Bind(Refused, Begin, Row[3]))
		Critical("Off"), _LNQF_AssertRefused(Refused, Begin, "an interruptible thread"), Critical("On")
		_LNQF_WhileReplaced(_LLM_NavEventOwnerPortFn, (*) => 0, () => _LNQF_AssertRefused(Refused, Begin, "a withdrawn owner"))
		AssertEqual(1, _LNQF_Loader("close_scope", Begin()), "a released loader stops again")
	}
}
Test("terminal stop scope: one uninterruptible stop at a time", () => _LNQF_WithState(_LNQT_IssuanceCase))

_LNQT_OpenFrameCase(Scope, Frame) {
	global _LLM_NavEventOwnerStopping, _LLM_NavEventOwnerTerminalRouteRefreshing
	_LNQF_With(&_LLM_NavEventOwnerTerminalRouteRefreshing, false, () => _LNQF_With(&_LLM_NavEventOwnerStopping, true,
		() => _LNQF_AssertRefused("The native stop scope cannot be issued.", _LNQF_Loader.Bind("begin_stop", 0),
			"an open registration")))
}
Test("terminal stop scope: a stop waits for an open registration", () => _LNQF_InFrame(_LNQT_OpenFrameCase))





; ===========================
; ===========================
; ======= 2/ Boundary =======
; ===========================
; ===========================
_LNQT_BoundaryCase() {
	global _LLM_NavEventOwnerStopping, _LLM_NavEventOwnerTerminalRouteRefreshing, _LLM_NavEventOwnerRuntimeEpoch
	global _LLM_NavEventOwnerTerminalRouteUnknown
	Dispatcher := "The original native stop dispatcher was withdrawn."
	Withdrawn := "The original native stop scope was withdrawn."
	_LNQT_InStop(0, Boundary)
	Boundary(Scope) {
		AssertEqual(0, Scope["requires_native"].Call(), "a controlled port owns no native registration")
		for Row in [[&_LLM_NavEventOwnerStopping, false, "the stop ended"], [&_LLM_NavEventOwnerTerminalRouteRefreshing, true, "a refresh"],
				[&_LLM_NavEventOwnerRuntimeEpoch, _LLM_NavEventOwnerRuntimeEpoch + 1, "another lifetime"],
				[&_LLM_NavEventOwnerTerminalRouteUnknown, Map(), "another uncertain frame"],
				[&_LLM_NavEventOwnerTerminalRouteUnknown, "0", "a retyped uncertain frame"]]
			_LNQF_With(Row[1], Row[2], _LNQF_AssertRefused.Bind(Withdrawn, Scope["native"], Row[3]))
		_LNQF_AssertRefused("", Scope["custom"])
		_LNQF_AssertRefused("The stop scope already selected its boundary.", Scope["custom"])
		_LNQF_AssertRefused(Withdrawn, Scope["native"], "the controlled boundary was selected")
		Original := Scope.Clone(), Scope["custom"] := (*) => 1
		for Name in ["guard", "custom", "native", "requires_native", "accept", "settle"]
			_LNQF_AssertRefused(Dispatcher, Original[Name], "a changed scope answers no " . Name)
		Scope["custom"] := Original["custom"]
		_LNQF_AssertRefused("", Scope["guard"], "the restored scope")
	}
}
Test("terminal stop scope: a stop selects one boundary", () => _LNQF_WithState(_LNQT_BoundaryCase))

_LNQT_AcceptCase() {
	global _LLM_NavEventOwnerStopping, _LLM_NavEventOwnerTerminalRouteRefreshing, _LLM_NavEventOwnerRuntimeEpoch
	global _LLM_NavEventOwnerTerminalRouteUnknown
	_LNQT_InStop(0, Accept)
	Accept(Scope) {
		AssertEqual(1, Scope["accept"].Call(), "nothing is retained")
		for Row in [[&_LLM_NavEventOwnerStopping, false, "the stop ended"], [&_LLM_NavEventOwnerTerminalRouteRefreshing, true, "a refresh"],
				[&_LLM_NavEventOwnerRuntimeEpoch, _LLM_NavEventOwnerRuntimeEpoch + 1, "another lifetime"],
				[&_LLM_NavEventOwnerTerminalRouteUnknown, Map(), "an uncertain frame"]]
			_LNQF_With(Row[1], Row[2], AssertNotAccepted.Bind(Scope, Row[3]))
		Critical("Off"), AssertNotAccepted(Scope, "an interruptible thread"), Critical("On")
	}
	AssertNotAccepted(Scope, Message) {
		AssertEqual(0, Scope["accept"].Call(), Message)
		AssertEqual(0, Scope["settle"].Call(), Message)
	}
	_LNQT_InStop(Map(), (Scope) => _LNQF_With(&_LLM_NavEventOwnerTerminalRouteUnknown, 0,
		() => AssertEqual(0, Scope["accept"].Call(), "a foreign frame is not the retained one")))
}
Test("terminal stop scope: an acknowledgement needs the same lifetime", () => _LNQF_WithState(_LNQT_AcceptCase))





; =============================
; =============================
; ======= 3/ Settlement =======
; =============================
; =============================
_LNQT_AssertRetired(Message) {
	Coverage := LLM_NavEventOwner_TerminalRouteCoverage()
	AssertEqual(6, Coverage.Count, Message)
	for Name in ["generation", "layout_id", "registered", "cohort_complete", "transformed_output_enabled"]
		AssertEqual(0, Coverage[Name], Message . ": " . Name)
	AssertEqual(1, Coverage["unconverted"].Length, Message)
	AssertEqual("native terminal owner retired", Coverage["unconverted"][1], Message)
}

_LNQT_SettleCase(State) {
	Refs := _LNQY_Globals()
	Snapshot := _LLM_NavEventOwnerTerminalRouteDecode(_LNTR_Receipt(), 901)
	Recipes := %Refs["recipes"]%, Models := %Refs["models"]%
	_LNQT_InStop(0, (Scope) => AssertEqual(1, Scope["settle"].Call()))
	_LNQT_AssertRetired("a stop retires the registration")
	AssertEqual(0, %Refs["recipes"]%.Count), AssertEqual(0, %Refs["models"]%.Count)
	AssertTrue(%Refs["recipes"]% != Recipes && %Refs["models"]% != Models, "the retired owners are replaced")
	%Refs["recipes"]% := Recipes, %Refs["models"]% := Models
	_LNQH_AssertStep("The historical terminal dictionary was not issued.", Snapshot, "a retired row never returns")
	; Nothing is owned any more, so a later stop leaves the public state alone.
	Foreign := Map("generation", 9, "unconverted", ["foreign"])
	%Refs["coverage"]% := Foreign
	_LNQT_InStop(0, (Scope) => AssertEqual(1, Scope["settle"].Call()))
	AssertEqual(Foreign, %Refs["coverage"]%, "a foreign coverage is not retired")
	AssertEqual(Recipes, %Refs["recipes"]%)
	AssertEqual(Models, %Refs["models"]%)
}
Test("terminal stop scope: a settled stop retires what was registered", () => _LNQF_Registered(_LNQT_SettleCase))

_LNQT_PartialOwnerCase(State) {
	Refs := _LNQY_Globals()
	ForeignRecipes := Map(1, Map()), ForeignModels := Map(1, Map())
	Models := %Refs["models"]%
	%Refs["recipes"]% := ForeignRecipes
	_LNQT_InStop(0, (Scope) => AssertEqual(1, Scope["settle"].Call()))
	AssertEqual(ForeignRecipes, %Refs["recipes"]%, "a foreign recipe Map is not retired")
	AssertTrue(%Refs["models"]% != Models, "the registered models are")
	_LNQT_AssertRetired("one owned Map retires the coverage")
	%Refs["recipes"]% := Map()
	AssertTrue(LLM_NavEventOwner_RefreshTerminalRoutes(State.Port), "a retired owner registers again")
	Recipes := %Refs["recipes"]%
	%Refs["models"]% := ForeignModels
	_LNQT_InStop(0, (Scope) => AssertEqual(1, Scope["settle"].Call()))
	AssertEqual(ForeignModels, %Refs["models"]%, "a foreign model Map is not retired")
	AssertTrue(%Refs["recipes"]% != Recipes, "the registered recipes are")
	_LNQT_AssertRetired("the other owned Map retires the coverage")
}
Test("terminal stop scope: a settled stop leaves foreign owners alone", () => _LNQF_Registered(_LNQT_PartialOwnerCase))

; An uncertain frame, published or not, is released only by its own stop.
_LNQT_RetainedCase(Published, Scope, Frame) {
	global _LLM_NavEventOwnerTerminalRouteUnknown, _LLM_NavEventOwnerTerminalRouteRefreshing
	global _LLM_NavEventOwnerModule
	Refs := _LNQY_Globals(), Recipes := %Refs["recipes"]%, Models := %Refs["models"]%
	_LNQF_Loader("retain_frame", Frame), _LNQF_Loader("close_scope", Scope)
	_LLM_NavEventOwnerTerminalRouteRefreshing := false
	_LLM_NavEventOwnerTerminalRouteUnknown := Published ? Frame : 0
	_LNQT_InStop(Published ? Frame.Clone() : Map(), Foreign)
	Foreign(Stop) {
		AssertEqual(0, Stop["accept"].Call(), "another frame retires nothing")
		AssertEqual(0, Stop["settle"].Call())
	}
	_LNQT_InStop(Published ? Frame : 0, Own)
	Own(Stop) {
		_LNQF_With(&_LLM_NavEventOwnerTerminalRouteUnknown, Map(),
			() => AssertEqual(0, Stop["accept"].Call(), "the public frame was exchanged"))
		; A library an earlier case loaded owns the frame until its own stop answers.
		if _LLM_NavEventOwnerModule > 0 {
			AssertEqual(0, Stop["accept"].Call(), "no native stop was received yet")
			AssertEqual(0, Stop["native"].Call(), "the native stop is acknowledged")
		}
		AssertEqual(1, Stop["accept"].Call())
		AssertEqual(1, Stop["settle"].Call())
	}
	AssertEqual(0, _LLM_NavEventOwnerTerminalRouteUnknown, "the uncertain frame is released")
	_LNQT_AssertRetired("a retained frame retires the coverage")
	AssertTrue(%Refs["recipes"]% != Recipes && %Refs["models"]% != Models, "its owners are replaced")
	_LLM_NavEventOwnerTerminalRouteRefreshing := true
	Second := _LNQF_Loader("begin_frame")
	AssertEqual(1, _LNQF_Loader("close_scope", Second), "the loader registers again")
}
Test("terminal stop scope: a published uncertain frame is released by its stop",
	() => _LNQF_InFrame(_LNQT_RetainedCase.Bind(true)))
Test("terminal stop scope: an unpublished uncertain frame is released by its stop",
	() => _LNQF_InFrame(_LNQT_RetainedCase.Bind(false)))
