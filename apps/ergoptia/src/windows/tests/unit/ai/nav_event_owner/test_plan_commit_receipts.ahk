; tests/unit/ai/nav_event_owner/test_plan_commit_receipts.ahk

; ==============================================================================
; MODULE: LLM Navigation Owner — Plan Commit Receipts
; DESCRIPTION:
; Which plans are prepared and committed, what a pause that crosses the commit
; leaves, and how test events and terminal captures reach the port.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================================
; ==================================================
; ======= 1/ Preparing and committing a plan =======
; ==================================================
; ==================================================
_LNPC_PrepareTable(State) {
	global _LLM_NavEventOwnerPreparedPlans, _LLM_NavEventOwnerReportTimes
	Plan := _LNEO_Plan()
	for Answer in [0, -1, "41", 41.0, ""] {
		Calls := _LNAF_Answer(State, "prepare_plan", Answer)
		Result := LLM_NavEventOwner_PreparePlan(Plan, State.Port)
		AssertTrue(Result is Integer, "a refused plan has no generation")
		AssertEqual(0, Result, "a refused plan has no generation")
		AssertEqual(ObjPtr(Plan), ObjPtr(Calls[1][1]), "the port receives the exact plan")
	}
	AssertEqual(0, _LLM_NavEventOwnerPreparedPlans.Count, "a refused plan is not kept")
	AssertEqual(0, _LLM_NavEventOwnerReportTimes.Count, "a refusal is not an error")
	_LNAF_Answer(State, "prepare_plan", Error("bad route"))
	AssertEqual(0, LLM_NavEventOwner_PreparePlan(Plan, State.Port))
	AssertEqual("Navigation event-owner plan preparation failed: bad route",
		_LNAF_OnlyReport("a preparation that throws is named"))
	Interrupts := []
	State.Port["prepare_plan"] := (*) => (Interrupts.Push(A_IsCritical), 1)
	AssertEqual(1, LLM_NavEventOwner_PreparePlan(Plan, State.Port),
		"one is the first generation")
	AssertEqual(ObjPtr(Plan), ObjPtr(_LLM_NavEventOwnerPreparedPlans[1]),
		"the plan waits under its generation")
	AssertTrue(Interrupts[1] > 0, "no thread may interrupt a preparation")
}

Test("LLM nav event owner: a plan is prepared under a positive generation",
	(*) => _LNAF_WithOwner(_LNPC_PrepareTable))

_LNPC_PrepareFences(State) {
	Plan := _LNEO_Plan()
	Refused(Allow, Name) {
		AssertEqual(0, LLM_NavEventOwner_PreparePlan(Plan, State.Port, Allow),
			Name . ": a fenced owner prepares nothing")
		AssertEqual(0, State.PrepareCalls, Name)
	}
	_LNAF_EachFence(["suspended", "stopping", "recovery", "quiesced"], Refused.Bind(false))
	_LNAF_EachFence(["suspended", "stopping"], Refused.Bind(true))
	_LNAF_EachFence(["recovery", "quiesced"], (Name) => AssertEqual(_LNEO_PLAN_GENERATION,
		LLM_NavEventOwner_PreparePlan(Plan, State.Port, true),
		Name . ": the lifecycle replay prepares under its own fence"))
	AssertEqual(2, State.PrepareCalls)
}

Test("LLM nav event owner: a fence refuses a plan before the port",
	(*) => _LNAF_WithOwner(_LNPC_PrepareFences))

