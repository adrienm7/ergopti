; tests/unit/ai/nav_event_owner/terminal/test_terminal_refresh_outcomes.ahk

; ==============================================================================
; MODULE: Terminal Refresh Outcomes
; DESCRIPTION:
; What one refresh of the terminal routes reads, publishes and retires, for each
; source, registration answer and held-recipe answer of a controlled port.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Digit source =======
; ===============================
; ===============================
; Runs ``Body`` with the number row set to ``Mode`` on a layout whose symbols are
; unshifted, the one shape on which the choice applies.
_LNQO_WithRow(Mode, Body) {
	global Features, CategoryEnabled, _DigitRowProfiles, _NumberRowForegroundLayout
	Saved := [Features, CategoryEnabled, _DigitRowProfiles, _NumberRowForegroundLayout]
	Plain := Map(), Shifted := Map(), Hkl := 0x7E57040C
	for Index, Key in KS_DIGIT_ROW_KEYS
		Plain[Key[2]] := "&", Shifted[Key[2]] := Mod(Index, 10) . ""
	try {
		Features := Map("layout", Map("direct_access_digits", Mode))
		CategoryEnabled := Map("Layout", true)
		_DigitRowProfiles := _LNQF_Copy(_DigitRowProfiles, Hkl,
			Map("shifted", true, "symbols", Plain, "shift_symbols", Shifted))
		_NumberRowForegroundLayout := Hkl
		Body.Call()
	} finally Features := Saved[1], CategoryEnabled := Saved[2],
		_DigitRowProfiles := Saved[3], _NumberRowForegroundLayout := Saved[4]
}

_LNQO_DigitSourceCase() {
	global Features
	for Mode in ["native", "digits"]
		_LNQO_WithRow(Mode, Captured)
	Captured() {
		Mode := Features["layout"]["direct_access_digits"]
		Issued := _LLM_NavEventOwnerCaptureDigitSource()
		AssertEqual(3, Issued.Count)
		Cell := Issued["source"]
		AssertEqual(3, Cell.Count)
		AssertEqual(Mode, Cell["mode"])
		AssertEqual(0, Cell["factory"], "no digit binding was registered")
		AssertEqual(0, Cell["rows"].Count)
		AssertCurrent(1, 1, "an untouched source")
		Cell["mode"] := StrUpper(Mode), AssertCurrent(0, 0, "a recased mode"), Cell["mode"] := Mode
		Cell["factory"] := "0", AssertCurrent(0, 0, "a retyped factory"), Cell["factory"] := 0
		Cell["rows"][2] := Map(), AssertCurrent(0, 0, "an invented row"), Cell["rows"].Delete(2)
		Cell["rows"] := Map(), AssertCurrent(0, 0, "other rows")
		Issued := _LLM_NavEventOwnerCaptureDigitSource()
		Features["layout"]["direct_access_digits"] := Mode == "native" ? "digits" : "native"
		AssertCurrent(1, 0, "another choice")
		Features["layout"]["direct_access_digits"] := Mode
		AssertCurrent(1, 1, "the first choice again")
		for Target in [DigitRow_BindingSource, DigitRow_CaptureBinding, NumberRowEffectiveMode,
				_LLM_NavEventOwnerTerminalRegistrationPlainMap, _LLM_NavEventOwnerTerminalRegistrationRefsCurrent]
			_LNQF_WhileReplaced(Target, (*) => "digits", () => (
				AssertCurrent(0, 0, "a replaced accessor"),
				_LNQF_AssertRefused("The original direct-digit source accessor was withdrawn.", _LLM_NavEventOwnerCaptureDigitSource)))
		AssertCurrent(Pure, Policy, Message) {
			AssertEqual(Pure, Issued["current"].Call(), Mode . ": " . Message)
			AssertEqual(Policy, Issued["mode_current"].Call(), Mode . " policy: " . Message)
		}
	}
}
Test("terminal refresh: an unregistered digit row owns no binding", _LNQO_DigitSourceCase)

