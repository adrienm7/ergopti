; tests/unit/ai/navigation/test_accept_refusal_gates.ahk

; ==============================================================================
; MODULE: Acceptance Refusal Gates
; DESCRIPTION:
; A prediction is inserted only by the user's own bare Tab, a released chord or
; an admitted external request, in the control it was shown for. These cases
; check the physical snapshot, each gate at its bounds with the name it gives
; its refusal, and which refusals the user is told about.
; ==============================================================================

#Requires AutoHotkey v2.0

global LARG_FOCUS := "the focus is not the control the prediction was rendered for"
global LARG_HELD := "a modifier is physically held"
global LARG_INCOMPLETE := "the input snapshot is incomplete"
global LARG_MISSING := "the input snapshot is missing"

; A verified bare Tab in the control the prediction was shown for.
_LARG_Input(Changes*) {
	Snapshot := Map("known", true, "tab_down", true, "ctrl_down", false, "alt_down", false,
		"shift_down", false, "win_down", false, "current_hwnd", 101, "current_control", 102)
	loop Changes.Length // 2 {
		if Changes[A_Index * 2] == "missing"
			Snapshot.Delete(Changes[A_Index * 2 - 1])
		else
			Snapshot[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
	}
	return Snapshot
}

_LARG_Source(Hwnd := 101, Control := 102) {
	return Map("hwnd", Hwnd, "control", Control)
}





; ========================================
; ========================================
; ======= 1/ The physical snapshot =======
; ========================================
; ========================================

_LARG_SnapshotReadsPhysicalKeys() {
	_LBF_Run(_Body)
	_Body(State) {
		_LBF_Stub(State, "GetKeyState", "WinGetID", "WIGetFocusedControlToken")
		Held := {Name: ""}
		State.Answers["GetKeyState"] := (Name, Mode := "") => Mode == "P" && Name == Held.Name
		State.Answers["WinGetID"] := (Title := "") => Title == "A" ? 101 : 0
		State.Answers["WIGetFocusedControlToken"] := 102
		for Name, Field in Map("", "", "Tab", "tab_down", "Ctrl", "ctrl_down", "Alt", "alt_down",
			"Shift", "shift_down", "LWin", "win_down", "RWin", "win_down") {
			Held.Name := Name
			Snapshot := _LLM_Accept_ReadInputSnapshot()
			AssertEqual(8, Snapshot.Count)
			AssertEqual(1, Snapshot["known"], Name . ": the focus was read")
			AssertEqual(101, Snapshot["current_hwnd"]), AssertEqual(102, Snapshot["current_control"])
			for Key in ["tab_down", "ctrl_down", "alt_down", "shift_down", "win_down"]
				AssertEqual(Key == Field ? 1 : 0, Snapshot[Key], "with <" . Name . "> physically held, " . Key)
		}
	}
}
Test("LLM accept snapshot: each key is read where the user presses it", _LARG_SnapshotReadsPhysicalKeys)

_LARG_SnapshotFocusTable() {
	_LBF_Run(_Body)
	_Body(State) {
		_LBF_Stub(State, "GetKeyState", "WinGetID", "WIGetFocusedControlToken")
		State.Answers["GetKeyState"] := false
		for Row in [[1, 1, 1], [0, 102, 0], [101, 0, 0], ["", 102, 0], [101, "", 0], [-1, 102, 0], [101, -1, 0]] {
			State.Answers["WinGetID"] := Row[1], State.Answers["WIGetFocusedControlToken"] := Row[2]
			AssertEqual(Row[3], _LLM_Accept_ReadInputSnapshot()["known"], "window <" . Row[1] . ">, control <" . Row[2] . ">")
		}
		State.Answers["GetKeyState"] := (*) => _LBF_Throw("keyboard unreadable")
		for Key, Value in _LLM_Accept_ReadInputSnapshot()
			AssertEqual(0, Value, "an unreadable keyboard states nothing: " . Key)
		State.Answers["GetKeyState"] := true, State.Answers["WinGetID"] := (*) => _LBF_Throw("no window")
		AssertEqual(0, _LLM_Accept_ReadInputSnapshot()["known"], "a focus that cannot be read is unknown")
	}
}
Test("LLM accept snapshot: a focus is known only with a window and a control", _LARG_SnapshotFocusTable)





; ==================================
; ==================================
; ======= 2/ Small decisions =======
; ==================================
; ==================================

_LARG_DeclaredModifiers() {
	for Row in [[[], false], [["Ctrl"], true], [["Ctrl", "Alt"], true], ["", false], ["Blind", true], [0, true], [Map(), true]]
		AssertEqual(Row[2], _LLM_Accept_HasDeclaredModifiers(Row[1]) ? true : false, "case " . A_Index)
}
Test("LLM accept gates: an unknown modifier declaration is a declaration", _LARG_DeclaredModifiers)

