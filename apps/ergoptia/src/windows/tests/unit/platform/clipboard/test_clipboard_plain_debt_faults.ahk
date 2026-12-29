; tests/unit/platform/clipboard/test_clipboard_plain_debt_faults.ahk

; ==============================================================================
; MODULE: Plain Paste Debt Faults
; DESCRIPTION:
; What the recovery of a plain paste does at its edges: a record retired before
; or during it is left as it is, a lease nobody saw closed keeps everything, a
; refused restore is armed once, a failure is raised with the first reason, and
; only a ready paste is handed to its delayed restore.
; ==============================================================================

#Requires AutoHotkey v2.0

; A record that also tells which key is read.
class _CDF_Record extends _MWC_Record {
	OnRead := 0
	__Item[Key] {
		get {
			Value := super[Key]
			if IsObject(this.OnRead)
				this.OnRead.Call(Key)
			return Value
		}
		set => super[Key] := value
	}
}





; ====================================
; ====================================
; ======= 1/ A retired record ========
; ====================================
; ====================================

_CDF_ARetiredRecordIsSettled() {
	_CBT_WithCapture(_Before)
	_Before(Token, Capture) {
		Record := _CBT_PublishedRecord(Capture)
		CBClipboardOwner.restore_debt := 0
		AssertTrue(_CB_PlainRetryDebt(Record), "a paste already retired owes nothing")
		AssertEqual(0, Record["attempts"], "and is not attempted")
	}
	_CBT_WithCapture(_During)
	_During(Token, Capture) {
		Record := _CBT_PublishedRecord(Capture)
		Record["lease_unknown"] := true
		Retire(Self, Seen) {
			CBClipboardOwner.restore_debt := 0
			return false
		}
		Answer := 0
		_MWT_Override(_CB_PlainAuthenticate, Retire, () => Answer := _CB_PlainRetryDebt(Record))
		AssertTrue(Answer, "nor does one retired while it was being proven")
	}
	_CBT_WithCapture(_Last)
	_Last(Token, Capture) {
		Source := _CBT_PublishedRecord(Capture), Record := _CDF_Record()
		for Key, Value in Source
			Record[Key] := Value
		CBClipboardOwner.restore_debt := Record
		Record.OnRead := (Key) => Key == "auth_sequence" ? CBClipboardOwner.restore_debt := 0 : 0
		AssertTrue(_CB_PlainRetryDebt(Record), "nor one retired just before its restore")
		AssertEqual("plain_native", Record["kind"], "which is then not turned into a restore")
	}
}
Test("plain debt faults: a paste retired meanwhile owes nothing (plain-debt-faults)", _CDF_ARetiredRecordIsSettled)





; ==============================
; ==============================
; ======= 2/ The retry =========
; ==============================
; ==============================

_CDF_AnUnseenCloseKeepsEverything() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Record := _CB_PlainRetain(Capture)
		Record["phase"] := "recovering", Record["lease_unknown"] := true, Record["allocation"] := 777
		Answer := 1
		Delays := _CBB_Timers(CB_RetryRestoreDebt, () => _MWT_Override(_CB_PlainAuthenticate, (*) => false,
			() => Answer := _CB_PlainRetryDebt(Record)))
		AssertTrue(Answer is Integer && Answer == 0)
		AssertEqual(777, Record["allocation"], "a block is not freed while its lease is in doubt")
		AssertTrue(CBClipboardOwner.restore_debt == Record, "the paste is kept")
		AssertEqual(0, Record["attempting"])
		AssertEqual("-50", _NIL_Join(Delays), "and asked about again once")
		Record["allocation"] := 0
	}
}
Test("plain debt faults: a lease nobody saw closed keeps the paste whole (plain-debt-faults)",
	_CDF_AnUnseenCloseKeepsEverything)

