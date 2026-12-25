; tests/unit/ai/nav_event_owner/test_lifecycle_replay.ahk

; ==============================================================================
; MODULE: LLM Navigation Owner — Lifecycle Replay
; DESCRIPTION:
; How a pause and a resume move the owner, what replaces a suspension that cannot
; be proved, and how the retained plan is replayed.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Pausing the owner =======
; ====================================
; ====================================
_LNLR_FenceCase(State) {
	global _LLM_NavEventOwnerLifecycleQuiesced
	Refused(Name) {
		for Suspended in [true, false]
			AssertEqual(false, LLM_NavEventOwner_QuiesceForLifecycle(Suspended),
				Name . ": two lifecycle transitions never overlap")
		AssertEqual(false, _LLM_NavEventOwnerLifecycleQuiesced,
			Name . ": the refused transition leaves no fence")
		AssertEqual(0, State.SuspendCalls.Length + State.StopCalls, Name)
	}
	_LNAF_EachFence(["recovery", "resuming", "effect"], Refused)
}

Test("LLM nav event owner: a pause is refused inside another transition",
	(*) => _LNAF_WithOwner(_LNLR_FenceCase))

_LNLR_PauseCase(State) {
	global _LLM_NavEventOwnerLifecycleQuiesced, _LLM_NavEventOwnerLifecycleResuming
	global _LLM_NavEventOwnerServiceArmed, _LLM_NavEventOwnerReportTimes
	global _LLM_NavEventOwnerLifecycleResumePlan, _LLM_NavEventOwnerLifecycleResumePort
	_LNAF_CommitPlan(State)
	_LLM_NavEventOwnerSetServiceTimer(true)
	Seen := []
	State.Port["suspend"] := (Value) => (Seen.Push([Value,
		_LLM_NavEventOwnerLifecycleQuiesced, _LLM_NavEventOwnerLifecycleResuming]), 1)
	AssertEqual(true, LLM_NavEventOwner_QuiesceForLifecycle(true))
	AssertEqual(1, Seen.Length)
	AssertEqual(1, Seen[1][1], "a pause suspends the hook")
	AssertEqual(true, Seen[1][2], "the fence is up before the hook is suspended")
	AssertEqual(false, Seen[1][3], "a pause is no resume")
	AssertEqual(true, _LLM_NavEventOwnerLifecycleQuiesced, "the fence lasts the pause")
	AssertEqual(false, _LLM_NavEventOwnerServiceArmed, "no receipt is served in a pause")
	AssertEqual(true, LLM_NavEventOwner_QuiesceForLifecycle(true), "a pause is idempotent")
	AssertEqual(1, Seen.Length, "the second pause does not call the hook")
	AssertEqual(true, _LLM_NavEventOwnerLifecycleQuiesced)
	AssertEqual(0, _LLM_NavEventOwnerLifecycleResumePlan,
		"a suspended hook keeps its own plan")

	_LLM_NavEventOwnerLifecycleResumePort := State.Port
	AssertEqual(true, LLM_NavEventOwner_QuiesceForLifecycle(false))
	AssertEqual(2, Seen.Length)
	AssertEqual(0, Seen[2][1], "a resume lifts the native suspension")
	AssertEqual(true, Seen[2][2], "the fence is still up during the resume")
	AssertEqual(true, Seen[2][3], "the resume owns its transition")
	AssertEqual(false, _LLM_NavEventOwnerLifecycleQuiesced)
	AssertEqual(false, _LLM_NavEventOwnerLifecycleResuming)
	AssertEqual(true, _LLM_NavEventOwnerServiceArmed, "receipts are served again")
	AssertEqual(0, _LLM_NavEventOwnerLifecycleResumePort, "no intent survives a resume")
	AssertEqual(0, _LLM_NavEventOwnerLifecycleResumePlan)
	AssertEqual(0, State.StopCalls)
	AssertEqual(1, State.StartCalls.Length)
	AssertEqual(0, _LLM_NavEventOwnerReportTimes.Count)
	_LLM_NavEventOwnerSetServiceTimer(false)
}

