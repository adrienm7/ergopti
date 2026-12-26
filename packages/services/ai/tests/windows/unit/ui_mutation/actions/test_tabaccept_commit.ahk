; tests/unit/ai/ui_mutation/test_tabaccept_commit.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: navigation modifier commits
; DESCRIPTION:
; Admission of a navigation or validation modifier edit, the wiring of its
; transaction port, and the slot helpers a bound navigation plan calls. Holds the
; fixture the other tabaccept files share: function hooks that are removed, and
; navigation globals that are put back, after every body.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Shared fixture =======
; =================================
; =================================

; What loading ai/ui/menu/tab_accept.ahk left behind, read before any test runs.
global _TACC_Boot := {
	Bound: _LLM_Menu_NavHotkeysBound, SlotPlans: _LLM_Menu_NavSlotPlans,
	ActiveSlot: _LLM_Menu_NavActiveSlot, LastRefusal: _LLM_Menu_NavLastRefusal
}
global _TACC_Hooked := []

; Replaces what a call of Target runs until the current body ends.
_TACC_Hook(Target, Callback) {
	global _TACC_Hooked
	if Target.HasOwnProp("Call")
		throw Error("The hook requires an unmodified function: " . Target.Name)
	Target.DefineProp("Call", { Call: (Self, Args*) => Callback(Args*) })
	_TACC_Hooked.Push(Target)
}

; Records each call of Target in Calls and answers Result.
_TACC_Spy(Target, Calls, Result) {
	_TACC_Hook(Target, Observe)
	Observe(Args*) {
		Calls.Push(Args)
		return Result
	}
}

; Runs Body, then removes its hooks and puts every navigation global back.
_TACC_With(Body) {
	global _TACC_Hooked, Features, _LLM_Menu, LayerEnabled
	global _LLM_Menu_NavHotkeysBound, _LLM_Menu_NavSlotPlans
	global _LLM_Menu_NavActiveSlot, _LLM_Menu_NavLastRefusal
	global LLM_NAV_CYCLE_ROUTES, LLM_NAV_CYCLE_KEYS, LLM_NAV_SHIFT_TAB_STEPS
	Saved := [Features, _LLM_Menu, LayerEnabled, _LLM_Menu_NavHotkeysBound,
		_LLM_Menu_NavSlotPlans, _LLM_Menu_NavActiveSlot, _LLM_Menu_NavLastRefusal,
		LLM_NAV_CYCLE_ROUTES, LLM_NAV_CYCLE_KEYS, LLM_NAV_SHIFT_TAB_STEPS]
	PreviousCritical := A_IsCritical
	try {
		_LLM_Menu_NavHotkeysBound := []
		_LLM_Menu_NavSlotPlans := Map(1, [], 2, [])
		_LLM_Menu_NavActiveSlot := 0
		_LLM_Menu_NavLastRefusal := 0
		Body()
	} finally {
		while _TACC_Hooked.Length
			_TACC_Hooked.Pop().DeleteProp("Call")
		Features := Saved[1]
		_LLM_Menu := Saved[2]
		LayerEnabled := Saved[3]
		_LLM_Menu_NavHotkeysBound := Saved[4]
		_LLM_Menu_NavSlotPlans := Saved[5]
		_LLM_Menu_NavActiveSlot := Saved[6]
		_LLM_Menu_NavLastRefusal := Saved[7]
		LLM_NAV_CYCLE_ROUTES := Saved[8]
		LLM_NAV_CYCLE_KEYS := Saved[9]
		LLM_NAV_SHIFT_TAB_STEPS := Saved[10]
		Critical(PreviousCritical)
	}
}

; The exact arguments of one recorded call: objects by identity, text by case.
_TACC_AssertArgs(Expected, Actual, Label) {
	AssertEqual(Expected.Length, Actual.Length, Label . ": argument count")
	for Index, Value in Expected
		AssertEqual(Value, Actual[Index], Label . ": argument " . Index)
}