_LNPC_CommitFences(State) {
	global _LLM_NavEventOwnerCommittedPlan, _LLM_NavEventOwnerPreparedPlans
	Plan := _LNEO_Plan()
	_LLM_NavEventOwnerPreparedPlans := Map(5, Plan, 6, "no plan")
	Refused(Allow, Name) {
		AssertEqual(false, LLM_NavEventOwner_CommitPlan(5, Allow),
			Name . ": a fenced owner commits nothing")
		AssertEqual(0, State.CommitPlanCalls.Length, Name)
	}
	Always := ["suspended", "!started", "quarantined", "starting", "rollback",
		"stopping", "stop_pending"]
	_LNAF_EachFence(Always, Refused.Bind(true))
	Always.Push("recovery", "quiesced")
	_LNAF_EachFence(Always, Refused.Bind(false))
	for Generation in [4, 6]
		AssertEqual(false, LLM_NavEventOwner_CommitPlan(Generation),
			"only a prepared plan commits")
	AssertEqual(0, State.CommitPlanCalls.Length)
	AssertEqual(0, _LLM_NavEventOwnerCommittedPlan)
	_LNAF_EachFence(["recovery", "quiesced"], Replay)
	Replay(Name) {
		global _LLM_NavEventOwnerPreparedPlans
		_LLM_NavEventOwnerPreparedPlans[5] := Plan
		AssertEqual(true, LLM_NavEventOwner_CommitPlan(5, true),
			Name . ": the lifecycle replay commits under its own fence")
	}
	AssertEqual(2, State.CommitPlanCalls.Length)
	AssertEqual(5, State.CommitPlanCalls[1], "the port receives the generation")
	AssertEqual(ObjPtr(Plan), ObjPtr(_LLM_NavEventOwnerCommittedPlan))
	AssertFalse(_LLM_NavEventOwnerPreparedPlans.Has(5), "a committed plan no longer waits")
}

Test("LLM nav event owner: only a prepared plan commits, outside every fence",
	(*) => _LNAF_WithOwner(_LNPC_CommitFences))

_LNPC_CommitRefusals(State) {
	global _LLM_NavEventOwnerCommittedPlan, _LLM_NavEventOwnerPreparedPlans
	Answers := _LNAF_NotAcks()
	Answers.Push(Error("commit"))
	Current := _LNAF_CommitPlan(State)
	for Answer in Answers {
		_LLM_NavEventOwnerPreparedPlans := Map(5, _LNEO_Plan())
		_LNAF_Answer(State, "commit_plan", Answer)
		AssertEqual(false, LLM_NavEventOwner_CommitPlan(5),
			"only the integer one acknowledges a plan")
		AssertEqual(ObjPtr(Current), ObjPtr(_LLM_NavEventOwnerCommittedPlan),
			"a refused plan leaves the current one in place")
		AssertEqual(0, _LLM_NavEventOwnerPreparedPlans.Count,
			"a refused generation cannot be committed later")
	}
	AssertEqual(0, State.StopCalls)
}

Test("LLM nav event owner: a refused plan leaves the committed one in place",
	(*) => _LNAF_WithOwner(_LNPC_CommitRefusals))

; What another transition does while the hook acknowledges generation five.
_LNPC_Cross(Name, Other) {
	global _LLM_NavEventOwnerRuntimeEpoch, _LLM_NavEventOwnerPreparedPlans
	if Name == "epoch"
		_LLM_NavEventOwnerRuntimeEpoch += 1
	else if Name == "deleted"
		_LLM_NavEventOwnerPreparedPlans.Delete(5)
	else if Name == "replaced"
		_LLM_NavEventOwnerPreparedPlans[5] := Other
	else
		_LNAF_Raise(Name)
	return 1
}

_LNPC_CrossedCommits() {
	for Name in ["!started", "epoch", "deleted", "replaced"]
		_LNAF_WithOwner(_LNPC_CrossedCommit.Bind(Name))
}

_LNPC_CrossedCommit(Name, State) {
	global _LLM_NavEventOwnerCommittedPlan, _LLM_NavEventOwnerPreparedPlans
	Other := _LNEO_Plan()
	_LLM_NavEventOwnerPreparedPlans := Map(5, _LNEO_Plan())
	State.Port["commit_plan"] := (*) => _LNPC_Cross(Name, Other)
	AssertEqual(false, LLM_NavEventOwner_CommitPlan(5),
		Name . ": a stale acknowledgement publishes no plan")
	AssertEqual(0, _LLM_NavEventOwnerCommittedPlan, Name)
	if Name == "replaced"
		AssertEqual(ObjPtr(Other), ObjPtr(_LLM_NavEventOwnerPreparedPlans[5]),
			"the newer plan keeps waiting")
	AssertEqual(0, State.StopCalls, Name . ": a stale acknowledgement stops nothing")
}

Test("LLM nav event owner: a plan acknowledgement cannot cross a newer owner",
	_LNPC_CrossedCommits)