Test("LLM nav event owner: a pause fences the owner and a resume lifts the fence",
	(*) => _LNAF_WithOwner(_LNLR_PauseCase))

_LNLR_StoppedCase(State) {
	global _LLM_NavEventOwnerLifecycleQuiesced, _LLM_NavEventOwnerReportTimes
	_LNAF_EachFence(["suspended"], (Name) => AssertEqual(true,
		LLM_NavEventOwner_QuiesceForLifecycle(true),
		"a stopped owner is safe to pause, even once AutoHotkey is suspended"))
	AssertEqual(true, _LLM_NavEventOwnerLifecycleQuiesced)
	AssertEqual(false, LLM_NavEventOwner_EnsureStarted(State.Port),
		"nothing starts during the pause")
	AssertEqual(true, LLM_NavEventOwner_QuiesceForLifecycle(false))
	AssertEqual(false, _LLM_NavEventOwnerLifecycleQuiesced)
	AssertEqual(0, State.StartCalls.Length + State.StopCalls + State.SuspendCalls.Length)
	AssertEqual(0, _LLM_NavEventOwnerReportTimes.Count)
	_LNAF_EachFence(["suspended"], (Name) => LLM_NavEventOwner_QuiesceForLifecycle(false))
	AssertEqual("Suspend transition could not be proved; stopping the hook",
		_LNAF_OnlyReport("a resume under a raw suspend proves nothing"))
}

Test("LLM nav event owner: a stopped owner pauses and resumes without a hook",
	(*) => _LNAF_WithoutOwner(_LNLR_StoppedCase))





; =====================================================
; =====================================================
; ======= 2/ A transition that cannot be proved =======
; =====================================================
; =====================================================
; Another transition happens while the hook acknowledges the suspension.
_LNLR_Cross(Name) {
	global _LLM_NavEventOwnerRuntimeEpoch
	if Name == "epoch"
		_LLM_NavEventOwnerRuntimeEpoch += 1
	else
		_LNAF_Raise(Name)
	return 1
}

_LNLR_UnprovedTable() {
	for Suspended in [true, false]
		for Name in ["!started", "quarantined", "stopping", "stop_pending",
			"recovery", "epoch", "suspended"]
			_LNAF_WithOwner(_LNLR_UnprovedCase.Bind(Suspended, Name))
}

_LNLR_UnprovedCase(Suspended, Name, State) {
	Label := (Suspended ? "pause" : "resume") . " crossed by " . Name
	if !Suspended
		AssertTrue(LLM_NavEventOwner_QuiesceForLifecycle(true), "setup: the owner pauses")
	State.Port["suspend"] := (*) => _LNLR_Cross(Name)
	LLM_NavEventOwner_QuiesceForLifecycle(Suspended)
	_LNAF_AssertReported("Suspend transition could not be proved; stopping the hook",
		Label . ": the acknowledgement is stale")
	AssertEqual(Name == "stopping" ? 0 : 1, State.StopCalls,
		Label . ": the stale hook is stopped once")
}

Test("LLM nav event owner: a transition that crosses a pause makes it stale",
	_LNLR_UnprovedTable)

_LNLR_FallbackTable() {
	; Suspended, a committed plan, the stop outcome, then the expected answer,
	; pause fence, starts and retained plan.
	for Row in [[true, true, "accept", true, true, 1, true],
		[true, false, "accept", true, true, 1, false],
		[true, true, "refuse", false, false, 1, true],
		[true, true, "pending", false, false, 1, true],
		[false, true, "accept", true, false, 2, false],
		[false, false, "accept", true, false, 1, false],
		[false, true, "refuse", false, false, 1, true],
		[false, true, "pending", false, false, 1, true]]
		_LNAF_WithOwner(_LNLR_FallbackCase.Bind(Row))
}

