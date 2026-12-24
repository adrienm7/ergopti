; tests/unit/ai/nav_event_owner/test_surface_token_ownership.ahk

; ==============================================================================
; MODULE: LLM Navigation Owner — Surface Token Ownership
; DESCRIPTION:
; Which token a surface holds, how a swap opens, commits or aborts, and when an
; owner is accepted, mirrored, routed and released.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================================
; ===========================================
; ======= 1/ Records and their tokens =======
; ===========================================
; ===========================================
_LNST_Prediction(SlotCount := 3, ActiveIdx := 2) {
	Slots := []
	Loop SlotCount
		Slots.Push("slot" . A_Index)
	Record := {Kind: "prediction", Slots: Slots, ActiveIdx: ActiveIdx}
	return {Record: Record, Surface: {LlmPresented: Record}}
}

; A retained entry built directly, with its token already on the record.
_LNST_Retain(Token, Active := true, Retired := false, Detached := false) {
	global _LLM_NavEventOwnerRecords
	Item := _LNST_Prediction()
	Item.Record.NavOwnerToken := Token
	Item.Entry := {Record: Item.Record, Surface: Item.Surface,
		Active: Active, Retired: Retired, NativeDetached: Detached}
	_LLM_NavEventOwnerRecords[Token] := Item.Entry
	return Item
}

_LNST_TokenTable() {
	AssertEqual(0, _LLM_NavEventOwnerRecordFromSurface(0), "no surface has no record")
	AssertEqual(0, _LLM_NavEventOwnerRecordFromSurface({}), "a plain surface has no record")
	Item := _LNST_Prediction()
	AssertEqual(ObjPtr(Item.Record), ObjPtr(_LLM_NavEventOwnerRecordFromSurface(Item.Surface)))
	AssertEqual(0, _LLM_NavEventOwnerTokenFromSurface(0))
	AssertEqual(0, _LLM_NavEventOwnerTokenFromSurface(Item.Surface),
		"an unattached record has no token")
	for Row in [[1, 1], [9, 9], [0, 0], [-1, 0], ["5", 0], [5.0, 0]] {
		Item.Record.NavOwnerToken := Row[1]
		AssertEqual(Row[2], _LLM_NavEventOwnerTokenFromSurface(Item.Surface),
			"a token is a positive integer")
	}
}

Test("LLM nav event owner: a surface token is a positive integer",
	_LNST_TokenTable)

_LNST_AllocateCase(State) {
	global _LLM_NavEventOwnerNextToken
	Saved := _LLM_NavEventOwnerNextToken
	try {
		for Row in [[0, 1], [7, 8], [-1, 1], [-5, 1], [0x7FFFFFFFFFFFFFFF, 1]] {
			_LLM_NavEventOwnerNextToken := Row[1]
			AssertEqual(Row[2], _LLM_NavEventOwnerAllocateToken(),
				"the token after " . Row[1])
			AssertEqual(Row[2], _LLM_NavEventOwnerNextToken)
		}
	} finally _LLM_NavEventOwnerNextToken := Saved
}

Test("LLM nav event owner: an allocated token stays positive when it wraps",
	(*) => _LNAF_WithOwner(_LNST_AllocateCase))

_LNST_AttachCase(State) {
	global _LLM_NavEventOwnerRecords
	Item := _LNST_Prediction()
	for Args in [[0, Item.Surface], [Item.Record, 0]]
		AssertEqual(0, LLM_NavEventOwner_AttachRecord(Args*), "both halves are objects")
	Token := LLM_NavEventOwner_AttachRecord(Item.Record, Item.Surface)
	AssertTrue(Token is Integer && Token > 0, "an attached record gets a token")
	AssertEqual(Token, Item.Record.NavOwnerToken)
	Entry := _LLM_NavEventOwnerRecords[Token]
	AssertEqual(ObjPtr(Item.Record), ObjPtr(Entry.Record))
	AssertEqual(ObjPtr(Item.Surface), ObjPtr(Entry.Surface))
	AssertFalse(Entry.Active || Entry.Retired || Entry.NativeDetached,
		"an attached record is only a candidate")
	AssertEqual(Token, LLM_NavEventOwner_AttachRecord(Item.Record, Item.Surface),
		"the same pair keeps its token")
	AssertEqual(0, LLM_NavEventOwner_AttachRecord(Item.Record, {}),
		"a record cannot move to another surface")
	AssertEqual(0, LLM_NavEventOwner_AttachRecord({NavOwnerToken: Token}, Item.Surface),
		"another record cannot take the token of a retained one")
	AssertEqual(1, _LLM_NavEventOwnerRecords.Count)
	for Stale in [Token + 900, 0, -1, "x"] {
		Other := _LNST_Prediction()
		Other.Record.NavOwnerToken := Stale
		Fresh := LLM_NavEventOwner_AttachRecord(Other.Record, Other.Surface)
		AssertEqual(Token + A_Index, Fresh, "a token that owns nothing is replaced")
	}
}

