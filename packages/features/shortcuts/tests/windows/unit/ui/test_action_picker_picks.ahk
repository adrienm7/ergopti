; tests/unit/shortcuts/ui/test_action_picker_picks.ahk

; ==============================================================================
; MODULE: Action Picker Pick Guard Tests
; DESCRIPTION:
; A pick assigns once: a second click during the assignment, a pick a slot or a
; program choice cannot take, and the page's request for a new workflow.
; ==============================================================================

#Requires AutoHotkey v2.0

_TAPMC_Twice(F) {
	global _ActPickWeb_OnConfirm
	Calls := [], Second := []
	Take(Id) {
		Calls.Push(Id)
		if Calls.Length == 1
			Second.Push(_ActPickWeb_Confirm("other_action"))
		return 1
	}
	_ActPickWeb_OnConfirm := Take
	AssertTrue(_ActPickWeb_Confirm("first_action"))
	AssertFalse(Second[1], "a pick arriving while one is being assigned is refused")
	AssertEqual(1, Calls.Length, "only the first pick is assigned")
}
Test("action picker picks: a second pick during the assignment is refused (action-picker-ui-picks)",
	(*) => TAPW_With(TAPW_Scope(), _TAPMC_Twice))

_TAPMC_SlotRefusals(F) {
	global _ActPickWeb_OnConfirm, _ActPickWeb_AfterClose, _ActPickWeb_ResetDone
	Calls := [], After := []
	Take := (Id) => (Calls.Push(Id), 1)
	_ActPickWeb_AfterClose := (Id) => After.Push(Id)
	for Row in [[Take, true, false], [Take, false, true], [0, false, false], ["", false, false]] {
		_ActPickWeb_OnConfirm := Row[1]
		AssertFalse(_ActPickWeb_Confirm("send_text", Row[2], "value", Row[3], false), "case " . A_Index)
	}
	AssertEqual(0, Calls.Length, "a refused slot pick saves nothing")
	AssertEqual(0, After.Length)
	AssertFalse(_ActPickWeb_ResetDone, "the slot picker stays open")
	AssertEqual(0, F.Logged("ERROR", "ERROR"), "a refusal is not a failed save")
	AssertEqual(0, F.Logged("WARNING", "WARNING"))
}
Test("action picker picks: a slot takes no parameter and needs a caller (action-picker-ui-picks)",
	(*) => TAPW_With(TAPW_Scope(), _TAPMC_SlotRefusals))

; A discovery session over passive ports.
_TAPMC_Owner() {
	global _SharedDir
	Raw := FSReadUtf8ExactBounded(_SharedDir . "\shortcuts\data\actions\program_providers.json", 65536)
	return ProgramProviderSession(Raw, Map("route", (*) => false, "identity", (*) => 0,
		"interpreter", (*) => 0, "list", (*) => 0, "retire", (*) => true))
}

_TAPMC_Provider(F) {
	global _ActPickWeb_OnConfirm, _ActPickWeb_ProgramOwner
	Calls := [], Resolved := []
	_ActPickWeb_OnConfirm := (Id) => (Calls.Push(Id), 1)
	Owner := _TAPMC_Owner()
	Owner.DefineProp("Resolve", {Call: (Self, Key, Arguments) => (Resolved.Push(Key), "value")})
	Choice := Map("key", "1:1", "arguments", [])
	for Row in [["send_text", Choice, Owner], ["run_program", false, Owner], ["run_program", Choice, 0]] {
		_ActPickWeb_ProgramOwner := Row[3]
		AssertFalse(_ActPickWeb_Confirm(Row[1], false, "", true, Row[2]), "case " . A_Index)
	}
	AssertEqual(0, Resolved.Length, "nothing is resolved for an unusable choice")
	AssertEqual(0, Calls.Length)
	AssertEqual(0, F.Logged("ERROR", "ERROR"), "it is refused, not failed")
}
Test("action picker picks: an unusable program choice is refused quietly (action-picker-ui-picks)",
	(*) => TAPW_With(TAPW_Scope(), _TAPMC_Provider))

