; tests/unit/ai/nav_event_owner/test_profile_swap_receipts.ahk

; ==============================================================================
; MODULE: LLM Navigation Owner — Profile Swap Receipts
; DESCRIPTION:
; How a profile swap opens, commits, aborts and releases its orders, and what an
; unproved native answer costs, seen through the port and the published state.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================================
; =========================================
; ======= 1/ Opening a profile swap =======
; =========================================
; =========================================
_LPSR_Entry(Order, Active := true, Retired := false) {
	return {Order: Order, Active: Active, Retired: Retired}
}

; Publishes ``Order`` as the live native profile owner and returns its token.
_LPSR_Publish(State, Order) {
	global _LLM_NavEventOwnerActiveProfileToken
	Swap := LLM_NavEventOwner_BeginProfileSwap(
		_LNEO_ProfilePlan(), Order, 1, Order, State.Port)
	AssertTrue(Swap is Map, "setup: the profile swap opens")
	AssertTrue(LLM_NavEventOwner_CommitProfileSwap(Swap), "setup: it commits")
	return _LLM_NavEventOwnerActiveProfileToken
}

_LPSR_ArgumentCase(State) {
	Plan := _LNEO_ProfilePlan()
	for Name, Args in Map(
		"no plan", [0, ["a"], 1, ["a"]],
		"a malformed order", [Plan, ["a", "a"], 1, ["a"]],
		"a malformed candidate set", [Plan, ["a"], 1, "a"],
		"an ordered profile that does not exist", [Plan, ["a", "b"], 1, ["a"]],
		"an enabled flag of two", [Plan, ["a"], 2, ["a"]],
		"a negative enabled flag", [Plan, ["a"], -1, ["a"]],
		"an enabled flag that is text", [Plan, ["a"], "1", ["a"]],
		"nothing to enable", [Plan, [], 1, []]) {
		Result := LLM_NavEventOwner_BeginProfileSwap(Args*)
		AssertTrue(Result is Integer, "a swap is refused with " . Name)
		AssertEqual(0, Result, "a swap is refused with " . Name)
	}
	AssertEqual(0, State.ProfileBeginCalls.Length,
		"a malformed request must never open the native fence")
	AssertEqual(0, State.StopCalls, "a malformed request is not a native fault")
}

Test("LLM nav event owner: a malformed profile swap never reaches the native port",
	(*) => _LNAF_WithOwner(_LPSR_ArgumentCase))

