; tests/unit/ai/prediction/bridge/test_bridge_injection_commit.ahk

; ==============================================================================
; MODULE: LLM Bridge Injection Transaction
; DESCRIPTION:
; An accepted prediction is one transaction: what the sender types, what the
; journal records and what the driver remembers of it. These cases check the
; record itself, the options handed to the sender, the order in which each
; mirror is updated, and the recovery that leaves no mirror half written.
; ==============================================================================

#Requires AutoHotkey v2.0

_LBI_Seed() {
	return Map("hwnd", 101, "control", 102, "physical_generation", 11, "content_generation", 5, "context_generation", 13)
}

_LBI_Transaction(Changes := unset) {
	Transaction := {Text: "accepted", Deletes: 0, DeletedText: "", RewriteSpan: "", SourceHwnd: 101,
		SourceControl: 102, Inline: false, Slots: ["accepted", "other"], ActiveIdx: 1, PresentedRecord: 0,
		PresentedLifecycle: 0, Admission: () => true, MetricsRecorded: false}
	if IsSet(Changes)
		for Name, Value in Changes.OwnProps()
			Transaction.%Name% := Value
	return Transaction
}

; Runs Fn as the sender does, with the thread held.
_LBI_Held(Fn) {
	Previous := Critical("On")
	try return Fn.Call()
	finally Critical(Previous)
}

; Runs Body(State) with the mirrors outside the bridge replaced.
_LBI_Run(Body) {
	_LBF_Run(_Body)
	_Body(State) {
		_LBF_Stub(State, "_PrefixCommitInputContext", "_PrefixFinishInputContext", "_LSCResetFrom",
			"WPMWidget_Push", "WPMWidget_Retract")
		State.Commit := {Name: "prefix commit"}
		State.Answers["_PrefixCommitInputContext"] := (*) => State.Commit
		Body.Call(State)
	}
}





; =============================
; =============================
; ======= 1/ The record =======
; =============================
; =============================

_LBI_RecordDefaults() {
	_LBF_Run(_Body)
	_Body(State) {
		Transaction := _LLM_Bridge_NewInjectionTransaction("text", _LBI_Seed(), 10)
		AssertEqual("text", Transaction.Text), AssertEqual(0, Transaction.Deletes, "a prediction only appends")
		AssertEqual("", Transaction.DeletedText), AssertEqual("", Transaction.RewriteSpan)
		AssertEqual(101, Transaction.SourceHwnd), AssertEqual(102, Transaction.SourceControl)
		AssertEqual(0, Transaction.Inline), AssertEqual(1, Transaction.ActiveIdx)
		AssertEqual(1, Transaction.Slots.Length), AssertEqual("text", Transaction.Slots[1], "a lone text is its own slot")
		AssertEqual(0, Transaction.PresentedRecord), AssertEqual(0, Transaction.PresentedLifecycle)
		AssertEqual(0, Transaction.MetricsRecorded, "nothing is recorded yet")
		AssertTrue(Transaction.Admission.Call(), "the current text admits it")
		AssertEqual("text", _LLM_Bridge_NewInjectionTransaction("text", _LBI_Seed(), 10, , "not a list").Slots[1])
		Slots := ["a", "b"], Record := {}, Lifecycle := {}
		Transaction := _LLM_Bridge_NewInjectionTransaction("b", _LBI_Seed(), 11, "yes", Slots, 2, Record, Lifecycle,
			Map("deletes", 3, "deleted_text", "old", "span", "the old"))
		AssertEqual(1, Transaction.Inline), AssertEqual(2, Transaction.ActiveIdx)
		AssertEqual("b", Transaction.Slots[2]), AssertFalse(Transaction.Slots == Slots, "the offer is copied")
		AssertTrue(Transaction.PresentedRecord == Record && Transaction.PresentedLifecycle == Lifecycle, "the offer it retires")
		AssertEqual(3, Transaction.Deletes), AssertEqual("old", Transaction.DeletedText), AssertEqual("the old", Transaction.RewriteSpan)
		AssertFalse(Transaction.Admission.Call(), "another request does not admit it")
	}
}
Test("LLM bridge injection: a transaction owns its text, target, offer and erasure", _LBI_RecordDefaults)