_LARG_Provenance() {
	Tap(Id) => Map("kind", "tap_hold_tap", "key_id", Id)
	for Row in [[true, "", true], [false, "", false], [2, "", false], ["1", "", false], [Tap("alt_gr"), "alt_gr", true],
		[Tap(""), "", false], [Tap(7), "", false], [Map("kind", "tap_hold_tap"), "", false],
		[Map("kind", "gesture", "key_id", "alt_gr"), "", false], [Map("key_id", "alt_gr"), "", false]] {
		AssertEqual(Row[2], _LLM_Accept_TapHoldTapKey(Row[1]), "the tapped key, case " . A_Index)
		AssertEqual(Row[3], _LLM_Accept_IsUserTabProvenance(Row[1]) ? true : false, "a key the user pressed, case " . A_Index)
	}
}
Test("LLM accept gates: only the physical Tab and a named tap come from the user", _LARG_Provenance)

_LARG_ModifierTable() {
	AssertEqual(0, _LLM_Accept_AnyModifierDown(_LARG_Input()))
	for Key in ["ctrl_down", "alt_down", "shift_down", "win_down"]
		AssertEqual(1, _LLM_Accept_AnyModifierDown(_LARG_Input(Key, true)), Key)
}
Test("LLM accept gates: any one modifier is held", _LARG_ModifierTable)

_LARG_FocusTable() {
	Matches(Input, Source) => _LLM_Accept_FocusMatchesSource(Input, Source) ? true : false
	AssertTrue(Matches(_LARG_Input(), _LARG_Source()), "the control it was shown for")
	AssertTrue(Matches(_LARG_Input("current_hwnd", 1, "current_control", 1), _LARG_Source(1, 1)), "the smallest handles")
	AssertFalse(Matches(0, _LARG_Source())), AssertFalse(Matches(_LARG_Input(), 0))
	AssertFalse(Matches(_LARG_Input("known", false), _LARG_Source()), "an unverified focus")
	AssertFalse(Matches(_LARG_Input("known", "missing"), _LARG_Source()), "a focus never verified")
	AssertFalse(Matches(_LARG_Input("current_hwnd", 100), _LARG_Source()), "another window")
	AssertFalse(Matches(_LARG_Input("current_control", 103), _LARG_Source()), "another control")
	for Value in [0, -1, "101"] {
		AssertFalse(Matches(_LARG_Input("current_hwnd", Value), _LARG_Source(Value)), "no window: <" . Value . ">")
		AssertFalse(Matches(_LARG_Input("current_control", Value), _LARG_Source(, Value)), "no control: <" . Value . ">")
	}
	AssertFalse(Matches(_LARG_Input("current_hwnd", 101), _LARG_Source("101")), "a window named as text")
	AssertFalse(Matches(_LARG_Input("current_control", 102), _LARG_Source(, "102")), "a control named as text")
	AssertFalse(Matches(_LARG_Input("current_hwnd", 1), Map("control", 102)), "a prediction without a window")
	AssertFalse(Matches(_LARG_Input("current_control", 1), Map("hwnd", 101)), "or without a control")
	AssertFalse(Matches(_LARG_Input("current_hwnd", "missing"), _LARG_Source(1)), "a focus without a window")
	AssertFalse(Matches(_LARG_Input("current_control", "missing"), _LARG_Source(, 1)), "or without a control")
}
Test("LLM accept gates: the focus matches one known window and control", _LARG_FocusTable)





; ==================================
; ==================================
; ======= 3/ The Tab's gates =======
; ==================================
; ==================================

