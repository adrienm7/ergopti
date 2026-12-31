; tests/unit/ai/nav_event_owner/test_receipt_drain.ahk

; ==============================================================================
; MODULE: LLM Navigation Owner — Receipt Drain
; DESCRIPTION:
; Which owner a receipt belongs to, how a profile key and a burst of receipts are
; served, and when a failed repaint hides its tooltip.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================================
; ==================================================
; ======= 1/ Matching a receipt to its owner =======
; ==================================================
; ==================================================
_LNRD_Retain(Token, SlotCount := 3, Active := true, Retired := false) {
	global _LLM_NavEventOwnerRecords
	Slots := []
	Loop SlotCount
		Slots.Push("slot" . A_Index)
	Record := {Kind: "prediction", Slots: Slots, ActiveIdx: 1, NavOwnerToken: Token}
	Entry := {Record: Record, Surface: {LlmPresented: Record},
		Active: Active, Retired: Retired, NativeDetached: false}
	_LLM_NavEventOwnerRecords[Token] := Entry
	return Entry
}

_LNRD_ApplyCase(State) {
	Entry := _LNRD_Retain(1)
	for Row in [[1, 1], [2, 3], [2, 1]] {
		AssertEqual(ObjPtr(Entry), ObjPtr(_LLM_NavEventOwnerApplyReceipt(
			Map("action", Row[1], "owner_token", 1, "target_idx", Row[2]))),
			"a cycle and a jump both move the active slot")
		AssertEqual(Row[2], Entry.Record.ActiveIdx)
	}
	Entry.Record.ActiveIdx := 2
	for Name, Receipt in Map("no receipt", 0,
		"no action", Map("owner_token", 1, "target_idx", 1),
		"action zero", Map("action", 0, "owner_token", 1, "target_idx", 1),
		"a profile action", Map("action", 3, "owner_token", 1, "target_idx", 1),
		"an action that is text", Map("action", "1", "owner_token", 1, "target_idx", 1),
		"no token", Map("action", 1, "target_idx", 1),
		"token zero", Map("action", 1, "owner_token", 0, "target_idx", 1),
		"another token", Map("action", 1, "owner_token", 2, "target_idx", 1),
		"no slot", Map("action", 1, "owner_token", 1),
		"slot zero", Map("action", 1, "owner_token", 1, "target_idx", 0),
		"a negative slot", Map("action", 1, "owner_token", 1, "target_idx", -1),
		"a slot past the end", Map("action", 1, "owner_token", 1, "target_idx", 4),
		"a slot that is text", Map("action", 1, "owner_token", 1, "target_idx", "1")) {
		AssertEqual(0, _LLM_NavEventOwnerApplyReceipt(Receipt), "refused with " . Name)
		AssertEqual(2, Entry.Record.ActiveIdx, "no slot moves with " . Name)
	}
	Entry.Record.Slots := "abc"
	AssertEqual(0, _LLM_NavEventOwnerApplyReceipt(
		Map("action", 1, "owner_token", 1, "target_idx", 1)), "slots are a list")
	Entry.Record := 0
	AssertEqual(0, _LLM_NavEventOwnerApplyReceipt(
		Map("action", 1, "owner_token", 1, "target_idx", 1)), "an owner has a record")
}

Test("LLM nav event owner: a receipt moves one slot of its exact owner",
	(*) => _LNAF_WithOwner(_LNRD_ApplyCase))

_LNRD_Profile(Token, Order) {
	global _LLM_NavEventOwnerProfileOwners
	Entry := {Order: Order, Active: true, Retired: false}
	_LLM_NavEventOwnerProfileOwners[Token] := Entry
	return Entry
}

_LNRD_ProfileReceipt(Overrides*) {
	Receipt := Map("seq", 6, "action", 3, "owner_token", 1, "owner_epoch", 1, "target_idx", 2)
	Loop Overrides.Length // 2 {
		Name := Overrides[A_Index * 2 - 1]
		if Overrides[A_Index * 2] == "unset"
			Receipt.Delete(Name)
		else
			Receipt[Name] := Overrides[A_Index * 2]
	}
	return Receipt
}

