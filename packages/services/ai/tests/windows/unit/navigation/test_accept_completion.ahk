; tests/unit/ai/navigation/test_accept_completion.ahk

; ==============================================================================
; MODULE: Accepted Slot Injection and Completion
; DESCRIPTION:
; An accepted slot is typed after what it erases, runs its own handler, or is
; refused because the text it rewrites moved. Whatever happens, its offer and its
; claim are retired exactly once. These cases check that choice and that end.
; ==============================================================================

#Requires AutoHotkey v2.0

_LACO_Transaction(Changes := unset) {
	Transaction := {Text: "text", Deletes: 0, DeletedText: "", RewriteSpan: "", Slots: ["text"], ActiveIdx: 1,
		PresentedRecord: {Name: "record"}, PresentedLifecycle: {Name: "lifecycle"}}
	if IsSet(Changes)
		for Name, Value in Changes.OwnProps()
			Transaction.%Name% := Value
	return Transaction
}





; ======================================
; ======================================
; ======= 1/ What a slot carries =======
; ======================================
; ======================================

_LACO_SlotEdit() {
	Slot := {Text: "New", Deletes: 3, DeletedText: "old", RewriteSpan: "the old"}
	AssertEqual(0, _LLM_Bridge_AcceptedSlotEdit("New"), "no offer, no erasure")
	for Row in [["New", [Slot], 0], ["New", [Slot], 2], ["New", "New", 1], ["New", ["New"], 1], ["New", [{Text: "New"}], 1]]
		AssertEqual(0, _LLM_Bridge_AcceptedSlotEdit(Row*), "case " . A_Index)
	for Row in [[[Slot, "b"], 1], [["a", Slot], 2]] {
		Edit := _LLM_Bridge_AcceptedSlotEdit("New", Row*)
		AssertEqual(3, Edit.Count), AssertEqual(3, Edit["deletes"]), AssertEqual("old", Edit["deleted_text"]), AssertEqual("the old", Edit["span"])
	}
	AssertEqual(3, _LLM_Bridge_AcceptedSlotEdit("New", [Slot])["deletes"], "the first slot by default")
	Message := "Error: The accepted text is not the text of the slot that carries its erasure."
	for Other in [Slot, {Deletes: 1, DeletedText: "o", RewriteSpan: "o"}]
		AssertEqual(Message, _LBF_Raised(_LLM_Bridge_AcceptedSlotEdit.Bind("new", [Other], 1)), "an erasure belongs to one exact text")
}
Test("LLM accepted slot: only a rewrite slot erases, and only for its own text", _LACO_SlotEdit)

_LACO_RewriteApplies() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer
		for Row in [["the old", 3, "the old", 1], ["see the old", 3, "the old", 1], ["the older", 3, "the old", 0], ["the old", 3, "The old", 0],
			["old", 3, "the old", 0], ["the old", 1, "", 0], ["", 1, "", 0], ["d", 1, "d", 1], ["other", 0, "the old", 1], ["other", -1, "the old", 1]] {
			_LLM_Bridge_Buffer := Row[1]
			AssertEqual(Row[4], _LLM_Bridge_RewriteStillApplies({Deletes: Row[2], RewriteSpan: Row[3]}), "case " . A_Index)
		}
	}
}
Test("LLM accepted slot: a rewrite applies only while its sentence ends the text", _LACO_RewriteApplies)

_LACO_SlotHandlers() {
	_LBF_Run(_Body)
	_Body(State) {
		_LBF_Stub(State, "TextSelectBack", "LLM_Rewrite_CodepointLength")
		State.Answers["LLM_Rewrite_CodepointLength"] := 4, State.Answers["TextSelectBack"] := true
		Handler := () => 0
		Acting := {Text: "text", OnAccept: Handler, SelectAfterAccept: true}
		for Row in [["none", 1], [[Acting], 0], [[Acting], 2], [["text"], 1], [[{Text: "text"}], 1], [[{OnAccept: "text", SelectAfterAccept: false}], 1]] {
			Transaction := _LACO_Transaction({Slots: Row[1], ActiveIdx: Row[2]})
			AssertEqual("", _LLM_Bridge_AcceptedSlotHandler(Transaction), "no handler, case " . A_Index)
			AssertEqual(0, _LLM_Bridge_SelectAcceptedText(Transaction), "no selection, case " . A_Index)
		}
		AssertEqual("", _LBF_Order(State))
		for Row in [[[Acting, "b"], 1], [["a", Acting], 2]] {
			Transaction := _LACO_Transaction({Slots: Row[1], ActiveIdx: Row[2]})
			AssertTrue(_LLM_Bridge_AcceptedSlotHandler(Transaction) == Handler), AssertEqual(1, _LLM_Bridge_SelectAcceptedText(Transaction))
		}
		AssertEqual("text", _LBF_Args(State, "LLM_Rewrite_CodepointLength")[1]), AssertEqual(4, _LBF_Args(State, "TextSelectBack")[1], "in whole characters")
		State.Answers["TextSelectBack"] := false
		AssertEqual(0, _LLM_Bridge_SelectAcceptedText(_LACO_Transaction({Slots: [Acting]})), "a selection that failed is told")
		AssertEqual(1, _LBF_Count(State, "LoggerWarn"))
	}
}
Test("LLM accepted slot: its handler and its selection are its own", _LACO_SlotHandlers)