Test("LLM nav event owner: a record keeps one token for its exact surface",
	(*) => _LNAF_WithOwner(_LNST_AttachCase))





; =========================================
; =========================================
; ======= 2/ Opening a surface swap =======
; =========================================
; =========================================
_LNST_BeginArguments(State) {
	Calls := _LNAF_Answer(State, "begin_swap", 77)
	Old := _LNST_Retain(4)
	Begin(Record) {
		LLM_NavEventOwner_BeginSurfaceSwap(Old.Surface, {LlmPresented: Record})
		return Calls[Calls.Length]
	}
	for Row in [
		["a prediction", {Kind: "prediction", Slots: ["a", "b"], ActiveIdx: 2,
			NavOwnerToken: 6}, [4, 6, 2, 2, 0]],
		["an exact prediction", {Kind: "prediction", Slots: ["a"], ActiveIdx: 1,
			NavOwnerToken: 6, NavOwnerRequireExactIndex: true}, [4, 6, 1, 1, 1]],
		["a prediction that waives it", {Kind: "prediction", Slots: ["a"], ActiveIdx: 1,
			NavOwnerToken: 6, NavOwnerRequireExactIndex: false}, [4, 6, 1, 1, 0]],
		["a requirement of two", {Kind: "prediction", Slots: ["a"], ActiveIdx: 1,
			NavOwnerToken: 6, NavOwnerRequireExactIndex: 2}, [4, 6, 1, 1, 0]],
		["a requirement that is text", {Kind: "prediction", Slots: ["a"], ActiveIdx: 1,
			NavOwnerToken: 6, NavOwnerRequireExactIndex: "1"}, [4, 6, 1, 1, 0]],
		["another tooltip", {Kind: "loading", Slots: ["a"], ActiveIdx: 1}, [4, 0, 0, 0, 0]],
		["a prediction without slots", {Kind: "prediction", Slots: 0, ActiveIdx: 1},
			[4, 0, 0, 0, 0]],
		["no tooltip", 0, [4, 0, 0, 0, 0]]] {
		Args := Begin(Row[2])
		AssertEqual(5, Args.Length)
		for Index, Value in Row[3]
			AssertEqual(Value, Args[Index], Row[1] . ": native argument " . Index)
	}
	Prepared := _LNST_Prediction()
	Swap := LLM_NavEventOwner_BeginSurfaceSwap(Old.Surface, Prepared.Surface, true)
	AssertEqual(7, Swap.Count, "a transaction carries exactly its seven facts")
	AssertEqual(true, Swap["native"])
	AssertEqual(77, Swap["ticket"])
	AssertEqual(false, Swap["retry"])
	AssertEqual(4, Swap["old_token"])
	AssertEqual(0, Swap["new_token"])
	AssertEqual(ObjPtr(Prepared.Surface), ObjPtr(Swap["prepared"]))
	AssertEqual(true, Swap["allow_lifecycle_resume"])
}

Test("LLM nav event owner: a surface swap describes both owners to the hook",
	(*) => _LNAF_WithOwner(_LNST_BeginArguments))