_LNRD_ProfileEntryCase(State) {
	Entry := _LNRD_Profile(1, ["a", "b"])
	for Index in [1, 2]
		AssertEqual(ObjPtr(Entry), ObjPtr(_LLM_NavEventOwnerProfileEntryFromReceipt(
			_LNRD_ProfileReceipt("target_idx", Index))), "each ordered profile is a target")
	AssertEqual(0, _LLM_NavEventOwnerProfileEntryFromReceipt(0))
	for Overrides in [["action", 2], ["action", "unset"], ["owner_token", 0],
		["owner_token", "unset"], ["owner_token", "1"], ["owner_token", 2, "owner_epoch", 2],
		["owner_epoch", 2], ["owner_epoch", "unset"], ["target_idx", 0], ["target_idx", -1],
		["target_idx", 3], ["target_idx", "1"], ["target_idx", "unset"]]
		AssertEqual(0, _LLM_NavEventOwnerProfileEntryFromReceipt(
			_LNRD_ProfileReceipt(Overrides*)), "refused with " . Overrides[1] . "=" . Overrides[2])
	Entry.Order := "ab"
	AssertEqual(0, _LLM_NavEventOwnerProfileEntryFromReceipt(_LNRD_ProfileReceipt()),
		"an owner has an order")
}

Test("LLM nav event owner: a profile receipt names one profile of its exact order",
	(*) => _LNAF_WithOwner(_LNRD_ProfileEntryCase))

_LNRD_CompleteCase(State) {
	Calls := _LNAF_Answer(State, "complete", 1)
	AssertEqual(true, _LLM_NavEventOwnerCompleteReceipt(4, 5, 6))
	for Index, Value in [4, 5, 6]
		AssertEqual(Value, Calls[1][Index], "sequence, token and slot reach the hook")
	Answers := _LNAF_NotAcks()
	Answers.Push(Error("complete"))
	for Answer in Answers {
		_LNAF_Answer(State, "complete", Answer)
		AssertEqual(false, _LLM_NavEventOwnerCompleteReceipt(4, 5, 6),
			"only the integer one completes a receipt")
	}
	_LNAF_Answer(State, "poll", Error("poll"))
	AssertEqual(0, _LLM_NavEventOwnerPollReceipt(), "a poll that throws found nothing")
}

Test("LLM nav event owner: only an acknowledged completion retires a receipt",
	(*) => _LNAF_WithOwner(_LNRD_CompleteCase))





; ========================================
; ========================================
; ======= 2/ Serving a profile key =======
; ========================================
; ========================================
_LNRD_SelectCase(State) {
	global _LLM_NavEventOwnerClaimedReceipt, _LLM_NavEventOwnerProfileEffectActive
	global _LLM_NavEventOwnerProfileFailures, _LLM_NavEventOwnerReportTimes
	_LNRD_Profile(1, ["a", "b"])
	Completed := _LNAF_Answer(State, "complete", 1)
	Seen := []
	Select := (Id) => (Seen.Push([Id, _LLM_NavEventOwnerProfileEffectActive]), 1)
	for Bad in [0, Map(), _LNRD_ProfileReceipt("target_idx", 9)]
		AssertEqual(false, _LLM_NavEventOwnerApplyProfileReceipt(Bad, Select))
	_LNAF_EachFence(["suspended", "quiesced"], (Name) => AssertEqual(false,
		_LLM_NavEventOwnerApplyProfileReceipt(_LNRD_ProfileReceipt(), Select),
		Name . ": no profile changes in a pause"))
	AssertEqual(0, Seen.Length)
	AssertEqual(0, Completed.Length)
	Receipt := _LNRD_ProfileReceipt()
	_LLM_NavEventOwnerClaimedReceipt := Receipt
	AssertEqual(true, _LLM_NavEventOwnerApplyProfileReceipt(Receipt, Select))
	AssertEqual(1, Seen.Length)
	AssertEqual("b", Seen[1][1], "the target names the profile of the order")
	AssertEqual(true, Seen[1][2], "the running effect is terminal debt")
	AssertEqual(false, _LLM_NavEventOwnerProfileEffectActive)
	AssertEqual(true, Receipt["profile_effect_done"])
	for Index, Value in [6, 1, 2]
		AssertEqual(Value, Completed[1][Index], "sequence, token and target complete")
	AssertEqual(0, _LLM_NavEventOwnerClaimedReceipt, "the served receipt is released")
	AssertEqual(0, _LLM_NavEventOwnerProfileFailures.Count)
	AssertEqual(0, _LLM_NavEventOwnerReportTimes.Count)
}

