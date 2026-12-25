; tests/unit/ai/nav_event_owner/terminal/test_terminal_registration_scope.ahk

; ==============================================================================
; MODULE: Terminal Registration Scope
; DESCRIPTION:
; What the loader issues for one registration or one stop, in which order its
; operations answer and what refuses them. No export is resolved.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Loader requests =======
; ==================================
; ==================================
_LNQS_RequestCase() {
	_LNQF_AssertRefused("The native owner constructor request is invalid.", _LNQF_Loader.Bind("unload"))
	for Payload in [1, "0", 0.0, Map()]
		_LNQF_AssertRefused("Frame construction accepts no supplied authority.", _LNQF_Loader.Bind("begin_frame", Payload))
	for Row in [[0, 0], [1, 40], [3, 120], [0xFFFFFFFF, 171798691800]]
		AssertEqual(Row[2], _LNQF_Loader("route_storage_size", Row[1]), "storage of " . Row[1])
	for Count in [-1, 0x100000000, "1", 1.0]
		_LNQF_AssertRefused("The terminal route descriptor count is invalid.", _LNQF_Loader.Bind("route_storage_size", Count))
	AssertEqual(1, _LNQF_Loader("allows_native_admission"))
	for Request in ["retain_frame", "close_scope", "owns_scope", "guard_frame", "digit_current"]
		AssertEqual(0, _LNQF_Loader(Request, Map()), Request . " of an unissued Map")
	for Request in ["frame_held", "protected_historical", "prune_historical"]
		_LNQF_AssertRefused("The historical frame request was not genuinely issued.", _LNQF_Loader.Bind(Request, Map("frame", 0)))
	_LNQF_WhileReplaced(_LLM_NavEventOwnerPortFn, (*) => 0, Withdrawn)
	Withdrawn() {
		AssertEqual(0, _LNQF_Loader("allows_native_admission"), "a withdrawn owner admits nothing")
		_LNQF_AssertRefused("The original terminal route storage owner was withdrawn.", _LNQF_Loader.Bind("route_storage_size", 1))
	}
}
Test("terminal registration scope: each loader request has one answer", _LNQS_RequestCase)

_LNQS_IssuanceCase(Scope, Frame) {
	global _LLM_NavEventOwnerTerminalRouteRefreshing, _LLM_NavEventOwnerStopping, _LLM_NavEventOwnerStopPending
	global _LLM_NavEventOwnerTerminalRouteUnknown
	Refused := "The native registration scope cannot be issued."
	Begin := _LNQF_Loader.Bind("begin_frame")
	Admitted() {
		Second := Begin()
		AssertEqual(1, _LNQF_Loader("owns_scope", Second), "a released loader issues again")
		AssertEqual(1, _LNQF_Loader("close_scope", Second))
	}
	_LNQF_AssertRefused(Refused, Begin, "one registration at a time")
	AssertEqual(1, _LNQF_Loader("close_scope", Scope))
	AssertEqual(0, _LNQF_Loader("close_scope", Scope), "a closed scope is no scope")
	AssertEqual(0, _LNQF_Loader("owns_scope", Scope))
	Admitted()
	for Row in [[&_LLM_NavEventOwnerTerminalRouteRefreshing, false, "no refresh"], [&_LLM_NavEventOwnerStopping, true, "a stop"],
			[&_LLM_NavEventOwnerStopPending, true, "a pending stop"], [&_LLM_NavEventOwnerTerminalRouteUnknown, Map(), "an uncertain frame"]]
		_LNQF_With(Row[1], Row[2], _LNQF_AssertRefused.Bind(Refused, Begin, Row[3]))
	Critical("Off")
	_LNQF_AssertRefused(Refused, Begin, "an interruptible thread")
	Critical("On")
	Admitted()
}
Test("terminal registration scope: one uninterruptible refresh at a time",
	() => _LNQF_InFrame(_LNQS_IssuanceCase))





