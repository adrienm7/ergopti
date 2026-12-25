; tests/unit/ai/nav_event_owner/test_recovery_admission.ahk

; ==============================================================================
; MODULE: LLM Navigation Owner — Recovery Admission
; DESCRIPTION:
; When a pending stop, a start rollback, a quarantine or a health fault may stop
; and replay the owner, and what one service tick does.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================================================
; ==========================================================
; ======= 1/ Terminal debt and the lifecycle barrier =======
; ==========================================================
; ==========================================================
; Leaves one debt a stop may not erase, by the name the tables use.
_LNRA_Owe(Debt) {
	global _LLM_NavEventOwnerClaimedReceipt, _LLM_NavEventOwnerPendingRepaints
	global _LLM_NavEventOwnerProfileEffectActive
	_LLM_NavEventOwnerClaimedReceipt := Debt == "claimed receipt" ? Map("seq", 1) : 0
	_LLM_NavEventOwnerPendingRepaints := Debt == "pending repaint" ? Map(3, {}) : Map()
	_LLM_NavEventOwnerProfileEffectActive := Debt == "profile effect"
}

_LNRA_DebtCase(State) {
	AssertEqual(false, _LLM_NavEventOwnerHasTerminalDebt(), "a settled owner owes nothing")
	for Debt in ["claimed receipt", "pending repaint", "profile effect"] {
		_LNRA_Owe(Debt)
		AssertEqual(true, _LLM_NavEventOwnerHasTerminalDebt(), "owed: " . Debt)
	}
	_LNRA_Owe("")
	AssertEqual(false, LLM_NavEventOwner_LifecycleBarrierActive(),
		"a running owner raises no barrier")
	_LNAF_EachFence(["recovery", "quiesced"], (Name) => AssertEqual(true,
		LLM_NavEventOwner_LifecycleBarrierActive(), Name . " is a barrier"))
}

Test("LLM nav event owner: a receipt, a repaint or a running effect is terminal debt",
	(*) => _LNAF_WithOwner(_LNRA_DebtCase))





; ========================================================
; ========================================================
; ======= 2/ Recovering a stop or a start rollback =======
; ========================================================
; ========================================================
; Both recoveries share one contract: the flag that asks for them, and the call.
_LNRA_EachRecovery(RecoveryCase) {
	_LNAF_WithOwner(RecoveryCase.Bind("stop_pending",
		_LLM_NavEventOwnerRecoverPendingStop))
	_LNAF_WithOwner(RecoveryCase.Bind("rollback",
		_LLM_NavEventOwnerRecoverStartRollback))
}

_LNRA_RecoveryFences(Flag, Recover, State) {
	global _LLM_NavEventOwnerPendingStopRecovery
	AssertEqual(true, Recover.Call(), Flag . ": nothing to recover is a success")
	AssertEqual(0, State.StopCalls, Flag . ": nothing to recover stops nothing")
	_LNAF_Raise(Flag)
	Refused(Name) {
		AssertEqual(false, Recover.Call(), Flag . ": refused under " . Name)
		AssertEqual(0, State.StopCalls, Flag . ": the hook is left alone under " . Name)
		AssertEqual(Name == "recovery", _LLM_NavEventOwnerPendingStopRecovery,
			Flag . ": a refusal neither takes nor releases the recovery")
	}
	_LNAF_EachFence(["suspended", "quiesced", "recovery", "drain", "effect"], Refused)
	for Debt in ["claimed receipt", "pending repaint"] {
		_LNRA_Owe(Debt)
		Refused(Debt)
	}
	_LNRA_Owe("")
}

Test("LLM nav event owner: a recovery waits for every fence and debt",
	(*) => _LNRA_EachRecovery(_LNRA_RecoveryFences))

_LNRA_RecoveryStop(Flag, Recover, State) {
	global _LLM_NavEventOwnerPendingStopRecovery
	_LNAF_Raise(Flag)
	Seen := []
	Answer := 0
	State.Port["stop"] := (*) => (Seen.Push(_LLM_NavEventOwnerPendingStopRecovery), Answer)
	AssertEqual(false, Recover.Call(), Flag . ": a refused stop recovers nothing")
	AssertEqual(1, Seen.Length)
	AssertEqual(true, Seen[1], Flag . ": the recovery is reserved during the stop")
	AssertEqual(false, _LLM_NavEventOwnerPendingStopRecovery,
		Flag . ": a failed recovery can be tried again")
	Answer := 1
	AssertEqual(true, Recover.Call(), Flag . ": an acknowledged stop ends the recovery")
	AssertEqual(2, Seen.Length)
	AssertEqual(false, _LLM_NavEventOwnerPendingStopRecovery)
	AssertEqual(0, %_LNAF_Fences()[Flag]%, Flag . ": the debt is settled")
	AssertEqual(1, State.StartCalls.Length,
		Flag . ": without a retained plan nothing restarts")
}