_LNLR_FallbackCase(Row, State) {
	global _LLM_NavEventOwnerLifecycleQuiesced, _LLM_NavEventOwnerLifecycleResuming
	global _LLM_NavEventOwnerLifecycleResumePlan, _LLM_NavEventOwnerLifecycleResumePort
	Label := (Row[1] ? "pause" : "resume") . (Row[2] ? " with a plan" : "")
		. ", stop " . Row[3]
	Plan := Row[2] ? _LNAF_CommitPlan(State) : 0
	if !Row[1]
		AssertTrue(LLM_NavEventOwner_QuiesceForLifecycle(true), "setup: the owner pauses")
	State.SuspendMode := "refuse"
	State.StopMode := Row[3]
	AssertEqual(Row[4], LLM_NavEventOwner_QuiesceForLifecycle(Row[1]), Label)
	_LNAF_AssertReported("Suspend transition could not be proved; stopping the hook", Label)
	AssertEqual(1, State.StopCalls, Label . ": one stop replaces the refused suspension")
	AssertEqual(Row[5], _LLM_NavEventOwnerLifecycleQuiesced,
		Label . ": only a proved pause keeps its fence")
	AssertEqual(false, _LLM_NavEventOwnerLifecycleResuming)
	AssertEqual(Row[6], State.StartCalls.Length, Label . ": only a resume restarts")
	AssertEqual(Row[7], _LLM_NavEventOwnerLifecycleResumePlan is Array,
		Label . ": the plan still owed")
	if Row[7] {
		AssertEqual(ObjPtr(Plan), ObjPtr(_LLM_NavEventOwnerLifecycleResumePlan), Label)
		AssertEqual(ObjPtr(State.Port), ObjPtr(_LLM_NavEventOwnerLifecycleResumePort), Label)
	}
	if Row[6] == 2
		AssertEqual(ObjPtr(Plan), ObjPtr(State.PreparedPlan), Label)
}

Test("LLM nav event owner: a refused suspension falls back on one proved stop",
	_LNLR_FallbackTable)

; A pause that falls back on a stop owes the plan of the running owner, not one
; an earlier transition left behind, unless no plan is running.
_LNLR_StaleIntentTable() {
	for Row in [["accept", true, "running"], ["accept", false, "stale"],
		["pending", true, "running"], ["pending", false, "stale"],
		["refuse", true, "stale"]]
		_LNAF_WithOwner(_LNLR_StaleIntent.Bind(Row))
}

_LNLR_StaleIntent(Row, State) {
	global _LLM_NavEventOwnerLifecycleResumePlan, _LLM_NavEventOwnerLifecycleResumePort
	Running := Row[2] ? _LNAF_CommitPlan(State) : 0
	Stale := _LNEO_Plan()
	StalePort := Map("stale", true)
	_LLM_NavEventOwnerLifecycleResumePlan := Stale
	_LLM_NavEventOwnerLifecycleResumePort := StalePort
	State.SuspendMode := "refuse"
	State.StopMode := Row[1]
	AssertEqual(Row[1] == "accept", LLM_NavEventOwner_QuiesceForLifecycle(true))
	IsRunning := Row[3] == "running"
	Label := "stop " . Row[1] . (Row[2] ? " with" : " without") . " a running plan"
	AssertEqual(ObjPtr(IsRunning ? Running : Stale),
		ObjPtr(_LLM_NavEventOwnerLifecycleResumePlan), Label)
	AssertEqual(ObjPtr(IsRunning ? State.Port : StalePort),
		ObjPtr(_LLM_NavEventOwnerLifecycleResumePort), Label)
}

Test("LLM nav event owner: a stopped pause owes the plan that was running",
	_LNLR_StaleIntentTable)

; A receipt service that is no function makes its timer calls raise.
_LNLR_BrokenServiceTable() {
	for Row in [["quarantined", false, 0,
		"Quarantined navigation-owner service could not resume: "],
		["", true, 1, "Receipt service timer transition failed: "],
		["plan", false, 1, ""]]
		_LNAF_WithOwner(_LNLR_BrokenService.Bind(Row))
}