Test("LLM nav event owner: a profile key selects its profile once and completes",
	(*) => _LNAF_WithOwner(_LNRD_SelectCase))

_LNRD_BudgetCases() {
	Refused := "Profile hotkey selection was refused."
	for Answer in _LNAF_NotAcks()
		_LNAF_WithOwner(_LNRD_BudgetCase.Bind(Answer, Refused))
	_LNAF_WithOwner(_LNRD_BudgetCase.Bind(Error("no menu"),
		"Profile hotkey selection raised an error: no menu."))
}

_LNRD_BudgetCase(Answer, Detail, State) {
	global _LLM_NavEventOwnerClaimedReceipt, _LLM_NavEventOwnerProfileFailures
	global _LLM_NavEventOwnerProfileEffectActive
	_LNRD_Profile(1, ["a", "b"])
	Completed := _LNAF_Answer(State, "complete", 1)
	Tried := []
	Select := (Id) => (Tried.Push(Id), _LNAF_Give(Answer))
	Receipt := _LNRD_ProfileReceipt()
	_LLM_NavEventOwnerClaimedReceipt := Receipt
	Loop 2 {
		AssertEqual(false, _LLM_NavEventOwnerApplyProfileReceipt(Receipt, Select))
		AssertEqual(ObjPtr(Receipt), ObjPtr(_LLM_NavEventOwnerClaimedReceipt),
			"a refused profile keeps its receipt")
		AssertEqual(1, _LLM_NavEventOwnerProfileFailures.Count)
		AssertEqual(A_Index, _LLM_NavEventOwnerProfileFailures["6:1:2"],
			"each failure of that receipt is counted")
		AssertEqual(false, _LLM_NavEventOwnerProfileEffectActive)
	}
	AssertEqual(RTrim(Detail, "."), _LNAF_OnlyReport("the failure is named"))
	AssertEqual(0, Completed.Length)
	AssertEqual(true, _LLM_NavEventOwnerApplyProfileReceipt(Receipt, Select),
		"the third failure gives the key back")
	AssertEqual(3, Tried.Length)
	AssertEqual(1, Completed.Length)
	AssertEqual(0, _LLM_NavEventOwnerClaimedReceipt)
	AssertEqual(0, _LLM_NavEventOwnerProfileFailures.Count)
	_LNAF_AssertReported(Detail . " Retiring the receipt after 3 attempts; "
		. "the profile is unchanged and the key is released", "the retirement is named")
}

Test("LLM nav event owner: a profile that keeps failing releases its key",
	_LNRD_BudgetCases)

_LNRD_RetryCase(State) {
	global _LLM_NavEventOwnerProfileFailures
	_LNRD_Profile(1, ["a", "b"])
	Answers := [0, 1]
	Select := (Id) => Answers.RemoveAt(1)
	Receipt := _LNRD_ProfileReceipt()
	_LNAF_Answer(State, "complete", 0)
	AssertEqual(false, _LLM_NavEventOwnerApplyProfileReceipt(Receipt, Select))
	AssertEqual(1, _LLM_NavEventOwnerProfileFailures.Count)
	_LNAF_ClearReports()
	AssertEqual(false, _LLM_NavEventOwnerApplyProfileReceipt(Receipt, Select),
		"a completion the hook refuses keeps the receipt")
	AssertEqual(0, _LLM_NavEventOwnerProfileFailures.Count, "a success forgets the failures")
	AssertEqual("Profile hotkey receipt completion was not acknowledged",
		_LNAF_OnlyReport("the refused completion is named"))
	_LNAF_EachFence(["suspended", "quiesced"], (Name) => AssertEqual(false,
		_LLM_NavEventOwnerApplyProfileReceipt(Receipt, Select),
		Name . ": the completion waits for the end of the pause"))
	_LNAF_Answer(State, "complete", 1)
	AssertEqual(true, _LLM_NavEventOwnerApplyProfileReceipt(Receipt, Select),
		"the completion alone is retried")
	AssertEqual(0, Answers.Length, "a selected profile is never selected twice")
}