; The error Body throws: a Class with exactly Message and Extra, which names Origin
; as the function that refused.
_TACC_AssertError(Class, Message, Extra, Origin, Body) {
	Caught := 0
	try Body()
	catch as Err
		Caught := Err
	AssertTrue(IsObject(Caught), "an error was expected: " . Message)
	AssertEqual(Class.Prototype.__Class, Type(Caught), "the error class (" . Caught.Message . ")")
	AssertEqual(Message, Caught.Message, "the error message")
	AssertEqual(Extra, Caught.Extra, "the error detail")
	AssertEqual(Origin, Caught.What, "the function the error names")
	return Caught
}





; =====================================
; =====================================
; ======= 2/ Modifier admission =======
; =====================================
; =====================================

_TACC_UnknownSettingIsIgnored() {
	Reached := []
	Record(Args*) {
		Reached.Push(Args)
		return true
	}
	for Key in ["enabled", "", "NAV_MODIFIERS", "Val_Modifiers", 0]
		for Raw in ["ctrl", "crtl"]
			AssertEqual(false, LLM_Menu_CommitNavModifier(Key, Raw, Record, Record, Record),
				"'" . Key . "' is not a navigation modifier setting")
	AssertEqual(0, Reached.Length, "another setting reaches neither the commit nor the refusal")
}
Test("AI tab accept: a setting that is not a navigation modifier is ignored (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_UnknownSettingIsIgnored))

_TACC_AcceptedTextReachesTheCommit() {
	Commits := []
	Refusals := []
	Commit(Args*) {
		Commits.Push(Args)
		return "committed"
	}
	Reject(Args*) {
		Refusals.Push(Args)
		return "refused"
	}
	Apply := (*) => true
	for Row in [
			["nav_modifiers", "val_modifiers", "the LLM navigation-modifier setting"],
			["val_modifiers", "nav_modifiers", "the LLM validation-modifier setting"]] {
		AssertEqual("committed", LLM_Menu_CommitNavModifier(Row[1], "  ctrl+alt ", Commit, Apply, Reject),
			Row[1] . ": the commit's own result is returned")
		Call := Commits.Pop()
		AssertEqual(3, Call.Length)
		AssertEqual(Row[3], Call[1], Row[1] . ": the context names the setting")
		AssertEqual(Apply, Call[3], Row[1] . ": the given application is used")
		Candidate := Map(Row[1], "shift", Row[2], "win")
		AssertEqual(true, Call[2].Call(Candidate), "the mutation accepts a candidate that has the setting")
		AssertEqual("ctrl+alt", Candidate[Row[1]], "the text is stored trimmed")
		AssertEqual("win", Candidate[Row[2]], "the other modifier setting is left alone")
		Missing := Map(Row[2], "win")
		AssertEqual(false, Call[2].Call(Missing), "a candidate without the setting is refused")
		AssertEqual(1, Missing.Count, "a refused candidate gains no setting")
	}
	LLM_Menu_CommitNavModifier("nav_modifiers", "", Commit, 0, Reject)
	AssertEqual(_LLM_Menu_ApplyNavCommitted, Commits.Pop()[3], "the standard application is the default")
	AssertEqual(0, Refusals.Length, "accepted text, empty included, is never refused")
}
Test("AI tab accept: accepted modifier text reaches the commit once, trimmed (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_AcceptedTextReachesTheCommit))

_TACC_RefusedTextReachesTheRefusal() {
	Commits := []
	Refusals := []
	Reports := []
	Commit := (Args*) => Commits.Push(Args)
	Reject(Args*) {
		Refusals.Push(Args)
		return "refused"
	}
	_TACC_Spy(ConfigReportPersistenceFailure, Reports, "reported")
	Composite := ["ctrl"]
	for Raw in ["crtl", "+", Composite, 5] {
		AssertEqual("refused", LLM_Menu_CommitNavModifier("nav_modifiers", Raw, Commit, 0, Reject),
			"the refusal's own result is returned")
		_TACC_AssertArgs(["the LLM navigation-modifier setting", Raw], Refusals.Pop(), "refusal")
	}
	AssertEqual(0, Reports.Length, "a caller's refusal replaces the standard report")
	AssertEqual("reported", LLM_Menu_CommitNavModifier("val_modifiers", "crtl", Commit))
	AssertEqual(1, Reports.Length, "without a refusal, the standard report runs once")
	_TACC_AssertArgs(["the LLM validation-modifier setting", 0, "the modifier syntax is invalid"],
		Reports[1], "report")
	AssertEqual(0, Commits.Length, "refused text never reaches the commit")
}
Test("AI tab accept: refused modifier text is reported and never committed (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_RefusedTextReachesTheRefusal))

; Without a commit function the edit goes through the menu transaction, each
; entry of the port at its own argument.
_TACC_PortReachesTheTransaction() {
	Calls := []
	_TACC_Spy(LLM_Menu_CommitMutation, Calls, "transaction")
	Port := Map("apply", {}, "writer", {}, "notify", {}, "acquire", {}, "settle", {}, "collect", {})
	AssertEqual("transaction", LLM_Menu_CommitNavModifier("nav_modifiers", " alt ", 0, 0, 0, Port),
		"the transaction's own result is returned")
	Call := Calls.Pop()
	AssertEqual(10, Call.Length)
	AssertEqual("the LLM navigation-modifier setting", Call[1])
	Candidate := Map("nav_modifiers", "")
	Call[2].Call(Candidate)
	AssertEqual("alt", Candidate["nav_modifiers"], "the transaction receives the edit")
	for Index, Name in ["apply", "writer", "notify", "acquire", "settle", "collect"]
		AssertEqual(Port[Name], Call[Index + 2], Name . " has its own place")

	for NoPort in [0, "port"] {
		AssertEqual("transaction", LLM_Menu_CommitNavModifier("val_modifiers", "alt", 0, 0, 0, NoPort))
		Call := Calls.Pop()
		Loop 5
			AssertEqual(0, Call[A_Index + 3], "an absent port entry leaves the production default")
	}
	Applied := []
	_TACC_Spy(_LLM_Menu_ApplyNavCommitted, Applied, "applied")
	Menu := Map()
	AssertEqual("applied", Call[3].Call(Menu), "the default application is the navigation one")
	_TACC_AssertArgs([Menu], Applied[1], "application")
}
Test("AI tab accept: a transaction port entry reaches its own argument (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_PortReachesTheTransaction))

_TACC_PortReachesPreparationAndPublication() {
	Calls := []
	Prepared := []
	Published := []
	_TACC_Spy(LLM_Menu_CommitMutation, Calls, true)
	_TACC_Spy(_LLM_Menu_PrepareNavBindingCandidate, Prepared, "prepared")
	_TACC_Spy(_LLM_Menu_PublishPreparedNavCandidate, Published, "published")
	Port := Map("hotkey", {}, "hotif", {}, "log", {}, "reset", {}, "key_resolver", {}, "native_owner", {})
	Menu := Map()
	_LLM_Menu_CommitNavMutation("context", (*) => true, Port)
	AssertEqual("prepared", Calls[1][9].Call(Menu))
	_TACC_AssertArgs([Menu, Port["hotkey"], Port["hotif"], Port["log"], Port["reset"],
		Port["key_resolver"], Port["native_owner"]], Prepared[1], "preparation")
	_LLM_Menu_CommitNavMutation("context", (*) => true)
	Calls[2][9].Call(Menu)
	_TACC_AssertArgs([Menu, 0, 0, 0, 0, 0, 0], Prepared[2], "preparation without a port")
	CandidateFeatures := Map()
	Owner := Map()
	AssertEqual("published", Calls[1][10].Call(CandidateFeatures, Menu, Owner))
	_TACC_AssertArgs([CandidateFeatures, Menu, Owner], Published[1], "publication")
}
Test("AI tab accept: the native seams reach the preparation and the publication (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_PortReachesPreparationAndPublication))

_TACC_CandidatePreparationForwards() {
	Calls := []
	_TACC_Spy(_LLM_Menu_PrepareNavHotkeys, Calls, "owner")
	Args := [Map(), {}, {}, {}, {}, {}, {}]
	AssertEqual("owner", _LLM_Menu_PrepareNavBindingCandidate(Args*))
	_TACC_AssertArgs(Args, Calls[1], "forwarded")
	_LLM_Menu_PrepareNavBindingCandidate(Args[1])
	_TACC_AssertArgs([Args[1], 0, 0, 0, 0, 0, 0], Calls[2], "defaults")
}
Test("AI tab accept: the candidate preparation forwards every seam in order (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_CandidatePreparationForwards))





; =================================
; =================================
; ======= 3/ Slot callbacks =======
; =================================
; =================================

; Shows Count slots with Active marked and records each move of the marker.
_TACC_Tooltip(Count, Active, Moves) {
	Slots := []
	Loop Count
		Slots.Push("slot" . A_Index)
	_TACC_Hook(LLM_Tooltip_GetSlots, (*) => Slots)
	_TACC_Hook(LLM_Tooltip_GetActiveIdx, (*) => Active)
	_TACC_Hook(LLM_Tooltip_SetActiveIdx, (Index) => Moves.Push(Index))
}

_TACC_CycleRow(Count, Active, Delta, Expected) {
	Body() {
		Moves := []
		_TACC_Tooltip(Count, Active, Moves)
		_LLM_Nav_Cycle(Delta)
		Label := Count . " slots, " . Delta . " from " . Active
		AssertEqual(Expected ? 1 : 0, Moves.Length, Label . ": moves")
		if Expected
			AssertEqual(Expected, Moves[1], Label . ": target")
	}
	_TACC_With(Body)
}

_TACC_CycleCallback() {
	for Row in [[0, 1, 1, 0], [1, 1, 1, 0], [1, 1, -1, 0], [2, 1, 1, 2], [2, 1, -1, 2],
			[3, 2, 1, 3], [3, 2, -1, 1], [3, 3, 1, 1], [3, 1, -1, 3]]
		_TACC_CycleRow(Row*)
}
Test("AI tab accept: the cycle callback moves the marker only between several slots (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_CycleCallback))

_TACC_JumpCallback() {
	Moves := []
	_TACC_Tooltip(3, 1, Moves)
	for Index in [4, 10]
		_LLM_Menu_MakeNavJump(Index).Call("hotkey name")
	AssertEqual(0, Moves.Length, "a digit beyond the shown slots moves nothing")
	for Index in [1, 2, 3] {
		_LLM_Menu_MakeNavJump(Index).Call("hotkey name")
		AssertEqual(Index, Moves.Length, "digit " . Index . " moves once")
		AssertEqual(Index, Moves[Index], "digit " . Index . " marks its slot, the last one included")
	}
}
Test("AI tab accept: a digit marks its slot up to the last one shown (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_JumpCallback))

_TACC_NativeWrappers() {
	Keys := []
	Criteria := []
	Callback := (*) => 0
	_TACC_Spy(Hotkey, Keys, 0)
	_TACC_Spy(HotIf, Criteria, 0)
	_LLM_Menu_NavNativeHotkey("^1", Callback, "On")
	_LLM_Menu_NavNativeHotIf(Callback)
	_LLM_Menu_NavNativeHotIf()
	AssertEqual(1, Keys.Length)
	_TACC_AssertArgs(["^1", Callback, "On"], Keys[1], "Hotkey")
	AssertEqual(2, Criteria.Length)
	_TACC_AssertArgs([Callback], Criteria[1], "HotIf")
	_TACC_AssertArgs([], Criteria[2], "HotIf reset")
}
Test("AI tab accept: the native seams call Hotkey and HotIf with the same arguments (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_NativeWrappers))
