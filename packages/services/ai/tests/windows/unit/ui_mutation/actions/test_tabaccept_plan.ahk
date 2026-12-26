; tests/unit/ai/ui_mutation/test_tabaccept_plan.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: navigation binding plan
; DESCRIPTION:
; The twelve bindings a modifier setting gives, every way a prepared plan can be
; wrong, the plan indexes, and the native steps that bind, undo and close one.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Building a plan =======
; ==================================
; ==================================

; A US keyboard, with one more named key (11) for a plan that is too long.
_TACC_UsKey(Key) {
	static Codes := Map("up", 0x148, "down", 0x150, "11", 0x57)
	if Codes.Has(Key)
		return Map("axis", "sc", "code", Codes[Key], "implicit_modifiers", "")
	if RegExMatch(Key, "^[0-9]$")
		return Map("axis", "vk", "code", Ord(Key), "implicit_modifiers", "")
	return false
}

_TACC_Menu(Nav, Val) {
	return Map("nav_modifiers", Nav, "val_modifiers", Val)
}

; A complete plan with its physical identities, as the preparation attaches them.
_TACC_Plan(Nav, Val) {
	Plan := _LLM_Menu_BuildNavBindingPlan(_TACC_Menu(Nav, Val))["plan"]
	AssertTrue(_LLM_Menu_AttachPlanPhysicalIdentities(Plan, _TACC_UsKey), "the fixture plan must resolve")
	return Plan
}

; The native spelling of the twelve bindings under two prefixes, in plan order.
_TACC_NativeSpecs(NavPrefix, ValPrefix) {
	Specs := ["~" . NavPrefix . "up", "~" . NavPrefix . "down"]
	Loop 9
		Specs.Push(ValPrefix . "vk3" . A_Index)
	Specs.Push(ValPrefix . "vk30")
	return Specs
}

_TACC_Join(Items) {
	Text := ""
	for Item in Items
		Text .= (A_Index == 1 ? "" : " ") . Item
	return Text
}

