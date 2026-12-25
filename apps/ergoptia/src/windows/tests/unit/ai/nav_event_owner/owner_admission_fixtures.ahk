; tests/unit/ai/nav_event_owner/owner_admission_fixtures.ahk

; ==============================================================================
; MODULE: LLM Navigation Owner — Admission Fixtures
; DESCRIPTION:
; Raises one lifecycle fence at a time over the injected native port, scripts a
; single port answer and reads what the owner reported.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================================
; ==============================================
; ======= 1/ Fences and scripted answers =======
; ==============================================
; ==============================================
; Every lifecycle flag that can refuse an owner operation, by the name the
; tables use. A leading "!" in a table clears the flag instead of raising it.
_LNAF_Fences() {
	global _LLM_NavEventOwnerStarted, _LLM_NavEventOwnerQuarantined
	global _LLM_NavEventOwnerStarting, _LLM_NavEventOwnerStartCancelled
	global _LLM_NavEventOwnerStartRollbackPending
	global _LLM_NavEventOwnerStopping, _LLM_NavEventOwnerStopPending
	global _LLM_NavEventOwnerPendingStopRecovery
	global _LLM_NavEventOwnerLifecycleQuiesced
	global _LLM_NavEventOwnerLifecycleResuming
	global _LLM_NavEventOwnerProfileEffectActive
	global _LLM_NavEventOwnerDrainActive
	global _LLM_NavEventOwnerTerminalRouteRefreshing
	return Map(
		"started", &_LLM_NavEventOwnerStarted,
		"quarantined", &_LLM_NavEventOwnerQuarantined,
		"starting", &_LLM_NavEventOwnerStarting,
		"cancelled", &_LLM_NavEventOwnerStartCancelled,
		"rollback", &_LLM_NavEventOwnerStartRollbackPending,
		"stopping", &_LLM_NavEventOwnerStopping,
		"stop_pending", &_LLM_NavEventOwnerStopPending,
		"recovery", &_LLM_NavEventOwnerPendingStopRecovery,
		"quiesced", &_LLM_NavEventOwnerLifecycleQuiesced,
		"resuming", &_LLM_NavEventOwnerLifecycleResuming,
		"effect", &_LLM_NavEventOwnerProfileEffectActive,
		"drain", &_LLM_NavEventOwnerDrainActive,
		"refreshing", &_LLM_NavEventOwnerTerminalRouteRefreshing)
}

_LNAF_Raise(Name) {
	if Name == "suspended" {
		Suspend(1)
		return
	}
	Ref := _LNAF_Fences()[LTrim(Name, "!")]
	%Ref% := SubStr(Name, 1, 1) != "!"
}

; Runs ``Attempt(Name)`` under each fence of ``Names`` alone, and puts the flag
; back before the next one.
_LNAF_EachFence(Names, Attempt) {
	for Name in Names {
		if Name == "suspended" {
			Suspend(1)
			try Attempt.Call(Name)
			finally Suspend(0)
			continue
		}
		Ref := _LNAF_Fences()[LTrim(Name, "!")]
		Saved := %Ref%
		_LNAF_Raise(Name)
		try Attempt.Call(Name)
		finally %Ref% := Saved
	}
}

; Lowers every fence, so a fixture can be stopped whatever a case left raised.
_LNAF_LowerAll() {
	Suspend(0)
	for Name, Ref in _LNAF_Fences()
		if Name != "started"
			%Ref% := false
}

; Values a native port may return that are not the integer acknowledgement 1.
_LNAF_NotAcks() {
	return [0, 2, -1, "1", 1.0, ""]
}

_LNAF_Give(Value) {
	if Value is Error
		throw Value
	return Value
}

; Makes one port entry answer ``Value`` (an Error is thrown) and returns the list
; of argument arrays it is called with.
_LNAF_Answer(State, Name, Value) {
	Calls := []
	State.Port[Name] := (Args*) => (Calls.Push(Args), _LNAF_Give(Value))
	return Calls
}

; Starts the owner over a fresh fake port with an empty report history, runs the
; case, then stops it whatever the case left raised.
_LNAF_WithOwner(CaseFn) {
	global _LLM_NavEventOwnerReportTimes
	SavedReports := _LLM_NavEventOwnerReportTimes
	SavedSuspended := A_IsSuspended
	State := _LNEO_Setup()
	_LLM_NavEventOwnerReportTimes := Map()
	StopFn := State.Port["stop"]
	try CaseFn.Call(State)
	finally {
		_LNAF_LowerAll()
		SetTimer(_LLM_NavEventOwnerQuarantineNow, 0)
		State.Port["stop"] := StopFn
		State.StopMode := "accept"
		State.StopModes := []
		_LNEO_Teardown()
		_LLM_NavEventOwnerReportTimes := SavedReports
		if SavedSuspended
			Suspend(1)
	}
}

; Same, with the owner stopped and ``State.Port`` never started.
_LNAF_WithoutOwner(CaseFn) {
	_LNAF_WithOwner(_LNAF_StoppedCase.Bind(CaseFn))
}

_LNAF_StoppedCase(CaseFn, State) {
	AssertTrue(LLM_NavEventOwner_Stop(false, true),
		"setup: the fixture owner must stop before a case starts its own")
	CaseFn.Call(_LNEO_NewNativeState())
}

; The one report the owner made since the history was cleared.
_LNAF_OnlyReport(Message) {
	global _LLM_NavEventOwnerReportTimes
	AssertEqual(1, _LLM_NavEventOwnerReportTimes.Count, Message . " (one report)")
	for Detail in _LLM_NavEventOwnerReportTimes
		return Detail
}

_LNAF_AssertReported(Detail, Message) {
	global _LLM_NavEventOwnerReportTimes
	Seen := ""
	for Known in _LLM_NavEventOwnerReportTimes
		Seen .= "[" . Known . "]"
	AssertTrue(_LLM_NavEventOwnerReportTimes.Has(Detail),
		Message . " - wanted [" . Detail . "], reported " . Seen)
}

_LNAF_ClearReports() {
	global _LLM_NavEventOwnerReportTimes
	_LLM_NavEventOwnerReportTimes := Map()
}

; A committed plan, as the menu publishes one before any lifecycle transition.
_LNAF_CommitPlan(State) {
	Plan := _LNEO_Plan()
	Generation := LLM_NavEventOwner_PreparePlan(Plan, State.Port)
	AssertEqual(_LNEO_PLAN_GENERATION, Generation, "setup: the plan is prepared")
	AssertTrue(LLM_NavEventOwner_CommitPlan(Generation), "setup: the plan is committed")
	return Plan
}