_TAPMC_Defaults(F) {
	global _ActPickWeb_OnConfirm, _GesturePickedParameter, _ActPickWeb_ResetDone
	Seen := []
	Take(Id) {
		global _GesturePickedParameter
		Seen.Push(_GesturePickedParameter)
		return 1
	}
	_ActPickWeb_OnConfirm := Take
	AssertTrue(_ActPickWeb_Confirm("send_text"))
	AssertEqual("", Seen[1], "a plain pick offers no parameter: the usual prompt asks for it")
	_ActPickWeb_OnConfirm := Take, _ActPickWeb_ResetDone := false
	AssertTrue(_ActPickWeb_Confirm("send_text", true))
	AssertEqual("", Seen[2]["value"], "a collected value that was not given is empty")
}
Test("action picker picks: a pick carries only the value it was given (action-picker-ui-picks)",
	(*) => TAPW_With(TAPW_Scope(), _TAPMC_Defaults))

; The workflow store and editor window, passive. Body receives the opened pages.
_TAPMC_WithWorkflows(Body, Fixture) {
	Owner := WorkflowsModule.Owner
	TryOpen := WebViewHost.GetOwnPropDesc("TryOpen")
	Opened := []
	WorkflowsModule.Owner := {base: WorkflowOwner.Prototype,
		Store: {Load: (Self) => Map("workflows", [Map("id", "old")])}}
	WebViewHost.DefineProp("TryOpen", {Call: (Self, Name, Options) => (Opened.Push(Name), {})})
	try TAPW_With(Fixture, (F) => Body.Call(F, Opened))
	finally {
		WorkflowEditorSettleCreation(Map("workflows", [Map("id", "drain")]))
		WorkflowsModule.Owner := Owner
		WebViewHost.DefineProp("TryOpen", TryOpen)
	}
}

_TAPMC_Message(F, Opened) {
	global _ActPickWeb_Gui
	AssertTrue(F.Open())
	Args := {}
	Args.DefineProp("TryGetWebMessageAsString", {Call: (Self) => '{"action":"new_workflow"}'})
	F.Browser.MessageHandler.Call(F.Browser, Args)
	TAPW_Drain()
	AssertEqual(0, _ActPickWeb_Gui, "the picker gives way to the editor")
	AssertEqual(1, Opened.Length, "the workflow editor opens")
	AssertEqual("user_workflows", Opened[1])
}
Test("action picker picks: the page's new workflow request opens the editor (action-picker-ui-picks)",
	(*) => _TAPMC_WithWorkflows(_TAPMC_Message, TAPW_Host()))

; The discovery notes whether its session was already torn down when retired.
_TAPMC_Watched(Seen) {
	global _ActPickWeb_ProgramOwner
	Note(Self) {
		global _ActPickWeb_ResetDone
		Seen.Push(_ActPickWeb_ResetDone)
		return true
	}
	_ActPickWeb_ProgramOwner := _TAPMC_Owner()
	_ActPickWeb_ProgramOwner.DefineProp("Invalidate", {Call: Note})
}

_TAPMC_RetiredFirst(F, Opened) {
	global _ActPickWeb_OnConfirm, _ActPickWeb_AfterClose, _ActPickWeb_ResetDone
	Seen := []
	_ActPickWeb_OnConfirm := (Id) => 1
	_TAPMC_Watched(Seen)
	AssertTrue(_ActPickWeb_NewWorkflow())
	AssertEqual(1, Seen.Length)
	AssertFalse(Seen[1], "the discovery is retired before the editor's picker is torn down")

	_ActPickWeb_ResetDone := false
	_ActPickWeb_OnConfirm := (Id) => 1, _ActPickWeb_AfterClose := (Id) => 0
	_TAPMC_Watched(Seen)
	AssertTrue(_ActPickWeb_Confirm("send_text"))
	AssertEqual(2, Seen.Length)
	AssertFalse(Seen[2], "and before a saved slot pick closes its picker")
}
Test("action picker picks: discovery is retired before the picker closes (action-picker-ui-picks)",
	(*) => _TAPMC_WithWorkflows(_TAPMC_RetiredFirst, TAPW_Scope()))
