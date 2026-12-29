; tests/unit/ai/nav_event_owner/terminal/test_terminal_live_changes.ahk

; ==============================================================================
; MODULE: Terminal Live Changes
; DESCRIPTION:
; What a refresh of the terminal routes makes of a change that shows only for a
; moment, of one that touches no layout and of a source that withdraws its owner
; before it fails by itself.
;
; ROOT CAUSE ENCODED:
; The number row is read again at each check. A row that changed for one check
; and came back would pass for a row that never changed.
; ==============================================================================

#Requires AutoHotkey v2.0

; A layout section whose number row gives ``Answers`` first, then the usual order.
class _LNLV_Section extends Map {
	Answers := []
	Get(Name, Fallback := "") {
		return this.Answers.Length ? this.Answers.RemoveAt(1) : super.Get(Name, Fallback)
	}
}

; The number row answers ``Answers`` to the checks that follow the held query, over
; routes the library itself registered: only its own stop releases them.
_LNLV_RowCase(Answers, Reason) {
	State := _LNTR_PortState()
	State.Port.Delete("register_terminal_routes")
	_LNQO_WithRow("native", Body)
	Body() {
		global Features, _LLM_NavEventOwnerReportTimes, _LLM_NavEventOwnerTerminalRouteUnknown
		Section := _LNLV_Section("direct_access_digits", "native"), Features["layout"] := Section
		Held := State.Port["list_terminal_held_recipes"], Saved := _LLM_NavEventOwnerReportTimes
		AssertTrue(LLM_NavEventOwner_RefreshTerminalRoutes(State.Port), "setup: an unchanged row registers")
		State.Port["list_terminal_held_recipes"] := (Args*) => (Section.Answers := Answers.Clone(), Held.Call(Args*))
		_LLM_NavEventOwnerReportTimes := Map()
		try {
			_LNQF_AssertRefused("The registration scope cannot certify its final closure.",
				() => LLM_NavEventOwner_RefreshTerminalRoutes(State.Port), "a row that changed is not certified")
			_LNAF_AssertReported("Terminal route recipe retirement deferred: " . Reason, "the check that saw it is named")
		} finally _LLM_NavEventOwnerReportTimes := Saved
		AssertEqual(0, Section.Answers.Length, "the changed row was read")
		AssertTrue(_LLM_NavEventOwnerTerminalRouteUnknown is Map, "the registration waits for a stop")
		AssertEqual(40, %_LNQY_Globals()["recipes"]%.Count, "no recipe retires")
	}
}
Test("terminal live change: a number row that changed for the check after the held query is uncertain",
	() => _LNQF_WithState(_LNLV_RowCase.Bind(["digits"], "Held-query callback withdrew the original registration authority")))
Test("terminal live change: a number row that changed for the check before the retirement is uncertain",
	() => _LNQF_WithState(_LNLV_RowCase.Bind(["native", "digits"], "Retirement cannot borrow a successor registration owner")))

; A note beside a model is no change of its layout.
_LNLV_NoteCase() {
	global _LLM_NavEventOwnerTerminalRouteUnknown
	State := _LNTR_PortState(), Register := State.Port["register_terminal_routes"]
	Models := %_LNQY_Globals()["models"]%, Noted := 0
	State.Port["register_terminal_routes"] := Noting
	AssertEqual(1, LLM_NavEventOwner_RefreshTerminalRoutes(State.Port), "the registration stands")
	AssertEqual(1, Noted, "setup: one model is noted")
	AssertEqual(0, _LLM_NavEventOwnerTerminalRouteUnknown, "and is certain")
	Noting(Args*) {
		for , Cell in Models
			Cell["note"] := "seen", Noted += 1
		return Register.Call(Args*)
	}
}
Test("terminal live change: a note beside a model leaves the registration certain",
	() => _LNQF_WithState(_LNLV_NoteCase))

; A withdrawn owner is the reason to tell, even when the source fails as well.
_LNLV_FailingSourceCase() {
	global _LLM_NavEventOwnerTerminalRouteUnknown
	State := _LNTR_PortState(), Target := _LLM_NavEventOwnerNativeRequireOk
	State.Port["terminal_route_source"] := Failing
	try _LNQF_AssertRefused("The registration scope was not genuinely issued.",
		() => LLM_NavEventOwner_RefreshTerminalRoutes(State.Port))
	finally Object.Prototype.DeleteProp.Call(Target, "Call")
	AssertEqual(0, State.Calls.Length, "nothing registers")
	AssertTrue(_LLM_NavEventOwnerTerminalRouteUnknown is Map, "the frame waits for a stop")
	Failing(*) {
		Object.Prototype.DefineProp.Call(Target, "Call", {Call: (*) => 1})
		throw Error("the source failed")
	}
}
Test("terminal live change: a source that withdraws its owner cannot hide it behind its own failure",
	() => _LNQF_WithState(_LNLV_FailingSourceCase))
