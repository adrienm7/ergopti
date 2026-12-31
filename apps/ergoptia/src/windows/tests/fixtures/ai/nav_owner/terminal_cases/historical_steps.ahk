; tests/fixtures/ai/nav_owner/terminal_cases/historical_steps.ahk

; ==============================================================================
; MODULE: Terminal Historical Steps
; DESCRIPTION:
; Which decoded receipts still name an admitted recipe, which one change makes
; them refuse, and how a start or a stop moves the admissions they rely on.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Receipt admission =======
; ====================================
; ====================================
; Runs ``CaseFn(Snapshot, State)`` with the decoded receipt of recipe 17.
_LNQH_Admitted(CaseFn) {
	_LNQF_Registered((State) => CaseFn.Call(_LLM_NavEventOwnerTerminalRouteDecode(_LNTR_Receipt(), 901), State))
}

; ``Snapshot`` with one value at ``Path``, or without it when Value is omitted.
_LNQH_Changed(Snapshot, Path, Value := unset) {
	Copy := Snapshot.Clone(), Target := Copy
	Loop Path.Length - 1
		Target := Target[Path[A_Index]] := Target[Path[A_Index]].Clone()
	if IsSet(Value)
		Target[Path[Path.Length]] := Value
	else
		Target.Delete(Path[Path.Length])
	return Copy
}

_LNQH_AssertStep(Expected, Snapshot, Message, State := "none") {
	_LNQF_AssertRefused(Expected, () => LLM_NavEventOwner_StepTerminalRoute(Snapshot, State), Message)
}

_LNQH_StepCase(Snapshot, *) {
	AssertTrue(Snapshot["admission_stamp"] > 0, "an admitted receipt is stamped")
	Step := LLM_NavEventOwner_StepTerminalRoute(Snapshot, "none")
	AssertEqual(5, Step.Count)
	for Name, Value in Map("Next", "none", "Output", "a", "metadata_only", 1, "cohort_complete", 0,
			"transformed_output_enabled", 0)
		AssertEqual(Value, Step[Name], Name)
	_LNQH_AssertStep("", _LNQH_Changed(Snapshot, ["event", "origin"], 2), "the owner's own replay")
	_LNQH_AssertStep("", _LNQH_Changed(Snapshot, ["event", "repeat"], 1), "an auto-repeat")
	_LNQH_AssertStep("", _LNQH_Changed(Snapshot, ["event", "vk"], 0), "a scan route ignores the virtual key")
	for Payload in [0, Map(), Map("snapshot", 0), Map("snapshot", [])]
		_LNQF_AssertRefused("The historical terminal step has no original owner.",
			_LNQF_Loader.Bind("step_historical", Payload), "payload " . A_Index)
}
Test("terminal historical step: an admitted receipt types its own row", () => _LNQH_Admitted(_LNQH_StepCase))

_LNQH_SubsetCase(Snapshot, *) {
	Refused := "The terminal recipe is outside the admitted neutral subset."
	for State in ["acute", "NONE.", "", 0]
		_LNQH_AssertStep(Refused, Snapshot, "state <" . State . ">", State)
	for Row in [[["status"], 1], [["status"], -1], [["status"], "0"], [["event"], 0], [["composition_before"], 0],
			[["composition_before", "dead_key_id"], 1], [["composition_before", "dead_key_id"], "0"]]
		_LNQH_AssertStep(Refused, _LNQH_Changed(Snapshot, Row*), Row[1][Row[1].Length] . " <" . Type(Row[2]) . ">")
	for Path in [["event"], ["composition_before"]]
		_LNQH_AssertStep(Refused, _LNQH_Changed(Snapshot, Path), "without " . Path[Path.Length])
	Identity := "The terminal recipe receipt has an invalid typed identity."
	for Name in ["owner", "route_generation", "route_layout_id"] {
		_LNQH_AssertStep(Identity, _LNQH_Changed(Snapshot, [Name]), "without " . Name)
		_LNQH_AssertStep(Identity, _LNQH_Changed(Snapshot, [Name], Snapshot[Name] . ""), Name . " as text")
	}
}
Test("terminal historical step: only a neutral admitted key steps", () => _LNQH_Admitted(_LNQH_SubsetCase))