Test("LLM nav event owner: an applied profile is not selected again",
	(*) => _LNAF_WithOwner(_LNRD_RetryCase))





; ====================================
; ====================================
; ======= 3/ Draining receipts =======
; ====================================
; ====================================
_LNRD_Queue(State, Sequence, Token, TargetIdx, Action := 2) {
	Receipt := _LNEO_Receipt(Sequence, Token, TargetIdx)
	Receipt["action"] := Action
	State.ReceiptQueue.Push(Receipt)
	State.Pending[Token] := State.Pending.Get(Token, 0) + 1
}

_LNRD_DrainFences(State) {
	global _LLM_NavEventOwnerDrainActive
	Polls := State.PollCalls
	_LNAF_EachFence(["suspended", "quiesced", "recovery", "drain"], (Name) =>
		AssertEqual(false, LLM_NavEventOwner_Drain(), Name . ": no receipt is drained"))
	AssertEqual(Polls, State.PollCalls)
	AssertEqual(true, LLM_NavEventOwner_Drain(), "an empty queue drains")
	AssertEqual(Polls + 1, State.PollCalls)
	AssertEqual(false, _LLM_NavEventOwnerDrainActive, "the drain releases its latch")
}

Test("LLM nav event owner: a drain waits for every fence",
	(*) => _LNAF_WithOwner(_LNRD_DrainFences))

_LNRD_BatchCase(State) {
	_LNRD_Retain(1)
	Loop 70
		_LNRD_Queue(State, A_Index, 1, Mod(A_Index, 3) + 1, 1)
	Rendered := []
	Render := (Record, Surface) => (Rendered.Push(Record.ActiveIdx), 1)
	AssertEqual(true, LLM_NavEventOwner_Drain(Render))
	AssertEqual(64, State.CompleteCalls.Length, "one drain serves at most 64 receipts")
	AssertEqual(1, Rendered.Length, "a burst is painted once")
	AssertEqual(2, Rendered[1], "with the slot of the last receipt served")
	AssertEqual(true, LLM_NavEventOwner_Drain(Render))
	AssertEqual(70, State.CompleteCalls.Length)
}

Test("LLM nav event owner: one drain serves a bounded burst and paints it once",
	(*) => _LNAF_WithOwner(_LNRD_BatchCase))

_LNRD_AcceptCase(State) {
	global _LLM_NavEventOwnerPendingRepaints, _LLM_NavEventOwnerRecords
	Entry := _LNRD_Retain(1)
	Past := _LNRD_Retain(2, 3, false, true)
	Accepted := []
	Accept := (Args*) => Accepted.Push(Args)
	Render := (Args*) => 1
	_LNRD_Queue(State, 1, 1, 2, 1)
	LLM_NavEventOwner_Drain(Render, 0, 0, Accept)
	AssertEqual(0, Accepted.Length, "a cycle only moves the active slot")
	_LNRD_Queue(State, 2, 1, 3)
	LLM_NavEventOwner_Drain(Render, 0, 0, Accept)
	AssertEqual(1, Accepted.Length, "a validation chord inserts its slot")
	AssertEqual(ObjPtr(Entry.Record), ObjPtr(Accepted[1][1]))
	AssertEqual(ObjPtr(Entry.Surface), ObjPtr(Accepted[1][2]))
	AssertEqual(3, Accepted[1][3])
	_LNRD_Queue(State, 3, 2, 3)
	LLM_NavEventOwner_Drain(Render, 0, 0, Accept)
	AssertEqual(1, Accepted.Length, "a replaced offer inserts nothing")
	AssertEqual(3, Past.Record.ActiveIdx)
	AssertFalse(_LLM_NavEventOwnerRecords.Has(2), "its last receipt releases it")
	AssertEqual(0, _LLM_NavEventOwnerPendingRepaints.Count)
	_LNRD_Queue(State, 4, 1, 1)
	LLM_NavEventOwner_Drain(Render, 0, 0, (Args*) => _LNAF_Give(Error("no timer")))
	AssertEqual("Validation chord insertion could not be armed: no timer",
		_LNAF_OnlyReport("an insertion that cannot be armed is named"))
}