Test("LLM nav event owner: a recovery ends with one acknowledged stop",
	(*) => _LNRA_EachRecovery(_LNRA_RecoveryStop))

_LNRA_RecoveryReplay(Flag, Recover, State) {
	global _LLM_NavEventOwnerLifecycleResumePlan, _LLM_NavEventOwnerLifecycleResumePort
	global _LLM_NavEventOwnerPort, _LLM_NavEventOwnerCommittedPlan
	global _LLM_NavEventOwnerPendingStopRecovery
	Plan := _LNEO_Plan()
	Next := _LNEO_NewNativeState()
	_LLM_NavEventOwnerLifecycleResumePlan := Plan
	_LLM_NavEventOwnerLifecycleResumePort := Next.Port
	Next.StartMode := "refuse"
	_LNAF_Raise(Flag)
	AssertEqual(false, Recover.Call(), Flag . ": a refused replay is not a recovery")
	AssertEqual(ObjPtr(Plan), ObjPtr(_LLM_NavEventOwnerLifecycleResumePlan),
		Flag . ": a refused replay keeps its plan")
	AssertEqual(1, Next.StartCalls.Length)
	AssertEqual(false, _LLM_NavEventOwnerPendingStopRecovery)
	Next.StartMode := "accept"
	_LNAF_Raise(Flag)
	AssertEqual(true, Recover.Call(), Flag . ": the retained plan is replayed")
	AssertEqual(2, Next.StartCalls.Length)
	AssertEqual(ObjPtr(Plan), ObjPtr(Next.PreparedPlan))
	AssertEqual(ObjPtr(Next.Port), ObjPtr(_LLM_NavEventOwnerPort),
		Flag . ": the plan is replayed on its own port")
	AssertEqual(ObjPtr(Plan), ObjPtr(_LLM_NavEventOwnerCommittedPlan))
	AssertEqual(0, _LLM_NavEventOwnerLifecycleResumePlan,
		Flag . ": a replayed plan is no longer owed")
	AssertEqual(false, _LLM_NavEventOwnerPendingStopRecovery)
}

Test("LLM nav event owner: a recovery replays the exact retained plan",
	(*) => _LNRA_EachRecovery(_LNRA_RecoveryReplay))





; =============================
; =============================
; ======= 3/ Quarantine =======
; =============================
; =============================
_LNRA_QuarantineFences(State) {
	global _LLM_NavEventOwnerPendingStopRecovery
	AssertEqual(true, _LLM_NavEventOwnerQuarantineNow(), "a trusted owner needs no stop")
	AssertEqual(0, State.StopCalls)
	_LNAF_Raise("quarantined")
	Refused(Name) {
		AssertEqual(false, _LLM_NavEventOwnerQuarantineNow(), "refused under " . Name)
		AssertEqual(0, State.StopCalls, "the hook is left alone under " . Name)
		AssertEqual(Name == "recovery", _LLM_NavEventOwnerPendingStopRecovery)
	}
	_LNAF_EachFence(["stop_pending", "recovery", "effect"], Refused)
	for Debt in ["claimed receipt", "pending repaint"] {
		_LNRA_Owe(Debt)
		Refused(Debt)
	}
	_LNRA_Owe("")
	AssertEqual(true, _LLM_NavEventOwnerQuarantineNow())
	AssertEqual(1, State.StopCalls, "a settled quarantine stops the hook")
	AssertEqual(1, State.StartCalls.Length, "a quarantine without a plan restarts nothing")
	AssertEqual(false, _LLM_NavEventOwnerPendingStopRecovery)
}

Test("LLM nav event owner: a quarantine stops only a settled owner",
	(*) => _LNAF_WithOwner(_LNRA_QuarantineFences))

