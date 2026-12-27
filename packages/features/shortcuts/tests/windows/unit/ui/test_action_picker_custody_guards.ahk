; tests/unit/shortcuts/ui/test_action_picker_custody_guards.ahk

; ==============================================================================
; MODULE: Action Picker Guard Tests
; DESCRIPTION:
; A close that lands between two steps of the opening, a program runner that is
; missing, and what the picker takes into custody for program discovery, from
; the state the driver boots in.
;
; A close can land as soon as a subscription call gives the thread back, so the
; test wraps that call and closes the picker right after it returned.
; ==============================================================================

#Requires AutoHotkey v2.0

; Read while the test files load, before any test has opened a picker.
global _APCG_BootCapturing := _ActPickWeb_ProgramCapturing

; Runs Body while Owner's call is Replacement, then gives the function back.
_APCG_Replacing(Owner, Replacement, Body) {
	Owner.DefineProp("Call", { Call: Replacement })
	try Body()
	finally Owner.DeleteProp("Call")
}

_APCG_ClosedAfter(F, Kind) {
	Closed := []
	Subscribe(Self, Host, Asked, Handler) {
		; The built-in Call runs the function itself, past this replacement.
		Result := Func.Prototype.Call.Call(Self, Host, Asked, Handler)
		if Asked == Kind {
			Closed.Push(Asked)
			_ActPickWeb_Close()
		}
		return Result
	}
	_APCG_Replacing(_ActPickWeb_Subscribe, Subscribe,
		() => AssertTrue(F.Open(), "a picker the user closed is consumed, not refused"))
	AssertEqual(1, Closed.Length, "the close landed")
	AssertEqual(0, F.Browser.Count("map"), "nothing is asked of a closed picker's view")
	AssertEqual(0, F.Browser.Count("navigate"))
}
Test("action picker guards: closed after the message subscription (action-picker-ui-guards)",
	(*) => TAPW_With(TAPW_Host(), (F) => _APCG_ClosedAfter(F, "message")))
Test("action picker guards: closed after the navigation subscription (action-picker-ui-guards)",
	(*) => TAPW_With(TAPW_Host(), (F) => _APCG_ClosedAfter(F, "navigation")))

_APCG_Row(Binding) {
	Js := _ActPickWeb_BuildInitJs("t", "none", [{ Type: "action", Id: "run_program", Label: "Run" }], false, Binding)
	for Item in TAPW_InitData(Js)["items"] {
		if Item.Get("id", "") == "run_program"
			return Item
	}
	throw Error("the program action is missing from the page")
}

_APCG_NoRunner(F) {
	AssertFalse(_APCG_Row("gesture__apcg").Has("disabled"), "offered while the runner is there")
	Gone() {
		Row := _APCG_Row("gesture__apcg")
		AssertTrue(Row.Has("disabled"), "grayed without its runner")
		AssertEqual(t("platform_reason.program_runner_unavailable"), Row["hint"])
	}
	_APCG_Replacing(ProgramActions_Available, (Self) => false, Gone)
}
Test("action picker guards: without the program runner its action is grayed (action-picker-ui-guards)",
	(*) => TAPW_With(TAPW_Host(), _APCG_NoRunner))

_APCG_ForeignOwner(F) {
	global _ActPickWeb_ProgramOwner
	Stranger := { Discover: (Self) => Map("choices", [], "providers", [], "truncated", false) }
	Open() {
		AssertTrue(F.Open())
		AssertTrue(TAPW_InitData(_ActPickWeb_InitJs)["programProviders"].Has("unavailable"),
			"what is not a discovery session publishes nothing")
		AssertFalse(IsObject(_ActPickWeb_ProgramOwner), "and is not kept")
	}
	_APCG_Replacing(ProgramProviders_Create, (Self) => Stranger, Open)
}
Test("action picker guards: only a real discovery session is taken (action-picker-ui-guards)",
	(*) => TAPW_With(TAPW_Host(), _APCG_ForeignOwner))

_APCG_FirstPicker(F) {
	global _ActPickWeb_ProgramCapturing, _APCG_BootCapturing
	_ActPickWeb_ProgramCapturing := _APCG_BootCapturing
	AssertTrue(F.Open())
	Programs := TAPW_InitData(_ActPickWeb_InitJs)["programProviders"]
	AssertFalse(Programs.Has("unavailable"), "the first picker of a session discovers the programs")
}
Test("action picker guards: the driver boots ready to discover programs (action-picker-ui-guards)",
	(*) => TAPW_With(TAPW_Host(), _APCG_FirstPicker))