_LNLR_BrokenService(Row, State) {
	global _LLM_NavEventOwnerServiceFn, _LLM_NavEventOwnerLifecycleResumePlan
	global _LLM_NavEventOwnerReportTimes
	Service := _LLM_NavEventOwnerServiceFn
	if Row[1] == "plan"
		_LLM_NavEventOwnerLifecycleResumePlan := _LNEO_Plan()
	else if Row[1] != ""
		_LNAF_Raise(Row[1])
	_LLM_NavEventOwnerServiceFn := {}
	try AssertEqual(false, LLM_NavEventOwner_QuiesceForLifecycle(Row[2]),
		"a transition whose service raises is not proved")
	finally _LLM_NavEventOwnerServiceFn := Service
	AssertEqual(Row[3], State.StopCalls)
	AssertEqual(1, State.StartCalls.Length, "nothing restarts over a broken service")
	Named := 0
	for Detail in _LLM_NavEventOwnerReportTimes
		if Row[4] != "" && InStr(Detail, Row[4], true) == 1
			Named += 1
	AssertEqual(Row[4] == "" ? 0 : 1, Named, "the broken service is named")
}

Test("LLM nav event owner: a transition over a broken receipt service is refused",
	_LNLR_BrokenServiceTable)

_LNLR_NoServiceCase(State) {
	global _LLM_NavEventOwnerServiceFn
	AssertTrue(LLM_NavEventOwner_QuiesceForLifecycle(true))
	_LLM_NavEventOwnerServiceFn := 0
	AssertEqual(true, LLM_NavEventOwner_QuiesceForLifecycle(false),
		"an owner without a service to resume is stopped instead")
	AssertEqual(1, State.StopCalls)
	_LNAF_AssertReported("Suspend transition could not be proved; stopping the hook",
		"a resume without its receipt service proves nothing")
}

Test("LLM nav event owner: a resume without its receipt service stops the hook",
	(*) => _LNAF_WithOwner(_LNLR_NoServiceCase))





; ===============================================================
; ===============================================================
; ======= 3/ Resuming an owner that owes a stop or a plan =======
; ===============================================================
; ===============================================================
_LNLR_OwedStopTable() {
	for Flag in ["stop_pending", "quarantined"]
		for HasService in [true, false]
			_LNAF_WithOwner(_LNLR_OwedStopCase.Bind(Flag, HasService))
}

_LNLR_OwedStopCase(Flag, HasService, State) {
	global _LLM_NavEventOwnerServiceFn, _LLM_NavEventOwnerServiceArmed
	global _LLM_NavEventOwnerLifecycleQuiesced, _LLM_NavEventOwnerLifecycleResuming
	global _LLM_NavEventOwnerReportTimes
	_LNAF_Raise("quiesced")
	_LNAF_Raise(Flag)
	if !HasService
		_LLM_NavEventOwnerServiceFn := 0
	AssertEqual(HasService, LLM_NavEventOwner_QuiesceForLifecycle(false),
		Flag . ": the resume succeeds with the service that settles the stop")
	AssertEqual(HasService, _LLM_NavEventOwnerServiceArmed, Flag)
	AssertEqual(0, State.SuspendCalls.Length + State.StopCalls,
		Flag . ": the ambiguous hook is never resumed in between")
	AssertEqual(false, _LLM_NavEventOwnerLifecycleQuiesced, Flag)
	AssertEqual(false, _LLM_NavEventOwnerLifecycleResuming, Flag)
	if HasService
		AssertEqual(0, _LLM_NavEventOwnerReportTimes.Count, Flag)
	else
		AssertEqual("Quarantined navigation-owner service was not re-armed on resume",
			_LNAF_OnlyReport(Flag))
	_LLM_NavEventOwnerSetServiceTimer(false)
}

Test("LLM nav event owner: a resume hands an owed stop to its service",
	_LNLR_OwedStopTable)