_LPSR_EnableDisableCase(State) {
	global _LLM_NavEventOwnerActiveProfileToken, _LLM_NavEventOwnerProfileOwners
	Plan := _LNEO_ProfilePlan()
	Order := ["a", "b"]
	First := LLM_NavEventOwner_BeginProfileSwap(
		Plan, Order, 1, ["a", "b", "c"], State.Port)
	AssertTrue(First is Map, "a valid order opens a swap")
	Token := First["new_token"]
	AssertTrue(Token is Integer && Token > 0, "an enabled order gets its own token")
	AssertEqual(6, First.Count, "the transaction carries exactly its six facts")
	AssertEqual(true, First["native"])
	AssertEqual(State.NextTicket, First["ticket"])
	AssertEqual(0, First["old_token"], "nothing was published before")
	AssertEqual(ObjPtr(State.Port), ObjPtr(First["port"]))
	AssertEqual(false, First["committed"])
	Entry := _LLM_NavEventOwnerProfileOwners[Token]
	AssertFalse(Entry.Active || Entry.Retired,
		"a prepared order is neither active nor retired before its commit")
	Order.Push("z")
	AssertEqual(2, Entry.Order.Length, "the owner keeps its own copy of the order")
	Call := State.ProfileBeginCalls[1]
	AssertEqual(0, Call["expected_token"])
	AssertEqual(ObjPtr(Plan), ObjPtr(Call["plan"]))
	AssertEqual(Token, Call["new_token"])
	AssertEqual(2, Call["profile_count"])

	AssertEqual(true, LLM_NavEventOwner_CommitProfileSwap(First))
	AssertEqual(First["ticket"], State.ProfileCommitCalls[1],
		"the commit names the exact ticket")
	AssertTrue(Entry.Active && !Entry.Retired, "the committed order is the active one")
	AssertEqual(Token, _LLM_NavEventOwnerActiveProfileToken)
	AssertEqual(true, First["committed"])
	AssertEqual(false, LLM_NavEventOwner_CommitProfileSwap(First),
		"a committed swap cannot commit twice")
	AssertEqual(1, State.ProfileCommitCalls.Length)
	AssertEqual(true, LLM_NavEventOwner_AbortProfileSwap(First),
		"aborting a committed swap has nothing left to undo")
	AssertEqual(0, State.ProfileAbortCalls.Length,
		"a committed swap must not be aborted natively")
	AssertTrue(_LLM_NavEventOwnerProfileOwners.Has(Token),
		"aborting a committed swap must keep its active order")

	Disable := LLM_NavEventOwner_BeginProfileSwap(
		Plan, ["a", "b"], 0, ["a", "b"], State.Port)
	AssertTrue(Disable is Map, "disabling opens a swap towards no owner")
	AssertEqual(Token, Disable["old_token"])
	AssertEqual(0, Disable["new_token"], "a disable publishes no order")
	AssertEqual(Token, State.ProfileBeginCalls[2]["expected_token"])
	AssertEqual(0, State.ProfileBeginCalls[2]["new_token"])
	AssertEqual(0, State.ProfileBeginCalls[2]["profile_count"])
	AssertEqual(1, _LLM_NavEventOwnerProfileOwners.Count,
		"a disable must not register an order")
	AssertEqual(true, LLM_NavEventOwner_CommitProfileSwap(Disable))
	AssertEqual(0, _LLM_NavEventOwnerActiveProfileToken)
	AssertEqual(0, _LLM_NavEventOwnerProfileOwners.Count,
		"a retired order without a pending receipt is released at once")
}

Test("LLM nav event owner: enabling then disabling profiles publishes one order then none",
	(*) => _LNAF_WithOwner(_LPSR_EnableDisableCase))

_LPSR_FenceCase(State) {
	global _LLM_NavEventOwnerStopPending
	Plan := _LNEO_ProfilePlan()
	Begin(Allow, Name) {
		Result := LLM_NavEventOwner_BeginProfileSwap(
			Plan, ["a"], 1, ["a"], State.Port, Allow)
		AssertFalse(Result, Name . ": a fenced owner opens no swap")
		AssertEqual(0, State.ProfileBeginCalls.Length,
			Name . ": a fenced owner must not call the native port")
	}
	_LNAF_EachFence(["suspended", "quarantined", "starting", "rollback",
		"stopping", "stop_pending", "recovery", "quiesced"], Begin.Bind(false))
	_LNAF_EachFence(["suspended", "quarantined", "starting", "rollback",
		"stopping", "stop_pending"], Begin.Bind(true))
	_LNAF_EachFence(["quiesced"], (Name) => AssertFalse(LLM_NavEventOwner_BeginProfileSwap(
		Plan, ["a"], 1, ["a"], State.Port), "a swap is no replay unless it says so"))
	Replayed := 0
	Replay(Name) {
		Swap := LLM_NavEventOwner_BeginProfileSwap(
			Plan, ["a"], 1, ["a"], State.Port, true)
		AssertTrue(Swap is Map, Name . ": the lifecycle replay crosses its own fence")
		AssertTrue(LLM_NavEventOwner_AbortProfileSwap(Swap))
		Replayed += 1
	}
	_LNAF_EachFence(["recovery", "quiesced"], Replay)
	AssertEqual(2, Replayed)
}

Test("LLM nav event owner: a lifecycle fence refuses a new profile swap",
	(*) => _LNAF_WithOwner(_LPSR_FenceCase))

_LPSR_StartsStoppedOwnerCase(State) {
	Swap := LLM_NavEventOwner_BeginProfileSwap(
		_LNEO_ProfilePlan(), ["a"], 1, ["a"], State.Port)
	AssertTrue(Swap is Map, "a profile swap starts the owner it needs")
	AssertEqual(1, State.StartCalls.Length)
	AssertEqual(1, State.ProfileBeginCalls.Length)
}

