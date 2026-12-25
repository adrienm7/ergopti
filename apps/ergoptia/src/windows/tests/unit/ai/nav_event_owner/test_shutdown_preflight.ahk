; tests/unit/ai/nav_event_owner/test_shutdown_preflight.ahk

; ==============================================================================
; MODULE: LLM Navigation Owner — Shutdown Preflight
; DESCRIPTION:
; How the owner proves a native suspension, what refuses or allows an exit, and
; how a suspend the driver did not ask for is adopted or undone.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Native suspension =======
; ====================================
; ====================================
_LNSH_SetSuspendedCase(State) {
	Refused(Name) {
		for Suspended in [true, false]
			AssertEqual(false, LLM_NavEventOwner_SetSuspended(Suspended),
				Name . ": an owner in transition cannot prove a suspension")
		AssertEqual(0, State.SuspendCalls.Length, Name . ": the hook is not touched")
	}
	_LNAF_EachFence(["starting", "rollback", "stopping", "stop_pending",
		"recovery", "quarantined"], Refused)
	_LNAF_EachFence(["!started"], (Name) => AssertEqual(true,
		LLM_NavEventOwner_SetSuspended(true), "a stopped owner is already suspended"))
	AssertEqual(0, State.SuspendCalls.Length)
	for Row in [[true, 1], [false, 0], ["yes", 1], [0, 0]] {
		AssertEqual(true, LLM_NavEventOwner_SetSuspended(Row[1]))
		AssertEqual(Row[2], State.SuspendCalls[A_Index], "the port receives one or zero")
	}
	for Answer in _LNAF_NotAcks() {
		_LNAF_Answer(State, "suspend", Answer)
		AssertEqual(false, LLM_NavEventOwner_SetSuspended(true),
			"only the integer one acknowledges a suspension")
	}
	_LNAF_Answer(State, "suspend", Error("suspend"))
	AssertEqual(false, LLM_NavEventOwner_SetSuspended(true),
		"a suspension that throws is not proved")
}

Test("LLM nav event owner: only an acknowledged suspension is proved",
	(*) => _LNAF_WithOwner(_LNSH_SetSuspendedCase))

_LNSH_CanStopCase(State) {
	Rows := [[1, true], [Error("debt"), false]]
	for Answer in _LNAF_NotAcks()
		Rows.Push([Answer, false])
	for Row in Rows {
		_LNAF_Answer(State, "can_stop", Row[1])
		AssertEqual(Row[2], _LLM_NavEventOwnerCanStop(),
			"only the integer one proves that no key is owed")
	}
	AssertEqual(true, _LLM_NavEventOwnerCanStop(Map("can_stop", () => 1)),
		"an explicit port answers instead of the installed one")
}

Test("LLM nav event owner: only an acknowledged debt query allows an exit",
	(*) => _LNAF_WithOwner(_LNSH_CanStopCase))





; =====================================
; =====================================
; ======= 2/ Shutdown preflight =======
; =====================================
; =====================================
_LNSH_StoppedCase(State) {
	global _LLM_NavEventOwnerShutdownFenced
	for Name in ["!started", "quarantined"]
		_LNAF_Raise(Name)
	_LLM_NavEventOwnerShutdownFenced := true
	AssertEqual(false, LLM_NavEventOwner_PrepareShutdown(),
		"a quarantined owner cannot prove its hook gone")
	AssertEqual(false, _LLM_NavEventOwnerShutdownFenced,
		"a stopped owner holds no shutdown fence")
	_LNAF_Raise("!quarantined")
	AssertEqual(true, LLM_NavEventOwner_PrepareShutdown(), "a stopped owner may exit")
	_LNAF_Raise("started")
	_LNAF_Raise("quarantined")
	AssertEqual(false, LLM_NavEventOwner_PrepareShutdown())
	AssertEqual(0, State.SuspendCalls.Length + State.CanStopCalls,
		"neither state may call the hook")
}

Test("LLM nav event owner: a stopped owner may exit unless it is quarantined",
	(*) => _LNAF_WithOwner(_LNSH_StoppedCase))