_LNST_BeginFences(State) {
	Calls := _LNAF_Answer(State, "begin_swap", 5)
	Item := _LNST_Prediction()
	Retried(Allow, Name) {
		Before := Calls.Length
		Swap := LLM_NavEventOwner_BeginSurfaceSwap(0, Item.Surface, Allow)
		AssertEqual(true, Swap["retry"], Name . ": a new owner waits for the fence")
		AssertEqual(false, Swap["native"], Name)
		AssertEqual(0, Swap["ticket"], Name)
		AssertEqual(Before, Calls.Length, Name . ": the hook is not called")
	}
	Opened(Allow, Surface, Name) {
		Swap := LLM_NavEventOwner_BeginSurfaceSwap(0, Surface, Allow)
		AssertTrue(Swap["native"] && !Swap["retry"], Name . ": the swap opens")
	}
	_LNAF_EachFence(["suspended", "quiesced", "recovery"], Retried.Bind(false))
	_LNAF_EachFence(["suspended"], Retried.Bind(true))
	_LNAF_EachFence(["quiesced", "recovery"], Opened.Bind(true, Item.Surface))
	; A pause must still be able to hide the current surface.
	_LNAF_EachFence(["suspended", "quiesced", "recovery"], Opened.Bind(false, 0))
	_LNAF_EachFence(["!started"], Locally)
	Locally(Name) {
		Before := Calls.Length
		Swap := LLM_NavEventOwner_BeginSurfaceSwap(0, Item.Surface)
		AssertFalse(Swap["native"] || Swap["retry"], "a stopped owner swaps locally")
		AssertEqual(Before, Calls.Length)
	}
}

Test("LLM nav event owner: a fence delays a new surface but never a hide",
	(*) => _LNAF_WithOwner(_LNST_BeginFences))

_LNST_DetachedCase(State) {
	Calls := _LNAF_Answer(State, "begin_swap", 5)
	Old := _LNST_Retain(4, false, false, true)
	Hide := LLM_NavEventOwner_BeginSurfaceSwap(Old.Surface, 0)
	AssertEqual(0, Calls.Length, "hiding a detached surface has no native owner to clear")
	AssertFalse(Hide["native"] || Hide["retry"])
	AssertEqual(4, Hide["old_token"])
	Item := _LNST_Prediction()
	LLM_NavEventOwner_AttachRecord(Item.Record, Item.Surface)
	Swap := LLM_NavEventOwner_BeginSurfaceSwap(Old.Surface, Item.Surface)
	AssertEqual(true, Swap["native"])
	AssertEqual(0, Calls[1][1], "a replacement starts from no native owner")
	AssertEqual(4, Swap["old_token"], "but still retires the detached record")
	Unknown := _LNST_Prediction()
	Unknown.Record.NavOwnerToken := 999
	LLM_NavEventOwner_BeginSurfaceSwap(Unknown.Surface, 0)
	AssertEqual(999, Calls[2][1], "a token without a record is still named")
}

Test("LLM nav event owner: a detached surface is replaced from no owner",
	(*) => _LNAF_WithOwner(_LNST_DetachedCase))

_LNST_BeginAnswers() {
	Refused := "Navigation owner surface preparation was not acknowledged"
	for Row in [[-1, "retry"], [1, "native"], [0, Refused], [-2, Refused], ["5", Refused],
		["", Refused], [5.0, Refused], [Error("fence lost"),
			"Navigation owner surface preparation raised an error: fence lost"]]
		_LNAF_WithOwner(_LNST_BeginAnswer.Bind(Row[1], Row[2]))
}

_LNST_BeginAnswer(Answer, Expected, State) {
	_LNAF_Answer(State, "begin_swap", Answer)
	Swap := LLM_NavEventOwner_BeginSurfaceSwap(0, _LNST_Prediction().Surface)
	if Expected == "retry" || Expected == "native" {
		AssertEqual(Expected == "retry", Swap["retry"])
		AssertEqual(Expected == "native", Swap["native"])
		AssertEqual(Expected == "native" ? 1 : 0, Swap["ticket"])
		AssertEqual(0, State.StopCalls)
		return
	}
	AssertEqual(false, Swap, "an ambiguous preparation opens nothing")
	AssertEqual(1, State.StopCalls, "an ambiguous preparation stops the owner")
	AssertEqual(Expected, _LNAF_OnlyReport("the ambiguity is named"))
}

Test("LLM nav event owner: a surface ticket is positive, minus one retries",
	_LNST_BeginAnswers)