_LNRA_BackoffCase(State) {
	global _LLM_NavEventOwnerReportTimes
	global _LLM_NavEventOwnerLastQuarantineStopAttemptTick
	State.StopMode := "refuse"
	_LNAF_Raise("quarantined")
	Attempt(Last, Respect, Expected, Message) {
		global _LLM_NavEventOwnerLastQuarantineStopAttemptTick
		Before := State.StopCalls
		_LLM_NavEventOwnerLastQuarantineStopAttemptTick := Last
		Now := A_TickCount
		AssertEqual(false, _LLM_NavEventOwnerQuarantineNow(Respect), Message)
		AssertEqual(Before + Expected, State.StopCalls, Message)
		if Expected
			AssertTrue(_LLM_NavEventOwnerLastQuarantineStopAttemptTick >= Now,
				"an attempt starts the next wait")
		else
			AssertEqual(Last, _LLM_NavEventOwnerLastQuarantineStopAttemptTick,
				"a skipped attempt does not extend the wait")
	}
	Attempt(0, true, 1, "a first attempt never waits")
	Attempt(A_TickCount, true, 0, "a retry waits after an attempt")
	Attempt(A_TickCount - 400, true, 0, "a retry waits for one second")
	Attempt(A_TickCount - 1000, true, 1, "a retry runs once the second has passed")
	Attempt(A_TickCount + 100000, true, 1, "a tick counter that wrapped does not block it")
	Attempt(A_TickCount, false, 1, "a direct quarantine never waits")
	AssertEqual("Navigation event owner quarantine stop was not acknowledged",
		_LNRA_LastReportBeside("stage=native_stop outcome=refused result_type=Integer result_code=0"),
		"the unproved quarantine is named")
	State.StopMode := "accept"
	_LNAF_ClearReports()
	AssertEqual(true, _LLM_NavEventOwnerQuarantineNow())
	AssertEqual(0, _LLM_NavEventOwnerLastQuarantineStopAttemptTick,
		"a proved stop forgets the attempts")
	AssertEqual(0, _LLM_NavEventOwnerReportTimes.Count, "a proved stop is no failure")
}

; The single report made beside ``Known``.
_LNRA_LastReportBeside(Known) {
	global _LLM_NavEventOwnerReportTimes
	AssertEqual(2, _LLM_NavEventOwnerReportTimes.Count)
	AssertTrue(_LLM_NavEventOwnerReportTimes.Has(Known))
	for Detail in _LLM_NavEventOwnerReportTimes
		if Detail != Known
			return Detail
}

Test("LLM nav event owner: the service retries a refused quarantine once a second",
	(*) => _LNAF_WithOwner(_LNRA_BackoffCase))

_LNRA_QuarantineReplayTable() {
	for Name in ["", "suspended", "quiesced", "!recovery"]
		_LNAF_WithOwner(_LNRA_QuarantineReplay.Bind(Name))
}

_LNRA_QuarantineReplay(Crossing, State) {
	global _LLM_NavEventOwnerLifecycleResumePlan, _LLM_NavEventOwnerLifecycleResumePort
	Plan := _LNEO_Plan()
	Next := _LNEO_NewNativeState()
	_LLM_NavEventOwnerLifecycleResumePlan := Plan
	_LLM_NavEventOwnerLifecycleResumePort := Next.Port
	_LNAF_Raise("quarantined")
	State.Port["stop"] := (*) => (Crossing == "" ? 0 : _LNAF_Raise(Crossing), 1)
	AssertEqual(true, _LLM_NavEventOwnerQuarantineNow(),
		"the proved stop is the result, crossed by <" . Crossing . ">")
	if Crossing == "" {
		AssertEqual(1, Next.StartCalls.Length, "the retained plan is replayed")
		AssertEqual(ObjPtr(Plan), ObjPtr(Next.PreparedPlan))
		AssertEqual(0, _LLM_NavEventOwnerLifecycleResumePlan)
		return
	}
	AssertEqual(0, Next.StartCalls.Length, "nothing restarts across " . Crossing)
	AssertEqual(ObjPtr(Plan), ObjPtr(_LLM_NavEventOwnerLifecycleResumePlan),
		"the plan waits for the end of " . Crossing)
	AssertEqual(ObjPtr(Next.Port), ObjPtr(_LLM_NavEventOwnerLifecycleResumePort))
}

Test("LLM nav event owner: a quarantine replays its plan unless a pause crossed it",
	_LNRA_QuarantineReplayTable)

