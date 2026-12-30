; tests/unit/platform/clipboard/test_clipboard_restore_faults.ahk

; ==============================================================================
; MODULE: Clipboard Restore Faults
; DESCRIPTION:
; What the restore of the user's copy does when Windows refuses or raises in the
; middle of it: a lease that cannot be closed keeps the debt and says nothing
; while it lasts, a lock that raises is named, a debt replaced meanwhile is left
; alone, and the bookkeeping runs uninterrupted.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Shared answers =======
; =================================
; =================================

; Runs Body while Windows' answers to some calls are replaced. Answers is a map of
; function name to Answer(Args, Nth), which returns { Value }, raises, or returns 0
; to let Windows answer.
; @returns {Object} { Value, Err, Names, Lines } Names are the calls made, in order.
_CRF_With(Answers, Body) {
	Outcome := { Value: "", Err: 0, Names: [], Lines: 0 }, Counts := Map(), Known := _CNL_Ledger()
	Outcome.Lines := _MWT_Logged(() => _MSC_Recorded(DllCall, Caught, Answer))
	return Outcome
	Caught() {
		try Outcome.Value := Body()
		catch Any as Raised
			Outcome.Err := Raised
	}
	Answer(Args) {
		Name := Known.NameOf(Args[1])
		if Name == ""
			return 0
		Name := StrSplit(Name, "\")[2]
		Outcome.Names.Push(Name), Counts[Name] := Counts.Get(Name, 0) + 1
		if !Answers.Has(Name)
			return 0
		Give := Answers[Name]
		return Give(Args, Counts[Name])
	}
}

; Makes a recorded call for real.
_CRF_Native(Args) {
	static Native := Func.Prototype.GetOwnPropDesc("Call").Call
	return Native(DllCall, Args*)
}

_CRF_Raise(*) {
	throw Error("injected")
}

_CRF_Asked(Names, Name) {
	Count := 0
	for Asked in Names
		Count += Asked == Name
	return Count
}

; Closes the lease a refused close left to this process.
_CRF_CloseForReal() {
	if DllCall("User32\GetOpenClipboardWindow", "Ptr") == A_ScriptHwnd
		DllCall("User32\CloseClipboard", "Int")
}





; ==============================================
; ==============================================
; ======= 2/ A lease that does not close =======
; ==============================================
; ==============================================

; Every way an attempt ends with its lease still to close: [what, expected
; sequence, forced, restore, sequence].
_CRF_Endings() {
	return [["an unreadable sequence", 501, false, (Saved) => true, _CRF_Raise],
		["an unfenced debt over a copy", 0, true, (Saved) => true, () => 777],
		["a newer copy", 501, false, (Saved) => true, () => 777],
		["nothing owed", 0, false, (Saved) => true, () => 501],
		["a restore that raises", 501, false, _CRF_Raise, () => 501],
		["a restore refused", 501, false, (Saved) => false, () => 501],
		["a restore made", 501, false, (Saved) => true, () => 501]]
}

_CRF_AnUnclosedLeaseKeepsTheDebt() {
	for Close in [(*) => { Value: 0 }, _CRF_Raise] {
		for Ending in _CRF_Endings()
			_CBT_Isolate(_Body.Bind(Ending, Close))
	}
	_Body(Ending, Close) {
		Outcome := _CRF_With(Map("CloseClipboard", Close),
			() => CB_RestoreOwnedAllEventually("original", Ending[2], 0, "crf_case", true, Ending[3], Ending[4], Ending[5]))
		_CRF_CloseForReal()
		AssertEqual(0, Outcome.Err, Ending[1] . " is answered")
		AssertTrue(Outcome.Value is Integer && Outcome.Value == 0, Ending[1] . ": not settled while the lease lasts")
		AssertTrue(CBClipboardOwner.restore_debt is Map, Ending[1] . ": the debt is kept")
		AssertEqual(0, _MWT_Count(Outcome.Lines, "from crf_case"), Ending[1] . ": nothing is logged inside the lease")
		AssertEqual(0, CBClipboardOwner.restore_debt["attempting"], Ending[1] . ": it can be tried again")
	}
}
Test("clipboard restore faults: a lease that does not close keeps the debt, silently (restore-faults)",
	_CRF_AnUnclosedLeaseKeepsTheDebt)

_CRF_ARaisingLockIsNamed() {
	_CBT_Isolate(_Body)
	_Body() {
		State := _CBT_DebtState(true, 501)
		Outcome := _CRF_With(Map("OpenClipboard", _CRF_Raise), () => _CBT_Debt(State))
		AssertTrue(Outcome.Value is Integer && Outcome.Value == 0, "nothing was restored")
		AssertEqual(1, _MWT_Count(Outcome.Lines, "[WARNING] [Clipboard]",
			"Restore debt from registry_case could not acquire its native lock: injected."))
		AssertEqual(0, State.Restores)
		AssertEqual(0, CBClipboardOwner.restore_debt["attempting"])
		AssertTrue(CB_RetryRestoreDebt(), "the next attempt pays the debt")
	}
}
Test("clipboard restore faults: a lock that raises is named and tried again (restore-faults)", _CRF_ARaisingLockIsNamed)

_CRF_ARefusedLockIsLoggedInterruptible() {
	for Open in [_CRF_Raise, (*) => { Value: 0 }]
		_CBT_Isolate(_Body.Bind(Open))
	_Body(Open) {
		Seen := [], State := _CBT_DebtState(true, 501)
		Previous := Critical("Off")
		try _MWT_Override(LoggerWarn, (*) => Seen.Push(A_IsCritical),
			() => _CRF_With(Map("OpenClipboard", Open), () => _CBT_Debt(State)))
		finally Critical(Previous)
		AssertEqual("0", _NIL_Join(Seen), "the log is written once, with the caller's own state back")
	}
}
Test("clipboard restore faults: a refused lock is logged out of the critical section (restore-faults)",
	_CRF_ARefusedLockIsLoggedInterruptible)

_CRF_AnUnansweredSequenceFreesTheClipboard() {
	_CBT_Isolate(_Body)
	_Body() {
		State := _CBT_DebtState(true, 0), Result := 1
		Delays := _CBB_Timers(CB_RetryRestoreDebt, () => Result := _CBT_Debt(State))
		AssertEqual(0, Result, "without a present sequence nobody knows whose copy it is")
		AssertEqual(0, State.Restores)
		_CBT_AssertReleased("the lease is given back")
		AssertEqual("-50", _NIL_Join(Delays), "and the debt is tried again once")
	}
}
Test("clipboard restore faults: an unanswered sequence gives the clipboard back (restore-faults)",
	_CRF_AnUnansweredSequenceFreesTheClipboard)





; ===================================
; ===================================
; ======= 3/ The bookkeeping ========
; ===================================
; ===================================

_CRF_AReplacedDebtIsLeftAlone() {
	_CBT_Isolate(_Body)
	_Body() {
		Other := Map("attempting", "untouched"), Result := 1
		Replace() {
			CBClipboardOwner.restore_debt := Other
			return 501
		}
		Delays := _CBB_Timers(CB_RetryRestoreDebt, () => Result := CB_RestoreOwnedAllEventually("original", 501, 0,
			"crf_case", true, false, (Saved) => true, Replace))
		AssertEqual(0, Result)
		AssertEqual("untouched", Other["attempting"], "the debt that took its place is not this attempt's")
		AssertEqual("", _NIL_Join(Delays), "nor is its retry")
		_CBT_AssertReleased("the lease is given back")
	}
}
Test("clipboard restore faults: a debt replaced meanwhile is left alone (restore-faults)", _CRF_AReplacedDebtIsLeftAlone)

_CRF_ASettledDebtArmsNothing() {
	for Present in [501, 777]
		_CBT_Isolate(_Body.Bind(Present))
	_Body(Present) {
		State := _CBT_DebtState(true, Present), Answer := 0
		AssertEqual("0", _NIL_Join(_CBB_Timers(CB_RetryRestoreDebt, () => Answer := _CBT_Debt(State))),
			"a debt paid, or lost to a newer copy, only stops its retry")
		AssertTrue(Answer, "and is settled")
		AssertFalse(CBClipboardOwner.restore_debt is Map)
	}
}
Test("clipboard restore faults: a paid debt arms no retry (restore-faults)", _CRF_ASettledDebtArmsNothing)

_CRF_TheAttemptIsMarkedUninterrupted() {
	_CBT_Isolate(_Body)
	_Body() {
		State := _CBT_DebtState(false, 501), Seen := []
		AssertFalse(_CBT_Debt(State), "setup: a debt is owed")
		_MWC_Recording(CBClipboardOwner.restore_debt, (Key, Value) => Key == "attempting" ? Seen.Push(Value, A_IsCritical) : 0)
		Previous := Critical("Off")
		try {
			Waits := { N: 0 }
			_MWT_Override(_CB_OutwaitForeignReader, (*) => Waits.N += 1, CB_RetryRestoreDebt)
			AssertEqual(1, Waits.N, "the readers of the last change are outwaited first")
			AssertEqual(0, A_IsCritical, "the caller's state is back")
		} finally Critical(Previous)
		AssertEqual(4, Seen.Length)
		AssertTrue(Seen[1] && Seen[2], "the attempt starts uninterrupted")
		AssertTrue(!Seen[3] && Seen[4], "and ends so")
	}
}
Test("clipboard restore faults: an attempt starts and ends uninterrupted (restore-faults)",
	_CRF_TheAttemptIsMarkedUninterrupted)

_CRF_TheLeaseIsReleasedUninterrupted() {
	_CBT_Isolate(_Body)
	_Body() {
		_CBT_TakeNativeLock(A_ScriptHwnd)
		Previous := Critical("Off"), Seen := []
		Lock := { Opened: true, Released: false, PreviousCritical: 0 }
		try Outcome := _CRF_With(Map("CloseClipboard", (*) => (Seen.Push(A_IsCritical), 0)),
			() => _CB_ReleaseRestoreLock(Lock))
		finally Critical(Previous)
		AssertTrue(Outcome.Value)
		AssertTrue(Seen.Length == 1 && Seen[1], "nothing runs between the check and the close")
		AssertEqual(0, Lock.Opened)
		AssertEqual(1, Lock.Released)
	}
}
Test("clipboard restore faults: the lease is closed uninterrupted (restore-faults)", _CRF_TheLeaseIsReleasedUninterrupted)

; A write gives an earlier debt one chance before it takes the clipboard.
_CRF_AWritePaysTheDebtFirst() {
	_CBT_WithClipboard(_Body)
	_Body() {
		State := _CBT_DebtState(false, 501)
		AssertFalse(_CBT_Debt(State), "setup: a debt is owed")
		State.Accept := true
		AssertTrue(CB_Write("after the debt"))
		AssertEqual(2, State.Restores, "the user's copy went back first")
		AssertEqual("after the debt", CB_Read())
	}
}
Test("clipboard restore faults: a write pays an earlier debt first (restore-faults)", _CRF_AWritePaysTheDebtFirst)

_CRF_EachSectionGivesTheCallersStateBack() {
	_CBT_Isolate(_Body)
	_Body() {
		CB_SetOwnershipObserverActive(true)
		Token := CB_TryBeginOwnedTransaction("crf_case")
		AssertFalse(CB_IsDriverPasteActive(), "a transaction hides no paste unless it asks to")
		Id := CB_ExpectOwnedChange()
		Previous := Critical("Off")
		try {
			for Section in [CB_IsDriverPasteActive, CB_IsPasteTransactionActive, () => CB_HasRestoreDebtForOwner(Token),
					CB_ConsumeOwnedChange, CB_ConsumeOwnedChange, () => CB_CancelExpectedChange(CB_ExpectOwnedChange()),
					() => CB_CancelExpectedChange(-7), CB_DiscardOwnedNotifications, CB_PrepareShutdown,
					() => CB_FormatContains("crf_absent_field", "x"), () => CB_EndOwnedTransaction(Token),
					() => CB_EndOwnedTransaction(Token), () => CB_SetOwnershipObserverActive(false)] {
				Section()
				AssertEqual(0, A_IsCritical, "section " . A_Index)
			}
		} finally Critical(Previous)
	}
}
Test("clipboard restore faults: each section gives the caller's state back (restore-faults)",
	_CRF_EachSectionGivesTheCallersStateBack)

_CRF_ATemporaryChangeIsKnownByDefault() {
	_CBT_Isolate(_Body)
	_Body() {
		CB_SetOwnershipObserverActive(true)
		CB_TryBeginOwnedTransaction("crf_case")
		CB_ExpectOwnedChange()
		AssertEqual("temporary", CB_ConsumeOwnedChange(), "the user's last copy keeps its origin unless told otherwise")
	}
}
Test("clipboard restore faults: a transaction's change is temporary by default (restore-faults)",
	_CRF_ATemporaryChangeIsKnownByDefault)
