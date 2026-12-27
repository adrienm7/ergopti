; tests/unit/shortcuts/ui/test_action_picker_confirm.ahk

; ==============================================================================
; MODULE: Action Picker Confirmation Tests
; DESCRIPTION:
; What a pick assigns, when the picker stays open instead, how a slot commits
; while the window is still shown, and how a new workflow is bound.
; ==============================================================================

#Requires AutoHotkey v2.0

; A headless open session holding one caller.
_TAPC_Session(Callback, After := 0) {
	global _ActPickWeb_OnConfirm, _ActPickWeb_AfterClose, _ActPickWeb_ResetDone
	_ActPickWeb_OnConfirm := Callback, _ActPickWeb_AfterClose := After, _ActPickWeb_ResetDone := false
}

_TAPC_Slot(F) {
	global _ActPickWeb_ResetDone, _ActPickWeb_Confirming
	Events := []
	Commit(Id) {
		global _ActPickWeb_ResetDone
		Events.Push("commit " . Id . (_ActPickWeb_ResetDone ? " closed" : " open"))
		return 1
	}
	After(Id) {
		global _ActPickWeb_ResetDone
		Events.Push("after " . Id . (_ActPickWeb_ResetDone ? " closed" : " open"))
	}
	for Id in ["layer", "__native__"] {
		_TAPC_Session(Commit, After)
		AssertTrue(_ActPickWeb_Confirm(Id))
		AssertFalse(_ActPickWeb_Confirming)
	}
	AssertEqual("commit layer open", Events[1], "the slot commits while its window is open")
	AssertEqual("after layer closed", Events[2], "its next step runs once the window has gone")
	AssertEqual("commit  open", Events[3])
	AssertEqual("after  closed", Events[4])

	Refused := []
	Asked(Id) {
		Refused.Push(Id)
		return 1
	}
	_TAPC_Session(Asked, After)
	AssertFalse(_ActPickWeb_Confirm("layer", true, "x"), "a slot takes no value")
	AssertFalse(_ActPickWeb_Confirm("layer", false, "", true, Map()), "nor a program choice")
	for Callback in [0, ""] {
		_TAPC_Session(Callback, After)
		AssertFalse(_ActPickWeb_Confirm("layer"))
	}
	AssertEqual(0, Refused.Length)
	AssertFalse(_ActPickWeb_ResetDone)
	AssertEqual(4, Events.Length)
}
Test("action picker confirm: a slot commits before it closes (action-picker-ui-confirm)",
	(*) => TAPW_With(TAPW_Scope(), _TAPC_Slot))

_TAPC_SlotRefused(F) {
	global _ActPickWeb_ResetDone
	Afters := []
	Failing(Id) {
		throw Error("disk full")
	}
	for Commit in [(Id) => 0, (Id) => "1", (Id) => 2, (Id) => "", Failing] {
		_TAPC_Session(Commit, (Id) => Afters.Push(Id))
		AssertFalse(_ActPickWeb_Confirm("layer"), "only the integer 1 means committed")
		AssertFalse(_ActPickWeb_ResetDone, "a refused pick keeps the picker open")
	}
	AssertEqual(0, Afters.Length)
	AssertTrue(F.Logged("WARNING", "The pick 'layer' was refused. The picker stays open.") > 0)
	AssertEqual(1, F.Logged("ERROR", "The pick 'layer' could not be saved: disk full. The picker stays open."))

	; The commit itself closed the picker: the next step is not run for it.
	Closing(Id) {
		_ActPickWeb_Close()
		return 1
	}
	_TAPC_Session(Closing, (Id) => Afters.Push(Id))
	AssertFalse(_ActPickWeb_Confirm("layer"))
	AssertEqual(0, Afters.Length)
}
Test("action picker confirm: a refused slot pick keeps the picker open (action-picker-ui-confirm)",
	(*) => TAPW_With(TAPW_Scope(), _TAPC_SlotRefused))