; ========================================
; ========================================
; ======= 3/ Ending a surface swap =======
; ========================================
; ========================================
_LNST_CommitCase(State) {
	global _LLM_NavEventOwnerRecords
	Commits := _LNAF_Answer(State, "commit_swap", 1)
	_LNAF_Answer(State, "get_owner", 3)
	for Swap in [0, "", [], Map("retry", true, "native", true)]
		AssertEqual(false, LLM_NavEventOwner_CommitSurfaceSwap(Swap),
			"nothing but an opened swap commits")
	AssertEqual(0, Commits.Length)
	Old := _LNST_Retain(1)
	AssertEqual(true, LLM_NavEventOwner_CommitSurfaceSwap(Map("native", true)))
	AssertEqual(0, Commits[1][1], "a missing ticket is passed as zero")
	AssertTrue(Old.Entry.Active && !Old.Entry.Retired,
		"a swap that names no owner retires none")

	New := _LNST_Retain(2, false, true)
	State.Pending[1] := 1
	Swap := Map("native", true, "ticket", 8, "old_token", 1, "new_token", 2)
	AssertEqual(true, LLM_NavEventOwner_CommitSurfaceSwap(Swap))
	AssertEqual(8, Commits[2][1])
	AssertEqual(false, Old.Entry.Active, "the replaced owner is no longer active")
	AssertEqual(true, Old.Entry.Retired)
	AssertEqual(false, Old.Entry.NativeDetached)
	AssertTrue(_LLM_NavEventOwnerRecords.Has(1), "a pending receipt retains it")
	AssertEqual(true, New.Entry.Active)
	AssertEqual(false, New.Entry.Retired)
	AssertEqual(3, New.Record.ActiveIdx, "the new record mirrors the native index")

	; A logical withdrawal keeps the pixels until they are hidden.
	AssertEqual(true, LLM_NavEventOwner_CommitSurfaceSwap(
		Map("native", true, "ticket", 9, "old_token", 2), true))
	AssertEqual(false, New.Entry.Active)
	AssertEqual(false, New.Entry.Retired, "a kept surface is not retired yet")
	AssertEqual(true, New.Entry.NativeDetached, "but no native owner remains")
	AssertTrue(_LLM_NavEventOwnerRecords.Has(2))
	AssertEqual(true, LLM_NavEventOwner_CommitSurfaceSwap(
		Map("native", false, "old_token", 2, "new_token", 70)))
	AssertEqual(3, Commits.Length, "a local swap does not call the hook")
	AssertFalse(_LLM_NavEventOwnerRecords.Has(2), "the hidden surface is released")
}

Test("LLM nav event owner: a committed swap retires the old owner and activates the new",
	(*) => _LNAF_WithOwner(_LNST_CommitCase))

_LNST_LocalCommitCase(State) {
	Reads := _LNAF_Answer(State, "get_owner", 0)
	New := _LNST_Retain(2, false, true)
	AssertEqual(true, LLM_NavEventOwner_CommitSurfaceSwap(Map("new_token", 2)),
		"a swap that is not native needs no native proof")
	AssertEqual(0, Reads.Length)
	AssertEqual(true, New.Entry.Active)
	AssertEqual(2, New.Record.ActiveIdx, "a local swap keeps the index of its record")
}

Test("LLM nav event owner: a local swap activates its surface without the hook",
	(*) => _LNAF_WithOwner(_LNST_LocalCommitCase))

_LNST_InheritanceTable() {
	for Row in [["quiesced", true, true], ["quiesced", false, false], ["", false, true]]
		_LNAF_WithOwner(_LNST_InheritanceCase.Bind(Row))
}

_LNST_InheritanceCase(Row, State) {
	_LNAF_Answer(State, "commit_swap", 1)
	_LNAF_Answer(State, "get_owner", 1)
	_LNST_Retain(2, false)
	if Row[1] != ""
		_LNAF_Raise(Row[1])
	Swap := Map("native", true, "ticket", 8, "new_token", 2)
	if Row[2]
		Swap["allow_lifecycle_resume"] := true
	AssertEqual(Row[3], LLM_NavEventOwner_CommitSurfaceSwap(Swap),
		"only a replay reads its owner inside the pause")
	AssertEqual(Row[3] ? 0 : 1, State.StopCalls)
	if !Row[3]
		AssertEqual("Navigation owner surface inheritance could not be verified",
			_LNAF_OnlyReport("the unread owner is named"))
}