_LNSH_ReadyCase(State) {
	global _LLM_NavEventOwnerShutdownFenced, _LLM_NavEventOwnerServiceArmed
	global _LLM_NavEventOwnerReportTimes
	Polls := State.PollCalls
	AssertEqual(true, LLM_NavEventOwner_PrepareShutdown(), "a settled owner may exit")
	AssertEqual(1, State.SuspendCalls.Length, "the hook is suspended once")
	AssertEqual(1, State.SuspendCalls[1])
	AssertEqual(Polls + 1, State.PollCalls, "the queued receipts are drained first")
	AssertEqual(1, State.CanStopCalls)
	AssertEqual(true, _LLM_NavEventOwnerShutdownFenced, "the fence holds until the exit")
	AssertEqual(0, _LLM_NavEventOwnerReportTimes.Count)
	AssertEqual(false, _LLM_NavEventOwnerServiceArmed)
	AssertEqual(true, LLM_NavEventOwner_CancelShutdown(), "a cancelled exit resumes")
	AssertEqual(2, State.SuspendCalls.Length)
	AssertEqual(0, State.SuspendCalls[2])
	AssertEqual(false, _LLM_NavEventOwnerShutdownFenced)
	AssertEqual(true, _LLM_NavEventOwnerServiceArmed, "and serves its receipts again")
	AssertEqual(true, LLM_NavEventOwner_CancelShutdown(), "there is nothing left to cancel")
	AssertEqual(2, State.SuspendCalls.Length)
	_LLM_NavEventOwnerSetServiceTimer(false)

	State.SuspendMode := "refuse"
	AssertEqual(false, LLM_NavEventOwner_PrepareShutdown(),
		"a hook that cannot be suspended refuses the exit")
	AssertEqual(false, _LLM_NavEventOwnerShutdownFenced, "no fence was proved")
	AssertEqual(1, State.CanStopCalls, "nothing more is asked")
	_LLM_NavEventOwnerShutdownFenced := true
	AssertEqual(false, LLM_NavEventOwner_CancelShutdown(),
		"a hook that does not resume keeps the fence")
	AssertEqual(true, _LLM_NavEventOwnerShutdownFenced)
	AssertEqual(false, _LLM_NavEventOwnerServiceArmed)
	AssertEqual("Refused shutdown could not resume the native event owner",
		_LNAF_OnlyReport("the stuck fence is named"))
}

Test("LLM nav event owner: a shutdown preflight suspends, drains and can be cancelled",
	(*) => _LNAF_WithOwner(_LNSH_ReadyCase))

_LNSH_PausedCase(State) {
	global _LLM_NavEventOwnerShutdownFenced
	Polls := State.PollCalls
	_LNAF_EachFence(["quiesced"], (Name) => AssertEqual(true,
		LLM_NavEventOwner_PrepareShutdown(), "an exit is allowed during a pause"))
	AssertEqual(0, State.SuspendCalls.Length, "the pause already suspended the hook")
	AssertEqual(false, _LLM_NavEventOwnerShutdownFenced, "the fence is the pause's")
	AssertEqual(Polls, State.PollCalls, "a pause keeps its receipts queued")
	AssertEqual(1, State.CanStopCalls)
	_LNAF_EachFence(["suspended"], (Name) => AssertEqual(true,
		LLM_NavEventOwner_PrepareShutdown(), "a raw suspend is a pause too"))
	AssertEqual(1, State.SuspendCalls.Length, "a raw suspend did not suspend the hook")
	AssertEqual(Polls, State.PollCalls)
	AssertTrue(LLM_NavEventOwner_CancelShutdown())
	State.SuspendCalls := []
	State.CanStopMode := "refuse"
	_LNAF_ClearReports()
	_LNAF_EachFence(["quiesced"], (Name) => AssertEqual(false,
		LLM_NavEventOwner_PrepareShutdown(), "an owed key refuses the exit"))
	AssertEqual("Shutdown preflight refused (paused=1, receipts_drained=1, "
		. "terminal_debt=0, native_can_stop=0)", _LNAF_OnlyReport("the refusal is named"))
	AssertEqual(0, State.SuspendCalls.Length,
		"a refusal must not resume the hook under a pause")
}

Test("LLM nav event owner: a pause may exit without touching its suspended hook",
	(*) => _LNAF_WithOwner(_LNSH_PausedCase))

_LNSH_Owe(State) {
	global _LLM_NavEventOwnerClaimedReceipt
	_LLM_NavEventOwnerClaimedReceipt := Map("seq", 9, "action", 0)
}

; A record without slots makes the drain itself fail.
_LNSH_BreakRecord(State) {
	global _LLM_NavEventOwnerRecords
	_LLM_NavEventOwnerRecords := Map(4, {Record: {}, Surface: {},
		Active: true, Retired: false, NativeDetached: false})
	State.ReceiptQueue.Push(_LNEO_Receipt(11, 4, 1))
}

_LNSH_RefusalTable() {
	for Row in [
		[(State) => State.CanStopMode := "refuse", true,
			"receipts_drained=1, terminal_debt=0, native_can_stop=0"],
		[(State) => State.CanStopMode := "throw", true,
			"receipts_drained=1, terminal_debt=0, native_can_stop=0"],
		[_LNSH_Owe, false, "receipts_drained=1, terminal_debt=1"],
		[(State) => _LNAF_Raise("drain"), false, "receipts_drained=0, terminal_debt=0"],
		[_LNSH_BreakRecord, false, "receipts_drained=0, terminal_debt=1"]]
		_LNAF_WithOwner(_LNSH_RefusalCase.Bind(Row*))
}