; =================================
; =================================
; ======= 2/ Scope identity =======
; =================================
; =================================
_LNQS_IdentityCase(Scope, Frame) {
	Owns := () => _LNQF_Loader("owns_scope", Scope)
	Guard := _LNQF_Loader.Bind("guard_frame", Frame)
	Withdrawn := "The original registration dispatcher was withdrawn."
	AssertEqual(11, Scope.Count, "ten operations and the frame")
	AssertEqual(1, Owns()), AssertEqual(1, Guard())
	AssertEqual(1, _LNQF_Loader("digit_current", Frame))
	for Foreign in [Scope.Clone(), Frame]
		AssertEqual(0, _LNQF_Loader("owns_scope", Foreign), "a copy is not the issued scope")
	for Foreign in [Frame.Clone(), 0]
		AssertEqual(0, _LNQF_Loader("guard_frame", Foreign) + _LNQF_Loader("digit_current", Foreign), "a foreign frame")
	AssertDenied(Message) {
		AssertEqual(0, Owns(), Message)
		AssertEqual(0, Guard(), Message)
		AssertEqual(0, _LNQF_Loader("digit_current", Frame), Message)
		_LNQF_AssertRefused(Withdrawn, Original["guard"], Message)
	}
	Original := Scope.Clone()
	Scope["more"] := 1, AssertDenied("an added operation"), Scope.Delete("more")
	for Name in ["guard", "frame"] {
		Scope[Name] := Name == "frame" ? Frame.Clone() : (*) => true
		AssertDenied("another " . Name)
		Scope[Name] := 5, AssertDenied("no " . Name)
		Scope.Delete(Name), AssertDenied("without " . Name)
		Scope["other"] := 1, AssertDenied("a renamed " . Name), Scope.Delete("other")
		Scope[Name] := Original[Name]
	}
	Scope.DefineProp("Get", {Call: (*) => 0}), AssertDenied("an observed scope"), Scope.DeleteProp("Get")
	_LNQF_WhileReplaced(Scope["custom"], (*) => 0, () => AssertDenied("a replaced operation"))
	AssertEqual(1, Owns(), "the restored scope is the issued one")
	_LNQF_WhileReplaced(_LLM_NavEventOwnerPortFn, (*) => 0, () => AssertDenied("a withdrawn owner"))
	_LNQF_WhileReplaced(KeylayoutEmulation_CaptureCanonicalSource, (*) => 0, () => (
		AssertEqual(0, Guard(), "a withdrawn layout source"),
		AssertEqual(0, _LNQF_Loader("digit_current", Frame)),
		_LNQF_AssertRefused("The original canonical source changed during registration.", Scope["guard"])))
	_LNQF_AssertRefused("", Scope["guard"])
}
Test("terminal registration scope: one changed operation withdraws the scope",
	() => _LNQF_InFrame(_LNQS_IdentityCase))





; ======================================
; ======================================
; ======= 3/ Order of operations =======
; ======================================
; ======================================
_LNQS_OrderCase(Scope, Frame) {
	Boundary := "The registration scope already selected its boundary or lacks source capture."
	Sealed := "The original candidate witness cannot be issued twice."
	Native := "The original native registration scope was withdrawn."
	_LNQF_AssertRefused(Sealed, Scope["seal_candidate"], "no source is captured yet")
	_LNQF_AssertRefused(Boundary, Scope["custom"], "no source is captured yet")
	Cell := Scope["capture_digit_source"].Call()
	AssertEqual(Cell, Frame["digit_source"], "the captured source is published")
	AssertEqual("native", Cell["mode"])
	_LNQF_AssertRefused("The registration frame already attempted source capture.", Scope["capture_digit_source"])
	_LNQF_AssertRefused(Boundary, Scope["custom"], "no candidate is sealed yet")
	_LNQF_AssertRefused(Native, Scope["native"].Bind(1, 1, 1, Buffer(0), 0), "no candidate is sealed yet")
}

_LNQS_SealedOrderCase(Scope, Frame) {
	global _LLM_NavEventOwnerRuntimeEpoch, _LLM_NavEventOwnerTerminalRouteUnknown
	Native := Scope["native"].Bind(1, 1, 1, Buffer(0), 0)
	Withdrawn := "The original native registration scope was withdrawn."
	_LNQF_Seal(Scope, Frame)
	_LNQF_AssertRefused("The original candidate witness cannot be issued twice.", Scope["seal_candidate"])
	_LNQF_With(&_LLM_NavEventOwnerRuntimeEpoch, _LLM_NavEventOwnerRuntimeEpoch + 1, () => (
		_LNQF_AssertRefused(Withdrawn, Native, "another lifetime"),
		_LNQF_AssertRefused("The registration scope cannot certify its final closure.", Scope["complete"])))
	AssertEqual("", Scope["custom"].Call(), "a boundary is selected")
	_LNQF_AssertRefused("The registration scope already selected its boundary or lacks source capture.", Scope["custom"])
	_LNQF_AssertRefused("The original candidate witness cannot be issued twice.", Scope["seal_candidate"])
	_LNQF_AssertRefused(Withdrawn, Native, "the controlled boundary was selected")
	_LNQF_With(&_LLM_NavEventOwnerTerminalRouteUnknown, Map(),
		() => _LNQF_AssertRefused("The registration scope cannot certify its final closure.", Scope["complete"]))
	AssertEqual("", _LNQF_Refusal(Scope["complete"]), "an acknowledged registration completes")
	_LNQF_AssertRefused("A retired historical row cannot be admitted again.", Scope["complete"])
}
Test("terminal registration scope: nothing registers before its source and candidate",
	() => _LNQF_InFrame(_LNQS_OrderCase))
Test("terminal registration scope: a sealed candidate reaches one boundary once",
	() => _LNQF_InFrame(_LNQS_SealedOrderCase))