_TAPC_Ordinary(F) {
	global _ActPickWeb_ResetDone, _ActPickWeb_Confirming, _GesturePickedParameter
	Calls := []
	for Answer in [1, "", "0", 2] {
		_TAPC_Session(((Value) => (Id) => (Calls.Push(Id), Value))(Answer))
		AssertTrue(_ActPickWeb_Confirm("none"), "any answer but false closes: " . Answer)
		AssertTrue(_ActPickWeb_ResetDone)
	}
	_TAPC_Session((Id) => (Calls.Push(Id), 0))
	AssertFalse(_ActPickWeb_Confirm("none"))
	AssertFalse(_ActPickWeb_ResetDone)
	AssertEqual(1, F.Logged("WARNING", "Action picker confirmation was refused; the picker stays open."))
	AssertEqual(5, Calls.Length)

	for Callback in [0, ""] {
		_TAPC_Session(Callback)
		AssertFalse(_ActPickWeb_Confirm("none"), "nobody to assign to")
		AssertTrue(_ActPickWeb_ResetDone, "such a picker is closed")
	}
	_TAPC_Session((Id) => Calls.Push(Id))
	_ActPickWeb_Confirming := true
	AssertFalse(_ActPickWeb_Confirm("none"), "a second pick while one is assigned is dropped")
	AssertEqual(5, Calls.Length)
	AssertTrue(_ActPickWeb_Confirming, "the pick in flight keeps its guard")
	_ActPickWeb_Confirming := false
}
Test("action picker confirm: a pick closes unless the caller refuses it (action-picker-ui-confirm)",
	(*) => TAPW_With(TAPW_Scope(), _TAPC_Ordinary))

_TAPC_Throws(F) {
	global _ActPickWeb_ResetDone, _ActPickWeb_Confirming, _GesturePickedParameter
	Failing(Id) {
		throw ValueError("broken owner")
	}
	Raw(Id) {
		throw 41
	}
	for Callback in [Failing, Raw] {
		_TAPC_Session(Callback)
		AssertFalse(_ActPickWeb_Confirm("send_text", true, "v"))
		AssertFalse(_ActPickWeb_ResetDone, "a failed assignment keeps the picker open")
		AssertFalse(_ActPickWeb_Confirming, "and it can be retried")
		AssertEqual("", _GesturePickedParameter)
	}
	AssertEqual(1, F.Logged("ERROR", "Action picker confirmation failed (ValueError): broken owner."))
	AssertEqual(1, F.Logged("ERROR", "Action picker confirmation failed with a thrown Integer value."))
}
Test("action picker confirm: a failing assignment is logged and retried (action-picker-ui-confirm)",
	(*) => TAPW_With(TAPW_Scope(), _TAPC_Throws))

; The caller opened another picker: only its own session may be closed.
_TAPC_Replaced(F) {
	global _ActPickWeb_Gui, _ActPickWeb_OnConfirm
	Successor := (Id) => 1
	AssertTrue(F.Open(Map("confirm", (Id) => F.Open(Map("confirm", Successor)) && 1)))
	AssertTrue(_ActPickWeb_Confirm("none"))
	AssertTrue(IsObject(_ActPickWeb_Gui), "the successor stays open")
	AssertEqual(Successor, _ActPickWeb_OnConfirm)
}
Test("action picker confirm: a picker opened by the assignment survives it (action-picker-ui-confirm)",
	(*) => TAPW_With(TAPW_Host(), _TAPC_Replaced))

; A discovery session built with passive ports, its answers scripted.
_TAPC_Owner(Answer) {
	Raw := FSReadUtf8ExactBounded(_SharedDir . "\shortcuts\data\actions\program_providers.json", 65536)
	Owner := ProgramProviderSession(Raw, Map("route", (*) => false, "identity", (*) => 0,
		"interpreter", (*) => 0, "list", (*) => 0, "retire", (*) => true))
	Owner.DefineProp("Resolve", {Call: (Self, Key, Arguments) => Answer.Call()})
	return Owner
}