_LNLR_OwedPlanCase(State) {
	global _LLM_NavEventOwnerLifecycleResumePlan, _LLM_NavEventOwnerLifecycleResumePort
	global _LLM_NavEventOwnerPort, _LLM_NavEventOwnerLifecycleQuiesced
	Plan := _LNEO_Plan()
	Next := _LNEO_NewNativeState()
	_LLM_NavEventOwnerLifecycleResumePlan := Plan
	_LLM_NavEventOwnerLifecycleResumePort := Next.Port
	_LNAF_Raise("quiesced")
	State.StopMode := "refuse"
	AssertEqual(false, LLM_NavEventOwner_QuiesceForLifecycle(false),
		"a running owner must stop before its retained plan is replayed")
	AssertEqual(1, State.StopCalls)
	AssertEqual(0, Next.StartCalls.Length)
	AssertEqual(ObjPtr(Plan), ObjPtr(_LLM_NavEventOwnerLifecycleResumePlan))
	AssertEqual(0, State.SuspendCalls.Length, "the old hook is never resumed")
	State.StopMode := "accept"
	_LNAF_Raise("quiesced")
	AssertEqual(true, LLM_NavEventOwner_QuiesceForLifecycle(false))
	AssertEqual(2, State.StopCalls)
	AssertEqual(1, Next.StartCalls.Length)
	AssertEqual(ObjPtr(Plan), ObjPtr(Next.PreparedPlan))
	AssertEqual(ObjPtr(Next.Port), ObjPtr(_LLM_NavEventOwnerPort))
	AssertEqual(0, _LLM_NavEventOwnerLifecycleResumePlan)
	AssertEqual(false, _LLM_NavEventOwnerLifecycleQuiesced)

	; A pause whose fallback already stopped the hook only has the plan to replay.
	AssertTrue(LLM_NavEventOwner_Stop(false, true))
	_LLM_NavEventOwnerLifecycleResumePlan := Plan
	_LLM_NavEventOwnerLifecycleResumePort := Next.Port
	_LLM_NavEventOwnerPort := Next.Port
	_LNAF_Raise("quiesced")
	Stops := Next.StopCalls
	AssertEqual(true, LLM_NavEventOwner_QuiesceForLifecycle(false))
	AssertEqual(Stops, Next.StopCalls, "a stopped hook is not stopped again")
	AssertEqual(2, Next.StartCalls.Length)
}

Test("LLM nav event owner: a resume replays its retained plan after a proved stop",
	(*) => _LNAF_WithOwner(_LNLR_OwedPlanCase))





; ===================================
; ===================================
; ======= 4/ Replaying a plan =======
; ===================================
; ===================================
_LNLR_ReplayAdmission(State) {
	global _LLM_NavEventOwnerPendingStopRecovery, _LLM_NavEventOwnerLifecycleResumePlan
	global _LLM_NavEventOwnerLifecycleResumePort
	Plan := _LNEO_Plan()
	; One is the first generation a plan can be prepared under.
	_LNAF_Answer(State, "prepare_plan", 1)
	Refused(Owned, Name) {
		Recovery := _LLM_NavEventOwnerPendingStopRecovery
		AssertEqual(false, _LLM_NavEventOwnerRestartLifecyclePlan(Plan, State.Port, Owned),
			Name . ": the replay is not admitted")
		AssertEqual(0, State.StartCalls.Length, Name)
		AssertEqual(0, _LLM_NavEventOwnerLifecycleResumePlan,
			Name . ": a refused replay publishes no intent")
		AssertEqual(Recovery, _LLM_NavEventOwnerPendingStopRecovery,
			Name . ": a refused replay leaves the recovery to its owner")
	}
	Refused(true, "an owner that lost its recovery")
	_LNAF_EachFence(["recovery", "suspended"], Refused.Bind(false))
	_LNAF_Raise("recovery")
	_LNAF_EachFence(["suspended"], Refused.Bind(true))
	Seen := []
	State.Port["start"] := (*) => (Seen.Push([_LLM_NavEventOwnerPendingStopRecovery,
		_LLM_NavEventOwnerLifecycleResumePlan]), 1)
	AssertEqual(true, _LLM_NavEventOwnerRestartLifecyclePlan(Plan, State.Port, true),
		"the owner of a recovery replays inside it")
	AssertEqual(true, _LLM_NavEventOwnerPendingStopRecovery,
		"a recovery owned by the caller is the caller's to release")
	_LNAF_Raise("!recovery")
	AssertTrue(LLM_NavEventOwner_Stop(false, true))
	AssertEqual(true, _LLM_NavEventOwnerRestartLifecyclePlan(Plan, State.Port))
	AssertEqual(false, _LLM_NavEventOwnerPendingStopRecovery,
		"a replay releases the recovery it took")
	for Row in Seen {
		AssertEqual(true, Row[1], "the recovery is held during the start")
		AssertEqual(ObjPtr(Plan), ObjPtr(Row[2]), "the intent is published before the start")
	}
	AssertEqual(2, Seen.Length)
	AssertEqual(0, _LLM_NavEventOwnerLifecycleResumePlan)
	AssertEqual(0, _LLM_NavEventOwnerLifecycleResumePort)
}