Test("LLM nav event owner: a profile swap starts a stopped owner",
	(*) => _LNAF_WithoutOwner(_LPSR_StartsStoppedOwnerCase))





; ========================================
; ========================================
; ======= 2/ Ambiguous preparation =======
; ========================================
; ========================================
_LPSR_AmbiguousBegin(Result, ExpectedReport) {
	global _LLM_NavEventOwnerStarted, _LLM_NavEventOwnerQuarantined
	Run(State) {
		Calls := _LNAF_Answer(State, "begin_profile_swap", Result)
		Swap := LLM_NavEventOwner_BeginProfileSwap(
			_LNEO_ProfilePlan(), ["a"], 1, ["a"], State.Port)
		AssertEqual(1, Calls.Length)
		AssertFalse(Swap is Map, "an ambiguous preparation returns no transaction")
		AssertEqual(1, State.StopCalls, "an ambiguous preparation stops the owner")
		AssertEqual(0, State.ProfileAbortCalls.Length)
		AssertFalse(_LLM_NavEventOwnerStarted || _LLM_NavEventOwnerQuarantined,
			"an acknowledged stop ends the quarantine")
		AssertEqual(ExpectedReport, _LNAF_OnlyReport("the ambiguity is named"))
	}
	_LNAF_WithOwner(Run)
}

_LPSR_AmbiguousTable() {
	Malformed := "Profile hotkey owner preparation returned a malformed result"
	NoTicket := "Profile hotkey owner preparation returned no abortable ticket"
	for Result in [1, -1, "0", 0.0, "", [1]]
		_LPSR_AmbiguousBegin(Result, Malformed)
	for Result in [Map(), Map("ticket", 0, "pending_mask", 0),
		Map("ticket", -1, "pending_mask", 0), Map("ticket", "5", "pending_mask", 0)]
		_LPSR_AmbiguousBegin(Result, NoTicket)
	_LPSR_AmbiguousBegin(Error("lost native return."),
		"Profile hotkey owner preparation raised an ambiguous error: lost native return")
}

Test("LLM nav event owner: an ambiguous profile preparation quarantines the owner",
	_LPSR_AmbiguousTable)

_LPSR_ExplicitRefusalCase(State) {
	global _LLM_NavEventOwnerStarted, _LLM_NavEventOwnerReportTimes
	global _LLM_NavEventOwnerProfileOwners
	_LNAF_Answer(State, "begin_profile_swap", 0)
	Result := LLM_NavEventOwner_BeginProfileSwap(
		_LNEO_ProfilePlan(), ["a"], 1, ["a"], State.Port)
	AssertEqual(0, Result, "an explicit refusal is zero")
	AssertEqual(0, State.StopCalls, "a refusal before the fence is not a fault")
	AssertEqual(true, _LLM_NavEventOwnerStarted, "the owner keeps running")
	AssertEqual(0, _LLM_NavEventOwnerReportTimes.Count, "a refusal is not an error")
	AssertEqual(0, _LLM_NavEventOwnerProfileOwners.Count, "a refusal registers no order")
}

Test("LLM nav event owner: an explicit profile refusal leaves the owner running",
	(*) => _LNAF_WithOwner(_LPSR_ExplicitRefusalCase))