_LBI_SenderOptions() {
	_LBI_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer
		_LBF_Stub(State, "KL_PrepareLlmOutputJournal", "KL_CommitPreparedLlmOutputJournal")
		State.Answers["KL_PrepareLlmOutputJournal"] := "token", State.Answers["KL_CommitPreparedLlmOutputJournal"] := true
		Transaction := _LBI_Transaction({Deletes: 2, DeletedText: "ld"})
		Options := _LLM_Bridge_InjectionOptions(Transaction)
		AssertEqual(9, Options.Count)
		AssertEqual("auto", Options["mode"]), AssertEqual(1, Options["atomic_input"])
		AssertEqual(2, Options["erase_before"]), AssertEqual("ld", Options["deleted_text"])
		AssertTrue(Options["admission"] == Transaction.Admission)
		AssertEqual("token", Options["atomic_prepare"].Call(), "the journal is prepared first")
		_LLM_Bridge_Buffer := "old"
		AssertTrue(_LBI_Held(() => Options["atomic_journal"].Call(Map("entries", ["row"]))))
		AssertTrue(Transaction.MetricsRecorded, "for this transaction")
		_LBI_Held(() => Options["atomic_commit"].Call())
		AssertEqual("oaccepted", _LLM_Bridge_Buffer, "then the mirrors follow the screen")
		_LBI_Held(() => Options["commit_failure"].Call("reason"))
		AssertEqual("", _LLM_Bridge_Buffer, "a failed commit resets them")
	}
}
Test("LLM bridge injection: the sender receives one hook for each step", _LBI_SenderOptions)





; =============================
; =============================
; ======= 2/ The commit =======
; =============================
; =============================

_LBI_CommitMirrorsTheScreen() {
	_LBI_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer, _LLM_Engine
		_LLM_Bridge_Buffer := "hello wrld", _LLM_Engine["inline_last_typed"] := "before"
		Finish := _LBI_Held(() => _LLM_Bridge_CommitInjectedText(
			_LBI_Transaction({Text: "world!!", DeletedText: "wrld", MetricsRecorded: true})))
		AssertEqual("hello world!!", _LLM_Bridge_Buffer, "the erased end goes, the text arrives")
		AssertEqual("before", _LLM_Engine["inline_last_typed"], "a shown prediction is not an inline one")
		Commit := _LBF_Args(State, "_PrefixCommitInputContext")
		AssertEqual(102, Commit[1], "the hotstring context follows into the same control")
		AssertEqual(0, Commit[2], "at no known word boundary")
		AssertEqual(4, _LBF_Args(State, "WPMWidget_Retract")[1], "the erased characters leave the speed")
		AssertEqual(7, _LBF_Count(State, "WPMWidget_Push"), "then each accepted character enters it")
		Sample := _LBF_Args(State, "WPMWidget_Push", 7)
		AssertEqual(0, Sample[1], "not as a hotstring"), AssertEqual(1, Sample[2], "but as AI text")
		Order := _LBF_Order(State, "WPMWidget_Retract", "WPMWidget_Push")
		AssertEqual(1, InStr(Order, "WPMWidget_Retract"), "the erasure is counted first")
		AssertEqual("rld!!", _LBI_Join(_LBF_Args(State, "_LSCResetFrom")[1]), "the last five characters are the last sent")
		AssertEqual(0, _LBF_Count(State, "_PrefixFinishInputContext"), "the display work waits for the sender")
		Finish.Call()
		AssertTrue(_LBF_Args(State, "_PrefixFinishInputContext")[1] == State.Commit, "and finishes that very commit")
	}
}
Test("LLM bridge injection: the commit mirrors the erasure, then the text", _LBI_CommitMirrorsTheScreen)

_LBI_Join(Parts) {
	Text := ""
	for Part in Parts
		Text .= Part
	return Text
}