_TAPC_Provider(F) {
	global _ActPickWeb_ProgramOwner, _ActPickWeb_ResetDone, _ActPickWeb_SessionEpoch
	Calls := []
	Choice := Map("key", "1:1", "arguments", [])
	_TAPC_Session((Id) => Calls.Push(Id))
	_ActPickWeb_ProgramOwner := _TAPC_Owner(() => "value")
	AssertFalse(_ActPickWeb_Confirm("send_text", false, "", true, Choice), "only run_program takes a choice")
	AssertFalse(_ActPickWeb_Confirm("run_program", false, "", true, false), "an unreadable choice is refused")
	_ActPickWeb_ProgramOwner := 0
	AssertFalse(_ActPickWeb_Confirm("run_program", false, "", true, Choice), "no discovery, no choice")
	AssertEqual(0, Calls.Length)
	AssertFalse(_ActPickWeb_ResetDone)

	Browser := TAPW_Browser()
	global _ActPickWeb_WebView := Browser
	_ActPickWeb_ProgramOwner := _TAPC_Owner(() => false)
	AssertFalse(_ActPickWeb_Confirm("run_program", false, "", true, Choice))
	AssertEqual(1, Browser.Scripts.Length, "the page is told the choice no longer holds")
	AssertEqual("if(window.programProviderRefused)window.programProviderRefused()", Browser.Scripts[1])

	Replaced() {
		global _ActPickWeb_ProgramOwner
		_ActPickWeb_ProgramOwner := 0
		return "value"
	}
	_ActPickWeb_ProgramOwner := _TAPC_Owner(Replaced)
	AssertFalse(_ActPickWeb_Confirm("run_program", false, "", true, Choice), "a replaced discovery's value is refused")
	AssertEqual(2, Browser.Scripts.Length)

	Closed() {
		global _ActPickWeb_SessionEpoch
		_ActPickWeb_SessionEpoch += 1
		return "value"
	}
	_ActPickWeb_ProgramOwner := _TAPC_Owner(Closed)
	AssertFalse(_ActPickWeb_Confirm("run_program", false, "", true, Choice))
	AssertEqual(2, Browser.Scripts.Length, "a closed session's page is not spoken to")
	AssertEqual(0, Calls.Length)
}
Test("action picker confirm: a program choice must still hold (action-picker-ui-confirm)",
	(*) => TAPW_With(TAPW_Scope(), _TAPC_Provider))

; The workflow store and editor window, passive: the save is delivered by hand.
_TAPC_Workflows(Body) {
	Owner := WorkflowsModule.Owner
	TryOpen := WebViewHost.GetOwnPropDesc("TryOpen")
	Opened := []
	WorkflowsModule.Owner := {base: WorkflowOwner.Prototype,
		Store: {Load: (Self) => Map("workflows", [Map("id", "old")])}}
	WebViewHost.DefineProp("TryOpen", {Call: (Self, Name, Options) => (Opened.Push(Name), {})})
	try TAPW_With(TAPW_Scope(), (F) => Body.Call(F, Opened))
	finally {
		WorkflowEditorSettleCreation(Map("workflows", [Map("id", "drain")]))
		WorkflowsModule.Owner := Owner
		WebViewHost.DefineProp("TryOpen", TryOpen)
	}
}

_TAPC_NewWorkflow(F, Opened) {
	global _ActPickWeb_ResetDone
	for Pair in [[(Id) => 1, (Id) => 0], [0, 0], ["", 0]] {
		_TAPC_Session(Pair*)
		AssertFalse(_ActPickWeb_NewWorkflow(), "no workflow section for a slot or without a caller")
		AssertFalse(_ActPickWeb_ResetDone)
	}
	AssertEqual(0, Opened.Length)

	Bound := []
	Take(Id) {
		global _GesturePickedParameter
		Bound.Push({Id: Id, Parameter: _GesturePickedParameter})
	}
	_TAPC_Session(Take)
	AssertTrue(_ActPickWeb_NewWorkflow())
	AssertTrue(_ActPickWeb_ResetDone, "the picker gives way to the editor")
	AssertEqual(1, Opened.Length)
	AssertEqual("user_workflows", Opened[1])
	AssertEqual(1, F.Logged("INFO", "Action picker asked for a new workflow."))
	AssertEqual(0, Bound.Length, "nothing is bound before the save")
	WorkflowEditorSettleCreation(Map("workflows", [Map("id", "old"), Map("id", "fresh")]))
	AssertEqual(1, Bound.Length)
	AssertEqual("run_workflow", Bound[1].Id)
	AssertEqual("run_workflow", Bound[1].Parameter["action"])
	AssertEqual("fresh", Bound[1].Parameter["value"], "the slot that asked gets the workflow just created")
	AssertEqual("", _GesturePickedParameter)
}
Test("action picker confirm: a new workflow is bound to the asking slot (action-picker-ui-confirm)",
	(*) => _TAPC_Workflows(_TAPC_NewWorkflow))

_TAPC_BindFails(F) {
	global _GesturePickedParameter
	Failing(Id) {
		throw TypeError("cannot")
	}
	_ActPickWeb_BindCreatedWorkflow(Failing, "fresh")
	AssertEqual(1, F.Logged("ERROR", "The new workflow could not be bound (TypeError)."))
	AssertEqual("", _GesturePickedParameter, "the offered id is withdrawn after a failure too")
}
Test("action picker confirm: a failed workflow binding is logged (action-picker-ui-confirm)",
	(*) => TAPW_With(TAPW_Scope(), _TAPC_BindFails))