_LNQO_LiveSourceCase() {
	global KLE_Model, KLE_Id, KLE_KeyCodes, KLE_State, Features
	SavedFeatures := Features
	Caps := GetKeyState("CapsLock", "T") ? 1 : 0
	try {
		for Active in [0, 1] {
			Features := _LNQF_Copy(SavedFeatures, "layout",
				_LNQF_Copy(SavedFeatures["layout"], ConfigLeaf.ERGOPTI_BASE, Active == 1))
			AssertEqual(Active, _LLM_NavEventOwnerTerminalRouteSource()["active"], "the base layer decides")
		}
	} finally Features := SavedFeatures
	Source := _LLM_NavEventOwnerTerminalRouteSource()
	AssertEqual(8, Source.Count)
	for Name, Value in Map("caps", Caps, "model", KLE_Model, "layout_name", KLE_Id, "composition_state", KLE_State,
			"capture", KeylayoutEmulation_CaptureReplayRoute, "eligible", _KLE_BaseCriterion)
		AssertEqual(Value, Source[Name], Name)
	AssertTrue(Source["keys"] != KLE_KeyCodes, "the keys are a copy")
	AssertTrue(_LLM_NavEventOwnerTerminalRegistrationRefsCurrent(Source["keys"], KLE_KeyCodes))
	_LNQF_With(&KLE_Model, 0, Inactive)
	Inactive() {
		Source := _LLM_NavEventOwnerTerminalRouteSource()
		AssertEqual(2, Source.Count, "no layout, no keys")
		AssertEqual(0, Source["active"])
		AssertEqual(Caps, Source["caps"])
	}
}
Test("terminal refresh: the live source names the loaded layout", () => _LNQF_WithState(_LNQO_LiveSourceCase))





; ===============================
; ===============================
; ======= 2/ Registration =======
; ===============================
; ===============================
_LNQO_Refresh(State) {
	return LLM_NavEventOwner_RefreshTerminalRoutes(State.Port)
}

_LNQO_SourceShapeCase() {
	State := _LNTR_PortState(), Refs := _LNQY_Globals()
	Observed := _LNTR_Source(State)
	Observed.DefineProp("Seen", {Value: 1})
	for Row in [["The terminal source must be an original plain Map.", 0],
			["The terminal source must be an original plain Map.", _LNQW_DerivedMap()],
			["The terminal source cannot invoke a map observer.", Observed]] {
		State.Port["terminal_route_source"] := _LNQB_Answer.Bind(Row[2])
		_LNQF_AssertRefused(Row[1], _LNQO_Refresh.Bind(State))
	}
	AssertEqual(0, State.Calls.Length, "no refused source registers")
	AssertEqual(0, %Refs["generation"]%, "no refused source takes a generation")
	State.Port["terminal_route_source"] := _LNTR_Source.Bind(State)
	_LNQF_With(Refs["generation"], 0x7FFFFFFFFFFFFFFF,
		() => _LNQF_AssertRefused("Terminal route registration generation overflowed.", _LNQO_Refresh.Bind(State)))
	AssertEqual(0, State.Calls.Length)
	AssertTrue(_LNQO_Refresh(State), "a refused source leaves the owner free")
}
Test("terminal refresh: only a plain source registers", () => _LNQF_WithState(_LNQO_SourceShapeCase))

_LNQO_FenceCase() {
	global _LLM_NavEventOwnerTerminalRouteRefreshing, _LLM_NavEventOwnerStopping, _LLM_NavEventOwnerStopPending
	global _LLM_NavEventOwnerTerminalRouteUnknown
	State := _LNTR_PortState()
	for Ref in [&_LLM_NavEventOwnerTerminalRouteRefreshing, &_LLM_NavEventOwnerStopping, &_LLM_NavEventOwnerStopPending]
		_LNQF_With(Ref, true, () => AssertEqual(0, _LNQO_Refresh(State), "a raised fence refuses quietly"))
	_LNQF_With(&_LLM_NavEventOwnerTerminalRouteUnknown, Map(),
		() => _LNQF_AssertRefused("Uncertain terminal registration retains its original native owner.", _LNQO_Refresh.Bind(State)))
	_LNQF_WhileReplaced(_LLM_NavEventOwnerNativeEnsureLoaded, (*) => 1,
		() => _LNQF_AssertRefused("The original registration constructor was withdrawn.", _LNQO_Refresh.Bind(State)))
	AssertEqual(0, State.Calls.Length)
	AssertEqual(0, _LLM_NavEventOwnerTerminalRouteRefreshing, "a refused refresh releases its fence")
	PreviousCritical := Critical("Off")
	try {
		AssertTrue(_LNQO_Refresh(State))
		AssertEqual(0, A_IsCritical, "a refresh restores the caller's thread")
	} finally Critical(PreviousCritical)
}
Test("terminal refresh: a fence refuses before the source is read", () => _LNQF_WithState(_LNQO_FenceCase))