; ===============================
; ===============================
; ======= 2/ Injecting it =======
; ===============================
; ===============================

; Runs Body(State, Seed) with the sender and the completion replaced.
_LACO_Injecting(Body) {
	_LBF_Run(_Body)
	_Body(State) {
		_LBF_Stub(State, "TextSend", "_LLM_Bridge_OnInjectComplete")
		State.Answers["LLM_Engine_StopGeneration"] := 11
		Body.Call(State, _LLM_Bridge_CaptureAdmissionSeed(State.Focus))
	}
}

_LACO_TypesTheText() {
	_LACO_Injecting(_Body)
	_Body(State, Seed) {
		global _LLM_Engine, _LLM_Bridge_Buffer
		_LLM_Engine["request_id"] := 11, _LLM_Bridge_Buffer := "see the old"
		LLM_Bridge_OnAccept("text", Seed)
		AssertEqual("LLM_Engine_StopGeneration,TextSend", _LBF_Order(State), "every request ends before the text is typed")
		Args := _LBF_Args(State, "TextSend")
		AssertEqual("text", Args[1]), AssertEqual(0, Args[2]["erase_before"]), AssertTrue(Args[2]["admission"].Call(), "the new request is the only one admitted")
		_LLM_Engine["request_id"] := 10
		AssertFalse(Args[2]["admission"].Call())
		Args[3].Call(true, "note")
		Done := _LBF_Args(State, "_LLM_Bridge_OnInjectComplete")
		AssertEqual(1, Done[2]), AssertEqual("note", Done[3], "the sender's answer completes it")
		AssertEqual("text", Done[1].Text), AssertEqual(1, Done[1].ActiveIdx), AssertEqual(0, Done[1].Inline)
		AssertEqual(0, Done[1].PresentedRecord), AssertEqual(0, Done[1].PresentedLifecycle), AssertEqual("text", Done[1].Slots[1])
		State.Calls := [], Record := {}, Lifecycle := {}
		Slot := {Text: "New", Deletes: 3, DeletedText: "old", RewriteSpan: "the old"}
		LLM_Bridge_OnAccept("New", Seed, ["a", Slot], 2, Record, Lifecycle)
		Args := _LBF_Args(State, "TextSend")
		AssertEqual(3, Args[2]["erase_before"]), AssertEqual("old", Args[2]["deleted_text"], "a rewrite erases first")
		Args[3].Call(true), Transaction := _LBF_Args(State, "_LLM_Bridge_OnInjectComplete")[1]
		AssertTrue(Transaction.PresentedRecord == Record && Transaction.PresentedLifecycle == Lifecycle), AssertEqual(2, Transaction.ActiveIdx)
	}
}
Test("LLM accept injection: the sender types the slot for the request that ended the others", _LACO_TypesTheText)