Test("LLM nav event owner: a swap must read back the owner it published",
	_LNST_InheritanceTable)

_LNST_UnprovedEnds() {
	for Verb in ["commit", "abort"] {
		for Answer in _LNAF_NotAcks()
			_LNAF_WithOwner(_LNST_UnprovedEnd.Bind(Verb, Answer,
				"Navigation owner surface " . Verb . " was not acknowledged"))
		_LNAF_WithOwner(_LNST_UnprovedEnd.Bind(Verb, Error("swap lost"),
			"Navigation owner surface " . Verb . " raised an error: swap lost"))
	}
}

_LNST_UnprovedEnd(Verb, Answer, Expected, State) {
	Calls := _LNAF_Answer(State, Verb . "_swap", Answer)
	Swap := Map("native", true, "ticket", 6)
	AssertEqual(false, Verb == "commit" ? LLM_NavEventOwner_CommitSurfaceSwap(Swap)
		: LLM_NavEventOwner_AbortSurfaceSwap(Swap), Verb . ": an unproved end fails")
	AssertEqual(6, Calls[1][1])
	AssertEqual(1, State.StopCalls, Verb . ": an unproved end stops the owner")
	AssertEqual(Expected, _LNAF_OnlyReport(Verb))
}

Test("LLM nav event owner: an unproved surface commit or abort quarantines the owner",
	_LNST_UnprovedEnds)

_LNST_AbortCase(State) {
	global _LLM_NavEventOwnerRecords
	Aborts := _LNAF_Answer(State, "abort_swap", 1)
	for Swap in [0, "", []]
		AssertEqual(false, LLM_NavEventOwner_AbortSurfaceSwap(Swap))
	; Retried, native and local swaps all release the surface they prepared.
	for Row in [[Map("retry", true, "native", true, "ticket", 3), 0],
		[Map("native", true, "ticket", 4), 1], [Map(), 1], [Map("native", true), 2]] {
		Item := _LNST_Retain(A_Index, false)
		Row[1]["prepared"] := Item.Surface
		AssertEqual(true, LLM_NavEventOwner_AbortSurfaceSwap(Row[1]))
		AssertEqual(Row[2], Aborts.Length, "native aborts after case " . A_Index)
		AssertEqual(0, _LLM_NavEventOwnerRecords.Count, "the prepared surface is released")
	}
	AssertEqual(4, Aborts[1][1])
	AssertEqual(0, Aborts[2][1], "a missing ticket is passed as zero")
	AssertEqual(true, LLM_NavEventOwner_AbortSurfaceSwap(Map("retry", true)),
		"a swap that prepared nothing has nothing to release")
}

Test("LLM nav event owner: an aborted swap releases the surface it prepared",
	(*) => _LNAF_WithOwner(_LNST_AbortCase))