_LPSR_MaskCase(State) {
	global _LLM_NavEventOwnerProfileOwners, _LLM_NavEventOwnerStarted
	InvalidMask := "Profile hotkey owner preparation returned an invalid pending mask"
	; Begin, abort and mask answers belong to the port of the swap, not to the
	; installed one: only this port may be told to close the fence.
	Other := {Port: State.Port.Clone()}
	Aborts := _LNAF_Answer(Other, "abort_profile_swap", 1)
	_LLM_NavEventOwnerProfileOwners := Map(1, _LPSR_Entry(["q"]))
	for Mask in [0x200, -1, "0", 0.0, "unset"] {
		Answer := Map("ticket", 1, "pending_mask", Mask)
		if Mask == "unset"
			Answer.Delete("pending_mask")
		_LNAF_Answer(Other, "begin_profile_swap", Answer)
		_LNAF_ClearReports()
		Result := LLM_NavEventOwner_BeginProfileSwap(
			_LNEO_ProfilePlan(), ["a"], 1, ["a"], Other.Port)
		AssertEqual(0, Result, "an invalid mask opens no swap")
		AssertEqual(A_Index, Aborts.Length, "the opened fence is closed exactly once")
		AssertEqual(1, Aborts[A_Index][1], "the abort names the ticket of the fence")
		AssertEqual(InvalidMask, _LNAF_OnlyReport("an invalid mask is named"))
		AssertTrue(_LLM_NavEventOwnerProfileOwners.Has(1),
			"closing the fence must not drop another published order")
		AssertEqual(1, _LLM_NavEventOwnerProfileOwners.Count,
			"a refused order is never registered")
	}
	AssertEqual(0, State.ProfileAbortCalls.Length, "the installed port is left alone")
	AssertEqual(true, _LLM_NavEventOwnerStarted)
	for Mask in [0, 0x1FF] {
		_LNAF_Answer(Other, "begin_profile_swap", Map("ticket", 9, "pending_mask", Mask))
		_LLM_NavEventOwnerProfileOwners := Map()
		Swap := LLM_NavEventOwner_BeginProfileSwap(
			_LNEO_ProfilePlan(), ["a"], 1, ["a"], Other.Port)
		AssertTrue(Swap is Map, "zero and all nine bits are valid masks")
		AssertEqual(ObjPtr(Other.Port), ObjPtr(Swap["port"]))
	}
	_LNAF_ClearReports()
	_LNAF_Answer(Other, "begin_profile_swap", Map("ticket", 8, "pending_mask", 0x200))
	_LNAF_Answer(Other, "abort_profile_swap", 0)
	AssertFalse(LLM_NavEventOwner_BeginProfileSwap(
		_LNEO_ProfilePlan(), ["a"], 1, ["a"], Other.Port),
		"a fence that cannot be closed opens no swap")
	AssertEqual("Profile hotkey owner abort was not acknowledged",
		_LNAF_OnlyReport("the failed abort is the fault, not the mask"))
	AssertEqual(1, State.StopCalls, "a fence left open stops the owner")
}

Test("LLM nav event owner: an invalid pending mask closes the fence it came with",
	(*) => _LNAF_WithOwner(_LPSR_MaskCase))

_LPSR_InadmissibleCase(State) {
	global _LLM_NavEventOwnerProfileOwners, _LLM_NavEventOwnerActiveProfileToken
	Token := _LPSR_Publish(State, ["a", "b"])
	_LNEO_QueueProfileReceipt(State, 7001, Token, 2)
	Result := LLM_NavEventOwner_BeginProfileSwap(
		_LNEO_ProfilePlan(), ["a"], 1, ["a"], State.Port)
	AssertEqual(0, Result, "the pending profile cannot be deleted")
	AssertEqual(1, State.ProfileAbortCalls.Length, "the refused swap closes its fence")
	AssertEqual(1, _LLM_NavEventOwnerProfileOwners.Count,
		"the refused order is never registered")
	AssertEqual(Token, _LLM_NavEventOwnerActiveProfileToken)
	Kept := LLM_NavEventOwner_BeginProfileSwap(
		_LNEO_ProfilePlan(), ["b"], 1, ["b"], State.Port)
	AssertTrue(Kept is Map && LLM_NavEventOwner_CommitProfileSwap(Kept),
		"an order that keeps the pending profile is published")
	Old := _LLM_NavEventOwnerProfileOwners[Token]
	AssertEqual(false, Old.Active, "the replaced order is no longer active")
	AssertEqual(true, Old.Retired, "the replaced order waits for its receipt")
	AssertEqual(2, _LLM_NavEventOwnerProfileOwners.Count)
}