_LNRA_PublishQuarantineCase(State) {
	global _LLM_NavEventOwnerStarted, _LLM_NavEventOwnerQuarantined
	Seen := []
	State.Port["stop"] := (*) => (Seen.Push([_LLM_NavEventOwnerStarted,
		_LLM_NavEventOwnerQuarantined]), 0)
	AssertEqual(false, _LLM_NavEventOwnerQuarantine("Broken owner."),
		"a quarantine always answers false")
	AssertEqual(1, Seen.Length, "outside Critical the hook stops at once")
	AssertEqual(false, Seen[1][1], "the owner is withdrawn before the stop")
	AssertEqual(true, Seen[1][2], "and quarantined before the stop")
	_LNAF_AssertReported("Broken owner", "the reason is reported")
	PreviousCritical := Critical("On")
	try {
		AssertEqual(false, _LLM_NavEventOwnerQuarantine("Critical owner."))
		AssertEqual(1, Seen.Length, "a critical thread never joins the hook thread")
	} finally Critical(PreviousCritical)
	Started := A_TickCount
	while Seen.Length < 2 && !TickExpired(Started, TEST_NATIVE_SETTLE_TIMEOUT_MS)
		Sleep(5)
	Sleep(40)  ; host-bound: a run that must not come has no event to wait for
	AssertEqual(2, Seen.Length, "the deferred stop is attempted exactly once")
}

Test("LLM nav event owner: a quarantine is published before its stop",
	(*) => _LNAF_WithOwner(_LNRA_PublishQuarantineCase))





; ================================================
; ================================================
; ======= 4/ Native health and the service =======
; ================================================
; ================================================
_LNRA_HealthFences(State) {
	global _LLM_NavEventOwnerRuntimeEpoch
	State.LastOsError := 5
	Idle(Name) {
		AssertEqual(true, _LLM_NavEventOwnerCheckNativeHealth(),
			Name . ": an owner in transition is not questioned")
		AssertEqual(0, State.LastErrorCalls, Name)
		AssertEqual(false, _LLM_NavEventOwnerRecoverNativeHealth(5,
			_LLM_NavEventOwnerRuntimeEpoch), Name . ": nor is it restarted")
		AssertEqual(0, State.StopCalls, Name)
	}
	_LNAF_EachFence(["!started", "quarantined", "starting", "stopping",
		"stop_pending", "recovery"], Idle)
	AssertEqual(false, _LLM_NavEventOwnerRecoverNativeHealth(5,
		_LLM_NavEventOwnerRuntimeEpoch - 1), "a fault of an older epoch restarts nothing")
	AssertEqual(0, State.StopCalls)
}

Test("LLM nav event owner: a health fault is ignored during a transition",
	(*) => _LNAF_WithOwner(_LNRA_HealthFences))

_LNRA_HealthTable() {
	Unread := "Navigation event owner health query was not acknowledged; restarting its exact plan"
	for Row in [[0, ""], [5, "Navigation event owner reported Win32 5; restarting its exact plan"],
		[1, "Navigation event owner reported Win32 1; restarting its exact plan"],
		[-1, Unread], ["0", Unread], ["5", Unread], ["", Unread], [0.0, Unread],
		[Error("health"), Unread]]
		for HasPlan in [true, false]
			_LNAF_WithOwner(_LNRA_HealthCase.Bind(Row[1], Row[2], HasPlan))
}

_LNRA_HealthCase(Answer, Report, HasPlan, State) {
	global _LLM_NavEventOwnerReportTimes, _LLM_NavEventOwnerStarted
	global _LLM_NavEventOwnerLifecycleResumePlan, _LLM_NavEventOwnerQuarantined
	Plan := HasPlan ? _LNAF_CommitPlan(State) : 0
	Calls := _LNAF_Answer(State, "last_error", Answer)
	AssertEqual(true, _LLM_NavEventOwnerCheckNativeHealth(),
		"a healthy or restarted owner is healthy")
	AssertEqual(1, Calls.Length)
	if Report == "" {
		AssertEqual(0, State.StopCalls, "error zero is health")
		AssertEqual(0, _LLM_NavEventOwnerReportTimes.Count)
		return
	}
	AssertEqual(1, State.StopCalls, "a fault stops the hook once")
	AssertEqual(Report, _LNAF_OnlyReport("the fault is named"))
	AssertEqual(HasPlan ? 2 : 1, State.StartCalls.Length,
		"only an owner with a committed plan restarts")
	AssertEqual(HasPlan ? true : false, _LLM_NavEventOwnerStarted)
	AssertEqual(false, _LLM_NavEventOwnerQuarantined)
	AssertEqual(0, _LLM_NavEventOwnerLifecycleResumePlan)
	if HasPlan
		AssertEqual(ObjPtr(Plan), ObjPtr(State.PreparedPlan), "the exact plan is replayed")
}