_LNSH_RefusalCase(Prepare, AsksHook, Facts, State) {
	global _LLM_NavEventOwnerShutdownFenced, _LLM_NavEventOwnerReportTimes
	Prepare.Call(State)
	AssertEqual(false, LLM_NavEventOwner_PrepareShutdown(), Facts)
	_LNAF_AssertReported("Shutdown preflight refused (paused=0, " . Facts . ")",
		"the refusal names what is owed")
	AssertEqual(AsksHook ? 1 : 0, State.CanStopCalls,
		"the hook is asked only once nothing else is owed")
	AssertEqual(false, _LLM_NavEventOwnerShutdownFenced, "the refused exit resumes")
	AssertEqual(2, State.SuspendCalls.Length)
	AssertEqual(0, State.SuspendCalls[2])
	Raised := 0
	for Detail in _LLM_NavEventOwnerReportTimes
		if InStr(Detail, "Shutdown receipt drain raised an error: ", true) == 1
			Raised += 1
	AssertEqual(InStr(Facts, "drained=0, terminal_debt=1") ? 1 : 0, Raised,
		"a drain that fails is reported on its own")
}

Test("LLM nav event owner: a refused shutdown names what is still owed",
	_LNSH_RefusalTable)

_LNSH_InjectedCase(State) {
	global _LLM_NavEventOwnerActiveProfileToken
	Swap := LLM_NavEventOwner_BeginProfileSwap(
		_LNEO_ProfilePlan(), ["a", "b"], 1, ["a", "b"], State.Port)
	AssertTrue(LLM_NavEventOwner_CommitProfileSwap(Swap))
	_LNEO_QueueProfileReceipt(State, 21, _LLM_NavEventOwnerActiveProfileToken, 2)
	Selected := []
	Asked := []
	AssertEqual(true, LLM_NavEventOwner_PrepareShutdown(
		(Id) => (Selected.Push(Id), 1), Map("can_stop", () => (Asked.Push(1), 1))))
	AssertEqual(1, Selected.Length, "a queued profile key is served before the exit")
	AssertEqual("b", Selected[1])
	AssertEqual(1, Asked.Length, "the explicit port answers the last question")
	AssertEqual(0, State.CanStopCalls)
}

Test("LLM nav event owner: a shutdown serves its queued profile key first",
	(*) => _LNAF_WithOwner(_LNSH_InjectedCase))





; =======================================================
; =======================================================
; ======= 3/ A suspend the driver did not ask for =======
; =======================================================
; =======================================================
_LNSH_ExternalTable() {
	; Suspended, enter result, debt answer ("none": no callback), resume result,
	; then the expected answer, final state and calls in order.
	for Row in [[true, true, "none", true, true, true, "icon enter"],
		[true, true, true, true, true, true, "icon enter"],
		[true, false, "none", true, false, false, "icon enter suspend0 icon"],
		[true, false, false, true, false, false, "icon enter debt suspend0 icon"],
		[true, false, true, true, false, false, "icon enter debt suspend0 resume icon"],
		[false, true, true, true, true, false, "icon resume"],
		[false, true, "none", false, false, false, "icon resume"]]
		_LNSH_ExternalCase(Row*)
}

_LNSH_ExternalCase(Suspended, Entered, Debt, Resumed, Expected, ExpectedState, Order) {
	global _LastSuspendState
	Saved := IsSet(_LastSuspendState) ? _LastSuspendState : "unset"
	Calls := ""
	Note(Name, Value) {
		Calls .= (Calls == "" ? "" : " ") . Name
		return Value
	}
	try {
		_LastSuspendState := !ExpectedState
		AssertEqual(Expected, _LLM_NavEventOwnerApplyExternalSuspendTransition(Suspended,
			() => Note("enter", Entered), () => Note("resume", Resumed),
			(Value) => Note("suspend" . Value, 1), () => Note("icon", 1),
			Debt == "none" ? 0 : () => Note("debt", Debt)), Order)
		AssertEqual(Order, Calls, "a raw suspend is applied or undone in order")
		AssertEqual(ExpectedState, _LastSuspendState, "the recorded state after " . Order)
	} finally _LastSuspendState := Saved == "unset" ? unset : Saved
}

Test("LLM nav event owner: a raw suspend is adopted or undone in order",
	_LNSH_ExternalTable)

_LNSH_ExternalCallbacks() {
	global _LastSuspendState
	Saved := IsSet(_LastSuspendState) ? _LastSuspendState : "unset"
	Calls := []
	Count := (*) => Calls.Push(1)
	try {
		_LastSuspendState := "untouched"
		for Missing in [1, 2, 3, 4] {
			Callbacks := [Count, Count, Count, Count]
			Callbacks[Missing] := 0
			AssertEqual(false,
				_LLM_NavEventOwnerApplyExternalSuspendTransition(true, Callbacks*),
				"a transition needs its four callbacks, without number " . Missing)
		}
		AssertEqual(0, Calls.Length, "an incomplete transition calls nothing")
		AssertEqual("untouched", _LastSuspendState)
	} finally _LastSuspendState := Saved == "unset" ? unset : Saved
}

Test("LLM nav event owner: a raw suspend needs all four callbacks",
	_LNSH_ExternalCallbacks)