Test("LLM nav event owner: only a live validation chord inserts its slot",
	(*) => _LNAF_WithOwner(_LNRD_AcceptCase))

_LNRD_RetainedReceipt(State) {
	global _LLM_NavEventOwnerClaimedReceipt
	_LNRD_Retain(1)
	_LNRD_Queue(State, 1, 1, 9)
	_LNRD_Queue(State, 2, 1, 2)
	Render := (Args*) => 1
	AssertEqual(true, LLM_NavEventOwner_Drain(Render))
	AssertEqual("Navigation receipt could not be applied to its exact owner",
		_LNAF_OnlyReport("the impossible slot is named"))
	AssertEqual(1, _LLM_NavEventOwnerClaimedReceipt["seq"])
	AssertEqual(1, State.ReceiptQueue.Length, "a stuck receipt blocks the next one")
	AssertEqual(0, State.CompleteCalls.Length)
	_LLM_NavEventOwnerClaimedReceipt := 0
	State.CompleteMode := "refuse"
	_LNAF_ClearReports()
	Loop 2
		LLM_NavEventOwner_Drain(Render)
	AssertEqual("Navigation receipt completion was not acknowledged",
		_LNAF_OnlyReport("the refused completion is named"))
	AssertEqual(2, _LLM_NavEventOwnerClaimedReceipt["seq"])
	AssertEqual(2, State.CompleteCalls.Length, "the claimed receipt itself is retried")
	State.CompleteMode := "accept"
	LLM_NavEventOwner_Drain(Render)
	AssertEqual(0, _LLM_NavEventOwnerClaimedReceipt)
}

Test("LLM nav event owner: a receipt that cannot settle stays claimed",
	(*) => _LNAF_WithOwner(_LNRD_RetainedReceipt))

; An owner that is gone serves nothing, so its receipt would hold the key, the next
; receipts and the stop for good.
_LNRD_OrphanReceipt(State) {
	global _LLM_NavEventOwnerClaimedReceipt
	Entry := _LNRD_Retain(1), Selected := []
	Select := (Id) => (Selected.Push(Id), 1)
	for Action in [2, 3] {
		_LNRD_Queue(State, Action * 10, 7, 2, Action)
		_LNRD_Queue(State, Action * 10 + 1, 1, Action, 2)
		State.CompleteMode := "refuse"
		Asked := State.CompleteCalls.Length
		LLM_NavEventOwner_Drain((*) => 1, 0, Select)
		AssertEqual(Action * 10, _LLM_NavEventOwnerClaimedReceipt["seq"], "it stays claimed until the hook lets it go")
		AssertEqual(Asked + 1, State.CompleteCalls.Length)
		State.CompleteMode := "accept"
		_LNAF_ClearReports()
		AssertEqual(true, LLM_NavEventOwner_Drain((*) => 1, 0, Select))
		AssertEqual("Navigation receipt could not be applied to its exact owner",
			_LNAF_OnlyReport("the released receipt is named"))
		AssertEqual(0, _LLM_NavEventOwnerClaimedReceipt)
		AssertEqual(0, State.Pending.Get(7, 0), "the hook lets its key go")
		AssertEqual(0, State.ReceiptQueue.Length)
		AssertEqual(Action, Entry.Record.ActiveIdx, "the next receipt is served")
	}
	AssertEqual(0, Selected.Length, "no profile is chosen for it")
	_LNRD_Profile(1, ["a", "b"])
	Completed := State.CompleteCalls.Length
	for Bad in [_LNRD_ProfileReceipt("target_idx", 9), _LNRD_ProfileReceipt("owner_epoch", 2)]
		AssertEqual(false, _LLM_NavEventOwnerApplyProfileReceipt(Bad, Select))
	AssertEqual(Completed, State.CompleteCalls.Length, "a malformed receipt of a living owner is kept")
	Orphan := _LNRD_ProfileReceipt("owner_token", 9, "owner_epoch", 9)
	_LNAF_EachFence(["suspended", "quiesced"], (Name) => AssertEqual(false,
		_LLM_NavEventOwnerApplyProfileReceipt(Orphan, Select), Name . ": nothing is released in a pause"))
	AssertEqual(Completed, State.CompleteCalls.Length)
}