Test("LLM nav event owner: only the integer zero is a healthy native error",
	_LNRA_HealthTable)

_LNRA_HealthRefusedCase(State) {
	global _LLM_NavEventOwnerLifecycleResumePlan, _LLM_NavEventOwnerLifecycleResumePort
	global _LLM_NavEventOwnerStarted, _LLM_NavEventOwnerQuarantined
	Plan := _LNAF_CommitPlan(State)
	State.LastOsError := 6
	State.StopMode := "refuse"
	AssertEqual(false, _LLM_NavEventOwnerCheckNativeHealth(),
		"a fault whose stop is refused is not recovered")
	AssertEqual(false, _LLM_NavEventOwnerStarted, "the faulty owner is withdrawn")
	AssertEqual(true, _LLM_NavEventOwnerQuarantined)
	AssertEqual(ObjPtr(Plan), ObjPtr(_LLM_NavEventOwnerLifecycleResumePlan),
		"the plan to restart is kept")
	AssertEqual(ObjPtr(State.Port), ObjPtr(_LLM_NavEventOwnerLifecycleResumePort))
}

Test("LLM nav event owner: a fault with a refused stop keeps its plan",
	(*) => _LNAF_WithOwner(_LNRA_HealthRefusedCase))

_LNRA_ServiceTable() {
	; Flags raised, then the expected polls, health reads and stops.
	for Row in [[[], 1, 1, 0], [["!started"], 0, 0, 0],
		[["quarantined"], 1, 0, 1], [["quarantined", "!started"], 1, 0, 1],
		[["stop_pending"], 1, 0, 1], [["stop_pending", "quarantined", "!started"], 1, 0, 1],
		[["rollback"], 1, 1, 1], [["rollback", "quarantined"], 1, 0, 1],
		[["stop_pending", "rollback"], 1, 0, 1]]
		_LNAF_WithOwner(_LNRA_ServiceCase.Bind(Row))
}

_LNRA_ServiceCase(Row, State) {
	Label := "flags"
	for Name in Row[1] {
		_LNAF_Raise(Name)
		Label .= " " . Name
	}
	State.StopMode := "refuse"
	Polls := State.PollCalls
	AssertEqual("", _LLM_NavEventOwnerService(), Label)
	AssertEqual(Row[2], State.PollCalls - Polls, Label . ": receipts are polled")
	AssertEqual(Row[3], State.LastErrorCalls, Label . ": health is read")
	AssertEqual(Row[4], State.StopCalls, Label . ": one stop is attempted at most")
}

Test("LLM nav event owner: one service tick drains, checks health and retries one stop",
	_LNRA_ServiceTable)

_LNRA_ServiceBackoffCase(State) {
	State.StopMode := "refuse"
	_LNAF_Raise("quarantined")
	_LLM_NavEventOwnerService()
	_LLM_NavEventOwnerService()
	AssertEqual(1, State.StopCalls, "a service tick respects the wait between stops")
	AssertEqual(0, _LLM_NavEventOwnerOnWake(1, 2, 3, 4), "a wake message is answered zero")
}

Test("LLM nav event owner: a service tick respects the quarantine wait",
	(*) => _LNAF_WithOwner(_LNRA_ServiceBackoffCase))

_LNRA_ScheduledDrainCase(State) {
	Before := State.PollCalls
	AssertEqual(true, LLM_NavEventOwner_ScheduleDrain())
	AssertEqual(Before, State.PollCalls, "the drain waits for the current thread")
	try {
		Started := A_TickCount
		while State.PollCalls == Before
				&& !TickExpired(Started, TEST_NATIVE_SETTLE_TIMEOUT_MS)
			Sleep(5)
		Sleep(40)  ; host-bound: a run that must not come has no event to wait for
		AssertEqual(Before + 1, State.PollCalls, "one scheduled drain runs once")
	} finally SetTimer(_LLM_NavEventOwnerRetryDrain, 0)
}

Test("LLM nav event owner: a scheduled drain runs exactly once",
	(*) => _LNAF_WithOwner(_LNRA_ScheduledDrainCase))