_LACO_RefusesToType() {
	_LACO_Injecting(_Body)
	_Body(State, Seed) {
		global _LLM_Bridge_Buffer
		for Id in ["", -1] {
			State.Answers["LLM_Engine_StopGeneration"] := Id
			AssertEqual("Error: LLM acceptance requires initialized engine state.", _LBF_Raised(() => LLM_Bridge_OnAccept("text", Seed)))
		}
		AssertEqual(0, _LBF_Count(State, "TextSend"))
		State.Answers["LLM_Engine_StopGeneration"] := 0
		LLM_Bridge_OnAccept("text", Seed)
		AssertEqual(1, _LBF_Count(State, "TextSend"), "the first request of an engine is a request")
		State.Calls := [], _LLM_Bridge_Buffer := "the older"
		LLM_Bridge_OnAccept("New", Seed, [{Text: "New", Deletes: 3, DeletedText: "old", RewriteSpan: "the old"}])
		AssertEqual(0, _LBF_Count(State, "TextSend"), "a rewrite of a text that moved is not typed")
		Done := _LBF_Args(State, "_LLM_Bridge_OnInjectComplete")
		AssertEqual(0, Done[2]), AssertEqual("the rewritten sentence no longer ends the typed text", Done[3])
		State.Calls := [], Handler := () => 0
		LLM_Bridge_OnAccept("text", Seed, [{Text: "text", OnAccept: Handler}])
		AssertEqual("LLM_Engine_StopGeneration,_LLM_Bridge_OnInjectComplete,SetTimer", _LBF_Order(State), "an action retires its offer, then runs on its own thread")
		AssertEqual(1, _LBF_Args(State, "_LLM_Bridge_OnInjectComplete")[2])
		AssertTrue(_LBF_Args(State, "SetTimer")[1] == Handler), AssertEqual(-1, _LBF_Args(State, "SetTimer")[2])
	}
}
Test("LLM accept injection: a moved rewrite or an action types nothing", _LACO_RefusesToType)





; ==========================
; ==========================
; ======= 3/ Its end =======
; ==========================
; ==========================

_LACO_Completion() {
	_LBF_Run(_Body)
	_Body(State) {
		_LBF_Stub(State, "LLM_Tooltip_FinalizeAcceptance", "LLM_Bridge_DeferTooltipHide", "_LLM_Accept_DeferClaimRelease", "_LLM_Bridge_SelectAcceptedText")
		Transaction := _LACO_Transaction()
		Ends(Accepted) {
			Final := _LBF_Args(State, "LLM_Tooltip_FinalizeAcceptance"), Hide := _LBF_Args(State, "LLM_Bridge_DeferTooltipHide")
			AssertTrue(Final[1] == Transaction.PresentedLifecycle && Hide[2] == Transaction.PresentedRecord, "the very offer it came from")
			AssertEqual(Accepted, Final[2]), AssertEqual(Accepted, Hide[1])
		}
		_LLM_Bridge_OnInjectComplete(Transaction)
		AssertEqual("LLM_Tooltip_FinalizeAcceptance,LLM_Bridge_DeferTooltipHide,_LLM_Accept_DeferClaimRelease,_LLM_Bridge_SelectAcceptedText",
			_LBF_Order(State), "the offer is retired and the claim released before the selection")
		Ends(1), AssertTrue(_LBF_Args(State, "_LLM_Bridge_SelectAcceptedText")[1] == Transaction)
		State.Calls := [], _LLM_Bridge_OnInjectComplete(Transaction, true, "clipboard slow")
		AssertEqual("Prediction output completed with a non-retryable warning: clipboard slow", _LBF_Line(State, "LoggerWarn")), Ends(1)
		State.Calls := [], _LLM_Bridge_OnInjectComplete(Transaction, false, "focus moved")
		AssertEqual("LoggerWarn,LLM_Tooltip_FinalizeAcceptance,LLM_Bridge_DeferTooltipHide,_LLM_Accept_DeferClaimRelease", _LBF_Order(State), "a refused output selects nothing")
		AssertEqual("Prediction acceptance was not injected: focus moved", _LBF_Line(State, "LoggerWarn")), Ends(0)
		State.Calls := [], State.Answers["_LLM_Bridge_SelectAcceptedText"] := (*) => _LBF_Throw("selection down")
		AssertEqual("Error: selection down", _LBF_Raised(() => _LLM_Bridge_OnInjectComplete(Transaction)))
		AssertEqual(1, _LBF_Count(State, "_LLM_Accept_DeferClaimRelease"), "the claim is released once")
		State.Calls := [], State.Answers["LLM_Bridge_DeferTooltipHide"] := (*) => _LBF_Throw("tooltip down")
		for Ok in [true, false]
			AssertEqual("Error: tooltip down", _LBF_Raised(_LLM_Bridge_OnInjectComplete.Bind(Transaction, Ok)))
		AssertEqual(2, _LBF_Count(State, "_LLM_Accept_DeferClaimRelease"), "even when the offer could not be hidden")
	}
}
Test("LLM accept completion: the offer and the claim end once, whatever happened", _LACO_Completion)