Test("LLM nav event owner: a pending profile receipt decides which order may follow",
	(*) => _LNAF_WithOwner(_LPSR_InadmissibleCase))





; ============================================
; ============================================
; ======= 3/ Commit, abort and release =======
; ============================================
; ============================================
_LPSR_NotATransaction(State) {
	global _LLM_NavEventOwnerProfileOwners, _LLM_NavEventOwnerActiveProfileToken
	Commits := _LNAF_Answer(State, "commit_profile_swap", 1)
	Aborts := _LNAF_Answer(State, "abort_profile_swap", 1)
	for Swap in [0, "", [], Map(), Map("ticket", 4), Map("native", false, "ticket", 4)] {
		AssertEqual(false, LLM_NavEventOwner_CommitProfileSwap(Swap),
			"only a native transaction commits")
		AssertEqual(false, LLM_NavEventOwner_AbortProfileSwap(Swap),
			"only a native transaction aborts")
	}
	AssertEqual(0, Commits.Length)
	AssertEqual(0, Aborts.Length)

	; A transaction that names no token touches no published order.
	_LLM_NavEventOwnerProfileOwners := Map(1, _LPSR_Entry(["a"]))
	Bare := Map("native", true)
	AssertEqual(true, LLM_NavEventOwner_AbortProfileSwap(Bare))
	AssertEqual(0, Aborts[1][1], "a missing ticket is passed as zero")
	AssertTrue(_LLM_NavEventOwnerProfileOwners.Has(1),
		"an abort without a new token drops nothing")
	AssertEqual(true, LLM_NavEventOwner_CommitProfileSwap(Bare))
	AssertEqual(0, Commits[1][1], "a missing ticket is passed as zero")
	Entry := _LLM_NavEventOwnerProfileOwners[1]
	AssertTrue(Entry.Active && !Entry.Retired,
		"a commit without an old token retires nothing")
	AssertEqual(0, _LLM_NavEventOwnerActiveProfileToken)
	AssertEqual(true, Bare["committed"])
	Unknown := Map("native", true, "ticket", 3, "old_token", 70, "new_token", 71)
	AssertEqual(true, LLM_NavEventOwner_CommitProfileSwap(Unknown),
		"tokens whose order is already gone do not fail a native commit")
	AssertEqual(71, _LLM_NavEventOwnerActiveProfileToken)
	Unknown["committed"] := false
	AssertEqual(true, LLM_NavEventOwner_AbortProfileSwap(Unknown),
		"an abort of an order that is already gone succeeds")
}

Test("LLM nav event owner: only a native transaction commits or aborts a profile swap",
	(*) => _LNAF_WithOwner(_LPSR_NotATransaction))

_LPSR_SwapPortCase(State) {
	global _LLM_NavEventOwnerProfileOwners
	Other := {Port: State.Port.Clone()}
	Commits := _LNAF_Answer(Other, "commit_profile_swap", 1)
	Aborts := _LNAF_Answer(Other, "abort_profile_swap", 1)
	Masks := _LNAF_Answer(Other, "profile_pending_mask", 4)
	_LLM_NavEventOwnerProfileOwners := Map(
		2, _LPSR_Entry(["a"]), 3, _LPSR_Entry(["b"], false, true))
	Swap := Map("native", true, "ticket", 12, "old_token", 2, "new_token", 3,
		"port", Other.Port, "committed", false)
	AssertEqual(true, LLM_NavEventOwner_AbortProfileSwap(Swap))
	AssertEqual(12, Aborts[1][1])
	AssertFalse(_LLM_NavEventOwnerProfileOwners.Has(3), "the aborted order is dropped")
	AssertTrue(_LLM_NavEventOwnerProfileOwners.Has(2), "the live order is kept")
	_LLM_NavEventOwnerProfileOwners[3] := _LPSR_Entry(["b"], false, true)
	AssertEqual(true, LLM_NavEventOwner_CommitProfileSwap(Swap))
	AssertEqual(12, Commits[1][1])
	New := _LLM_NavEventOwnerProfileOwners[3]
	AssertEqual(true, New.Active)
	AssertEqual(false, New.Retired)
	AssertEqual(2, Masks[1][1], "the retired order is checked on the port of the swap")
	AssertTrue(_LLM_NavEventOwnerProfileOwners.Has(2),
		"a receipt pending on that port keeps the retired order")
	AssertEqual(0, State.ProfileCommitCalls.Length + State.ProfileAbortCalls.Length)
}