_CDF_ARefusedRestoreIsArmedOnce() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		State := { Accept: false, Tries: 0 }, Seen := [], Answer := 1
		Record := _MWC_Recording(_CBT_PublishedRecord(Capture),
			(Key, Value) => Key == "expected_sequence" ? Seen.Push(A_IsCritical) : 0)
		Record["restore_fn"] := (Saved) => (State.Tries += 1, State.Accept)
		Previous := Critical("Off")
		try Delays := _CBB_Timers(CB_RetryRestoreDebt, () => Answer := _CBT_RetryDebt(Record))
		finally Critical(Previous)
		AssertTrue(Answer is Integer && Answer == 0, "the restore was refused")
		AssertEqual(1, State.Tries)
		AssertEqual("-50", _NIL_Join(Delays), "one retry is armed, not one for each layer")
		AssertTrue(Seen.Length == 1 && Seen[1], "the paste becomes a restore uninterrupted")
		AssertEqual("restore", Record["kind"])
		; From here on it is an ordinary restore: its sequence is already bound.
		CBClipboardOwner.restore_debt["attempts"] := 19
		Lines := _MWT_Logged(() => AssertFalse(CB_RestorePlainSnapshotEventually(Capture["saved"],
			Record["auth_sequence"] + 5, Token, "cdf_case")))
		AssertEqual(1, _MWT_Count(Lines, "Restore debt from plain_record_case is still blocked after attempt 20"),
			"a debt that lasts names the paste that made it")
		AssertEqual(2, State.Tries, "asking for it again tries again")
		State.Accept := true
		AssertTrue(CB_RestorePlainSnapshotEventually(Capture["saved"], Record["auth_sequence"] + 5, Token, "cdf_case"))
		AssertFalse(CBClipboardOwner.restore_debt is Map)
	}
}
Test("plain debt faults: a refused restore is armed once and can be asked again (plain-debt-faults)",
	_CDF_ARefusedRestoreIsArmedOnce)

_CDF_ASettledPasteArmsNothing() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Record := _CB_PlainRetain(Capture)
		Record["phase"] := "recovering"
		Answer := 0
		AssertEqual("0", _NIL_Join(_CBB_Timers(CB_RetryRestoreDebt, () => Answer := _CB_PlainRetryDebt(Record))),
			"a paste that changed nothing only stops its retry")
		AssertTrue(Answer)
	}
}
Test("plain debt faults: a paste that changed nothing arms no retry (plain-debt-faults)", _CDF_ASettledPasteArmsNothing)





; ================================
; ================================
; ======= 3/ The failures ========
; ================================
; ================================

_CDF_TheFirstReasonIsRaised() {
	for Earlier in [0, Error("the first reason")]
		_CBT_WithCapture(_Body.Bind(Earlier))
	_Body(Earlier, Token, Capture) {
		Record := _CB_PlainRetain(Capture)
		Handle := DllCall("Kernel32\GlobalAlloc", "UInt", 0x42, "UPtr", 8, "Ptr")
		Record["phase"] := "recovering", Record["allocation"] := Handle, Record["allocation_locked"] := true
		Record["failure"] := Earlier
		Outcome := _CRF_With(Map("GlobalUnlock", _CPF_Refuse), () => _CB_PlainRetryDebt(Record))
		AssertTrue(Outcome.Err is Error, "a recovery that fails is raised")
		AssertTrue(Record["failure"] == Outcome.Err, "and is the paste's failure")
		if Earlier
			AssertEqual("the first reason", Outcome.Err.Message, "the reason the user needs is the first one")
		else
			AssertEqual(5, Outcome.Err.Number)
		AssertEqual(Handle, Record["allocation"])
		Record["allocation_locked"] := false
		AssertTrue(_CB_PlainFreeAllocation(Record))
	}
}
Test("plain debt faults: a recovery raises the paste's first failure (plain-debt-faults)", _CDF_TheFirstReasonIsRaised)

_CDF_AFailedPasteKeepsItsReason() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Seen := { Record: 0 }, Sequence := 0
		Fail(*) {
			Seen.Record := CBClipboardOwner.restore_debt
			throw Error("the wait failed")
		}
		Err := _MWT_Override(_CB_PlainReaderRetryAllowed, Fail,
			() => _MWT_Thrown(() => CB_WritePlainSnapshot(Capture, "payload", &Sequence)))
		AssertEqual("the wait failed", Err.Message)
		AssertTrue(Seen.Record["failure"] == Err, "the record keeps why")
		_CPF_AssertGivenBack("a failed wait")
	}
}
Test("plain debt faults: a paste that fails keeps its reason (plain-debt-faults)", _CDF_AFailedPasteKeepsItsReason)

_CDF_OnlyAReadyPasteIsRestored() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Sequence := 0
		AssertTrue(CB_WritePlainSnapshot(Capture, "payload", &Sequence), "setup: the paste is ready")
		Record := CBClipboardOwner.restore_debt
		Record["phase"] := "recovering"
		AssertFalse(CB_RestorePlainSnapshotEventually(Capture["saved"], Sequence, Token, "cdf_case"),
			"a paste in recovery is not its callback's")
		AssertEqual("plain_native", Record["kind"])
		Record["phase"] := "ready"
		AssertTrue(CB_RestorePlainSnapshotEventually(Capture["saved"], Sequence, Token, "cdf_case"))
		AssertEqual("original", CB_Read())
		AssertEqual("restore", Record["kind"], "it became an ordinary restore")
	}
}
Test("plain debt faults: only a ready paste is handed to its restore (plain-debt-faults)", _CDF_OnlyAReadyPasteIsRestored)