; ====================================================
; ====================================================
; ======= 2/ A pause that wins over the commit =======
; ====================================================
; ====================================================
_LNPC_SuspendTable() {
	; The commit answer, replay flag, stop outcome and suspension outcome, then
	; the expected stops, suspensions, pause fence, kept plan and AHK suspension.
	for Row in [[0, false, "accept", "accept", 0, 0, false, "", true],
		[1, false, "accept", "accept", 1, 0, false, "", true],
		[1, true, "accept", "accept", 1, 0, false, "earlier", true],
		[1, false, "refuse", "accept", 1, 1, true, "own", true],
		[1, false, "pending", "accept", 1, 0, true, "own", true],
		[1, false, "refuse", "refuse", 2, 1, true, "own", false]]
		_LNAF_WithOwner(_LNPC_SuspendCase.Bind(Row))
}

_LNPC_SuspendCase(Row, State) {
	global _LLM_NavEventOwnerPreparedPlans, _LLM_NavEventOwnerCommittedPlan
	global _LLM_NavEventOwnerLifecycleResumePlan, _LLM_NavEventOwnerLifecycleResumePort
	global _LLM_NavEventOwnerLifecycleQuiesced, _LLM_NavEventOwnerServiceArmed
	Label := "commit=" . Row[1] . " replay=" . Row[2] . " stop=" . Row[3] . " suspend=" . Row[4]
	Plan := _LNEO_Plan()
	Earlier := _LNEO_Plan()
	_LLM_NavEventOwnerPreparedPlans := Map(5, Plan)
	if Row[4] == "accept" {
		_LLM_NavEventOwnerLifecycleResumePlan := Row[1] ? Earlier : 0
		_LLM_NavEventOwnerSetServiceTimer(true)
	}
	State.StopMode := Row[3]
	State.SuspendMode := Row[4]
	State.Port["commit_plan"] := (*) => (Suspend(1), Row[1])
	AssertEqual(false, LLM_NavEventOwner_CommitPlan(5, Row[2]),
		Label . ": a pause wins over a plan")
	AssertEqual(Row[9], A_IsSuspended, Label . ": the pause lasts while the hook is safe")
	AssertEqual(Row[5], State.StopCalls, Label . ": native stops")
	AssertEqual(Row[6], State.SuspendCalls.Length, Label . ": native suspensions")
	if Row[6]
		AssertEqual(1, State.SuspendCalls[1], Label . ": the hook is asked to suspend")
	AssertEqual(Row[7], _LLM_NavEventOwnerLifecycleQuiesced, Label . ": the pause fence")
	Kept := _LLM_NavEventOwnerLifecycleResumePlan
	if Row[8] == ""
		AssertEqual(0, Kept, Label . ": no plan is owed")
	else
		AssertEqual(ObjPtr(Row[8] == "own" ? Plan : Earlier), ObjPtr(Kept),
			Label . ": the plan to replay")
	if Row[8] == "own"
		AssertEqual(ObjPtr(State.Port), ObjPtr(_LLM_NavEventOwnerLifecycleResumePort), Label)
	AssertEqual(0, _LLM_NavEventOwnerCommittedPlan, Label . ": the plan never published")
	if Row[8] == "own" && Row[9]
		AssertEqual(false, _LLM_NavEventOwnerServiceArmed,
			Label . ": no receipt is served in the pause")
	if !Row[9]
		_LNAF_AssertReported(
			"Navigation plan rollback could not prove a fail-open native boundary",
			Label . ": an unsafe hook ends the pause and is named")
}

Test("LLM nav event owner: a pause that crosses a plan leaves a safe hook",
	_LNPC_SuspendTable)





; =====================================================
; =====================================================
; ======= 3/ Test dispatch and terminal capture =======
; =====================================================
; =====================================================
_LNPC_DispatchCase(State) {
	Decision := Map("disposition", 1)
	Calls := _LNAF_Answer(State, "test_dispatch", Decision)
	Event := Map("vk", 1)
	for Bad in [0, "", [], {}]
		AssertEqual(0, LLM_NavEventOwner_TestDispatch(Bad), "an event is a map")
	_LNAF_EachFence(["!started"], (Name) => AssertEqual(0,
		LLM_NavEventOwner_TestDispatch(Event), "a stopped owner decides nothing"))
	AssertEqual(0, Calls.Length)
	AssertEqual(ObjPtr(Decision), ObjPtr(LLM_NavEventOwner_TestDispatch(Event)))
	AssertEqual(ObjPtr(Event), ObjPtr(Calls[1][1]))
	AssertEqual(7, LLM_NavEventOwner_TestDispatch(Event, Map("test_dispatch", (E) => 7)),
		"an explicit port decides instead of the installed one")
	_LNAF_Answer(State, "test_dispatch", Error("dispatch"))
	AssertEqual(0, LLM_NavEventOwner_TestDispatch(Event), "a failed decision is a pass")
}