Test("LLM nav event owner: a profile swap ends on the port that opened it",
	(*) => _LNAF_WithOwner(_LPSR_SwapPortCase))

_LPSR_UnprovedEnd(Verb, Answer, ExpectedReport) {
	Run(State) {
		global _LLM_NavEventOwnerActiveProfileToken
		Swap := LLM_NavEventOwner_BeginProfileSwap(
			_LNEO_ProfilePlan(), ["a"], 1, ["a"], State.Port)
		AssertTrue(Swap is Map)
		Calls := _LNAF_Answer(State, Verb . "_profile_swap", Answer)
		Result := Verb == "commit" ? LLM_NavEventOwner_CommitProfileSwap(Swap)
			: LLM_NavEventOwner_AbortProfileSwap(Swap)
		AssertEqual(false, Result, Verb . ": an unproved end is a failure")
		AssertEqual(1, Calls.Length)
		AssertEqual(1, State.StopCalls, Verb . ": an unproved end stops the owner")
		AssertEqual(false, Swap["committed"], Verb . ": the swap never committed")
		AssertEqual(0, _LLM_NavEventOwnerActiveProfileToken)
		AssertEqual(ExpectedReport, _LNAF_OnlyReport(Verb . ": the failure is named"))
	}
	_LNAF_WithOwner(Run)
}

_LPSR_UnprovedEndTable() {
	for Verb in ["commit", "abort"] {
		for Answer in _LNAF_NotAcks()
			_LPSR_UnprovedEnd(Verb, Answer,
				"Profile hotkey owner " . Verb . " was not acknowledged")
		_LPSR_UnprovedEnd(Verb, Error("lost end."),
			"Profile hotkey owner " . Verb . " raised an error: lost end")
	}
}

Test("LLM nav event owner: an unproved profile commit or abort quarantines the owner",
	_LPSR_UnprovedEndTable)

_LPSR_CollectCase(State) {
	global _LLM_NavEventOwnerProfileOwners
	Pending := 0
	State.Port["profile_pending_mask"] := (Token) => Pending
	_LLM_NavEventOwnerProfileOwners := Map(
		0, _LPSR_Entry(["a"]), 1, _LPSR_Entry(["a"]), "4", _LPSR_Entry(["a"]))
	for Token in [0, -1, "4", 9]
		AssertEqual(true, _LLM_NavEventOwnerCollectProfileToken(Token),
			"a token that names no order has nothing left to release")
	AssertEqual(3, _LLM_NavEventOwnerProfileOwners.Count)
	for Row in [["active", true, false, 0, false], ["active and retired", true, true, 0, false],
		["prepared", false, false, 0, false], ["retired with a receipt", false, true, 2, false],
		["retired with an unknown mask", false, true, -1, false],
		["retired and settled", false, true, 0, true]] {
		_LLM_NavEventOwnerProfileOwners := Map(1, _LPSR_Entry(["a"], Row[2], Row[3]))
		Pending := Row[4]
		AssertEqual(Row[5], _LLM_NavEventOwnerCollectProfileToken(1),
			"release of an order that is " . Row[1])
		AssertEqual(Row[5] ? 0 : 1, _LLM_NavEventOwnerProfileOwners.Count,
			"retention of an order that is " . Row[1])
	}
	Other := Map("profile_pending_mask", (Token) => 1)
	_LLM_NavEventOwnerProfileOwners := Map(1, _LPSR_Entry(["a"], false, true))
	AssertEqual(false, _LLM_NavEventOwnerCollectProfileToken(1, Other),
		"an explicit port decides whether a receipt is pending")
}

Test("LLM nav event owner: a profile order is released only once retired and settled",
	(*) => _LNAF_WithOwner(_LPSR_CollectCase))
