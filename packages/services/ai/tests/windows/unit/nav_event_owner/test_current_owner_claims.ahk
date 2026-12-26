; tests/unit/ai/nav_event_owner/test_current_owner_claims.ahk

; ==============================================================================
; MODULE: LLM Navigation Owner — Current Owner Claims
; DESCRIPTION:
; When the live owner is accepted, released, mirrored from the hook, routed and
; published, over the retained records of the surface token tests.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================================================
; ===========================================================
; ======= 1/ Acceptance, release and pending receipts =======
; ===========================================================
; ===========================================================
_LNCO_ClaimFences(State) {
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
	(*) => _LNAF_WithOwner(_LNCO_ClaimFences))

_LNCO_ClaimAnswers() {
	Refused := "Navigation owner acceptance claim was not acknowledged"
	for Row in [[0, ""], [2, Refused], [-1, Refused], ["1", Refused], ["0", Refused],
		[1.0, Refused], [Error("claim lost"),
			"Navigation owner acceptance claim raised an error: claim lost"]]
		_LNAF_WithOwner(_LNCO_ClaimAnswer.Bind(Row[1], Row[2]))
}

_LNCO_ClaimAnswer(Answer, Expected, State) {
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
	_LNCO_ClaimAnswers)

_LNCO_ReleaseCase(State) {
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
	(*) => _LNAF_WithOwner(_LNCO_ReleaseCase))

_LNCO_PendingCase(State) {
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
	(*) => _LNAF_WithOwner(_LNCO_PendingCase))





; ===========================================================
; ===========================================================
; ======= 2/ Reading and publishing the current owner =======
; ===========================================================
; ===========================================================
_LNCO_SyncTable(State) {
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
	(*) => _LNAF_WithOwner(_LNCO_SyncTable))

_LNCO_RoutesCase(State) {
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
	(*) => _LNAF_WithOwner(_LNCO_RoutesCase))

_LNCO_PublishCase(State) {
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
	(*) => _LNAF_WithOwner(_LNCO_PublishCase))

_LNCO_ProfileOwnerRaises(State) {
	global _LLM_Menu_ProfileHotkeyOwner
	Saved := _LLM_Menu_ProfileHotkeyOwner
	Broken := Map()
	Broken.DefineProp("Get", {Call: (*) => _LNAF_Give(Error("menu lost"))})
	try {
		_LLM_Menu_ProfileHotkeyOwner := Broken
		AssertEqual(false, _LLM_NavEventOwnerPublishCurrentProfileSurface(),
			"a profile owner that raises is not published")
	} finally _LLM_Menu_ProfileHotkeyOwner := Saved
	AssertEqual("Current profile hotkey owner publication raised an error: menu lost",
		_LNAF_OnlyReport("the raised publication is named"))
}

Test("LLM nav event owner: a profile owner that raises is named and not published",
	(*) => _LNAF_WithOwner(_LNCO_ProfileOwnerRaises))





; ====================================================
; ====================================================
; ======= 3/ Before the adapter is initialized =======
; ====================================================
; ====================================================
; A parse-time #HotIf can ask about a record before the adapter's globals exist.
_LNCO_UnsetGlobals(State) {
	global _LLM_NavEventOwnerStarted, _LLM_NavEventOwnerQuarantined
	global _LLM_NavEventOwnerPendingStopRecovery, _LLM_NavEventOwnerLifecycleQuiesced
	global _LLM_NavEventOwnerCommittedPlan, _LLM_NavEventOwnerPort
	Item := _LNST_Retain(1)
	_LNAF_Answer(State, "get_owner", 1)
	_LLM_NavEventOwnerCommittedPlan := _LNEO_Plan()
	AssertEqual(true, LLM_NavEventOwner_SyncRecord(Item.Record))
	AssertEqual(true, LLM_NavEventOwner_RoutesRecord(Item.Record))
	Unknown(Name) {
		AssertEqual(false, LLM_NavEventOwner_RoutesRecord(Item.Record),
			"nothing is routed before " . Name . " exists")
		if Name != "the committed plan"
			AssertEqual(false, LLM_NavEventOwner_SyncRecord(Item.Record),
				"nothing is certified before " . Name . " exists")
	}
	Plan := _LLM_NavEventOwnerCommittedPlan
	Port := _LLM_NavEventOwnerPort
	try {
		_LLM_NavEventOwnerStarted := unset
		Unknown("the started flag")
		_LLM_NavEventOwnerStarted := true
		_LLM_NavEventOwnerQuarantined := unset
		Unknown("the quarantine flag")
		_LLM_NavEventOwnerQuarantined := false
		_LLM_NavEventOwnerPendingStopRecovery := unset
		Unknown("the recovery flag")
		_LLM_NavEventOwnerPendingStopRecovery := false
		_LLM_NavEventOwnerLifecycleQuiesced := unset
		Unknown("the pause flag")
		_LLM_NavEventOwnerLifecycleQuiesced := false
		_LLM_NavEventOwnerCommittedPlan := unset
		Unknown("the committed plan")
		_LLM_NavEventOwnerPort := unset
		AssertEqual(0, _LLM_NavEventOwnerPortFn("get_owner"),
			"no port entry exists before the port does")
	} finally {
		_LLM_NavEventOwnerStarted := true
		_LLM_NavEventOwnerQuarantined := false
		_LLM_NavEventOwnerPendingStopRecovery := false
		_LLM_NavEventOwnerLifecycleQuiesced := false
		_LLM_NavEventOwnerCommittedPlan := Plan
		_LLM_NavEventOwnerPort := Port
	}
}

Test("LLM nav event owner: a record is unknown before the adapter is initialized",
	(*) => _LNAF_WithOwner(_LNCO_UnsetGlobals))