_LNQH_EventCase(Snapshot, *) {
	Malformed := "The terminal recipe event is malformed."
	for Name in ["origin", "key_up", "repeat", "vk", "scan"] {
		_LNQH_AssertStep(Malformed, _LNQH_Changed(Snapshot, ["event", Name]), "without " . Name)
		_LNQH_AssertStep(Malformed, _LNQH_Changed(Snapshot, ["event", Name], "1"), Name . " as text")
	}
	for Row in [["origin", 0], ["origin", 3], ["key_up", 1], ["key_up", -1], ["repeat", -1], ["repeat", 2]]
		_LNQH_AssertStep("The terminal recipe event provenance is unsupported.",
			_LNQH_Changed(Snapshot, ["event", Row[1]], Row[2]), Row[1] . " " . Row[2])
	Key := "The terminal recipe no longer describes its captured key."
	_LNQH_AssertStep(Key, _LNQH_Changed(Snapshot, ["event", "scan"], 0x11), "another key")
	Virtual := _LNQH_Changed(Snapshot, ["route", "axis"], 1)
	_LNQH_AssertStep(Key, Virtual, "another virtual key")
	_LNQH_AssertStep("The historical terminal admission was withdrawn.",
		_LNQH_Changed(Virtual, ["event", "vk"], 0x10), "a virtual key route the recipe never had")
}
Test("terminal historical step: the event is the captured key press", () => _LNQH_Admitted(_LNQH_EventCase))





; =================================
; =================================
; ======= 2/ Withdrawn rows =======
; =================================
; =================================
; Changes of the receipt alone. Each also loses its stamp when it is decoded.
_LNQH_ReceiptCase(Snapshot, *) {
	Withdrawn := "The historical terminal admission was withdrawn."
	Stamp := (Changed) => _LNQF_Loader("stamp_historical", Changed)
	AssertEqual(Snapshot["admission_stamp"], Stamp(Snapshot), "a receipt is stamped alike")
	for Name in ["owner", "route_generation", "route_layout_id"] {
		Changed := _LNQH_Changed(Snapshot, [Name], Snapshot[Name] + 1)
		_LNQH_AssertStep(Withdrawn, Changed, "another " . Name)
		AssertEqual(0, Stamp(Changed), "no stamp for another " . Name)
	}
	for Value in [Snapshot["admission_stamp"] + 1, 0, Snapshot["admission_stamp"] . ""]
		_LNQH_AssertStep(Withdrawn, _LNQH_Changed(Snapshot, ["admission_stamp"], Value), "stamp <" . Value . ">")
	_LNQH_AssertStep(Withdrawn, _LNQH_Changed(Snapshot, ["admission_stamp"]), "no stamp")
	Changed := _LNQH_Changed(Snapshot, ["route", "route_id"], 18)
	_LNQH_AssertStep(Withdrawn, Changed, "another route identity")
	AssertEqual(0, Stamp(Changed))
	Changed := _LNQH_Changed(Snapshot, ["route", "recipe_id"], 99)
	_LNQH_AssertStep("The historical terminal row is not retained.", Changed, "an unknown recipe")
	AssertEqual(0, Stamp(Changed))
	for Row in [[["status"], 2], [["route"], 0], [["route", "recipe_id"], "17"]]
		AssertEqual(0, Stamp(_LNQH_Changed(Snapshot, Row*)), "no stamp for " . Row[1][Row[1].Length])
	AssertEqual(0, Stamp(_LNQH_Changed(Snapshot, ["status"]))), AssertEqual(0, Stamp(_LNQH_Changed(Snapshot, ["route"])))
	for Value in [0, []]
		_LNQF_AssertRefused("The historical metadata owner was withdrawn.", _LNQF_Loader.Bind("stamp_historical", Value))
	_LNQH_AssertStep("The original terminal descriptor validator was withdrawn.",
		_LNQH_Changed(Snapshot, ["route"], 0), "no route")
	_LNQH_AssertStep("The terminal route contains an invalid typed field.",
		_LNQH_Changed(Snapshot, ["route", "kind"], 9), "the descriptor is validated again")
}
Test("terminal historical step: a changed receipt neither steps nor is stamped",
	() => _LNQH_Admitted(_LNQH_ReceiptCase))

_LNQH_RetiredCase(Snapshot, State) {
	AssertTrue(LLM_NavEventOwner_RefreshTerminalRoutes(State.Port))
	_LNQH_AssertStep("The historical terminal row is not retained.", Snapshot, "a row no key holds is forgotten")
}
Test("terminal historical step: a retired row is forgotten", () => _LNQH_Admitted(_LNQH_RetiredCase))