; ===========================================================
; ===========================================================
; ======= 4/ Acceptance, release and pending receipts =======
; ===========================================================
; ===========================================================
_LNST_ClaimFences(State) {
	Item := _LNST_Retain(1)
	Calls := _LNAF_Answer(State, "claim_owner", 1)
	Refused(Name) => AssertEqual(false, LLM_NavEventOwner_ClaimAcceptance(
		Item.Record, Item.Surface, 1), Name . ": no acceptance under a fence")
	_LNAF_EachFence(["suspended", "quarantined", "recovery", "quiesced"], Refused)
	_LNAF_EachFence(["!started"], (Name) => AssertEqual(true,
		LLM_NavEventOwner_ClaimAcceptance(0, 0, 0), "a stopped owner has no rival"))
	for Args in [[0, Item.Surface, 1], [Item.Record, 0, 1], [Item.Record, Item.Surface, 0],
		[Item.Record, Item.Surface, 11], [Item.Record, Item.Surface, "1"],
		[Item.Record, {}, 1], [{}, Item.Surface, 1]]
		AssertEqual(false, LLM_NavEventOwner_ClaimAcceptance(Args*),
			"an acceptance names its exact record, surface and slot")
	Item.Record.NavOwnerToken := 9
	AssertEqual(false, LLM_NavEventOwner_ClaimAcceptance(Item.Record, Item.Surface, 1),
		"an acceptance needs a retained token")
	Item.Record.NavOwnerToken := 1
	; Another surface of the same record is not the one the owner retained.
	AssertEqual(false, LLM_NavEventOwner_ClaimAcceptance(Item.Record,
		{LlmPresented: Item.Record}, 1))
	for Flags in [[false, false, false], [true, true, false], [true, false, true]] {
		Other := _LNST_Retain(2, Flags*)
		AssertEqual(false, LLM_NavEventOwner_ClaimAcceptance(Other.Record, Other.Surface, 1),
			"only the live owner is accepted")
	}
	AssertEqual(0, Calls.Length)
	for Index in [1, 10] {
		Item := _LNST_Retain(1)
		AssertEqual(true, LLM_NavEventOwner_ClaimAcceptance(Item.Record, Item.Surface, Index),
			"slots one to ten can be accepted")
		AssertEqual(1, Calls[A_Index][1])
		AssertEqual(Index, Calls[A_Index][2])
		AssertEqual(false, Item.Entry.Active, "an accepted owner is over")
		AssertEqual(true, Item.Entry.NativeDetached)
		AssertEqual(false, Item.Entry.Retired, "its pixels are not hidden yet")
	}
}

Test("LLM nav event owner: an acceptance claims the exact live owner",
	(*) => _LNAF_WithOwner(_LNST_ClaimFences))

_LNST_ClaimAnswers() {
	Refused := "Navigation owner acceptance claim was not acknowledged"
	for Row in [[0, ""], [2, Refused], [-1, Refused], ["1", Refused], ["0", Refused],
		[1.0, Refused], [Error("claim lost"),
			"Navigation owner acceptance claim raised an error: claim lost"]]
		_LNAF_WithOwner(_LNST_ClaimAnswer.Bind(Row[1], Row[2]))
}

_LNST_ClaimAnswer(Answer, Expected, State) {
	Item := _LNST_Retain(1)
	_LNAF_Answer(State, "claim_owner", Answer)
	AssertEqual(false, LLM_NavEventOwner_ClaimAcceptance(Item.Record, Item.Surface, 1))
	AssertEqual(true, Item.Entry.Active, "a claim that failed changes no owner")
	AssertEqual(false, Item.Entry.NativeDetached)
	AssertEqual(Expected == "" ? 0 : 1, State.StopCalls,
		"a lost race is no fault, an unknown answer is one")
	if Expected != ""
		AssertEqual(Expected, _LNAF_OnlyReport("the unknown claim is named"))
}

Test("LLM nav event owner: a lost claim is refused, an unknown one quarantines",
	_LNST_ClaimAnswers)

_LNST_ReleaseCase(State) {
	global _LLM_NavEventOwnerRecords
	Unknown := _LNST_Prediction()
	AssertEqual(true, LLM_NavEventOwner_ReleaseSurface(0), "no surface holds nothing")
	AssertEqual(true, LLM_NavEventOwner_ReleaseSurface(Unknown.Surface))
	Unknown.Record.NavOwnerToken := 50
	AssertEqual(true, LLM_NavEventOwner_ReleaseSurface(Unknown.Surface))
	Live := _LNST_Retain(1)
	AssertEqual(false, LLM_NavEventOwner_ReleaseSurface(Live.Surface),
		"the live surface cannot be released")
	AssertEqual(false, Live.Entry.Retired)
	Live.Entry.Active := false
	State.Pending[1] := 1
	AssertEqual(false, LLM_NavEventOwner_ReleaseSurface(Live.Surface),
		"a pending receipt retains a released surface")
	AssertEqual(true, Live.Entry.Retired, "which is retired meanwhile")
	State.Pending[1] := 0
	AssertEqual(true, LLM_NavEventOwner_ReleaseSurface(Live.Surface))
	AssertEqual(0, _LLM_NavEventOwnerRecords.Count)

	for Token in [0, -1, 9]
		AssertEqual(true, _LLM_NavEventOwnerCollectToken(Token),
			"a token that names no record holds nothing")
	for Flags in [[true, false], [true, true], [false, false]] {
		_LNST_Retain(1, Flags*)
		AssertEqual(false, _LLM_NavEventOwnerCollectToken(1), "only a retired owner is released")
		AssertEqual(1, _LLM_NavEventOwnerRecords.Count)
	}
}