_LNQO_RegisteredCase(State) {
	global _LLM_NavEventOwnerTerminalRouteOwner
	Refs := _LNQY_Globals(), Call := State.Calls[1]
	AssertEqual(_LLM_NavEventOwnerTerminalRouteOwner, Call["owner"])
	AssertEqual(1, Call["generation"]), AssertEqual(2, Call["layout"]), AssertEqual(20, Call["count"])
	Coverage := LLM_NavEventOwner_TerminalRouteCoverage()
	AssertEqual(6, Coverage.Count)
	for Name, Value in Map("generation", 1, "layout_id", 2, "registered", 20, "cohort_complete", 0, "transformed_output_enabled", 0)
		AssertEqual(Value, Coverage[Name], Name)
	AssertEqual(10, Coverage["unconverted"].Length)
	Recipes := %Refs["recipes"]%
	Loop 20
		AssertEqual(A_Index, Recipes[A_Index]["route"]["recipe_id"], "an admission under its identity")
	for Status in [-1, -2, -3, -4, -5, -6, -9] {
		State.Status := Status
		_LNQF_AssertRefused("Terminal route registration failed with status " . Status, _LNQO_Refresh.Bind(State))
		AssertEqual(20, Recipes.Count, "a refusal publishes nothing")
	}
	State.Status := -11
	AssertEqual(0, _LNQO_Refresh(State), "a busy owner refuses quietly")
	AssertEqual(1, LLM_NavEventOwner_TerminalRouteCoverage()["generation"])
	State.Status := 0
	AssertEqual(1, _LNQO_Refresh(State))
	AssertEqual(10, State.Calls[State.Calls.Length]["generation"], "each attempt takes a generation")
	AssertEqual(10, LLM_NavEventOwner_TerminalRouteCoverage()["generation"])
}
Test("terminal refresh: an acknowledged registration is published whole", () => _LNQF_Registered(_LNQO_RegisteredCase))

_LNQO_UnknownAckCase(Status, State) {
	global _LLM_NavEventOwnerTerminalRouteUnknown
	State.Status := Status
	_LNQF_AssertRefused("Terminal route registration returned an unknown ACK.", _LNQO_Refresh.Bind(State))
	Unknown := _LLM_NavEventOwnerTerminalRouteUnknown
	AssertTrue(Unknown is Map, "an unknown answer retains its frame")
	AssertEqual(1, Unknown["native_attempted"])
	AssertEqual(20, Unknown["candidate"]["routes"].Length)
}
for _LNQO_Status in [1, -7, -8, -10, -12, 0.0, ""]
	Test("terminal refresh: answer <" . _LNQO_Status . "> of type " . Type(_LNQO_Status) . " retains the registration",
		_LNQF_Registered.Bind(_LNQO_UnknownAckCase.Bind(_LNQO_Status)))





; ===============================
; ===============================
; ======= 3/ Held recipes =======
; ===============================
; ===============================
; Registers twice, the second time with ``Reply`` for the held recipes, and
; checks the retirement was deferred for ``Reason``.
_LNQO_AssertDeferred(Reason, Reply, State) {
	global _LLM_NavEventOwnerReportTimes
	Refs := _LNQY_Globals()
	State.Port["list_terminal_held_recipes"] := _LNQO_Reply.Bind(Reply)
	_LLM_NavEventOwnerReportTimes := Map()
	Count := %Refs["recipes"]%.Count
	AssertEqual(1, _LNQO_Refresh(State), "a deferred retirement keeps the registration")
	_LNAF_AssertReported("Terminal route recipe retirement deferred: " . Reason, "a deferral is reported")
	AssertEqual(Count + 20, %Refs["recipes"]%.Count, "nothing retires: " . Reason)
}

; Writes ``Reply.Ids`` and answers ``Reply.Answer``.
_LNQO_Reply(Reply, Owner, Ids, Capacity) {
	AssertEqual(512, Ids.Size), AssertEqual(64, Capacity)
	for Index, Id in Reply.Ids
		NumPut("Int64", Id, Ids, (Index - 1) * 8)
	return Reply.Answer
}

_LNQO_Held(Ids, Changes*) {
	return {Ids: Ids, Answer: _LNQF_Copy(Map("status", 0, "count", Ids.Length), Changes*)}
}