_LNQS_WithdrawnCandidateCase(Scope, Frame) {
	Candidate := _LNQF_Seal(Scope, Frame)
	Digit := _LNQF_Loader.Bind("digit_current", Frame)
	Changed := "The original direct-digit source changed during registration."
	AssertChanged(Message) {
		AssertEqual(0, Digit(), Message)
		_LNQF_AssertRefused(Changed, Scope["guard"], Message)
	}
	AssertEqual(1, Digit(), "a sealed candidate is current")
	Frame["candidate"] := Candidate.Clone(), AssertChanged("another candidate"), Frame["candidate"] := Candidate
	Candidate["routes"][1]["code"] += 1, AssertChanged("a changed route"), Candidate["routes"][1]["code"] -= 1
	Source := Frame["digit_source"]
	Frame["digit_source"] := Source.Clone(), AssertChanged("another digit source"), Frame["digit_source"] := Source
	Source["mode"] := "NATIVE", AssertChanged("a changed digit source"), Source["mode"] := "native"
	AssertEqual(1, Digit(), "the restored candidate is current")
}
Test("terminal registration scope: a changed candidate withdraws the frame",
	() => _LNQF_InFrame(_LNQS_WithdrawnCandidateCase))





; =============================
; =============================
; ======= 4/ Retirement =======
; =============================
; =============================
_LNQS_PruneCase(Scope, Frame) {
	Candidate := _LNQF_Seal(Scope, Frame)
	Scope["custom"].Call()
	Protected := _LNQF_Loader("protected_historical", Map("frame", Frame))
	AssertEqual(2, Protected.Count)
	AssertEqual(0, Protected["recipes"].Length + Protected["models"].Count, "a controlled port has no native custody")
	for Request in ["frame_held", "protected_historical", "prune_historical"]
		_LNQF_AssertRefused("The historical frame request was not genuinely issued.",
			_LNQF_Loader.Bind(Request, Map("frame", Frame.Clone(), "keep", Map(), "models", Map())), Request)
	Observed := Buffer(512, 0)
	Observed.DefineProp("Seen", {Value: 1})
	for Row in [["The original held-query output lifetime is invalid.", Buffer(511, 0)],
			["The original held-query output lifetime is invalid.", Buffer(520, 0)],
			["The original held-query output lifetime is invalid.", 0],
			["The held-query output cannot invoke an observer.", Observed]]
		_LNQF_AssertRefused(Row[1], _LNQF_Loader.Bind("frame_held", Map("frame", Frame, "buffer", Row[2])))
	Prune := (Keep, Models) => _LNQF_Loader("prune_historical", Map("frame", Frame, "keep", Keep, "models", Models))
	Invalid := "The historical prune request is invalid or duplicated."
	_LNQF_AssertRefused(Invalid, () => Prune([], Map()))
	_LNQF_AssertRefused(Invalid, () => Prune(Map(), []))
	Critical("Off")
	_LNQF_AssertRefused(Invalid, () => Prune(Map(), Map()), "an interruptible thread")
	_LNQF_AssertRefused("The original held-query output lifetime is invalid.",
		_LNQF_Loader.Bind("frame_held", Map("frame", Frame, "buffer", Buffer(512, 0))), "an interruptible thread")
	Critical("On")
	AssertEqual(1, Prune(Map(), Map()))
	_LNQF_AssertRefused(Invalid, () => Prune(Map(), Map()), "one retirement a registration")
}
Test("terminal registration scope: a retirement is requested once by its own frame",
	() => _LNQF_InFrame(_LNQS_PruneCase))

; A frame whose closure is uncertain blocks its successor until a stop retires it.
_LNQS_RetainedCase(Scope, Frame) {
	AssertEqual(0, _LNQF_Loader("retain_frame", Frame.Clone()), "only the open frame is retained")
	AssertEqual(1, _LNQF_Loader("retain_frame", Frame))
	AssertEqual(1, _LNQF_Loader("close_scope", Scope))
	AssertEqual(0, _LNQF_Loader("retain_frame", Frame), "a closed frame is no longer open")
	_LNQF_AssertRefused("The native registration scope cannot be issued.", _LNQF_Loader.Bind("begin_frame"))
	_LNQS_Release()
	Second := _LNQF_Loader("begin_frame")
	AssertEqual(1, _LNQF_Loader("close_scope", Second), "an acknowledged stop releases the loader")
}

_LNQS_Release() {
	global _LLM_NavEventOwnerTerminalRouteRefreshing
	_LNQF_With(&_LLM_NavEventOwnerTerminalRouteRefreshing, false,
		() => AssertTrue(_LNTR_StopFixtureState(), "the stop is acknowledged"))
}
Test("terminal registration scope: an uncertain frame waits for a stop",
	() => _LNQF_InFrame(_LNQS_RetainedCase))