Test("LLM nav event owner: a replay runs inside exactly one recovery",
	(*) => _LNAF_WithoutOwner(_LNLR_ReplayAdmission))

; Another transition takes the intent over while the plan commits.
_LNLR_TakeIntent(Plan) {
	global _LLM_NavEventOwnerLifecycleResumePlan
	_LLM_NavEventOwnerLifecycleResumePlan := Plan
	return 1
}

_LNLR_ReplayFailures() {
	Unrestored := "Resume fallback stopped the hook but could not restore its committed plan"
	for Row in [
		["prepare_plan", () => 0, Unrestored],
		["prepare_plan", () => -1, Unrestored],
		["prepare_plan", () => "41", Unrestored],
		["commit_plan", () => 0, Unrestored],
		["commit_plan", () => _LNLR_TakeIntent(_LNEO_Plan()), ""],
		["commit_plan", () => _LNLR_TakeIntent(0), ""],
		["commit_plan", () => (_LNAF_Raise("!recovery"), 1), ""]]
		_LNAF_WithoutOwner(_LNLR_ReplayFailure.Bind(Row))
}

_LNLR_ReplayFailure(Row, State) {
	global _LLM_NavEventOwnerLifecycleResumePlan, _LLM_NavEventOwnerLifecycleResumePort
	global _LLM_NavEventOwnerStarted, _LLM_NavEventOwnerPendingStopRecovery
	global _LLM_NavEventOwnerReportTimes
	Plan := _LNEO_Plan()
	Answer := Row[2]
	State.Port[Row[1]] := (*) => Answer.Call()
	AssertEqual(false, _LLM_NavEventOwnerRestartLifecyclePlan(Plan, State.Port),
		Row[1] . ": a plan that is not exactly restored is no resume")
	AssertEqual(1, State.StopCalls, "the hook without its plan is stopped")
	AssertEqual(false, _LLM_NavEventOwnerStarted)
	AssertEqual(ObjPtr(Plan), ObjPtr(_LLM_NavEventOwnerLifecycleResumePlan),
		"the exact plan is kept for a later resume")
	AssertEqual(ObjPtr(State.Port), ObjPtr(_LLM_NavEventOwnerLifecycleResumePort))
	AssertEqual(false, _LLM_NavEventOwnerPendingStopRecovery)
	if Row[3] == ""
		AssertEqual(0, _LLM_NavEventOwnerReportTimes.Count,
			"an intent another transition replaced is no failure")
	else
		AssertEqual(Row[3], _LNAF_OnlyReport("the lost plan is named"))
}

Test("LLM nav event owner: a replay that cannot restore its plan stops and keeps it",
	_LNLR_ReplayFailures)
