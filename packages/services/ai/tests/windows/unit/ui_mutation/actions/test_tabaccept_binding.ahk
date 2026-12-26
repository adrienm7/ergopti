; tests/unit/ai/ui_mutation/test_tabaccept_binding.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: navigation binding transaction
; DESCRIPTION:
; Preparation of a navigation plan in the inactive slot, through the native
; owner or the injected Hotkey seams, with a failure at every step; then its
; publication, which changes the live state entirely or not at all.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Recording seams =======
; ==================================
; ==================================

; Seams that write what they are asked, in order, to Seam.Events, and throw at
; the events Seam.Fail names: Map(event, [error, times]).
_TACC_Seam() {
	Seam := { Events: [], Fail: Map(), Logs: [], Critical: [], LogCritical: [], Callbacks: Map() }
	Step(Event) {
		Seam.Events.Push(Event)
		Seam.Critical.Push(A_IsCritical)
		Rule := Seam.Fail.Get(Event, 0)
		if Rule && Rule[2] > 0 {
			Rule[2] -= 1
			throw Rule[1]
		}
	}
	Bind(Spec, Action, Mode := "") {
		if !(Action is String) {
			Seam.Callbacks[Spec] := Action
			Action := Mode
		}
		Step(Action . " " . Spec)
	}
	Criterion(Args*) {
		Step(!Args.Length ? "close" : Args[1] == _LLM_Menu_NavSlotPredicate(1) ? "slot1"
			: Args[1] == _LLM_Menu_NavSlotPredicate(2) ? "slot2" : "unknown criterion")
	}
	Log(Message) {
		Seam.Logs.Push(Message)
		Seam.LogCritical.Push(A_IsCritical)
	}
	Seam.Hotkey := Bind
	Seam.HotIf := Criterion
	Seam.Log := Log
	Seam.Reset := (Args*) => Step("reset")
	return Seam
}

_TACC_Prepare(Seam, Menu) {
	return _LLM_Menu_PrepareNavHotkeys(Menu, Seam.Hotkey, Seam.HotIf, Seam.Log, Seam.Reset, _TACC_UsKey)
}

; Prefixes every spec with Action, joined as Seam.Events is.
_TACC_Steps(Action, Specs, Count := 0) {
	Steps := []
	for Spec in Specs {
		if Count && A_Index > Count
			break
		Steps.Push(Action . " " . Spec)
	}
	return _TACC_Join(Steps)
}

_TACC_AssertRefusal(Seam, Message, Kind) {
	global _LLM_Menu_NavLastRefusal
	_TACC_AssertArgs([Message], Seam.Logs, "the log")
	AssertEqual(0, Seam.LogCritical[1], "the refusal is logged outside Critical")
	AssertEqual(Kind, _LLM_Menu_NavLastRefusal["kind"], Message)
	AssertEqual(Message, _LLM_Menu_NavLastRefusal["detail"])
}

; The identities of Plan, in order.
_TACC_Ids(Plan) {
	Ids := []
	for Entry in Plan
		Ids.Push(Entry["native_id"])
	return _TACC_Join(Ids)
}





; =======================================
; =======================================
; ======= 2/ Preparation refusals =======
; =======================================
; =======================================