; Runs ``Body`` while each object of ``Targets`` carries a foreign property.
_LNQH_WhileObserved(Targets, Body) {
	AssertTrue(Targets.Length > 0, "setup: there is an object to observe")
	for Target in Targets
		Target.DefineProp("Seen", {Value: 1})
	try Body.Call()
	finally for Target in Targets
		Target.DeleteProp("Seen")
}

; Changes of the registered state, which a receipt decoded earlier survives not.
_LNQH_OwnerCase(Snapshot, *) {
	global _LLM_NavEventOwnerRuntimeEpoch
	Withdrawn := "The historical terminal admission was withdrawn."
	Refs := _LNQY_Globals()
	AssertStale(Expected, Message) {
		_LNQH_AssertStep(Expected, Snapshot, Message)
		AssertEqual(0, _LNQF_Loader("stamp_historical", Snapshot), "no stamp: " . Message)
	}
	_LNQF_With(Refs["owner"], Snapshot["owner"] + 1, () => AssertStale(Withdrawn, "another native owner"))
	_LNQF_With(&_LLM_NavEventOwnerRuntimeEpoch, _LLM_NavEventOwnerRuntimeEpoch + 1,
		() => AssertStale(Withdrawn, "another lifetime"))
	Recipes := %Refs["recipes"]%, Admission := Recipes[17]
	for Dictionary in [Recipes.Clone(), 0]
		_LNQF_With(Refs["recipes"], Dictionary,
			() => AssertStale("The historical terminal dictionary was not issued.", "another dictionary"))
	_LNQF_With(Refs["models"], %Refs["models"]%.Clone(),
		() => _LNQH_AssertStep(Withdrawn, Snapshot, "another model dictionary"))
	; The issued objects themselves, once somebody else has put a property on them.
	_LNQH_WhileObserved([Recipes],
		() => _LNQH_AssertStep("The historical terminal dictionary was not issued.", Snapshot, "an observed dictionary"))
	_LNQH_WhileObserved([%Refs["models"]%], () => _LNQH_AssertStep(Withdrawn, Snapshot, "observed models"))
	_LNQH_WhileObserved(_LNTC_Rows, () => _LNQH_AssertStep(Withdrawn, Snapshot, "observed graph rows"))
	_LNQH_AssertStep("", Snapshot, "the issued objects as they were")
	Recipes.Delete(17), AssertStale(Withdrawn, "a removed admission")
	Recipes[17] := Admission.Clone(), AssertStale(Withdrawn, "an exchanged admission")
	Recipes[17] := Admission, _LNQH_AssertStep("", Snapshot, "the restored admission")
	Admission["generation"] := 9, AssertStale(Withdrawn, "a changed admission"), Admission["generation"] := 1
	_LNQF_WhileReplaced(_LLM_NavEventOwnerPortFn, (*) => 0, () => (
		_LNQH_AssertStep("The historical terminal step has no original owner.", Snapshot, "a withdrawn owner"),
		_LNQF_AssertRefused("The historical metadata owner was withdrawn.", _LNQF_Loader.Bind("stamp_historical", Snapshot))))
	_LNQH_AssertStep("", Snapshot, "the restored owner")
}
Test("terminal historical step: a changed owner retires every receipt", () => _LNQH_Admitted(_LNQH_OwnerCase))





; ==================================
; ==================================
; ======= 3/ Published epoch =======
; ==================================
; ==================================
; The state a start publishes its epoch from: uninterruptible and starting.
_LNQH_WhileStarting(Body) {
	global _LLM_NavEventOwnerStarting
	PreviousCritical := Critical("On")
	try _LNQF_With(&_LLM_NavEventOwnerStarting, true, Body)
	finally Critical(PreviousCritical)
}