_LBI_CommitLastCharacters() {
	for Row in [["", ""], ["a", "a"], ["abcd", "abcd"], ["abcde", "abcde"], ["abcdef", "bcdef"]]
		_LBI_Run(_Body.Bind(Row))
	_Body(Row, State) {
		_LBI_Held(() => _LLM_Bridge_CommitInjectedText(_LBI_Transaction({Text: Row[1]})))
		Tail := _LBF_Args(State, "_LSCResetFrom")[1]
		AssertEqual(StrLen(Row[2]), Tail.Length, "one entry for each remembered character")
		AssertEqual(Row[2], _LBI_Join(Tail), "in the order they were typed")
		AssertEqual(0, _LBF_Count(State, "WPMWidget_Push") + _LBF_Count(State, "WPMWidget_Retract"), "an output the journal refused is not counted")
	}
}
Test("LLM bridge injection: at most five characters are remembered as sent", _LBI_CommitLastCharacters)

_LBI_CommitRefusals() {
	_LBI_Run(_Body)
	_Body(State) {
		global _LLM_Engine, _LLM_Bridge_Buffer
		Commit(Transaction) => () => _LLM_Bridge_CommitInjectedText(Transaction)
		Previous := Critical("Off")
		try Message := _LBF_Raised(Commit(_LBI_Transaction()))
		finally Critical(Previous)
		AssertEqual("Error: LLM injected-text commit requires a Critical output transaction.", Message)
		AssertEqual("", _LLM_Bridge_Buffer, "a refused commit edits nothing")
		_LBI_Held(Commit(_LBI_Transaction({Inline: true})))
		AssertEqual("accepted", _LLM_Engine["inline_last_typed"], "an inline prediction is remembered as typed")
		_LLM_Engine := 0
		AssertEqual("Error: LLM engine state is unavailable during inline commit.",
			_LBF_Raised(() => _LBI_Held(Commit(_LBI_Transaction({Inline: true})))))
		_LBI_Held(Commit(_LBI_Transaction()))
		AssertEqual("acceptedacceptedaccepted", _LLM_Bridge_Buffer, "a shown prediction needs no engine")
	}
}
Test("LLM bridge injection: a commit outside the sender's transaction is refused", _LBI_CommitRefusals)





; ===============================
; ===============================
; ======= 3/ The recovery =======
; ===============================
; ===============================

_LBI_RecoveryResetsEveryMirror() {
	_LBI_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer, _LLM_Engine
		_LLM_Bridge_Buffer := "text", _LLM_Engine["inline_last_typed"] := "before"
		Previous := Critical("Off")
		try Message := _LBF_Raised(() => _LLM_Bridge_RecoverInjectedState(_LBI_Transaction()))
		finally Critical(Previous)
		AssertEqual("Error: LLM injected-text recovery requires a Critical output transaction.", Message)
		AssertEqual("text", _LLM_Bridge_Buffer)
		Finish := _LBI_Held(() => _LLM_Bridge_RecoverInjectedState(_LBI_Transaction()))
		AssertEqual("", _LLM_Bridge_Buffer, "the prediction context")
		AssertEqual("before", _LLM_Engine["inline_last_typed"], "an inline memory another output owns stays")
		Commit := _LBF_Args(State, "_PrefixCommitInputContext")
		AssertEqual(0, Commit[1], "the hotstring context, in no known control"), AssertEqual(0, Commit[2], "at no known boundary")
		AssertEqual(0, _LBF_Args(State, "_LSCResetFrom")[1].Length, "and the last sent characters")
		Finish.Call()
		AssertTrue(_LBF_Args(State, "_PrefixFinishInputContext")[1] == State.Commit)
		_LBI_Held(() => _LLM_Bridge_RecoverInjectedState(_LBI_Transaction({Inline: true}), "why"))
		AssertEqual("", _LLM_Engine["inline_last_typed"], "an inline output is forgotten")
	}
}
Test("LLM bridge injection: a failed commit resets every mirror", _LBI_RecoveryResetsEveryMirror)