_TACC_BuiltPlan() {
	Built := _LLM_Menu_BuildNavBindingPlan(_TACC_Menu("alt", "ctrl+shift"))
	AssertEqual(3, Built.Count)
	AssertEqual("!", Built["nav_prefix"])
	AssertEqual("^+", Built["val_prefix"])
	Specs := ["~!Up", "~!Down", "^+1", "^+2", "^+3", "^+4", "^+5", "^+6", "^+7", "^+8", "^+9", "^+0"]
	Plan := Built["plan"]
	AssertEqual(12, Plan.Length)
	Cycles := []
	Jumps := []
	_TACC_Spy(_LLM_Nav_Cycle, Cycles, 0)
	_TACC_Spy(_LLM_Nav_Jump, Jumps, 0)
	for Index, Entry in Plan {
		AssertEqual(4, Entry.Count)
		AssertEqual(Specs[Index], Entry["spec"], "binding " . Index)
		AssertEqual(Index <= 2 ? 0 : Index - 2, Entry["jump_idx"], Specs[Index] . ": its slot")
		AssertEqual("", Entry["native_id"], "the identity is attached later")
		Entry["callback"].Call("hotkey name")
		if Index <= 2
			_TACC_AssertArgs([Index == 1 ? -1 : 1], Cycles.Pop(), Specs[Index])
		else
			_TACC_AssertArgs([Index - 2], Jumps.Pop(), Specs[Index])
		AssertEqual(0, Cycles.Length + Jumps.Length, Specs[Index] . ": one action")
	}
	for Menu in [0, _TACC_Menu("crtl", ""), _TACC_Menu("", "crtl")]
		AssertEqual(false, _LLM_Menu_BuildNavBindingPlan(Menu), "refused modifiers give no plan")
}
Test("AI tab accept: a modifier setting gives twelve exact bindings (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_BuiltPlan))

_TACC_RecordDefaults() {
	Record := _LLM_Menu_NavBindingRecord("^1")
	AssertEqual(4, Record.Count)
	AssertEqual("^1", Record["spec"])
	AssertEqual(0, Record["callback"])
	AssertEqual(0, Record["jump_idx"])
	AssertEqual("", Record["native_id"])
}
Test("AI tab accept: a binding record starts without an action or a slot (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_RecordDefaults))





; ====================================
; ====================================
; ======= 2/ Validating a plan =======
; ====================================
; ====================================

; Asserts that Poison alone turns a valid plan into a refused one.
_TACC_Poisoned(Label, Poison) {
	Menu := _TACC_Menu("alt", "")
	Plan := _TACC_Plan("alt", "")
	AssertEqual(true, _LLM_Menu_NavPlanIsValid(Plan, Menu), Label . ": the plan starts valid")
	Replacement := Poison(Plan)
	AssertEqual(false, _LLM_Menu_NavPlanIsValid(IsObject(Replacement) ? Replacement : Plan, Menu), Label)
}

_TACC_InvalidPlans() {
	; Every binding, each field: a wrong or absent value refuses the whole plan.
	Loop 12 {
		Index := A_Index
		Set(Key, Value) {
			return (Plan) => (Plan[Index][Key] := Value, 0)
		}
		Drop(Key) {
			return (Plan) => (Plan[Index].Delete(Key), 0)
		}
		Slot := Index <= 2 ? 0 : Index - 2
		Label := "binding " . Index . ": "
		_TACC_Poisoned(Label . "another slot", Set("jump_idx", Slot + 1))
		_TACC_Poisoned(Label . "a text slot", Set("jump_idx", String(Slot)))
		_TACC_Poisoned(Label . "no slot", Drop("jump_idx"))
		_TACC_Poisoned(Label . "a callback that cannot run", Set("callback", "callback"))
		_TACC_Poisoned(Label . "no callback", Drop("callback"))
		_TACC_Poisoned(Label . "another spec", Set("spec", "^F1"))
		_TACC_Poisoned(Label . "no spec", Drop("spec"))
		_TACC_Poisoned(Label . "no descriptor", Drop("descriptor"))
		_TACC_Poisoned(Label . "another identity", Set("native_id", "f1"))
		_TACC_Poisoned(Label . "a hole", (Plan) => (Plan.Delete(Index), 0))
		_TACC_Poisoned(Label . "not a record", (Plan) => (Plan[Index] := "~!Up", 0))
	}
	; The descriptor compares a lower-case spec, so only the plan sees the case.
	_TACC_Poisoned("the case of an arrow", (Plan) => (Plan[1]["spec"] := "~!up", 0))
	_TACC_Poisoned("two bindings exchanged", (Plan) => (Entry := Plan[1], Plan[1] := Plan[2], Plan[2] := Entry, 0))
	_TACC_Poisoned("eleven bindings", (Plan) => (Plan.Pop(), 0))
	_TACC_Poisoned("no binding", (*) => [])
	_TACC_Poisoned("not an array", (*) => Map())
}
Test("AI tab accept: one wrong field refuses the whole plan (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_InvalidPlans))

; The thirteenth binding is the one the pattern of the digits would continue to,
; complete in itself: only the length refuses it.
_TACC_PlanTooLong() {
	Poison(Plan) {
		Entry := _LLM_Menu_NavBindingRecord("11", (*) => 0, 11)
		Extra := [Entry]
		AssertTrue(_LLM_Menu_AttachPlanPhysicalIdentities(Extra, _TACC_UsKey))
		AssertTrue(_LLM_Menu_PlanEntryDescriptorIsValid(Entry), "the extra binding is well formed")
		Plan.Push(Entry)
		return 0
	}
	_TACC_Poisoned("thirteen bindings", Poison)
}
Test("AI tab accept: a plan holds twelve bindings, not one more (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_PlanTooLong))

; Two bindings on one physical key, each complete in itself.
_TACC_DuplicateOwners() {
	Rebind(Plan, Index, Resolver) {
		Entry := Plan[Index]
		Descriptor := HotkeyRegistrarResolvedNativeDescriptor(Entry["spec"], Resolver)
		Entry["descriptor"] := Descriptor
		Entry["native_spec"] := Descriptor["native_spec"]
		Entry["native_id"] := _LLM_Menu_NavNativeIdentity(Descriptor["native_spec"])
		Entry["physical_id"] := Descriptor["identity"]
		AssertTrue(_LLM_Menu_PlanEntryDescriptorIsValid(Entry), "the binding itself is well formed")
		return 0
	}
	UpCode := (*) => Map("axis", "sc", "code", 0x148, "implicit_modifiers", "")
	DigitOne := (*) => Map("axis", "vk", "code", 0x31, "implicit_modifiers", "")
	_TACC_Poisoned("Down on the key of Up", (Plan) => Rebind(Plan, 2, UpCode))
	_TACC_Poisoned("0 on the key of 1", (Plan) => Rebind(Plan, 12, DigitOne))
}
Test("AI tab accept: two bindings never share a physical key (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_DuplicateOwners))

_TACC_PlanBelongsToItsMenu() {
	Plan := _TACC_Plan("alt", "")
	for Menu in [_TACC_Menu("ctrl", ""), _TACC_Menu("alt", "ctrl"), _TACC_Menu("crtl", ""), 0]
		AssertEqual(false, _LLM_Menu_NavPlanIsValid(Plan, Menu), "the plan is another setting's")
	AssertEqual(true, _LLM_Menu_NavPlanIsValid(Plan, _TACC_Menu("alt", "")))
}
Test("AI tab accept: a plan is valid only for the setting it was built from (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_PlanBelongsToItsMenu))





; ===========================================
; ===========================================
; ======= 3/ Indexes and native steps =======
; ===========================================
; ===========================================

_TACC_Indexes() {
	A := Map("native_id", "a"), B := Map("native_id", "b"), C := Map("native_id", "c")
	NewB := Map("native_id", "b")
	Index := _LLM_Menu_NavBindingIndex([B, A, NewB])
	AssertEqual(2, Index.Count)
	AssertEqual(A, Index["a"])
	AssertEqual(NewB, Index["b"], "the last binding of an identity wins")
	AssertEqual(0, _LLM_Menu_NavBindingIndex([]).Count)
	Merged := _LLM_Menu_NavBindingUnion([B, A], [NewB, C])
	_TACC_AssertArgs([A, NewB, C], Merged, "the union holds each identity once, the later plan's")
	AssertEqual(0, _LLM_Menu_NavBindingUnion().Length)
	AssertEqual(0, _LLM_Menu_NavBindingUnion([], []).Length)
}
Test("AI tab accept: plan indexes keep one binding per identity (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_Indexes))

_TACC_DisableIfPresent() {
	Calls := []
	Failure := 0
	Off(Args*) {
		Calls.Push(Args)
		if Failure
			throw Failure
	}
	for Row in [[0, true], [TargetError("missing"), true], [Error("refused"), false], [OSError(5), false]] {
		Failure := Row[1]
		AssertEqual(Row[2], _LLM_Menu_NavDisableIfPresent("^1", Off))
		AssertEqual(1, Calls.Length, "one native call")
		_TACC_AssertArgs(["^1", "Off"], Calls.Pop(), "disable")
	}
}
Test("AI tab accept: a binding that is already absent counts as disabled (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_DisableIfPresent))

_TACC_CloseHotIf() {
	Failures := 0
	Closes := []
	Resets := []
	Close(Args*) {
		Closes.Push(Args.Length)
		if Closes.Length <= Failures
			throw Error("injected close failure")
	}
	Reset(Args*) {
		Resets.Push(Args.Length)
		if Failures == 3
			throw Error("injected reset failure")
	}
	for Row in [[0, 1, 0], [1, 2, 0], [2, 2, 1]] {
		Failures := Row[1]
		Closes := []
		Resets := []
		AssertEqual(true, _LLM_Menu_NavCloseHotIf(Close, Reset), Failures . " failures: closed")
		AssertEqual(Row[2], Closes.Length, Failures . " failures: attempts")
		AssertEqual(Row[3], Resets.Length, Failures . " failures: resets")
	}
	Failures := 3
	Closes := []
	Resets := []
	_TACC_AssertError(Error, "Navigation HotIf reset could not be proven", "injected reset failure",
		"_LLM_Menu_NavCloseHotIf",
		() => _LLM_Menu_NavCloseHotIf(Close, Reset))
	AssertEqual(2, Closes.Length)
	AssertEqual(1, Resets.Length)
	AssertEqual(0, Resets[1], "the reset names no criterion")
	AssertEqual(0, Closes[1], "the close names no criterion")
}
Test("AI tab accept: the hotkey criterion is closed in two attempts, then one reset (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_CloseHotIf))

_TACC_RestorePlan() {
	Events := []
	Fails := Map()
	Native(Spec, Action, Mode := "") {
		Event := (Action is String ? Action : Mode . ":" . Action.Call()) . " " . Spec
		Events.Push(Event)
		if Fails.Has(Event)
			throw Fails[Event]
	}
	Entry(Id, Tag) {
		return Map("native_id", Id, "native_spec", "~" . Id, "callback", (*) => Tag)
	}
	OldPlan := [Entry("a", "old"), Entry("b", "old")]
	Candidate := [Entry("c", "new"), Entry("a", "new"), Entry("d", "new")]
	Expected := "Off ~c Off ~d On:old ~a On:old ~b"
	for Row in [
			["", 0, true],
			["Off ~c", TargetError("missing"), true],
			["Off ~c", Error("refused"), false],
			["Off ~d", Error("refused"), false],
			["On:old ~a", Error("refused"), false],
			["On:old ~b", TargetError("missing"), false]] {
		Events := []
		Fails := Map(Row[1], Row[2])
		AssertEqual(Row[3], _LLM_Menu_RestoreNavBindingPlan(OldPlan, Candidate, Native), "failure at '" . Row[1] . "'")
		AssertEqual(Expected, _TACC_Join(Events), "a failure at '" . Row[1] . "' never stops the restoration")
	}
}
Test("AI tab accept: a restoration removes the new keys and binds every old one (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_RestorePlan))

_TACC_RefusalRecord() {
	global _LLM_Menu_NavLastRefusal, LLM_NAV_REFUSAL_EXTERNAL, LLM_NAV_REFUSAL_INVALID
	Logged := []
	Seen := []
	_TACC_Spy(LoggerError, Logged, 0)
	for Kind in [LLM_NAV_REFUSAL_EXTERNAL, LLM_NAV_REFUSAL_INVALID] {
		_LLM_Menu_LogNavBindingFailure("cause " . Kind, (Args*) => Seen.Push(Args), Kind)
		_TACC_AssertArgs(["cause " . Kind], Seen.Pop(), Kind . ": the given log")
		AssertEqual(2, _LLM_Menu_NavLastRefusal.Count)
		AssertEqual(Kind, _LLM_Menu_NavLastRefusal["kind"])
		AssertEqual("cause " . Kind, _LLM_Menu_NavLastRefusal["detail"])
	}
	Broken(*) {
		throw Error("injected log failure")
	}
	_LLM_Menu_LogNavBindingFailure("kept", Broken, LLM_NAV_REFUSAL_EXTERNAL)
	AssertEqual("kept", _LLM_Menu_NavLastRefusal["detail"], "a log that fails does not hide the refusal")
	AssertEqual(0, Logged.Length, "a given log replaces the driver's")
	_LLM_Menu_LogNavBindingFailure("written", 0, LLM_NAV_REFUSAL_INVALID)
	AssertEqual(1, Logged.Length)
	_TACC_AssertArgs(["LLM", "{1}", "written"], Logged[1], "the driver's log")
	; A closure does not keep the loop variable, so each cause is bound.
	for Kind in ["", "other", "External"]
		_TACC_AssertError(ValueError, "A navigation binding refusal must name its cause.", Kind,
			"_LLM_Menu_LogNavBindingFailure",
			_LLM_Menu_LogNavBindingFailure.Bind("unnamed", 0, Kind))
	_TACC_AssertError(ValueError, "A navigation binding refusal must name its cause.", "", "_LLM_Menu_LogNavBindingFailure",
		() => _LLM_Menu_LogNavBindingFailure("unnamed"))
	AssertEqual("written", _LLM_Menu_NavLastRefusal["detail"], "an unnamed cause is not recorded")
	AssertEqual(1, Logged.Length, "nor logged")
}
Test("AI tab accept: a refusal is recorded with its cause and logged once (tabaccept-mutation)",
	_TACC_With.Bind(_TACC_RefusalRecord))