Test("LLM nav event owner: a receipt whose owner is gone is released",
	(*) => _LNAF_WithOwner(_LNRD_OrphanReceipt))





; =============================
; =============================
; ======= 4/ Repainting =======
; =============================
; =============================
_LNRD_Owed(Entries*) {
	global _LLM_NavEventOwnerPendingRepaints, _LLM_NavEventOwnerRepaintFailures
	_LLM_NavEventOwnerPendingRepaints := Map()
	_LLM_NavEventOwnerRepaintFailures := Map()
	for Entry in Entries {
		_LLM_NavEventOwnerPendingRepaints[Entry.Record.NavOwnerToken] := Entry
		_LLM_NavEventOwnerRepaintFailures[Entry.Record.NavOwnerToken] := 0
	}
}

_LNRD_RepaintBudgets() {
	Hidden := "Navigation receipt repaint retry budget was exhausted; hiding its exact tooltip owner"
	Unhidden := "Navigation repaint degradation was not acknowledged"
	for Row in [[0, 1, [Hidden]], [-1, 1, [Hidden]], ["1", 1, [Hidden]], [1.0, 1, [Hidden]],
		[Error("gdi"), 1, ["Navigation receipt repaint failed: gdi", Hidden]],
		[0, 0, [Hidden, Unhidden]],
		[0, Error("hide"), [Hidden, "Navigation repaint degradation failed: hide", Unhidden]]]
		_LNAF_WithOwner(_LNRD_RepaintBudget.Bind(Row))
}

_LNRD_RepaintBudget(Row, State) {
	global _LLM_NavEventOwnerPendingRepaints, _LLM_NavEventOwnerRepaintFailures
	global _LLM_NavEventOwnerReportTimes
	Entry := _LNRD_Retain(1)
	_LNRD_Owed(Entry)
	Painted := []
	Hidden := []
	Render := (Args*) => (Painted.Push(Args), _LNAF_Give(Row[1]))
	Hide := (Args*) => (Hidden.Push(Args), _LNAF_Give(Row[2]))
	Loop 2 {
		AssertEqual(true, LLM_NavEventOwner_Drain(Render, Hide))
		AssertEqual(A_Index, _LLM_NavEventOwnerRepaintFailures[1], "each failure is counted")
		AssertEqual(0, Hidden.Length)
	}
	AssertEqual(ObjPtr(Entry.Record), ObjPtr(Painted[1][1]))
	AssertEqual(ObjPtr(Entry.Surface), ObjPtr(Painted[1][2]))
	Loop 2
		LLM_NavEventOwner_Drain(Render, Hide)
	AssertEqual(3, Painted.Length, "three failures end the repaints")
	AssertEqual(1, Hidden.Length, "and hide the tooltip once")
	AssertEqual(ObjPtr(Entry.Record), ObjPtr(Hidden[1][1]))
	AssertEqual(0, _LLM_NavEventOwnerPendingRepaints.Count)
	AssertEqual(0, _LLM_NavEventOwnerRepaintFailures.Count)
	AssertEqual(Row[3].Length, _LLM_NavEventOwnerReportTimes.Count, "each fault is named once")
	for Detail in Row[3]
		_LNAF_AssertReported(Detail, "repaint budget")
}

Test("LLM nav event owner: a tooltip that cannot repaint is hidden after three tries",
	_LNRD_RepaintBudgets)

_LNRD_LastTryCase(State) {
	global _LLM_NavEventOwnerRepaintFailures
	_LNRD_Owed(_LNRD_Retain(1))
	_LLM_NavEventOwnerRepaintFailures[1] := 2
	LLM_NavEventOwner_Drain((Args*) => _LNAF_Give(Error("gdi")), (Args*) => 1)
	AssertEqual("Navigation receipt repaint retry budget was exhausted; "
		. "hiding its exact tooltip owner",
		_LNAF_OnlyReport("the hide replaces the report of the last failure"))
}

