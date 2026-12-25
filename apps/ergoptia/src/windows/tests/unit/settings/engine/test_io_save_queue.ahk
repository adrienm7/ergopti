; tests/unit/settings/engine/test_io_save_queue.ahk

; ==============================================================================
; MODULE: Full-save obligation bookkeeping
; DESCRIPTION:
; Which save requests are accepted, what stays pending after a success, a
; rejection or an abandonment, and when a retry is armed. A lost request is a
; setting the user changed and never finds again.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\long_temp.ahk





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

global _TIOQ_Arms := []

_TIOQ_Fresh() => {
	requested_generation: 0, committed_generation: 0, settled_generation: 0,
	terminal_required_generation: 0, bound_path: "", bound_path_key: "",
	reload_required: false, timer_armed: false, reported_failure_generation: 0
}

_TIOQ_Timer(Callback, Delay) {
	global _TIOQ_Arms
	_TIOQ_Arms.Push(Delay)
}

_TIOQ_ThrowingTimer(Callback, Delay) {
	throw Error("no timer left")
}

; Runs Body with a fresh coordinator, then puts the previous one back.
_TIOQ_With(Body) {
	global _TIOQ_Arms
	_TIOQ_Arms := []
	Prior := _ConfigFullSaveCoordinator()
	State := _ConfigFullSaveCoordinator(_TIOQ_Fresh())
	try Body.Call(State)
	finally _ConfigFullSaveCoordinator(Prior)
}

_TIOQ_Case(Name, Body) {
	Test("io save queue: " . Name, _TIOQ_With.Bind(Body))
}

_TIOQ_Request(File := "one") => _ConfigFullSaveRequest(true, TestLongTemp() . "\io_queue_" . File . ".toml")





; ================================================
; ================================================
; ======= 2/ Requests and acknowledgements =======
; ================================================
; ================================================