_LARG_TabGateTable() {
	global LARG_FOCUS, LARG_HELD, LARG_INCOMPLETE, LARG_MISSING
	_LBF_Run(_Body)
	_Body(State) {
		global _TapHoldTapInDispatch
		Check(Expected, Label, Provenance := true, Modifiers := [], Input := unset, Source := unset) {
			Snapshot := IsSet(Input) ? Input : _LARG_Input()
			Shown := IsSet(Source) ? Source : _LARG_Source()
			Bare := Expected == LARG_FOCUS ? "" : Expected
			AssertEqual(Bare, _LLM_Accept_BareTabRefusal(Provenance, Modifiers, Snapshot), Label . ": the key's gate")
			AssertEqual(Bare == "", _LLM_Accept_IsBareUserTabEvent(Provenance, Modifiers, Snapshot) ? true : false, Label . ": is it the bare Tab")
			AssertEqual(Expected, _LLM_Accept_RefusalGate(Provenance, Modifiers, Snapshot, Shown), Label . ": the named gate")
			AssertEqual(Expected == "", _LLM_Accept_IsAllowed(Provenance, Modifiers, Snapshot, Shown) ? true : false, Label . ": the decision")
		}
		Tap := Map("kind", "tap_hold_tap", "key_id", "alt_gr")
		Check("", "the bare Tab")
		Check("the Tab is neither the physical Tab nor a tap-hold's tap", "a gesture's Tab", false)
		Check("the Tab is neither the physical Tab nor a tap-hold's tap", "a number is no event", 2)
		Check("the Tab declares modifiers", "a remapped chord", true, ["Ctrl"])
		Check(LARG_MISSING, "no snapshot", true, [], 0)
		for Key in ["known", "tab_down", "ctrl_down", "alt_down", "shift_down", "win_down", "current_hwnd", "current_control"]
			Check(LARG_INCOMPLETE, "without " . Key, true, [], _LARG_Input(Key, "missing"))
		for Key in ["known", "tab_down", "ctrl_down", "alt_down", "shift_down", "win_down"]
			Check(LARG_INCOMPLETE, Key . " read as text", true, [], _LARG_Input(Key, ""))
		Check("the focus could not be verified", "an unverified focus", true, [], _LARG_Input("known", false))
		Check("Tab is not physically down", "Tab already up", true, [], _LARG_Input("tab_down", false))
		for Key in ["ctrl_down", "alt_down", "shift_down", "win_down"]
			Check(LARG_HELD, Key, true, [], _LARG_Input(Key, true))
		Check(LARG_FOCUS, "another control", true, [], , _LARG_Source(, 103))
		Check("the tap of alt_gr is no longer being dispatched", "a tap replayed", Tap, [], _LARG_Input("tab_down", false))
		_TapHoldTapInDispatch := "alt_gr"
		Check("", "the tap being dispatched", Tap, [], _LARG_Input("tab_down", false))
		Check("", "the physical Tab during a tap")
		_TapHoldTapInDispatch := "left_alt"
		Check("the tap of alt_gr is no longer being dispatched", "another key's tap", Tap, [], _LARG_Input("tab_down", false))
	}
}
Test("LLM accept gates: a refused Tab names exactly the gate that refused it", _LARG_TabGateTable)

_LARG_ReportTable() {
	_LBF_Run(_Body)
	_Body(State) {
		global _Stub_LlmTooltipVisible, _Stub_LlmTooltipLoading
		for Row in [[true, false, true], [false, false, false], [true, true, false], [false, true, false]] {
			State.Calls := []
			_Stub_LlmTooltipVisible := Row[1], _Stub_LlmTooltipLoading := Row[2]
			AssertEqual(Row[3], LLM_Tooltip_ReportTabRefusal("the gate") ? true : false, "case " . A_Index)
			AssertEqual(Row[3] ? 1 : 0, _LBF_Count(State, "LoggerWarn"), "one line for a shown prediction, case " . A_Index)
		}
		for Gate in ["", 0]
			AssertEqual("ValueError: A refused Tab must name the gate that refused it.",
				_LBF_Raised(LLM_Tooltip_ReportTabRefusal.Bind(Gate)))
		State.Answers["LoggerWarn"] := (*) => _LBF_Throw("log down")
		_Stub_LlmTooltipVisible := true, _Stub_LlmTooltipLoading := false
		AssertTrue(LLM_Tooltip_ReportTabRefusal("the gate"), "a failing log refuses nothing more")
	}
}
Test("LLM accept gates: a refusal is told only over a shown prediction", _LARG_ReportTable)





; ======================================================
; ======================================================
; ======= 4/ The chord's and the request's gates =======
; ======================================================
; ======================================================

_LARG_Presented(Changes := unset) {
	Presented := {Record: {}, Surface: {}, Lifecycle: {Name: "offer"}, Text: "b", Slots: ["a", "b", "c"],
		ActiveIdx: 2, AcceptSource: _LARG_Source()}
	if IsSet(Changes)
		for Name, Value in Changes.OwnProps()
			Presented.%Name% := Value
	return Presented
}