Test("LLM nav event owner: a surface is released once retired and settled",
	(*) => _LNAF_WithOwner(_LNST_ReleaseCase))

_LNST_PendingCase(State) {
	Calls := _LNAF_Answer(State, "pending", 4)
	for Token in [0, -1]
		AssertEqual(0, _LLM_NavEventOwnerPendingForToken(Token), "no token owes nothing")
	_LNAF_EachFence(["quarantined"], (Name) => AssertEqual(1,
		_LLM_NavEventOwnerPendingForToken(1), "a quarantined owner may owe a receipt"))
	_LNAF_EachFence(["!started"], (Name) => AssertEqual(0,
		_LLM_NavEventOwnerPendingForToken(1), "a stopped owner owes nothing"))
	AssertEqual(0, Calls.Length)
	AssertEqual(4, _LLM_NavEventOwnerPendingForToken(1))
	AssertEqual(1, Calls[1][1])
	for Row in [[0, 0], [-1, 1], [-5, 1], ["0", 1], [0.0, 1], ["", 1], [Error("count"), 1]] {
		_LNAF_Answer(State, "pending", Row[1])
		AssertEqual(Row[2], _LLM_NavEventOwnerPendingForToken(1),
			"an unreadable count owes one receipt")
	}
}

Test("LLM nav event owner: an unreadable receipt count retains its owner",
	(*) => _LNAF_WithOwner(_LNST_PendingCase))





; ===========================================================
; ===========================================================
; ======= 5/ Reading and publishing the current owner =======
; ===========================================================
; ===========================================================
_LNST_SyncTable(State) {
	Calls := _LNAF_Answer(State, "get_owner", 1)
	Item := _LNST_Retain(1)
	Refused(Allow, Name) => AssertEqual(false,
		LLM_NavEventOwner_SyncRecord(Item.Record, Allow), Name . ": nothing is certified")
	_LNAF_EachFence(["suspended", "quarantined", "recovery", "quiesced"], Refused.Bind(false))
	_LNAF_EachFence(["suspended", "quarantined"], Refused.Bind(true))
	_LNAF_EachFence(["!started"], (Name) => AssertEqual(true,
		LLM_NavEventOwner_SyncRecord(Item.Record), "a stopped owner contradicts nothing"))
	for Record in [0, {}]
		AssertEqual(true, LLM_NavEventOwner_SyncRecord(Record),
			"a record without a token is not native")
	AssertEqual(0, Calls.Length)
	AssertEqual(2, Item.Record.ActiveIdx)
	for Row in [[1, true, 1], [3, true, 3], [4, false, 3], [0, false, 3], [-1, false, 3],
		["2", false, 3], [2.0, false, 3], [Error("owner"), false, 3]] {
		Calls := _LNAF_Answer(State, "get_owner", Row[1])
		AssertEqual(Row[2], LLM_NavEventOwner_SyncRecord(Item.Record),
			"a native index is one of the slots")
		AssertEqual(1, Calls[1][1])
		AssertEqual(Row[3], Item.Record.ActiveIdx, "an invalid index changes no record")
	}
	_LNAF_Answer(State, "get_owner", 2)
	_LNAF_EachFence(["recovery", "quiesced"], (Name) => AssertEqual(true,
		LLM_NavEventOwner_SyncRecord(Item.Record, true), Name . ": a replay may read"))
	Item.Record.Slots := "ab"
	AssertEqual(false, LLM_NavEventOwner_SyncRecord(Item.Record), "slots are a list")
}

Test("LLM nav event owner: a record mirrors only a native index of its slots",
	(*) => _LNAF_WithOwner(_LNST_SyncTable))