_LBI_RecoveryReportsEveryFailure() {
	_LBI_Run(_Body)
	_Body(State) {
		global _LLM_Engine
		Finish := _LBI_Held(() => _LLM_Bridge_RecoverInjectedState(_LBI_Transaction()))
		State.Answers["_PrefixFinishInputContext"] := (*) => _LBF_Throw("finalizer down")
		AssertEqual("Error: prefix_finalizer=finalizer down", _LBF_Raised(Finish), "a lone failure is the whole message")
		_LBF_Stub(State, "_LLM_Bridge_ClearBuffer")
		State.Answers["_LLM_Bridge_ClearBuffer"] := (*) => _LBF_Throw("buffer down")
		State.Answers["_PrefixCommitInputContext"] := (*) => _LBF_Throw("context down")
		State.Answers["_LSCResetFrom"] := (*) => _LBF_Throw("ring down")
		State.Calls := [], _LLM_Engine := 0
		Finish := _LBI_Held(() => _LLM_Bridge_RecoverInjectedState(_LBI_Transaction({Inline: true})))
		AssertEqual("_LLM_Bridge_ClearBuffer,_PrefixCommitInputContext,_LSCResetFrom", _LBF_Order(State), "one failure stops no other reset")
		AssertEqual("Error: bridge=buffer down; inline=engine state unavailable; prefix=context down; lsc=ring down",
			_LBF_Raised(Finish), "each is named, in order")
		AssertEqual(0, _LBF_Count(State, "_PrefixFinishInputContext"), "a context never committed is not finished")
	}
}
Test("LLM bridge injection: the recovery reports each mirror it could not reset", _LBI_RecoveryReportsEveryFailure)





; ==============================
; ==============================
; ======= 4/ The journal =======
; ==============================
; ==============================

_LBI_JournalDescriptor() {
	_LBI_Run(_Body)
	_Body(State) {
		_LBF_Stub(State, "KL_PrepareLlmOutputJournal")
		Transaction := _LBI_Transaction({Text: "b", Slots: ["a", "b"], ActiveIdx: 2, Deletes: 3, DeletedText: "old"})
		_LLM_Bridge_PrepareOutputJournal(Transaction)
		Args := _LBF_Args(State, "KL_PrepareLlmOutputJournal")
		Descriptor := Args[1]
		AssertEqual(7, Descriptor.Count)
		AssertEqual(101, Descriptor["source_hwnd"]), AssertEqual("b", Descriptor["prediction"])
		AssertTrue(Descriptor["all_predictions"] == Transaction.Slots), AssertEqual(2, Descriptor["chosen_index"])
		AssertEqual(3, Descriptor["deletes"]), AssertEqual("old", Descriptor["deleted_text"])
		AssertTrue(Args[2] == Transaction.Admission, "the journal keeps the output's own admission")
		for Row in [[false, 0, false], [true, 0, true], [false, {Suggested: true}, false],
			[false, {Suggested: false}, true], [true, {Suggested: true}, true]] {
			_LLM_Bridge_PrepareOutputJournal(_LBI_Transaction({Inline: Row[1], PresentedLifecycle: Row[2]}))
			AssertEqual(Row[3], _LBF_Args(State, "KL_PrepareLlmOutputJournal", A_Index + 1)[1]["include_suggested"] ? true : false,
				"an offer is counted as suggested once, case " . A_Index)
		}
	}
}
Test("LLM bridge injection: the journal describes the exact output", _LBI_JournalDescriptor)

_LBI_JournalAnswer() {
	_LBI_Run(_Body)
	_Body(State) {
		_LBF_Stub(State, "KL_CommitPreparedLlmOutputJournal")
		for Row in [[true, Map("entries", ["row"]), true], [true, Map("entries", ["a", "b"]), true],
			[true, Map("entries", []), false], [true, Map(), false], [true, Map("entries", "row"), false],
			[true, 0, false], [false, Map("entries", ["row"]), false]] {
			State.Answers["KL_CommitPreparedLlmOutputJournal"] := Row[1]
			Transaction := _LBI_Transaction({MetricsRecorded: !Row[3]})
			AssertEqual(Row[1], _LLM_Bridge_CommitOutputJournal(Transaction, Row[2]), "the journal's answer is the sender's")
			AssertTrue(_LBF_Args(State, "KL_CommitPreparedLlmOutputJournal", A_Index)[1] == Row[2])
			AssertEqual(Row[3], Transaction.MetricsRecorded ? true : false, "recorded only with a committed row, case " . A_Index)
		}
	}
}
Test("LLM bridge injection: an output counts as recorded only with a committed row", _LBI_JournalAnswer)