_LARG_SlotGateTable() {
	global LARG_FOCUS, LARG_HELD, LARG_INCOMPLETE, LARG_MISSING
	Inactive := "the chosen slot is not the active one"
	Nothing := "no prediction offers an acceptable snapshot"
	Replaced := "another prediction replaced the one the chord named"
	Shown := _LARG_Presented()
	Check(Expected, Label, Presented := unset, Record := unset, Surface := unset, Slot := 2, Input := unset) {
		P := IsSet(Presented) ? Presented : Shown, R := IsSet(Record) ? Record : {Lifecycle: Shown.Lifecycle}
		F := IsSet(Surface) ? Surface : {}, I := IsSet(Input) ? Input : _LARG_Input("tab_down", false)
		AssertEqual(Expected, _LLM_Accept_SlotRefusal(P, R, F, Slot, I), Label)
		AssertEqual(Expected == "", _LLM_Accept_SlotIsAllowed(P, R, F, Slot, I) ? true : false, Label . ": the decision")
	}
	Check("", "the active slot of the same offer")
	Check(Nothing, "nothing shown", 0), Check(Nothing, "no record", , 0), Check(Nothing, "no surface", , , 0)
	Check(Replaced, "another offer", , {Lifecycle: {}}), Check(Replaced, "a record without an offer", , {})
	Check(Inactive, "a slot named as text", , , , "2"), Check(Inactive, "slot zero", _LARG_Presented({ActiveIdx: 0, Lifecycle: Shown.Lifecycle}), , , 0)
	Check(Inactive, "a slot beyond the offer", _LARG_Presented({ActiveIdx: 4, Lifecycle: Shown.Lifecycle}), , , 4)
	Check(Inactive, "a slot no longer active", , , , 1)
	Check(Inactive, "an offer without slots", _LARG_Presented({Slots: "b", Lifecycle: Shown.Lifecycle}))
	for Slot in [1, 3]
		Check("", "slot " . Slot, _LARG_Presented({ActiveIdx: Slot, Lifecycle: Shown.Lifecycle}), , , Slot)
	Check(LARG_MISSING, "no snapshot", , , , , 0)
	for Key in ["ctrl_down", "alt_down", "shift_down", "win_down"] {
		Check(LARG_INCOMPLETE, "without " . Key, , , , , _LARG_Input(Key, "missing"))
		Check(LARG_INCOMPLETE, Key . " read as text", , , , , _LARG_Input(Key, ""))
		Check(LARG_HELD, Key, , , , , _LARG_Input(Key, true))
	}
	Check(LARG_FOCUS, "another control", , , , , _LARG_Input("current_control", 103))
}
Test("LLM accept gates: a refused chord names exactly the gate that refused it", _LARG_SlotGateTable)

_LARG_SameOfferTable() {
	Lifecycle := {}
	Same(A, B) => _LLM_Accept_SameOffer(A, B) ? true : false
	AssertTrue(Same({Lifecycle: Lifecycle}, {Lifecycle: Lifecycle}), "a repaint keeps its offer")
	AssertFalse(Same({Lifecycle: Lifecycle}, {Lifecycle: {}}), "an equal offer is another one")
	AssertFalse(Same({}, {Lifecycle: Lifecycle})), AssertFalse(Same({Lifecycle: Lifecycle}, {}))
	AssertFalse(Same({Lifecycle: 0}, {Lifecycle: Lifecycle})), AssertFalse(Same({Lifecycle: Lifecycle}, {Lifecycle: 0}))
	AssertFalse(Same({Lifecycle: 0}, {Lifecycle: 0}), "no offer is not the same offer")
}
Test("LLM accept gates: an offer is one lifecycle, not one that looks like it", _LARG_SameOfferTable)

_LARG_AutomationGateTable() {
	global LARG_FOCUS, LARG_HELD, LARG_INCOMPLETE, LARG_MISSING
	Check(Expected, Label, Presented := unset, Input := unset) =>
		AssertEqual(Expected, _LLM_Accept_AutomationRefusal(IsSet(Presented) ? Presented : _LARG_Presented(),
			IsSet(Input) ? Input : _LARG_Input("tab_down", false)), Label)
	Check("", "a request in the right control")
	Check("no prediction offers an acceptable snapshot", "nothing shown", 0)
	Check(LARG_MISSING, "no snapshot", , 0)
	for Key in ["known", "ctrl_down", "alt_down", "shift_down", "win_down"] {
		Check(LARG_INCOMPLETE, "without " . Key, , _LARG_Input(Key, "missing"))
		Check(LARG_INCOMPLETE, Key . " read as text", , _LARG_Input(Key, ""))
	}
	for Key in ["ctrl_down", "alt_down", "shift_down", "win_down"]
		Check(LARG_HELD, Key, , _LARG_Input(Key, true))
	Check(LARG_FOCUS, "an unverified focus", , _LARG_Input("known", false))
	Check(LARG_FOCUS, "another window", , _LARG_Input("current_hwnd", 100))
}
Test("LLM accept gates: a refused external request names its gate", _LARG_AutomationGateTable)
