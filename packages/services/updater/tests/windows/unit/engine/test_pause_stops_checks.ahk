; tests/unit/updater/engine/test_pause_stops_checks.ahk

; ==============================================================================
; MODULE: Updater Pause Acknowledgment
; DESCRIPTION:
; The pause stops the background update checks and goes on only when they say so
; with true. The function once lost its answer: every pause was then refused and
; the driver resumed at once (pause-refused-by-updater, 2026-12-26). The pause's
; own tests put a stand-in there, so only a real driver showed it. Here the real
; function runs through the pause's own step; test_lifecycle_pause.ahk holds that
; the pause requires an answer of it.
; ==============================================================================

#Requires AutoHotkey v2.0





; Runs the step the pause gives the updater, and answers its debts.
_UPSC_PauseDebts() {
	global UPDATER_CANCEL_REASON_SUSPEND, _LifecycleLatestTransition, _LifecycleTransitionsByPhase
	SavedLatest := _LifecycleLatestTransition, SavedPhases := _LifecycleTransitionsByPhase
	try {
		_LifecycleTransitionsByPhase := Map()
		Transition := LifecycleTransitionBegin("suspend")
		_LifecycleRunRequiredStep(Transition, "updater-checks",
			_Updater_CancelAsyncChecks.Bind(UPDATER_CANCEL_REASON_SUSPEND), true)
		Debts := ""
		for Debt in Transition.debt
			Debts .= Debt.owner . ": " . Debt.message . "`n"
		return Debts
	} finally _LifecycleLatestTransition := SavedLatest, _LifecycleTransitionsByPhase := SavedPhases
}

_UPSC_NothingRuns() {
	Saved := _UpdaterTest_SaveRequestState()
	try {
		_UpdaterTest_ResetRequestState()
		AssertEqual("", _UPSC_PauseDebts(), "a pause with no check in flight is not refused")
	} finally _UpdaterTest_RestoreRequestState(Saved)
}
Test("updater pause: a pause with no check in flight is accepted (pause-refused-by-updater)", _UPSC_NothingRuns)

_UPSC_CheckRuns() {
	global UPDATER_REQUEST_ORIGIN_BACKGROUND
	Saved := _UpdaterTest_SaveRequestState()
	try {
		_UpdaterTest_ResetRequestState()
		State := { TerminalCount: 0, PublishCount: 0 }
		Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_BACKGROUND, false)
		Id := _Updater_RegisterAsyncRequest(_UpdaterTestReadyHttp(), "main",
			(Json, Completed, Terminal := 0) => _UpdaterTest_RecordRequestTerminal(State, true, Json, Completed),
			"test://latest", Request)
		Assert(Id > 0, "a background check is in flight")
		AssertEqual("", _UPSC_PauseDebts(), "a pause that stops a check is not refused")
		AssertEqual("1 0", State.TerminalCount . " " . State.PublishCount, "the check ends once and publishes nothing")
	} finally _UpdaterTest_RestoreRequestState(Saved)
}
Test("updater pause: a pause that stops a running check is accepted (pause-refused-by-updater)", _UPSC_CheckRuns)