_LNQO_DeferredCase(State) {
	global _LLM_NavEventOwnerReportTimes
	Observed := _LNQO_Held([])
	Observed.Answer.DefineProp("Seen", {Value: 1})
	Derived := _LNQW_DerivedMap(), Derived["status"] := 0, Derived["count"] := 0
	Malformed := "Held terminal recipe query returned a malformed ACK"
	Count := "Held terminal recipe query returned an invalid count"
	Unknown := "Held terminal recipe query returned an unknown or duplicate identity"
	SavedReports := _LLM_NavEventOwnerReportTimes
	try {
		for Row in [[Malformed, {Ids: [], Answer: 0}], [Malformed, {Ids: [], Answer: _LNQW_DerivedMap()}], [Malformed, {Ids: [], Answer: Derived}],
				["Held terminal recipe query cannot invoke a map observer", Observed],
				[Malformed, _LNQO_Held([], "status", "0")], [Malformed, {Ids: [], Answer: Map()}],
				["Held terminal recipe query refused with status 5", _LNQO_Held([], "status", 5)],
				["Held terminal recipe query refused with status -1", _LNQO_Held([], "status", -1)],
				[Count, _LNQO_Held([], "count", -1)], [Count, _LNQO_Held([], "count", 65)], [Count, _LNQO_Held([], "count", "0")],
				[Count, {Ids: [], Answer: Map("status", 0)}], [Unknown, _LNQO_Held([], "count", 1)], [Unknown, _LNQO_Held([-1])],
				[Unknown, _LNQO_Held([5, 5])], [Unknown, _LNQO_Held([1, 9999])]]
			_LNQO_AssertDeferred(Row[1], Row[2], State)
	} finally _LLM_NavEventOwnerReportTimes := SavedReports
}
Test("terminal refresh: an unusable held answer defers the retirement", () => _LNQF_Registered(_LNQO_DeferredCase))

_LNQO_HeldLimitCase(State) {
	Refs := _LNQY_Globals()
	Loop 3
		_LNQO_AssertDeferred("Held terminal recipe query refused with status 7", _LNQO_Held([], "status", 7), State)
	Ids := []
	Loop 64
		Ids.Push(A_Index)
	State.Port["list_terminal_held_recipes"] := _LNQO_Reply.Bind(_LNQO_Held(Ids))
	AssertEqual(1, _LNQO_Refresh(State))
	Recipes := %Refs["recipes"]%
	AssertEqual(84, Recipes.Count, "sixty-four held recipes and the current twenty stay")
	for Id, Kept in Map(1, 1, 64, 1, 65, 0, 80, 0, 81, 1, 100, 1)
		AssertEqual(Kept, Recipes.Has(Id), "recipe " . Id)
	State.Port["list_terminal_held_recipes"] := _LNQO_Reply.Bind(_LNQO_Held([81]))
	AssertEqual(1, _LNQO_Refresh(State))
	AssertEqual(21, Recipes.Count, "a released recipe retires")
	AssertTrue(Recipes.Has(81))
	; A port that registers but cannot list what is held retires nothing.
	State.Port.Delete("list_terminal_held_recipes")
	AssertEqual(1, _LNQO_Refresh(State))
	AssertEqual(41, Recipes.Count, "no held list, no retirement")
}
Test("terminal refresh: the held list retires all but sixty-four recipes", () => _LNQF_Registered(_LNQO_HeldLimitCase))

_LNQO_ModelCase(State) {
	Refs := _LNQY_Globals(), Models := %Refs["models"]%
	Keys := [_LNQO_OnlyKey(Models)]
	for Base in ["b", "c"] {
		_LNTR_LoadFixture(Base)
		State.HeldIds := Base == "b" ? [17] : [17, 21]
		AssertEqual(1, _LNQO_Refresh(State))
		Keys.Push(ObjPtr(_LNTR_Source(State)["model"]))
	}
	AssertEqual(2, Models.Count, "a natural recipe holds no model")
	for Index, Kept in [1, 0, 1]
		AssertEqual(Kept, Models.Has(Keys[Index]), "model " . Index)
	State.HeldIds := [], State.Caps := 1
	AssertEqual(1, _LNQO_Refresh(State))
	AssertEqual(1, Models.Count, "the source model stays without any of its recipes")
	AssertTrue(Models.Has(Keys[3]))
	State.Port["terminal_route_source"] := _LNQB_Answer.Bind(Map("active", 0, "caps", 0))
	AssertEqual(1, _LNQO_Refresh(State))
	AssertEqual(0, Models.Count, "a source without a model keeps none")
}

_LNQO_OnlyKey(Owned) {
	for Key in Owned
		return Key
}
Test("terminal refresh: a model lives as long as a recipe that uses it", () => _LNQF_Registered(_LNQO_ModelCase))

_LNQO_PruneFrameCase() {
	_LNQF_AssertRefused("Held-query pruning requires its already issued Frame.",
		_LLM_NavEventOwnerTerminalRoutePrune.Bind(Map(), Map(), 0))
}
Test("terminal refresh: a retirement needs an issued frame", _LNQO_PruneFrameCase)