Test("LLM nav event owner: the last repaint failure is reported as the hide",
	(*) => _LNAF_WithOwner(_LNRD_LastTryCase))

_LNRD_StaleRepaints() {
	for Name in ["inactive", "released", "replaced"]
		for During in [false, true]
			for Result in [0, 1]
				_LNAF_WithOwner(_LNRD_StaleRepaint.Bind(Name, During, Result))
}

_LNRD_StaleRepaint(Name, During, Result, State) {
	global _LLM_NavEventOwnerRecords, _LLM_NavEventOwnerPendingRepaints
	global _LLM_NavEventOwnerRepaintFailures
	Entry := _LNRD_Retain(1)
	_LNRD_Owed(Entry)
	; The third failure would hide a live tooltip: a stale one must not be hidden.
	_LLM_NavEventOwnerRepaintFailures[1] := 2
	Supersede() {
		if Name == "inactive"
			Entry.Active := false
		else if Name == "released"
			_LLM_NavEventOwnerRecords.Delete(1)
		else
			_LNRD_Retain(1)
	}
	Painted := []
	Hidden := []
	if !During
		Supersede()
	LLM_NavEventOwner_Drain((Args*) => (Painted.Push(1), During ? Supersede() : 0, Result),
		(Args*) => Hidden.Push(1))
	AssertEqual(During ? 1 : 0, Painted.Length, Name . ": a stale owner is not painted")
	AssertEqual(0, Hidden.Length, Name . ": a stale owner is not hidden")
	AssertEqual(0, _LLM_NavEventOwnerPendingRepaints.Count, Name . ": its debt is dropped")
	AssertEqual(0, _LLM_NavEventOwnerRepaintFailures.Count, Name)
}

Test("LLM nav event owner: a stale repaint is dropped without a hide",
	_LNRD_StaleRepaints)

_LNRD_CrossedRepaint(State) {
	global _LLM_NavEventOwnerPendingRepaints, _LLM_NavEventOwnerRepaintFailures
	First := _LNRD_Retain(1)
	Second := _LNRD_Retain(2)
	Newer := {Record: First.Record, Surface: {}, Active: true, Retired: false,
		NativeDetached: false}
	_LNRD_Owed(First, Second)
	Painted := []
	Replace(Record, Surface) {
		global _LLM_NavEventOwnerPendingRepaints
		Painted.Push(Record.NavOwnerToken)
		if Record.NavOwnerToken == 1
			_LLM_NavEventOwnerPendingRepaints[1] := Newer
		return 1
	}
	LLM_NavEventOwner_Drain(Replace, (Args*) => 1)
	AssertEqual(2, Painted.Length)
	AssertEqual(ObjPtr(Newer), ObjPtr(_LLM_NavEventOwnerPendingRepaints[1]),
		"a newer repaint of the same token is still owed")
	AssertEqual(false, _LLM_NavEventOwnerPendingRepaints.Has(2))

	; A repaint owed by the second owner and dropped while the first one paints.
	_LNRD_Owed(First, Second)
	Painted := []
	LLM_NavEventOwner_Drain((Record, Surface) => (Painted.Push(1),
		_LLM_NavEventOwnerPendingRepaints.Has(2)
			? _LLM_NavEventOwnerPendingRepaints.Delete(2) : 0, 1), (Args*) => 1)
	AssertEqual(1, Painted.Length, "a repaint that is no longer owed is skipped")

	_LNRD_Owed(First, Second)
	Painted := []
	AssertEqual(true, LLM_NavEventOwner_Drain((Record, Surface) => (Painted.Push(1),
		_LNAF_Raise("quiesced"), 1), (Args*) => 1))
	AssertEqual(1, Painted.Length, "a pause stops the repaints that follow")
	AssertEqual(1, _LLM_NavEventOwnerPendingRepaints.Count)
	AssertTrue(_LLM_NavEventOwnerPendingRepaints.Has(2), "the other repaint stays owed")
}

Test("LLM nav event owner: a repaint settles only its own debt",
	(*) => _LNAF_WithOwner(_LNRD_CrossedRepaint))
