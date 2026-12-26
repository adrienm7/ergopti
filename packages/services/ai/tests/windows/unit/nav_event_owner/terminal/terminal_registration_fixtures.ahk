; tests/unit/ai/nav_event_owner/terminal/terminal_registration_fixtures.ahk

; ==============================================================================
; MODULE: Terminal Registration — Fixtures
; DESCRIPTION:
; Fake native exports, exact refusals and the smallest registered routes the
; terminal registration cases share. No DLL is loaded and no hook is installed.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Exact refusals =======
; =================================
; =================================
; The message a call refuses with, or "" when it answers.
_LNQF_Refusal(Fn) {
	try Fn.Call()
	catch as Err
		return Err.Message
	return ""
}

_LNQF_AssertRefused(Expected, Fn, Message := "the call must refuse") {
	AssertEqual(Expected, _LNQF_Refusal(Fn), Message)
}

; Withdraws a function for the time of a case, as a foreign facade would.
_LNQF_WhileReplaced(Target, Replacement, Body) {
	Object.Prototype.DefineProp.Call(Target, "Call", {Call: Replacement})
	try Body.Call()
	finally Object.Prototype.DeleteProp.Call(Target, "Call")
}

_LNQF_Copy(Source, Changes*) {
	Copy := Source.Clone()
	Loop Changes.Length // 2
		Copy[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
	return Copy
}

_LNQF_Without(Source, Name) {
	Copy := Source.Clone()
	Copy.Delete(Name)
	return Copy
}





; ======================================
; ======================================
; ======= 2/ Fake native exports =======
; ======================================
; ======================================
; Answers every export lookup with a callback of ``Handlers`` while ``Body``
; runs: a Map of export name to [parameter count, function]. The two lookups are
; replaced, so a DLL another case has loaded is neither called nor withdrawn.
; ``Body`` receives the list of the names it asked for.
_LNQF_WithExports(Handlers, Body) {
	Pointers := Map(), Asked := []
	for Name, Handler in Handlers
		Pointers[Name] := CallbackCreate(Handler[2], "F", Handler[1])
	Lookup(Owner, Name) {
		Asked.Push(Name)
		if !Pointers.Has(Name)
			throw Error("no fake export " . Name)
		return Pointers[Name]
	}
	try {
		_LNQF_WhileReplaced(_LLM_NavEventOwnerNativeExport, Lookup,
			() => _LNQF_WhileReplaced(_LLM_NavEventOwnerNativeTypingExport, Lookup, () => Body.Call(Asked)))
	} finally {
		for , Pointer in Pointers
			CallbackFree(Pointer)
	}
}

; One export that records its arguments and answers ``State.Status``.
_LNQF_WithExport(Name, Count, State, Body) {
	State.Calls := []
	Answer(Args*) {
		State.Calls.Push(Args)
		if State.HasOwnProp("Write")
			State.Write.Call(Args)
		return State.Status
	}
	_LNQF_WithExports(Map(Name, [Count, Answer]), Body)
}





; =================================
; =================================
; ======= 3/ Route fixtures =======
; =================================
; =================================
; A canonical character route, every other field neutral.
_LNQF_Route(Changes*) {
	return _LNQF_Copy(_LLM_NavEventOwnerTerminalRouteDescriptor(17, 5, 2, 0x10, 1), Changes*)
}

; Runs ``CaseFn(State)`` over the replay layout with a controlled registration port.
_LNQF_Registered(CaseFn) {
	_LNQF_WithState(Body)
	Body() {
		State := _LNTR_PortState()
		AssertTrue(LLM_NavEventOwner_RefreshTerminalRoutes(State.Port), "setup: the routes register")
		CaseFn.Call(State)
	}
}





; ================================
; ================================
; ======= 4/ Issued scopes =======
; ================================
; ================================
_LNQF_Loader(Request, Payload := 0) {
	return _LLM_NavEventOwnerNativeEnsureLoaded(Request, Payload)
}

; Releases a frame the loader still retains, through the stop production uses. A
; library an earlier case loaded stays resident, and only its own stop does it.
_LNQF_ReleaseLoader() {
	global _LLM_NavEventOwnerTerminalRouteRefreshing
	PreviousCritical := Critical("On")
	try {
		_LLM_NavEventOwnerTerminalRouteRefreshing := true
		try {
			_LNQF_Loader("close_scope", _LNQF_Loader("begin_frame"))
			return
		} catch as Err
			Retained := Err
		_LLM_NavEventOwnerTerminalRouteRefreshing := false
		if !_LNTR_StopFixtureState()
			throw Retained
	} finally {
		_LLM_NavEventOwnerTerminalRouteRefreshing := false
		Critical(PreviousCritical)
	}
}

; The replay layout over a loader that is free before the case and after it.
_LNQF_WithState(Body) {
	_LNTR_WithState(Run)
	Run() {
		_LNQF_ReleaseLoader()
		try Body.Call()
		finally if !IsObject(_LLM_NavEventOwnerTerminalRouteUnknown)
			_LNQF_ReleaseLoader()
	}
}

; Opens the registration scope the loader issues, runs ``Body(Scope, Frame)`` and
; closes it, whatever the case withdrew.
_LNQF_InFrame(Body) {
	_LNQF_WithState(Run)
	Run() {
		global _LLM_NavEventOwnerTerminalRouteRefreshing
		PreviousCritical := Critical("On"), Scope := 0
		_LLM_NavEventOwnerTerminalRouteRefreshing := true
		try {
			Scope := _LNQF_Loader("begin_frame")
			Body.Call(Scope, Scope["frame"])
		} finally {
			try _LNQF_Loader("close_scope", Scope)
			finally {
				_LLM_NavEventOwnerTerminalRouteRefreshing := false
				Critical(PreviousCritical)
			}
		}
	}
}

; Builds and seals the candidate of an open frame, as a refresh does before it
; reaches a registration boundary. ``Source`` defaults to an inactive layout.
_LNQF_Seal(Scope, Frame, Source := Map("active", 0, "caps", 0)) {
	global _LLM_NavEventOwnerTerminalRouteGeneration
	Scope["capture_digit_source"].Call()
	_LLM_NavEventOwnerTerminalRouteGeneration += 1
	Frame["generation"] := _LLM_NavEventOwnerTerminalRouteGeneration
	Candidate := _LLM_NavEventOwnerTerminalRouteBuild(Source, Frame["generation"], Frame, Scope["guard"])
	Frame["candidate"] := Candidate
	Scope["seal_candidate"].Call()
	_LLM_NavEventOwnerTerminalRegistrationAdvance(Frame, Candidate, Source)
	_LLM_NavEventOwnerTerminalRegistrationRetain(Frame)
	return Candidate
}

; Runs ``Body`` with a global variable holding ``Value``, given by reference.
_LNQF_With(Ref, Value, Body) {
	Saved := %Ref%
	%Ref% := Value
	try Body.Call()
	finally %Ref% := Saved
}





; ===============================
; ===============================
; ======= 5/ Shared parts =======
; ===============================
; ===============================
; A digit cell whose ten rows name their digit.
_LNQB_DigitCell(Changes*) {
	Rows := Map()
	Loop 10
		Rows[A_Index + 1] := Map("digit", Mod(A_Index, 10) . "")
	return _LNQF_Copy(Map("mode", "digits", "factory", _LNQB_Answer.Bind(0), "rows", Rows), Changes*)
}

; The live replay layout as a source, with ``Changes``.
_LNQB_Source(Changes*) {
	return _LNQF_Copy(_LNTR_Source({Caps: 0}), Changes*)
}

_LNQB_Answer(Value, *) {
	return Value
}

; A Map that answers through a prototype of its own.
class _LNQW_DerivedMap extends Map {
}

_LNQS_Release() {
	global _LLM_NavEventOwnerTerminalRouteRefreshing
	_LNQF_With(&_LLM_NavEventOwnerTerminalRouteRefreshing, false,
		() => AssertTrue(_LNTR_StopFixtureState(), "the stop is acknowledged"))
}

; The public state of a registration, by the name the tables use.
_LNQY_Globals() {
	global _LLM_NavEventOwnerTerminalRouteOwner, _LLM_NavEventOwnerTerminalRouteGeneration
	global _LLM_NavEventOwnerTerminalRouteRecipes, _LLM_NavEventOwnerTerminalRouteModels
	global _LLM_NavEventOwnerTerminalRouteCoverage, _LLM_NavEventOwnerTerminalRouteNextRecipe
	global _LLM_NavEventOwnerTerminalRouteNextLayout
	return Map("owner", &_LLM_NavEventOwnerTerminalRouteOwner, "generation", &_LLM_NavEventOwnerTerminalRouteGeneration,
		"recipes", &_LLM_NavEventOwnerTerminalRouteRecipes, "models", &_LLM_NavEventOwnerTerminalRouteModels,
		"coverage", &_LLM_NavEventOwnerTerminalRouteCoverage, "next_recipe", &_LLM_NavEventOwnerTerminalRouteNextRecipe,
		"next_layout", &_LLM_NavEventOwnerTerminalRouteNextLayout)
}