_LNQH_PublishCase(Snapshot, *) {
	global _LLM_NavEventOwnerRuntimeEpoch
	Epoch := _LLM_NavEventOwnerRuntimeEpoch
	Publish := (From, To) => _LNQF_Loader("publish_start_epoch", Map("from", From, "to", To))
	_LNQF_With(&_LLM_NavEventOwnerRuntimeEpoch, Epoch + 1, () => _LNQH_WhileStarting(Started))
	Started() {
		Invalid := "The published start epoch is invalid."
		for Row in [[Epoch, Epoch], [Epoch, Epoch + 2], [Epoch + 1, Epoch + 2], [Epoch . "", Epoch + 1],
				[Epoch, (Epoch + 1) . ""], [-1, 0]]
			_LNQF_AssertRefused(Invalid, Publish.Bind(Row*), "epochs " . Row[1] . " to " . Row[2])
		for Payload in [0, Map(), Map("from", Epoch), Map("to", Epoch + 1)]
			_LNQF_AssertRefused(Invalid, _LNQF_Loader.Bind("publish_start_epoch", Payload))
		_LNQF_With(&_LLM_NavEventOwnerRuntimeEpoch, Epoch + 5,
			() => _LNQF_AssertRefused(Invalid, Publish.Bind(Epoch, Epoch + 5), "a start raises the epoch by one"))
		_LNQF_With(&_LLM_NavEventOwnerRuntimeEpoch, Epoch + 2,
			() => AssertEqual(1, Publish(Epoch + 1, Epoch + 2), "a later start"))
		_LNQF_With(&_LLM_NavEventOwnerRuntimeEpoch, Epoch + 2, () => _LNQH_AssertStep(
			"The historical terminal admission was withdrawn.", Snapshot, "a later start leaves the rows of another epoch"))
		_LNQH_AssertStep("The historical terminal admission was withdrawn.", Snapshot, "a refused epoch moves no row")
		AssertEqual(1, Publish(Epoch, Epoch + 1))
		_LNQH_AssertStep("", Snapshot, "the startup routes joined the published epoch")
	}
}
Test("terminal historical step: a start carries its routes into its epoch", () => _LNQH_Admitted(_LNQH_PublishCase))

_LNQH_PublishFenceCase() {
	global _LLM_NavEventOwnerRuntimeEpoch, _LLM_NavEventOwnerStarting, _LLM_NavEventOwnerStopping
	global _LLM_NavEventOwnerStopPending, _LLM_NavEventOwnerTerminalRouteRefreshing
	global _LLM_NavEventOwnerTerminalRouteUnknown
	Refused := "The start epoch cannot be published over an open registration."
	Publish := _LNQF_Loader.Bind("publish_start_epoch", Map("from", 0, "to", 1))
	_LNQF_With(&_LLM_NavEventOwnerRuntimeEpoch, 1, () => _LNQH_WhileStarting(Started))
	Started() {
		AssertEqual(1, Publish(), "the first epoch")
		for Row in [[&_LLM_NavEventOwnerStarting, false, "no start"], [&_LLM_NavEventOwnerStopping, true, "a stop"],
				[&_LLM_NavEventOwnerStopPending, true, "a pending stop"],
				[&_LLM_NavEventOwnerTerminalRouteRefreshing, true, "a refresh"],
				[&_LLM_NavEventOwnerTerminalRouteUnknown, Map(), "an uncertain frame"]]
			_LNQF_With(Row[1], Row[2], _LNQF_AssertRefused.Bind(Refused, Publish, Row[3]))
		Critical("Off"), _LNQF_AssertRefused(Refused, Publish, "an interruptible thread"), Critical("On")
		_LNQF_WhileReplaced(_LLM_NavEventOwnerPortFn, (*) => 0,
			() => _LNQF_AssertRefused(Refused, Publish, "a withdrawn owner"))
	}
}
Test("terminal historical step: an epoch waits for a closed registration",
	() => _LNQF_WithState(_LNQH_PublishFenceCase))

_LNQH_OpenScopeCase(Scope, Frame) {
	global _LLM_NavEventOwnerRuntimeEpoch, _LLM_NavEventOwnerTerminalRouteRefreshing
	Refused := "The start epoch cannot be published over an open registration."
	Publish := _LNQF_Loader.Bind("publish_start_epoch", Map("from", 0, "to", 1))
	_LNQF_With(&_LLM_NavEventOwnerRuntimeEpoch, 1, () => _LNQF_With(&_LLM_NavEventOwnerTerminalRouteRefreshing, false,
		() => _LNQH_WhileStarting(() => _LNQF_AssertRefused(Refused, Publish, "an open frame"))))
	_LNQF_Loader("retain_frame", Frame), _LNQF_Loader("close_scope", Scope)
	_LNQF_With(&_LLM_NavEventOwnerRuntimeEpoch, 1, () => _LNQF_With(&_LLM_NavEventOwnerTerminalRouteRefreshing, false,
		() => _LNQH_WhileStarting(() => _LNQF_AssertRefused(Refused, Publish, "a retained frame"))))
	_LNQS_Release()
}
Test("terminal historical step: an epoch waits for an uncertain frame", () => _LNQF_InFrame(_LNQH_OpenScopeCase))
