; tests/unit/ai/ui_mutation/test_tabaccept_chords.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: navigation chord ownership
; DESCRIPTION:
; Every modifier set against every configured chord, the Shift+Tab sides, their
; actions, and the predicates that decide which bound navigation key is live.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Arrow chords =======
; ===============================
; ===============================

; A key state source over a held set. A held key answers 2, not 1: the callers
; must compare whether it is held, not the number.
_TACC_Held(Names) {
	Held := Map()
	for Name in Names
		Held[Name] := 2
	return (Name) => Held.Get(Name, 0)
}

; The members of Names whose bit is set in Mask.
_TACC_Subset(Names, Mask) {
	Chosen := []
	for Index, Name in Names {
		if Mask & (1 << (Index - 1))
			Chosen.Push(Name)
	}
	return Chosen
}

_TACC_Bind(UpId, DownId) {
	global _LLM_Menu_NavHotkeysBound
	_LLM_Menu_NavHotkeysBound := [Map("physical_id", UpId), Map("physical_id", DownId)]
}

_TACC_ExactChordMatrix() {
	Queries := []
	_TACC_Spy(LLM_TooltipNavCycleIsOwned, Queries, "owned")
	Symbols := ["^", "!", "+", "#"]
	Names := ["Ctrl", "Alt", "Shift", "LWin", "RWin"]
	Checked := 0
	Loop 16 {
		Mask := A_Index - 1
		Prefix := ""
		for Symbol in _TACC_Subset(Symbols, Mask)
			Prefix .= Symbol
		_TACC_Bind(Prefix . "sc0148", Prefix . "sc0150")
		Loop 32 {
			HeldMask := A_Index - 1
			Exact := (HeldMask & 7) == (Mask & 7) && ((HeldMask & 24) != 0) == ((Mask & 8) != 0)
			for Key in ["Up", "Down", "Left", "Right"] {
				Before := Queries.Length
				Result := LLM_Menu_NavCycleChordIsOwned(Key, _TACC_Held(_TACC_Subset(Names, HeldMask)))
				Label := "'" . Prefix . "' " . Key . " held mask " . HeldMask
				AssertEqual(Exact ? "owned" : false, Result, Label)
				AssertEqual(Exact ? 1 : 0, Queries.Length - Before, Label . ": tooltip queries")
				Checked++
			}
		}
	}
	AssertEqual(2048, Checked)
}
Test("AI tab accept: an arrow is owned under exactly the configured modifiers (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_ExactChordMatrix))

_TACC_MalformedPlans() {
	global _LLM_Menu_NavHotkeysBound
	_TACC_Spy(LLM_TooltipNavCycleIsOwned, [], "owned")
	Nothing := _TACC_Held([])
	Owned := (Key) => LLM_Menu_NavCycleChordIsOwned(Key, Nothing)
	; Up needs the first route only, Down the second.
	_LLM_Menu_NavHotkeysBound := [Map("physical_id", "sc0148")]
	AssertEqual("owned", Owned("Up"), "one route is enough for Up")
	AssertEqual("owned", Owned("Left"), "Left shares the route of Up")
	AssertEqual(false, Owned("Down"), "Down has no route in a plan of one")
	AssertEqual(false, Owned("Right"), "Right has no route in a plan of one")
	_LLM_Menu_NavHotkeysBound := []
	AssertEqual(false, Owned("Up"), "an empty plan owns nothing")
	; The hexadecimal digits of the DLL plan are read in either case.
	_TACC_Bind("SC0148", "Sc0150")
	AssertEqual("owned", Owned("Up"))
	AssertEqual("owned", Owned("Down"))
	for Key in ["Home", "up", "", "Tab"]
		AssertEqual(false, Owned(Key), "'" . Key . "' is no arrow of the chord")
	; The key must be the route's own, and the identity exactly one chord.
	_TACC_Bind("sc0150", "sc0148")
	AssertEqual(false, Owned("Up"), "the key of Down cannot stand for Up")
	AssertEqual(false, Owned("Down"), "the key of Up cannot stand for Down")
	for Id in ["*sc0148", "sc01480", "xsc0148", "vk0148", "sc0148 ", ""] {
		_TACC_Bind(Id, Id)
		AssertEqual(false, Owned("Up"), "'" . Id . "' is not the identity of the Up chord")
	}
	for Entry in [Map(), 0, "sc0148"] {
		_LLM_Menu_NavHotkeysBound := [Entry, Entry]
		AssertEqual(false, Owned("Up"), "an entry without an identity owns nothing")
	}
	for Plan in [0, "plan", Map(1, Map("physical_id", "sc0148"))] {
		_LLM_Menu_NavHotkeysBound := Plan
		AssertEqual(false, Owned("Up"), "a plan is an array")
	}
	_LLM_Menu_NavHotkeysBound := unset
	AssertEqual(false, Owned("Up"), "before this file's globals exist, the key is the application's")
}
Test("AI tab accept: a malformed or foreign plan owns no arrow (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_MalformedPlans))

_TACC_RoutesBeforeTheirGlobals() {
	global LLM_NAV_CYCLE_ROUTES, LLM_NAV_CYCLE_KEYS
	AssertEqual(LLM_NAV_CYCLE_ROUTES["Up"], _LLM_Menu_NavCycleRoute("Left"))
	AssertEqual(LLM_NAV_CYCLE_ROUTES["Down"], _LLM_Menu_NavCycleRoute("Right"))
	AssertEqual(0, _LLM_Menu_NavCycleRoute("Home"))
	Routes := LLM_NAV_CYCLE_ROUTES
	LLM_NAV_CYCLE_ROUTES := unset
	AssertEqual(0, _LLM_Menu_NavCycleRoute("Up"), "no route table yet")
	LLM_NAV_CYCLE_ROUTES := Routes
	LLM_NAV_CYCLE_KEYS := unset
	AssertEqual(0, _LLM_Menu_NavCycleRoute("Up"), "no key table yet")
}
Test("AI tab accept: a criterion evaluated before the route tables answers no route (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_RoutesBeforeTheirGlobals))

_TACC_LogicalKeyStateIsTheDefault() {
	Down := Map("Ctrl", 1)
	Asked := []
	State(Name, Args*) {
		Asked.Push(Name)
		AssertEqual(0, Args.Length, "the logical state is asked, not a mode")
		return Down.Get(Name, 0)
	}
	_TACC_Hook(GetKeyState, State)
	_TACC_Spy(LLM_TooltipNavCycleIsOwned, [], "owned")
	_TACC_Bind("^sc0148", "^sc0150")
	for NoSeam in [0, "GetKeyState"]
		AssertEqual("owned", LLM_Menu_NavCycleChordIsOwned("Up", NoSeam), "Ctrl is down")
	Down := Map()
	AssertEqual(false, LLM_Menu_NavCycleChordIsOwned("Up"), "Ctrl is up")
	AssertTrue(Asked.Length > 0, "the key state must be read")
	Down := Map("RShift", 1)
	AssertEqual("RShift", LLM_Menu_NavShiftTabSide())
	AssertEqual("owned", LLM_Menu_NavShiftTabIsOwned("RShift"))
	Cycles := []
	_TACC_Spy(LLM_TooltipCycleActiveIdx, Cycles, 1)
	AssertEqual(true, LLM_Menu_NavShiftTabTap())
	_TACC_AssertArgs([1, 0], Cycles[1], "the tap without seams")
	Down := Map()
	AssertEqual("", LLM_Menu_NavShiftTabSide("GetKeyState"))
}
Test("AI tab accept: without a seam the logical key state decides (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_LogicalKeyStateIsTheDefault))

_TACC_CycleActions() {
	Cycles := []
	Repaint := (*) => true
	_TACC_Spy(LLM_TooltipCycleActiveIdx, Cycles, "slot")
	for Row in [["Up", -1], ["Left", -1], ["Down", 1], ["Right", 1]] {
		AssertEqual("slot", LLM_Menu_NavCycleChord(Row[1], Repaint), Row[1] . ": the target is returned")
		_TACC_AssertArgs([Row[2], Repaint], Cycles.Pop(), Row[1])
	}
	LLM_Menu_NavCycleChord("Up")
	_TACC_AssertArgs([-1, 0], Cycles.Pop(), "Up without a seam")
	for Row in [["LShift", -1], ["RShift", 1]] {
		AssertEqual("slot", LLM_Menu_NavShiftTabCycle(Row[1], Repaint), Row[1] . ": the target is returned")
		_TACC_AssertArgs([Row[2], Repaint], Cycles.Pop(), Row[1])
	}
	LLM_Menu_NavShiftTabCycle("LShift")
	_TACC_AssertArgs([-1, 0], Cycles.Pop(), "LShift without a seam")
	_TACC_AssertError(ValueError, "A prediction cycle needs an arrow key.", "Home", "LLM_Menu_NavCycleChord",
		() => LLM_Menu_NavCycleChord("Home", Repaint))
	_TACC_AssertError(ValueError, "A Shift+Tab cycle needs the left or right Shift.", "Shift", "LLM_Menu_NavShiftTabCycle",
		() => LLM_Menu_NavShiftTabCycle("Shift", Repaint))
	AssertEqual(0, Cycles.Length, "a refused key cycles nothing")
}
Test("AI tab accept: each arrow and Shift moves the marker its own way (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_CycleActions))





; ============================
; ============================
; ======= 2/ Shift+Tab =======
; ============================
; ============================

_TACC_ShiftTabMatrix() {
	Queries := []
	Cycles := []
	_TACC_Spy(LLM_TooltipNavCycleIsOwned, Queries, "owned")
	_TACC_Spy(LLM_TooltipCycleActiveIdx, Cycles, 0)
	Repaint := (*) => true
	Names := ["LShift", "RShift", "Ctrl", "Alt", "LWin", "RWin"]
	Loop 64 {
		Mask := A_Index - 1
		HeldFn := _TACC_Held(_TACC_Subset(Names, Mask))
		Side := Mask == 1 ? "LShift" : Mask == 2 ? "RShift" : ""
		Label := "held mask " . Mask
		AssertEqual(Side, LLM_Menu_NavShiftTabSide(HeldFn), Label)
		for Asked in ["LShift", "RShift"] {
			Before := Queries.Length
			AssertEqual(Asked == Side ? "owned" : false, LLM_Menu_NavShiftTabIsOwned(Asked, HeldFn),
				Label . ", " . Asked)
			AssertEqual(Asked == Side ? 1 : 0, Queries.Length - Before, Label . ": tooltip queries")
		}
		AssertEqual(Side != "", LLM_Menu_NavShiftTabTap(HeldFn, Repaint), Label . ": the tap")
		AssertEqual(Side == "" ? 0 : 1, Cycles.Length, Label . ": cycles of the tap")
		if Cycles.Length
			_TACC_AssertArgs([Side == "LShift" ? -1 : 1, Repaint], Cycles.Pop(), Label)
	}
}
Test("AI tab accept: Shift+Tab needs exactly one Shift and no other modifier (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_ShiftTabMatrix))

_TACC_ShiftTabOtherOwners() {
	global LayerEnabled, LLM_NAV_SHIFT_TAB_STEPS
	Left := _TACC_Held(["LShift"])
	Owned := (Side := "LShift") => LLM_Menu_NavShiftTabIsOwned(Side, Left)
	Cycles := []
	Pressed := []
	TooltipOwned := true
	Kana := false
	Claimed := false
	PressIsOwned(Id) {
		Pressed.Push(Id)
		return Claimed
	}
	_TACC_Spy(LLM_TooltipCycleActiveIdx, Cycles, 1)
	_TACC_Hook(LLM_TooltipNavCycleIsOwned, () => TooltipOwned)
	_TACC_Hook(TapHoldKanaAltGrHeld, () => Kana)
	_TACC_Hook(TapHoldPressIsOwned, PressIsOwned)
	LayerEnabled := false
	AssertEqual(true, Owned(), "no other owner")
	_TACC_AssertArgs(["tab"], Pressed, "the claim asked for")
	LayerEnabled := true
	AssertEqual(false, Owned(), "the navigation layer keeps Tab")
	AssertEqual(false, LLM_Menu_NavShiftTabTap(Left), "nor does a tap navigate under the layer")
	LayerEnabled := unset
	AssertEqual(true, Owned(), "before the layer state exists, no layer is on")
	LayerEnabled := false
	Kana := true
	AssertEqual(false, Owned(), "the Kana AltGr keeps Tab")
	Kana := false
	Claimed := true
	AssertEqual(false, Owned(), "a tap-hold keeps its own press")
	Claimed := false
	TooltipOwned := false
	AssertEqual(false, Owned(), "no routed prediction")
	AssertEqual(false, LLM_Menu_NavShiftTabTap(Left), "the tap is then typed")
	TooltipOwned := true
	for Side in ["", "Shift", "lshift"]
		AssertEqual(false, Owned(Side), "'" . Side . "' is no side")
	LLM_NAV_SHIFT_TAB_STEPS := unset
	AssertEqual(false, Owned(), "before this file's globals exist, Shift+Tab is the application's")
	AssertEqual(0, Cycles.Length, "a tap another owner keeps never moves the marker")
}
Test("AI tab accept: the other owners of Tab keep Shift+Tab (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_ShiftTabOtherOwners))

; A tap without a side asks nothing: the ownership question names a side.
_TACC_TapWithoutSideAsksNothing() {
	Asked := []
	_TACC_Spy(LLM_Menu_NavShiftTabIsOwned, Asked, true)
	Cycles := []
	_TACC_Spy(LLM_TooltipCycleActiveIdx, Cycles, 1)
	AssertEqual(false, LLM_Menu_NavShiftTabTap(_TACC_Held([])))
	AssertEqual(0, Asked.Length, "no side, no question")
	Right := _TACC_Held(["RShift"])
	AssertEqual(true, LLM_Menu_NavShiftTabTap(Right))
	_TACC_AssertArgs(["RShift", Right], Asked[1], "the question carries the side and the key state")
	AssertEqual(1, Cycles.Length)
}
Test("AI tab accept: a tap without a Shift side asks nothing (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_TapWithoutSideAsksNothing))

; Hotkey(name, "On") throws unless that exact variant exists under the selected criterion,
; so AutoHotkey itself names the live hotkeys.
_TACC_DeclaredHotkeys() {
	Native := CreatedHotkeys.Prototype.GetOwnPropDesc("Create")
	Created := []
	Record(Group, Name, Handler) {
		Native.Call.Call(Group, Name, Handler)
		Created.Push({Name: Name, Criterion: Group.Criterion})
	}
	CreatedHotkeys.Prototype.DefineProp("Create", {Call: Record})
	try TabAcceptHotkeys()
	finally CreatedHotkeys.Prototype.DefineProp("Create", Native)
	Names := ""
	try {
		for Row in Created {
			Names .= Row.Name . " "
			HotIf(Row.Criterion)
			Hotkey(Row.Name, "On")
			_TACC_AssertMissingVariant("*SC147", Row.Name)
		}
	} finally HotIf()
	AssertEqual("*SC148 *SC150 *SC14B *SC14D <+SC00F >+SC00F ", Names, "one variant per arrow and Shift side")
}

_TACC_AssertMissingVariant(Name, Criterion) {
	Missing := false
	try Hotkey(Name, "On")
	catch TargetError
		Missing := true
	AssertTrue(Missing, Criterion . ": an undeclared variant must be reported missing")
}
Test("AI tab accept: AutoHotkey holds one variant per arrow and Shift side (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_DeclaredHotkeys))





; =======================================
; =======================================
; ======= 3/ Bound key predicates =======
; =======================================
; =======================================

_TACC_BootState() {
	global _TACC_Boot, LLM_NAV_REFUSAL_EXTERNAL, LLM_NAV_REFUSAL_INVALID
	AssertTrue(_TACC_Boot.Bound is Array, "no plan is bound at load")
	AssertEqual(0, _TACC_Boot.Bound.Length)
	AssertEqual(2, _TACC_Boot.SlotPlans.Count, "the two transaction slots exist at load")
	for Slot in [1, 2]
		AssertEqual(0, _TACC_Boot.SlotPlans[Slot].Length, "slot " . Slot . " starts empty")
	AssertEqual(0, _TACC_Boot.ActiveSlot, "no slot is active at load")
	AssertEqual(0, _TACC_Boot.LastRefusal, "nothing was refused at load")
	AssertEqual("external", LLM_NAV_REFUSAL_EXTERNAL)
	AssertEqual("invalid", LLM_NAV_REFUSAL_INVALID)
}
Test("AI tab accept: loading the module binds nothing (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_BootState))

_TACC_SlotPredicates() {
	global _LLM_Nav_HotIfPred1, _LLM_Nav_HotIfPred2
	Calls := []
	_TACC_Spy(_LLM_Menu_NavVariantIsActive, Calls, "active")
	AssertEqual(_LLM_Nav_HotIfPred1, _LLM_Menu_NavSlotPredicate(1))
	AssertEqual(_LLM_Nav_HotIfPred2, _LLM_Menu_NavSlotPredicate(2))
	for Slot in [1, 2] {
		AssertEqual("active", _LLM_Menu_NavSlotPredicate(Slot).Call("^1"))
		_TACC_AssertArgs([Slot, "^1"], Calls.Pop(), "slot " . Slot)
	}
}
Test("AI tab accept: each slot has its own stable predicate (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_SlotPredicates))

; Answers the accept snapshot with what Source holds, and records Critical.
_TACC_Snapshot(Source) {
	Answer(*) {
		Source.Critical.Push(A_IsCritical)
		if Source.Throws
			throw Error("injected snapshot failure")
		return Source.Value
	}
	_TACC_Hook(LLM_Tooltip_GetAcceptSnapshot, Answer)
}

_TACC_VariantIsActive() {
	global _LLM_Menu_NavHotkeysBound, _LLM_Menu_NavActiveSlot
	Source := { Critical: [], Throws: false, Value: { Slots: ["a", "b"] } }
	_TACC_Snapshot(Source)
	Active := (Spec, Slot := 1) => _LLM_Menu_NavVariantIsActive(Slot, Spec)
	_LLM_Menu_NavActiveSlot := 1
	_LLM_Menu_NavHotkeysBound := [0,
		Map("jump_idx", 0),
		Map("native_id", "^up", "jump_idx", 0),
		Map("native_id", "^down"),
		Map("native_id", "^1", "jump_idx", 1),
		Map("native_id", "^2", "jump_idx", 2),
		Map("native_id", "^3", "jump_idx", 3),
		Map("native_id", "^3", "jump_idx", 1),
		Map("native_id", "^4", "jump_idx", "1"),
		Map("native_id", "^5", "jump_idx", -1),
		Map("native_id", "^6", "jump_idx", 1.0)]
	for Row in [["^Up", true, "an arrow"], ["^Down", true, "an entry without a jump is an arrow"],
			["~^1", true, "the first slot"], ["$^2", true, "the last slot"],
			["^3", false, "past the last slot: the first matching entry decides"],
			["^4", false, "a jump that is text"], ["^5", false, "a negative jump"],
			["^6", false, "a fractional jump"], ["^7", false, "an unbound key"],
			["!1", false, "other modifiers"], ["", false, "no name"], ["<^1", false, "a sided name"]]
		AssertEqual(Row[2], Active(Row[1]), Row[3])
	Queries := Source.Critical.Length
	for Slot in [2, 0]
		AssertEqual(false, Active("^1", Slot), "slot " . Slot . " is not the active one")
	AssertEqual(Queries, Source.Critical.Length, "an inactive slot reads no snapshot")
	_LLM_Menu_NavActiveSlot := 2
	AssertEqual(true, Active("^1", 2), "the second slot when it is active")
	for Level in Source.Critical
		AssertTrue(Level != 0, "the plan and the snapshot are read as one")
	_LLM_Menu_NavActiveSlot := 1
	for Value in [0, "", { Slots: 0 }, { Slots: "ab" }] {
		Source.Value := Value
		AssertEqual(false, Active("^Up"), "no prediction with slots, no navigation")
	}
	Source.Value := { Slots: [] }
	AssertEqual(true, Active("^Up"))
	AssertEqual(true, Active("^Down"), "an arrow without a jump needs no slot")
	AssertEqual(false, Active("^1"), "no slot to jump to")
	Source.Throws := true
	AssertEqual(false, Active("^Up"), "an unreadable prediction owns nothing")
	Source.Throws := false
	for Plan in [0, "plan"] {
		_LLM_Menu_NavHotkeysBound := Plan
		AssertEqual(false, Active("^Up"), "a plan is an array")
	}
}
Test("AI tab accept: a bound key is live only for a slot on screen (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_VariantIsActive))

_TACC_NavOwnsSpec() {
	global _LLM_Menu_NavHotkeysBound, _LLM_Menu_NavActiveSlot
	Source := { Critical: [], Throws: false, Value: {} }
	_TACC_Snapshot(Source)
	_LLM_Menu_NavHotkeysBound := [0, Map("jump_idx", 9), Map("native_id", "^1"),
		Map("native_id", "^9", "jump_idx", 9)]
	for Row in [[0, false], [1, true], [2, true], [3, false], [-1, false]] {
		_LLM_Menu_NavActiveSlot := Row[1]
		AssertEqual(Row[2], LLM_Menu_NavOwnsSpec("~^1"), "active slot " . Row[1])
	}
	_LLM_Menu_NavActiveSlot := 1
	AssertEqual(true, LLM_Menu_NavOwnsSpec("^9"), "a digit past the shown slots stays reserved")
	for Spec in ["^2", "1", "", "<^1"]
		AssertEqual(false, LLM_Menu_NavOwnsSpec(Spec), "'" . Spec . "' is not bound")
	for Level in Source.Critical
		AssertTrue(Level != 0, "the plan and the snapshot are read as one")
	Source.Value := 0
	AssertEqual(false, LLM_Menu_NavOwnsSpec("^1"), "no prediction on screen")
	Source.Value := {}
	Source.Throws := true
	AssertEqual(false, LLM_Menu_NavOwnsSpec("^1"), "an unreadable prediction owns nothing")
	Source.Throws := false
	for Plan in [0, "plan"] {
		_LLM_Menu_NavHotkeysBound := Plan
		AssertEqual(false, LLM_Menu_NavOwnsSpec("^1"), "a plan is an array")
	}
}
Test("AI tab accept: navigation reserves every bound key while a prediction shows (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_NavOwnsSpec))

_TACC_PredicatesRestoreCritical() {
	global _LLM_Menu_NavActiveSlot
	_TACC_Snapshot({ Critical: [], Throws: false, Value: { Slots: ["a"] } })
	_LLM_Menu_NavActiveSlot := 1
	for Level in [0, 25] {
		Critical(Level ? Level : "Off")
		_LLM_Menu_NavVariantIsActive(1, "^1")
		AfterVariant := A_IsCritical
		LLM_Menu_NavOwnsSpec("^1")
		AfterOwns := A_IsCritical
		Critical("Off")
		AssertEqual(Level, AfterVariant, "the variant predicate restores the caller's Critical")
		AssertEqual(Level, AfterOwns, "the ownership query restores the caller's Critical")
	}
}
Test("AI tab accept: the key predicates restore the caller's Critical state (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_PredicatesRestoreCritical))