_LNST_RoutesCase(State) {
	global _LLM_NavEventOwnerCommittedPlan
	Item := _LNST_Retain(1)
	Calls := _LNAF_Answer(State, "get_owner", 1)
	AssertEqual(false, LLM_NavEventOwner_RoutesRecord(Item.Record),
		"an owner without a plan routes nothing")
	_LLM_NavEventOwnerCommittedPlan := _LNEO_Plan()
	_LNAF_EachFence(["!started", "quarantined"], (Name) => AssertEqual(false,
		LLM_NavEventOwner_RoutesRecord(Item.Record), Name . ": nothing is routed"))
	for Record in [0, {}, {NavOwnerToken: 0}, {NavOwnerToken: -1}, {NavOwnerToken: "1"}]
		AssertEqual(false, LLM_NavEventOwner_RoutesRecord(Record),
			"a record without a token is not routed")
	AssertEqual(0, Calls.Length)
	AssertEqual(true, LLM_NavEventOwner_RoutesRecord(Item.Record))
	_LNAF_EachFence(["suspended", "recovery", "quiesced"], (Name) => AssertEqual(false,
		LLM_NavEventOwner_RoutesRecord(Item.Record), Name . ": nothing is routed"))
	_LNAF_Answer(State, "get_owner", 0)
	AssertEqual(false, LLM_NavEventOwner_RoutesRecord(Item.Record),
		"a record the hook no longer owns is not routed")
}

Test("LLM nav event owner: a record is routed only by a running owner with a plan",
	(*) => _LNAF_WithOwner(_LNST_RoutesCase))

_LNST_PublishCase(State) {
	global _TooltipActiveSurface, _LLM_NavEventOwnerRecords
	AssertEqual(true, _LLM_NavEventOwnerPublishCurrentSurface(), "no tooltip is publishable")
	AssertEqual(0, State.BeginCalls[1]["new_token"])
	_TooltipActiveSurface := {LlmPresented: {Kind: "loading"}}
	AssertEqual(true, _LLM_NavEventOwnerPublishCurrentSurface())
	AssertEqual(0, _LLM_NavEventOwnerRecords.Count, "only a prediction gets an owner")

	; Terminal pixels keep their outcome: they never get a fresh owner.
	Item := _LNST_Prediction()
	Item.Record.Lifecycle := {Outcome: "accepted"}
	_TooltipActiveSurface := Item.Surface
	Begins := State.BeginCalls.Length
	AssertEqual(true, _LLM_NavEventOwnerPublishCurrentSurface())
	AssertEqual(Begins, State.BeginCalls.Length, "a finished offer publishes nothing")
	AssertEqual(0, _LLM_NavEventOwnerRecords.Count)

	for Lifecycle in ["none", 0, {}, {Outcome: ""}] {
		State.CurrentToken := 0
		_LLM_NavEventOwnerRecords := Map()
		Item := _LNST_Prediction()
		if Lifecycle != "none"
			Item.Record.Lifecycle := Lifecycle
		_TooltipActiveSurface := Item.Surface
		AssertEqual(true, _LLM_NavEventOwnerPublishCurrentSurface())
		Token := Item.Record.NavOwnerToken
		AssertEqual(Token, State.CurrentToken, "an open offer becomes the native owner")
		AssertEqual(true, _LLM_NavEventOwnerRecords[Token].Active)
	}
	State.CurrentToken := 0
	AssertEqual(true, _LLM_NavEventOwnerPublishCurrentSurface())
	AssertEqual(Token, State.CurrentToken, "a retained offer keeps its token")
	AssertEqual(0, State.BeginCalls[State.BeginCalls.Length]["old_token"])

	Item.Record.NavOwnerToken := Token + 500
	State.CurrentToken := 0
	AssertEqual(true, _LLM_NavEventOwnerPublishCurrentSurface())
	AssertEqual(Token + 1, Item.Record.NavOwnerToken, "a token of a past owner is replaced")

	_LNAF_EachFence(["quiesced"], (Name) => AssertEqual(false,
		_LLM_NavEventOwnerPublishCurrentSurface(), "a pause delays the publication"))
	State.CurrentToken := 0
	_LNAF_EachFence(["quiesced"], (Name) => AssertEqual(true,
		_LLM_NavEventOwnerPublishCurrentSurface(true), "except for the replay"))
	State.BeginMode := "refuse"
	AssertEqual(false, _LLM_NavEventOwnerPublishCurrentSurface())
}

Test("LLM nav event owner: the visible offer becomes the current owner",
	(*) => _LNAF_WithOwner(_LNST_PublishCase))