_TACC_PreparationRefusals() {
	global _LLM_Menu_NavActiveSlot, _LLM_Menu_NavSlotPlans
	Plans := _LLM_Menu_NavSlotPlans
	Refuse(Menu, Resolver, Message, Kind) {
		Seam := _TACC_Seam()
		AssertEqual(false, _LLM_Menu_PrepareNavHotkeys(Menu, Seam.Hotkey, Seam.HotIf, Seam.Log,
			Seam.Reset, Resolver), Message)
		AssertEqual(0, Seam.Events.Length, "a refused plan touches no hotkey: " . Message)
		_TACC_AssertRefusal(Seam, Message, Kind)
		AssertEqual(Plans, _LLM_Menu_NavSlotPlans)
		AssertEqual(0, Plans[1].Length + Plans[2].Length, "a refused plan enters no slot: " . Message)
	}
	Good := _TACC_Menu("alt", "ctrl")
	Refuse(_TACC_Menu("crtl", ""), _TACC_UsKey,
		"Navigation hotkeys rejected: invalid modifier configuration.", "invalid")
	Refuse(Good, (Key) => Key == "down" ? false : _TACC_UsKey(Key),
		"Navigation hotkeys rejected: physical ownership could not be resolved.", "external")
	Refuse(Good, Map("get_layout", (*) => 0),
		"Navigation hotkeys rejected: physical ownership could not be resolved.", "external")
	for Slot in [3, -1, ""] {
		_LLM_Menu_NavActiveSlot := Slot
		Refuse(Good, _TACC_UsKey, "Navigation hotkeys rejected: invalid active slot.", "invalid")
	}
	_LLM_Menu_NavActiveSlot := 0
	_TACC_Spy(_LLM_Menu_NavPlanIsValid, [], false)
	Refuse(Good, _TACC_UsKey, "Navigation hotkeys rejected: invalid candidate owner.", "invalid")
}
Test("AI tab accept: a refused preparation names its cause and binds nothing (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_PreparationRefusals))





; =========================================
; =========================================
; ======= 3/ Preparation by hotkeys =======
; =========================================
; =========================================

_TACC_PreparesTheInactiveSlot() {
	global _LLM_Menu_NavActiveSlot, _LLM_Menu_NavSlotPlans, _LLM_Menu_NavLastRefusal
	for Row in [[0, 1], [1, 2], [2, 1]] {
		_LLM_Menu_NavSlotPlans := Map()
		_LLM_Menu_NavActiveSlot := Row[1]
		Seam := _TACC_Seam()
		Owner := _TACC_Prepare(Seam, _TACC_Menu("alt", "ctrl"))
		Label := "active slot " . Row[1]
		AssertEqual(2, Owner.Count, Label)
		AssertEqual(Row[2], Owner["slot"], Label . ": the other slot is prepared")
		Plan := Owner["plan"]
		AssertEqual(true, _LLM_Menu_NavPlanIsValid(Plan, _TACC_Menu("alt", "ctrl")))
		AssertEqual(Plan, _LLM_Menu_NavSlotPlans[Row[2]], Label . ": the slot holds the plan")
		AssertEqual(1, _LLM_Menu_NavSlotPlans.Count, Label . ": the active slot is untouched")
		Specs := _TACC_NativeSpecs("!", "^")
		AssertEqual("slot" . Row[2] . " " . _TACC_Steps("On", Specs) . " close",
			_TACC_Join(Seam.Events), Label)
		for Index, Spec in Specs
			AssertEqual(Plan[Index]["callback"], Seam.Callbacks[Spec], Spec . ": its own callback")
		for Level in Seam.Critical
			AssertTrue(Level != 0, "the native steps run as one")
		AssertEqual(0, Seam.Logs.Length)
		AssertEqual(0, _LLM_Menu_NavLastRefusal, "a success records no refusal")
		AssertEqual(Row[1], _LLM_Menu_NavActiveSlot, "a prepared plan is not live yet")
	}
}
Test("AI tab accept: a plan is prepared in the inactive slot (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_PreparesTheInactiveSlot))

; Slot 2 holds an older plan (Alt arrows) that a new one (Ctrl arrows) replaces.
_TACC_WithOldPlan(Body) {
	global _LLM_Menu_NavActiveSlot, _LLM_Menu_NavSlotPlans
	OldPlan := _TACC_Plan("alt", "")
	_LLM_Menu_NavSlotPlans := Map(1, [], 2, OldPlan)
	_LLM_Menu_NavActiveSlot := 1
	Seam := _TACC_Seam()
	Body(Seam, OldPlan)
	AssertEqual(0, A_IsCritical, "the caller's Critical is restored")
	AssertEqual(0, _LLM_Menu_NavSlotPlans[1].Length, "the active slot is untouched")
}

_TACC_RetiresOnlyWhatLeft() {
	Body(Seam, OldPlan) {
		Seam.Fail["Off ~!up"] := [TargetError("already gone"), 1]
		Owner := _TACC_Prepare(Seam, _TACC_Menu("ctrl", ""))
		AssertEqual(Owner["plan"], _LLM_Menu_NavSlotPlans[2])
		AssertEqual("slot2 " . _TACC_Steps("On", _TACC_NativeSpecs("^", ""))
			. " Off ~!up Off ~!down close", _TACC_Join(Seam.Events),
			"only the bindings the new plan lost are removed")
		AssertEqual(0, Seam.Logs.Length)
	}
	_TACC_WithOldPlan(Body)
}
Test("AI tab accept: a replaced plan loses only the keys the new one dropped (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_RetiresOnlyWhatLeft))

_TACC_RollsBackAFailedStep() {
	New := _TACC_NativeSpecs("^", "")
	Restore := _TACC_Steps("On", _TACC_NativeSpecs("!", ""))
	Failed := (Seam, OldPlan, Message, Events) => (
		AssertEqual(false, _TACC_Prepare(Seam, _TACC_Menu("ctrl", ""))),
		AssertEqual(Events, _TACC_Join(Seam.Events), Message),
		_TACC_AssertRefusal(Seam, "Navigation hotkey transaction failed: " . Message, "external"),
		AssertEqual(OldPlan, _LLM_Menu_NavSlotPlans[2], "the slot keeps its older plan"))
	; The arrow that failed is removed too: it may have been bound before it threw.
	SecondArrow(Seam, OldPlan) {
		Seam.Fail["On ~^down"] := [Error("refused arrow"), 1]
		Failed(Seam, OldPlan, "refused arrow",
			"slot2 On ~^up On ~^down slot2 Off ~^up Off ~^down " . Restore . " close")
	}
	FirstArrow(Seam, OldPlan) {
		Seam.Fail["On ~^up"] := [Error("refused arrow"), 1]
		Failed(Seam, OldPlan, "refused arrow", "slot2 On ~^up slot2 Off ~^up " . Restore . " close")
	}
	Retirement(Seam, OldPlan) {
		Seam.Fail["Off ~!up"] := [Error("refused removal"), 1]
		Failed(Seam, OldPlan, "retired navigation variant could not be disabled",
			"slot2 " . _TACC_Steps("On", New) . " Off ~!up slot2 Off ~^up Off ~^down " . Restore . " close")
	}
	Criterion(Seam, OldPlan) {
		Seam.Fail["slot2"] := [Error("refused criterion"), 1]
		Failed(Seam, OldPlan, "refused criterion", "slot2 slot2 " . Restore . " close")
	}
	for Body in [SecondArrow, FirstArrow, Retirement, Criterion]
		_TACC_WithOldPlan(Body)
}
Test("AI tab accept: a failed native step restores the older plan (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_RollsBackAFailedStep))

; When the restoration is refused too, the slot remembers every key that may
; still be bound, so that the next preparation removes them.
_TACC_RemembersAnUnprovenRollback() {
	Suffix := "; restoring the previous generation was refused"
	StuckArrow(Seam, OldPlan) {
		Seam.Fail["On ~^down"] := [Error("refused arrow"), 1]
		Seam.Fail["Off ~^up"] := [Error("stuck"), 1]
		AssertEqual(false, _TACC_Prepare(Seam, _TACC_Menu("ctrl", "")))
		_TACC_AssertRefusal(Seam, "Navigation hotkey transaction failed: refused arrow" . Suffix, "external")
		Kept := _LLM_Menu_NavSlotPlans[2]
		AssertEqual(14, Kept.Length, "the twelve older keys and the two attempted arrows")
		for Id in ["^up", "^down", "!up", "!down", "vk31", "vk30"]
			AssertTrue(_LLM_Menu_NavBindingIndex(Kept).Has(Id), Id . " may still be bound")
	}
	NoCriterion(Seam, OldPlan) {
		Seam.Fail["slot2"] := [Error("refused criterion"), 2]
		AssertEqual(false, _TACC_Prepare(Seam, _TACC_Menu("ctrl", "")))
		AssertEqual("slot2 slot2 close", _TACC_Join(Seam.Events),
			"without its criterion, no key of another context is touched")
		_TACC_AssertRefusal(Seam, "Navigation hotkey transaction failed: refused criterion" . Suffix, "external")
		AssertFalse(_LLM_Menu_NavSlotPlans[2] == OldPlan, "the slot holds the union")
		AssertEqual(_TACC_Ids(_LLM_Menu_NavBindingUnion(OldPlan)), _TACC_Ids(_LLM_Menu_NavSlotPlans[2]))
	}
	for Body in [StuckArrow, NoCriterion]
		_TACC_WithOldPlan(Body)
}
Test("AI tab accept: an unproven rollback remembers every key it may have left (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_RemembersAnUnprovenRollback))

_TACC_UnprovenCloseFails() {
	Body(Seam, OldPlan) {
		Message := "Navigation HotIf reset could not be proven"
		Seam.Fail["close"] := [Error("refused close"), 2]
		Seam.Fail["reset"] := [Error("refused reset"), 1]
		_TACC_AssertError(Error, Message, "refused reset", "_LLM_Menu_NavCloseHotIf",
			() => _TACC_Prepare(Seam, _TACC_Menu("ctrl", "ctrl")))
		AssertEqual("slot2 " . _TACC_Steps("On", _TACC_NativeSpecs("^", "^")) . " "
			. _TACC_Steps("Off", _TACC_NativeSpecs("!", "")) . " close close reset", _TACC_Join(Seam.Events))
		_TACC_AssertRefusal(Seam, Message, "external")
		AssertEqual(24, _LLM_Menu_NavSlotPlans[2].Length,
			"both plans may still be bound under an open criterion")
	}
	_TACC_WithOldPlan(Body)
	Reset(Seam, OldPlan) {
		Seam.Fail["close"] := [Error("refused close"), 2]
		Owner := _TACC_Prepare(Seam, _TACC_Menu("alt", ""))
		AssertEqual(Owner["plan"], _LLM_Menu_NavSlotPlans[2], "a proven reset is a success")
		AssertEqual("slot2 " . _TACC_Steps("On", _TACC_NativeSpecs("!", "")) . " close close reset",
			_TACC_Join(Seam.Events))
		AssertEqual(0, Seam.Logs.Length)
	}
	_TACC_WithOldPlan(Reset)
}
Test("AI tab accept: a criterion that cannot be closed fails the preparation (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_UnprovenCloseFails))

; A caller in Critical gives the same preparation, run outside it, with every
; seam passed on, and gets its own level back.
_TACC_InheritedCritical() {
	Levels := []
	Resolver(Key) {
		Levels.Push(A_IsCritical)
		return _TACC_UsKey(Key)
	}
	Seam := _TACC_Seam()
	Seam.Fail["close"] := [Error("refused close"), 2]
	Critical(25)
	Owner := _LLM_Menu_PrepareNavHotkeys(_TACC_Menu("alt", "ctrl"), Seam.Hotkey, Seam.HotIf,
		Seam.Log, Seam.Reset, Resolver)
	After := A_IsCritical
	Refused := _LLM_Menu_PrepareNavHotkeys(_TACC_Menu("crtl", ""), Seam.Hotkey, Seam.HotIf,
		Seam.Log, Seam.Reset, Resolver)
	AfterRefusal := A_IsCritical
	Critical("Off")
	AssertEqual(25, After, "the caller's level is restored")
	AssertEqual(25, AfterRefusal, "a refusal restores it too")
	AssertEqual(1, Owner["slot"])
	AssertEqual("slot1 " . _TACC_Steps("On", _TACC_NativeSpecs("!", "^")) . " close close reset",
		_TACC_Join(Seam.Events))
	AssertTrue(Levels.Length > 0, "the given resolver is used")
	for Level in Levels
		AssertEqual(0, Level, "the layout is read outside Critical")
	AssertEqual(false, Refused)
	_TACC_AssertRefusal(Seam, "Navigation hotkeys rejected: invalid modifier configuration.", "invalid")

	Ports := []
	Port := Map()
	_TACC_Spy(LLM_NavEventOwner_PreparePlan, Ports, 7)
	Critical(25)
	Owner := _LLM_Menu_PrepareNavHotkeys(_TACC_Menu("alt", ""), 0, 0, 0, 0, _TACC_UsKey, Port)
	Critical("Off")
	_TACC_AssertArgs([Owner["plan"], Port], Ports[1], "the native owner's port is passed on")
}
Test("AI tab accept: a preparation asked in Critical runs outside it (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_InheritedCritical))

; One injected seam is enough to leave the native owner; the others are then
; the native calls.
_TACC_OneSeamKeepsTheOthersNative() {
	Native := _TACC_Seam()
	Injected := _TACC_Seam()
	Refused := []
	_TACC_Spy(LLM_NavEventOwner_PreparePlan, Refused, 0)
	_TACC_Hook(_LLM_Menu_NavNativeHotkey, Native.Hotkey)
	_TACC_Hook(_LLM_Menu_NavNativeHotIf, Native.HotIf)
	Binds := _TACC_Steps("On", _TACC_NativeSpecs("", ""))
	Menu := _TACC_Menu("", "")
	AssertEqual(1, _LLM_Menu_PrepareNavHotkeys(Menu, Injected.Hotkey, 0, 0, 0, _TACC_UsKey)["slot"])
	AssertEqual(Binds, _TACC_Join(Injected.Events))
	AssertEqual("slot1 close", _TACC_Join(Native.Events), "the criterion is the native one")
	Native.Events := []
	Injected.Events := []
	Injected.Fail["close"] := [Error("refused close"), 2]
	AssertEqual(1, _LLM_Menu_PrepareNavHotkeys(Menu, 0, Injected.HotIf, 0, 0, _TACC_UsKey)["slot"])
	AssertEqual("slot1 close close", _TACC_Join(Injected.Events))
	AssertEqual(Binds . " close", _TACC_Join(Native.Events), "the bindings and the reset are the native ones")
	AssertEqual(0, Refused.Length, "the native owner is not asked")
}
Test("AI tab accept: one injected seam leaves the others native (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_OneSeamKeepsTheOthersNative))





; ==================================================
; ==================================================
; ======= 4/ Preparation by the native owner =======
; ==================================================
; ==================================================

_TACC_NativeOwnerPreparation() {
	global _LLM_Menu, _LLM_Menu_NavActiveSlot, _LLM_Menu_NavSlotPlans
	Calls := []
	Generation := 0
	Prepare(Args*) {
		Calls.Push(Args)
		return Generation
	}
	_TACC_Hook(LLM_NavEventOwner_PreparePlan, Prepare)
	Port := Map()
	_LLM_Menu := _TACC_Menu("ctrl", "shift")
	OldPlan := _TACC_Plan("alt", "")
	_LLM_Menu_NavSlotPlans := Map(1, [], 2, OldPlan)
	_LLM_Menu_NavActiveSlot := 1
	for Refused in [0, -1, "5", 1.0, ""] {
		Generation := Refused
		Seam := _TACC_Seam()
		AssertEqual(false, _LLM_Menu_PrepareNavHotkeys(0, 0, 0, Seam.Log, 0, _TACC_UsKey, Port))
		_TACC_AssertRefusal(Seam, "Navigation event owner rejected the candidate plan.", "external")
		AssertEqual(OldPlan, _LLM_Menu_NavSlotPlans[2], "a refused plan leaves the slot alone")
	}
	Calls := []
	Generation := 1
	for Menu in [0, "menu"] {
		_LLM_Menu_NavSlotPlans[2] := OldPlan
		Owner := _LLM_Menu_PrepareNavHotkeys(Menu, 0, 0, 0, 0, _TACC_UsKey, Port)
		AssertEqual(4, Owner.Count)
		AssertEqual(2, Owner["slot"])
		AssertEqual(true, Owner["native_owner"])
		AssertEqual(1, Owner["native_generation"])
		AssertEqual(Owner["plan"], _LLM_Menu_NavSlotPlans[2])
		_TACC_AssertArgs([Owner["plan"], Port], Calls.Pop(), "the native owner")
		AssertEqual("~^Up", Owner["plan"][1]["spec"], "without a menu, the live one is used")
		AssertEqual("+1", Owner["plan"][3]["spec"])
		AssertEqual("+vk31", Owner["plan"][3]["native_spec"], "a digit is its digit-row key")
		AssertEqual(0, A_IsCritical)
	}
	Owner := _LLM_Menu_PrepareNavHotkeys(_TACC_Menu("alt", ""), 0, 0, 0, 0, _TACC_UsKey)
	AssertEqual("~!Up", Owner["plan"][1]["spec"], "a given menu replaces the live one")
	AssertEqual(0, Calls.Pop()[2], "no port by default")
}
Test("AI tab accept: the native owner admits a plan by a positive generation (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_NativeOwnerPreparation))

; On an AZERTY keyboard the character 1 needs Shift; the binding is the key.
_TACC_DigitsAreKeys() {
	_TACC_Spy(LLM_NavEventOwner_PreparePlan, [], 1)
	Azerty(Key) {
		Resolved := _TACC_UsKey(Key)
		if RegExMatch(Key, "^[0-9]$")
			Resolved["implicit_modifiers"] := "+"
		return Resolved
	}
	Plan := _LLM_Menu_PrepareNavHotkeys(_TACC_Menu("", ""), 0, 0, 0, 0, Azerty)["plan"]
	for Index, Spec in _TACC_NativeSpecs("", "")
		AssertEqual(Spec, Plan[Index]["native_spec"])
}
Test("AI tab accept: a digit binding is the digit-row key on every layout (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_DigitsAreKeys))





; ==============================
; ==============================
; ======= 5/ Publication =======
; ==============================
; ==============================

; The live state the publication may change, as one comparable list.
_TACC_Live() {
	return [Features, _LLM_Menu, _LLM_Menu_NavHotkeysBound, _LLM_Menu_NavActiveSlot]
}

_TACC_PublicationRefusals() {
	global _LLM_Menu_NavSlotPlans
	Commits := []
	Committed := false
	Commit(Args*) {
		Commits.Push(Args)
		return Committed
	}
	_TACC_Hook(LLM_NavEventOwner_CommitPlan, Commit)
	Menu := _TACC_Menu("alt", "")
	Plan := _TACC_Plan("alt", "")
	Before := _TACC_Live()
	Refuse(Label, Owner, CandidateFeatures := Map(), CandidateMenu := Menu) {
		AssertEqual(false, _LLM_Menu_PublishPreparedNavCandidate(CandidateFeatures, CandidateMenu, Owner), Label)
		_TACC_AssertArgs(Before, _TACC_Live(), Label . ": live state")
		AssertEqual(0, A_IsCritical, Label . ": Critical")
	}
	_LLM_Menu_NavSlotPlans := Map(1, Plan, 3, Plan)
	Good := Map("slot", 1, "plan", Plan)
	Refuse("features that are no map", Good, [])
	Refuse("a menu that is no map", Good, , [])
	Refuse("an owner that is no map", [])
	Refuse("no owner", 0)
	Refuse("an owner without a slot", Map("plan", Plan))
	Refuse("an owner without a plan", Map("slot", 1))
	Refuse("a slot that does not exist", Map("slot", 3, "plan", Plan))
	Refuse("a slot that was never prepared", Map("slot", 2, "plan", Plan))
	Refuse("another plan than the slot's", Map("slot", 1, "plan", Plan.Clone()))
	Refuse("a plan of another setting", Good, , _TACC_Menu("ctrl", ""))
	Native := (Generation) => Map("slot", 1, "plan", Plan, "native_owner", true, "native_generation", Generation)
	Committed := true
	for Generation in [0, -1, "5", 1.0]
		Refuse("generation " . Generation, Native(Generation))
	Refuse("no generation", Map("slot", 1, "plan", Plan, "native_owner", true))
	AssertEqual(0, Commits.Length, "no refusal so far reaches the native owner")
	Committed := false
	Refuse("a commit the native owner refused", Native(1))
	_TACC_AssertArgs([1], Commits[1], "the generation is committed")
}
Test("AI tab accept: a refused publication changes nothing (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_PublicationRefusals))

_TACC_Publication() {
	global _LLM_Menu_NavSlotPlans
	Commits := []
	Levels := []
	Commit(Args*) {
		Commits.Push(Args)
		Levels.Push(A_IsCritical)
		return true
	}
	_TACC_Hook(LLM_NavEventOwner_CommitPlan, Commit)
	Plan := _TACC_Plan("alt", "")
	Other := _TACC_Plan("alt", "")
	_LLM_Menu_NavSlotPlans := Map(1, Plan, 2, Other)
	for Row in [[1, Plan, false, 0], [2, Other, false, 25], [1, Plan, true, 0], [2, Other, true, 25]] {
		NewFeatures := Map()
		NewMenu := _TACC_Menu("alt", "")
		Owner := Map("slot", Row[1], "plan", Row[2])
		if Row[3]
			Owner["native_owner"] := true, Owner["native_generation"] := 1
		Critical(Row[4] ? Row[4] : "Off")
		Result := _LLM_Menu_PublishPreparedNavCandidate(NewFeatures, NewMenu, Owner)
		Level := A_IsCritical
		Critical("Off")
		AssertEqual(true, Result)
		AssertEqual(Row[4], Level, "the caller's Critical is restored")
		_TACC_AssertArgs([NewFeatures, NewMenu, Row[2], Row[1]], _TACC_Live(), "live state")
		AssertEqual(Row[3] ? 1 : 0, Commits.Length, "the native owner commits only its own plan")
		if Row[3]
			_TACC_AssertArgs([1], Commits.Pop(), "the committed generation")
	}
	AssertTrue(Levels[1] != 0, "the native commit and the live state change as one")
}
Test("AI tab accept: a publication changes the settings, the menu and the keys as one (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_Publication))





; ==========================
; ==========================
; ======= 6/ Binding =======
; ==========================
; ==========================

_TACC_BindForwards() {
	global _LLM_Menu, _LLM_Menu_NavHotkeysBound, _LLM_Menu_NavActiveSlot
	Prepared := []
	Checked := []
	Plan := []
	Answer := Map("plan", Plan, "slot", 2)
	Prepare(Args*) {
		Prepared.Push(Args)
		return Answer
	}
	_TACC_Hook(_LLM_Menu_PrepareNavHotkeys, Prepare)
	_TACC_Spy(_LLM_Menu_NavPlanIsValid, Checked, true)
	Args := [Map(), {}, {}, {}, {}, {}, {}]
	AssertEqual(true, LLM_Menu_BindNavHotkeys(Args*))
	_TACC_AssertArgs(Args, Prepared.Pop(), "the preparation")
	_TACC_AssertArgs([Plan, Args[1]], Checked.Pop(), "the last check")
	AssertEqual(Plan, _LLM_Menu_NavHotkeysBound)
	AssertEqual(2, _LLM_Menu_NavActiveSlot)
	_LLM_Menu := Map()
	for Menu in [0, "menu"] {
		LLM_Menu_BindNavHotkeys(Menu)
		_TACC_AssertArgs([Menu, 0, 0, 0, 0, 0, 0], Prepared.Pop(), "the preparation by default")
		_TACC_AssertArgs([Plan, _LLM_Menu], Checked.Pop(), "the live menu is checked by default")
	}
	Bound := _LLM_Menu_NavHotkeysBound := []
	for Refused in [false, 0, [], "owner"] {
		Answer := Refused
		AssertEqual(false, LLM_Menu_BindNavHotkeys(Args*))
		AssertEqual(Bound, _LLM_Menu_NavHotkeysBound, "without an owner nothing is bound")
	}
	AssertEqual(0, Checked.Length, "without an owner there is no plan to check")
}
Test("AI tab accept: a binding prepares with every seam and checks its plan (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_BindForwards))

_TACC_BindOutcomes() {
	global _LLM_Menu_NavHotkeysBound, _LLM_Menu_NavActiveSlot, _LLM_Menu_NavLastRefusal
	Mismatch := "Navigation hotkeys rejected: the prepared plan no longer matches its owner."
	Uncommitted := "Navigation event owner refused to commit the prepared plan."
	Owner := 0
	Valid := true
	Committed := true
	Commits := []
	Levels := []
	Commit(Args*) {
		Commits.Push(Args)
		Levels.Push(A_IsCritical)
		return Committed
	}
	_TACC_Hook(_LLM_Menu_PrepareNavHotkeys, (*) => Owner)
	_TACC_Hook(_LLM_Menu_NavPlanIsValid, (*) => Valid)
	_TACC_Hook(LLM_NavEventOwner_CommitPlan, Commit)
	; [native owner, generation, plan valid, commit accepted, refusal, cause, commits]
	Rows := [
		[false, 0, true, false, "", "", 0],
		[false, 0, false, true, Mismatch, "invalid", 0],
		[true, 1, true, true, "", "", 1],
		[true, 1, false, true, Mismatch, "invalid", 0],
		[true, 1, true, false, Uncommitted, "external", 1],
		[true, 0, true, true, Mismatch, "invalid", 0],
		[true, -1, true, true, Mismatch, "invalid", 0],
		[true, "5", true, true, Mismatch, "invalid", 0],
		[true, 1.0, true, true, Mismatch, "invalid", 0],
		[true, "absent", true, true, Mismatch, "invalid", 0]]
	for Level in [0, 25] {
		for Index, Row in Rows {
			Label := "row " . Index . ", Critical " . Level
			Owner := Map("plan", [], "slot", 2)
			if Row[1]
				Owner["native_owner"] := true
			if Row[2] != "absent"
				Owner["native_generation"] := Row[2]
			Valid := Row[3]
			Committed := Row[4]
			Commits := []
			OldPlan := _LLM_Menu_NavHotkeysBound := []
			_LLM_Menu_NavActiveSlot := 1
			_LLM_Menu_NavLastRefusal := 0
			Logs := []
			Critical(Level ? Level : "Off")
			Result := LLM_Menu_BindNavHotkeys(0, 0, 0, (Args*) => Logs.Push(Args))
			After := A_IsCritical
			Critical("Off")
			AssertEqual(Level, After, Label . ": the caller's Critical is restored")
			AssertEqual(Row[5] == "", Result, Label)
			AssertEqual(Row[7], Commits.Length, Label . ": commits")
			if Commits.Length
				_TACC_AssertArgs([1], Commits[1], Label . ": the committed generation")
			AssertEqual(Row[5] == "" ? Owner["plan"] : OldPlan, _LLM_Menu_NavHotkeysBound, Label . ": the bound plan")
			AssertEqual(Row[5] == "" ? 2 : 1, _LLM_Menu_NavActiveSlot, Label . ": the active slot")
			AssertEqual(Row[5] == "" ? 0 : 1, Logs.Length, Label . ": logs")
			if Row[5] == "" {
				AssertEqual(0, _LLM_Menu_NavLastRefusal, Label . ": no refusal")
				continue
			}
			_TACC_AssertArgs([Row[5]], Logs[1], Label . ": the log")
			AssertEqual(Row[6], _LLM_Menu_NavLastRefusal["kind"], Label . ": the cause")
		}
	}
	for Seen in Levels
		AssertTrue(Seen != 0, "the commit and the bound plan change as one")
}
Test("AI tab accept: a binding is live only after its owner committed it (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_BindOutcomes))