_TIOQ_Numbering(State) {
	Path := TestLongTemp() . "\io_queue_one.toml"
	AssertFalse(_ConfigFullSaveHasPending())
	AssertEqual(1, _TIOQ_Request())
	AssertEqual(2, _TIOQ_Request())
	AssertTrue(_ConfigFullSaveHasPending())
	AssertEqual(2, _ConfigFullSaveCapture())
	AssertEqual(2, State.terminal_required_generation)
	AssertEqual(Path, _ConfigFullSaveBoundPath())
	AssertTrue(_ConfigFullSavePathMatches(StrUpper(StrReplace(Path, "\", "/"))))
	AssertFalse(_ConfigFullSavePathMatches(TestLongTemp() . "\io_queue_other.toml"))
	AssertEqual(0, _TIOQ_Request("other"), "pending work never moves to another file")
	AssertEqual(2, _ConfigFullSaveCapture())
}
_TIOQ_Case("generations count up and stay bound to their file", _TIOQ_Numbering)

_TIOQ_EmptyPathRefused(State) {
	AssertEqual(0, _ConfigFullSaveRequest(true, ""))
	AssertFalse(_ConfigFullSaveHasPending())
}
_TIOQ_Case("a request without a concrete path is refused", _TIOQ_EmptyPathRefused)

_TIOQ_Acknowledge(State) {
	_TIOQ_Request(), _TIOQ_Request(), _TIOQ_Request()
	AssertTrue(_ConfigFullSaveAcknowledge(2))
	AssertEqual(2, State.committed_generation)
	AssertEqual(2, State.settled_generation)
	AssertTrue(_ConfigFullSaveHasPending(), "the newest request is not over-acknowledged")
	AssertTrue(_ConfigFullSavePathMatches(TestLongTemp() . "\io_queue_one.toml"))
	AssertTrue(_ConfigFullSaveAcknowledge(1))
	AssertEqual(2, State.settled_generation, "an older acknowledgement never goes back")
	AssertTrue(_ConfigFullSaveAcknowledge(99))
	AssertEqual(3, State.settled_generation, "nor past what was requested")
	AssertEqual(3, State.committed_generation)
	AssertFalse(_ConfigFullSaveHasPending())
	AssertEqual("", _ConfigFullSaveBoundPath())
	AssertFalse(_ConfigFullSavePathMatches(TestLongTemp() . "\io_queue_one.toml"))
	AssertEqual(4, _TIOQ_Request("other"), "a settled queue can bind another file")
}
_TIOQ_Case("an acknowledgement settles exactly what it names", _TIOQ_Acknowledge)

_TIOQ_Abandon(State) {
	_TIOQ_Request(), _TIOQ_Request()
	State.timer_armed := true
	AssertTrue(_ConfigFullSaveAbandonThrough(1))
	AssertEqual(1, State.settled_generation)
	AssertEqual(0, State.committed_generation, "abandoned is not committed")
	AssertFalse(State.timer_armed)
	AssertTrue(_ConfigFullSaveHasPending())
	AssertTrue(_ConfigFullSaveAbandonThrough(50))
	AssertEqual(2, State.settled_generation)
	AssertEqual("", _ConfigFullSaveBoundPath())
}
_TIOQ_Case("abandoning settles without claiming bytes reached disk", _TIOQ_Abandon)





; =================================================
; =================================================
; ======= 3/ Rejection and reload authority =======
; =================================================
; =================================================

_TIOQ_Reject(State) {
	_TIOQ_Request()
	for Bad in [0, -1, "1", 2]
		AssertFalse(_ConfigFullSaveRejectExact(Bad), "only the single newest generation: " . Bad)
	AssertTrue(_ConfigFullSaveRejectExact(1))
	AssertEqual(1, State.settled_generation)
	AssertTrue(State.reload_required)
	AssertEqual(0, State.committed_generation)
	AssertTrue(_ConfigFullSaveCapture() == 1)
	AssertEqual(TestLongTemp() . "\io_queue_one.toml", _ConfigFullSaveBoundPath(), "the sealed file stays bound")
	AssertEqual(0, _TIOQ_Request(), "no new save once disk is authoritative")
}
_TIOQ_Case("rejecting the only request seals the queue for a reload", _TIOQ_Reject)

_TIOQ_RejectWithOlderPending(State) {
	_TIOQ_Request(), _TIOQ_Request()
	AssertFalse(_ConfigFullSaveRejectExact(2), "an older request would be lost")
	AssertFalse(_ConfigFullSaveRejectExact(1), "it is not the newest")
	AssertEqual(2, _ConfigFullSaveResolveFailure(2, _TIOQ_Timer), "both stay pending and are retried")
	AssertEqual(-1000, _TIOQ_Arms[1])
	AssertEqual(0, State.settled_generation)
}
_TIOQ_Case("a rejection never discards an older request", _TIOQ_RejectWithOlderPending)

_TIOQ_ResolveAnswers(State) {
	AssertEqual(1, _ConfigFullSaveResolveFailure(0, _TIOQ_Timer), "no request means reload")
	AssertEqual(0, _ConfigFullSaveResolveFailure(3, _TIOQ_Timer), "nothing pending is blocked")
	_TIOQ_Request()
	AssertEqual(1, _ConfigFullSaveResolveFailure(1, _TIOQ_Timer))
	AssertEqual(0, _TIOQ_Arms.Length)
}
_TIOQ_Case("a failure resolves to reload, retry or blocked", _TIOQ_ResolveAnswers)

_TIOQ_ResumeRejected(State) {
	_TIOQ_Request()
	AssertFalse(_ConfigFullSaveResumeRejected(1, _TIOQ_Timer), "nothing was rejected")
	_ConfigFullSaveRejectExact(1)
	for Bad in [0, "1", 2]
		AssertFalse(_ConfigFullSaveResumeRejected(Bad, _TIOQ_Timer))
	AssertEqual(0, _TIOQ_Arms.Length)
	AssertTrue(_ConfigFullSaveResumeRejected(1, _TIOQ_Timer))
	AssertEqual(0, State.settled_generation)
	AssertFalse(State.reload_required)
	AssertTrue(_ConfigFullSaveHasPending())
	AssertEqual(-1000, _TIOQ_Arms[1])
	AssertEqual(2, _TIOQ_Request())
}
_TIOQ_Case("a reload that did not happen gives the request back", _TIOQ_ResumeRejected)

_TIOQ_ResumeNeverUndoesACommit(State) {
	_TIOQ_Request()
	_ConfigFullSaveAcknowledge(1)
	State.reload_required := true
	AssertFalse(_ConfigFullSaveResumeRejected(1, _TIOQ_Timer))
	AssertEqual(1, State.settled_generation)
}
_TIOQ_Case("a committed generation is never made pending again", _TIOQ_ResumeNeverUndoesACommit)





; =================================================
; =================================================
; ======= 4/ Retry timer and failure notice =======
; =================================================
; =================================================

_TIOQ_Arming(State) {
	AssertTrue(_ConfigArmFullSaveRetry(-100, _TIOQ_Timer), "nothing pending needs no timer")
	AssertEqual(0, _TIOQ_Arms.Length)
	_TIOQ_Request()
	AssertTrue(_ConfigArmFullSaveRetry(250, _TIOQ_Timer))
	AssertEqual(-250, _TIOQ_Arms[1], "always a one-shot")
	AssertTrue(_ConfigArmFullSaveRetry(-100, _TIOQ_Timer))
	AssertEqual(1, _TIOQ_Arms.Length, "an armed retry is not doubled")
	AssertTrue(_ConfigFullSaveTimerStarted())
	AssertFalse(State.timer_armed)
	AssertFalse(_ConfigArmFullSaveRetry(0, _TIOQ_Timer), "a zero delay is refused")
	AssertFalse(State.timer_armed)
	AssertFalse(_ConfigArmFullSaveRetry(-100, _TIOQ_ThrowingTimer))
	AssertFalse(State.timer_armed, "a failed registration can be retried")
	AssertTrue(_ConfigFullSaveHasPending(), "and keeps the request")
}
_TIOQ_Case("a retry is armed once, and a failed timer keeps the request", _TIOQ_Arming)

_TIOQ_NoticeOncePerGeneration(State) {
	Count := []
	Notify := (Message, Options) => Count.Push(Message)
	_TIOQ_Request()
	AssertFalse(_ConfigReportDeferredFullSaveFailure(Notify))
	AssertFalse(_ConfigReportDeferredFullSaveFailure(Notify))
	AssertEqual(1, Count.Length)
	AssertEqual(t("onboarding.error.write_failed"), Count[1])
	_TIOQ_Request()
	_ConfigReportDeferredFullSaveFailure(Notify)
	AssertEqual(2, Count.Length)
}
_TIOQ_Case("a deferred failure is announced once per generation", _TIOQ_NoticeOncePerGeneration)

_TIOQ_IdleTimerDoesNothing(State) {
	Writes := []
	Result := _SaveFullConfigDeferred((*) => Writes.Push(1), _TIOQ_Timer)
	AssertEqual(1, Result)
	AssertEqual(0, Writes.Length)
}
_TIOQ_Case("a stale timer with nothing pending writes nothing", _TIOQ_IdleTimerDoesNothing)

_TIOQ_DataAdmission(State) {
	AssertTrue(_ConfigFullSaveCoordinatorDataAdmitted(State))
	Bad := [["requested_generation", -1], ["settled_generation", "0"], ["committed_generation", 1.5],
		["terminal_required_generation", -1], ["reported_failure_generation", ""],
		["bound_path", 5], ["bound_path_key", 5], ["reload_required", 2], ["timer_armed", -1]]
	for Row in Bad {
		Candidate := _TIOQ_Fresh()
		Candidate.%Row[1]% := Row[2]
		AssertFalse(_ConfigFullSaveCoordinatorDataAdmitted(Candidate), Row[1])
		AssertThrows(_ConfigFullSaveCoordinator.Bind(Candidate), Row[1] . " is refused as a replacement")
	}
	AssertEqual(State, _ConfigFullSaveCoordinator())
}
_TIOQ_Case("only a well-formed state can replace the coordinator", _TIOQ_DataAdmission)