Test("LLM nav event owner: a test event reaches only a running owner",
	(*) => _LNAF_WithOwner(_LNPC_DispatchCase))

_LNPC_CaptureCase(State) {
	Verbs := Map("begin_terminal", "Terminal keyboard capture admission failed",
		"commit_terminal", "Terminal keyboard replay failed",
		"abort_terminal", "Terminal keyboard replay failed")
	Run(Verb, Token, Port := 0) {
		if Verb == "begin_terminal"
			return LLM_NavEventOwner_BeginTerminalCapture(Token, Port)
		return LLM_NavEventOwner_ReleaseTerminalCapture(Token,
			Verb == "commit_terminal", Port)
	}
	for Verb, Failure in Verbs {
		Calls := _LNAF_Answer(State, Verb, 1)
		for Token in [0, -1, "1", 1.0, ""]
			AssertEqual(false, Run(Verb, Token), Verb . ": an invalid token is refused")
		AssertEqual(0, Calls.Length, Verb . ": an invalid token never reaches the port")
		AssertEqual(true, Run(Verb, 1), Verb . ": token one is the first valid one")
		AssertEqual(1, Calls.Length)
		AssertEqual(1, Calls[1][1], Verb . ": the port receives the token")
		AssertEqual(true, Run(Verb, 2, Map(Verb, (Token) => Token == 2 ? 1 : 0)),
			Verb . ": an explicit port answers instead of the installed one")
		AssertEqual(1, Calls.Length)
		for Answer in _LNAF_NotAcks() {
			_LNAF_Answer(State, Verb, Answer)
			AssertEqual(false, Run(Verb, 1), Verb . ": only the integer one acknowledges")
		}
		_LNAF_ClearReports()
		_LNAF_Answer(State, Verb, Error("capture lost"))
		AssertEqual(false, Run(Verb, 1), Verb . ": a throw is a refusal")
		AssertEqual(Failure . ": capture lost", _LNAF_OnlyReport(Verb))
	}
}

Test("LLM nav event owner: a terminal capture needs a token and an acknowledgement",
	(*) => _LNAF_WithOwner(_LNPC_CaptureCase))

_LNPC_CaptureStartCase(State) {
	Calls := _LNAF_Answer(State, "begin_terminal", 1)
	AssertEqual(false, LLM_NavEventOwner_BeginTerminalCapture(0, State.Port))
	AssertEqual(0, State.StartCalls.Length, "an invalid token starts nothing")
	State.StartMode := "refuse"
	AssertEqual(false, LLM_NavEventOwner_BeginTerminalCapture(3, State.Port),
		"a capture needs a running owner")
	AssertEqual(0, Calls.Length)
	State.StartMode := "accept"
	AssertEqual(true, LLM_NavEventOwner_BeginTerminalCapture(3, State.Port),
		"a capture starts the owner it needs")
	AssertEqual(1, Calls.Length)
}

Test("LLM nav event owner: a terminal capture starts a stopped owner",
	(*) => _LNAF_WithoutOwner(_LNPC_CaptureStartCase))

_LNPC_ReadCaptureCase(State) {
	Capture := Map("token", 1)
	Calls := _LNAF_Answer(State, "get_terminal", Capture)
	for Token in [0, -1, "1", 1.0]
		AssertEqual(0, LLM_NavEventOwner_GetTerminalCapture(Token), "an invalid token")
	AssertEqual(0, Calls.Length)
	AssertEqual(ObjPtr(Capture), ObjPtr(LLM_NavEventOwner_GetTerminalCapture(1)))
	AssertEqual(1, Calls[1][1])
	AssertEqual(9, LLM_NavEventOwner_GetTerminalCapture(1, Map("get_terminal", (T) => 9)))
	_LNAF_Answer(State, "get_terminal", Error("read"))
	AssertEqual(0, LLM_NavEventOwner_GetTerminalCapture(1), "a failed read is no capture")
}

Test("LLM nav event owner: a terminal capture is read by its token",
	(*) => _LNAF_WithOwner(_LNPC_ReadCaptureCase))
