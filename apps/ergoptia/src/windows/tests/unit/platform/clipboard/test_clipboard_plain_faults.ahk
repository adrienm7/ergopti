; tests/unit/platform/clipboard/test_clipboard_plain_faults.ahk

; ==============================================================================
; MODULE: Plain Paste Faults
; DESCRIPTION:
; What the plain paste does when a step of its own publication, authentication or
; recovery fails: the failure is raised with its reason, nothing is claimed that
; was not proven, a record retired meanwhile is not touched, and the user's copy
; is given back.
; ==============================================================================

#Requires AutoHotkey v2.0

; Publishes "payload" over the user's copy with Windows' answers replaced.
_CPF_Write(Capture, Answers) {
	Sequence := 0
	Outcome := _CRF_With(Answers, () => CB_WritePlainSnapshot(Capture, "payload", &Sequence))
	Outcome.Sequence := Sequence
	return Outcome
}

; Lets the retry pay what a failed paste still owes, then checks the user's copy.
_CPF_AssertGivenBack(Why) {
	_CBT_Eventually(() => !(CBClipboardOwner.restore_debt is Map) || CB_RetryRestoreDebt())
	AssertFalse(CBClipboardOwner.restore_debt is Map, Why . ": nothing stays owed")
	AssertEqual("original", CB_Read(), Why . ": the user's copy is there")
}





; ===============================
; ===============================
; ======= 1/ The capture ========
; ===============================
; ===============================

_CPF_AnUnnumberedClipboardIsNotCaptured() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Again := 7
		Outcome := _CRF_With(Map("GetClipboardSequenceNumber", (*) => { Value: 0 }),
			() => CB_SavePlainSnapshot(Token, &Again))
		AssertTrue(Outcome.Value is Integer && Outcome.Value == 0, "a clipboard without a number cannot be bound")
		AssertEqual(0, Again)
	}
}
Test("plain paste faults: a clipboard without a sequence is not captured (plain-faults)",
	_CPF_AnUnnumberedClipboardIsNotCaptured)

_CPF_OnlyThePasteOwnerTakesASnapshot() {
	_CBT_Isolate(_Body)
	_Body() {
		Other := CB_TryBeginOwnedTransaction("cpf_other"), Taken := { N: 0 }, Capture := 0, Answer := 1
		_MWT_Override(CB_SaveAll, (*) => Taken.N += 1, () => Answer := CB_SavePlainSnapshot(Other, &Capture))
		AssertFalse(Answer)
		AssertEqual(0, Taken.N, "a transaction that pastes nothing does not have the clipboard read")
	}
}
Test("plain paste faults: only the paste owner has the clipboard read (plain-faults)",
	_CPF_OnlyThePasteOwnerTakesASnapshot)

_CPF_WhatHappensDuringTheSnapshotVoidsIt() {
	for Event in [["a debt", (Token) => CBClipboardOwner.restore_debt := Map("kind", "plain_native", "phase", "ready",
				"owner_token", 0)],
			["a driver change", (Token) => CB_ExpectOwnedChange()],
			["a user copy", (Token) => _CBA_PublishText("user copy")],
			["a lost paste slot", (Token) => CBClipboardOwner.paste_transaction := 0],
			["a lost owner", (Token) => CBClipboardOwner.active.Delete(Token)]]
		_CBT_WithCapture(_Body.Bind(Event))
	_Body(Event, Token, Capture) {
		Again := 7, Answer := 1, Happen := Event[2]
		During(Self) {
			Saved := Func.Prototype.Call.Call(Self)
			Happen(Token)
			return Saved
		}
		_MWT_Override(CB_SaveAll, During, () => Answer := CB_SavePlainSnapshot(Token, &Again))
		AssertTrue(Answer is Integer && Answer == 0, Event[1] . " during the snapshot voids it")
		AssertEqual(0, Again, Event[1])
	}
}
Test("plain paste faults: what happens during the snapshot voids it (plain-faults)",
	_CPF_WhatHappensDuringTheSnapshotVoidsIt)

_CPF_AFreshRecordOwesNothing() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Slot := CBClipboardOwner.paste_transaction
		CBClipboardOwner.paste_transaction := 0
		AssertEqual(0, _CB_PlainRetain(Capture), "a paste that lost its slot retains nothing")
		CBClipboardOwner.paste_transaction := Slot
		Record := _CB_PlainRetain(Capture)
		for Field in ["expected_sequence", "force", "mutation_id", "mutation_sequence", "allocation", "allocation_locked",
				"allocation_unknown", "expected_handle", "bytes", "changed", "published", "lease_unknown",
				"auth_sequence", "failure", "retry_failure", "reader_refused", "attempting", "attempts"]
			AssertEqual(0, Record[Field], "nothing is done, held or proven yet: " . Field)
		AssertTrue(Record["restoration_right"], "the user's copy may be given back")
		AssertTrue(Record["release_owner"], "and its owner released with it")
	}
}
Test("plain paste faults: a fresh record has done and proven nothing (plain-faults)", _CPF_AFreshRecordOwesNothing)





; ===================================
; ===================================
; ======= 2/ The publication ========
; ===================================
; ===================================

_CPF_Refuse(*) {
	A_LastError := 5
	return { Value: 0 }
}

; Windows' own number, kept in Numbers.
_CPF_Kept(Numbers, Args) {
	Numbers.Push(_CRF_Native(Args))
	return { Value: Numbers[Numbers.Length] }
}

_CPF_AFailedPreparationIsRaised() {
	for Fault in [["GlobalAlloc", "MemoryError", "The native plain clipboard allocation failed."],
			["GlobalLock", "OSError", OSError(5).Message], ["GlobalUnlock", "OSError", OSError(5).Message]]
		_CBT_WithCapture(_Body.Bind(Fault))
	_Body(Fault, Token, Capture) {
		; Only the first unlock is the preparation's own.
		Outcome := _CPF_Write(Capture, Map(Fault[1], (Args, Nth) => Nth == 1 ? _CPF_Refuse() : 0))
		AssertEqual(Fault[2], Type(Outcome.Err), Fault[1] . " refused is raised")
		AssertEqual(Fault[3], Outcome.Err.Message)
		AssertEqual(0, Outcome.Sequence)
		AssertEqual(0, _CRF_Asked(Outcome.Names, "EmptyClipboard"), Fault[1] . ": the clipboard was not touched")
		_CPF_AssertGivenBack(Fault[1])
	}
}
Test("plain paste faults: a preparation that fails is raised and touches nothing (plain-faults)",
	_CPF_AFailedPreparationIsRaised)

_CPF_AnEarlierErrorIsNotThisUnlocks() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		; An unlock that answers 0 without an error of its own has succeeded.
		A_LastError := 5
		Outcome := _CPF_Write(Capture, Map("GlobalUnlock", (Args, *) => _Unlock(Args)))
		AssertEqual(0, Outcome.Err, "an error left by another call is not the unlock's")
		AssertTrue(Outcome.Value)
		CB_RestorePlainSnapshotEventually(Capture["saved"], Outcome.Sequence, Token, "cpf_case")
		_CPF_AssertGivenBack("after the paste")
	}
	; Windows leaves the last error as it was.
	_Unlock(Args) {
		Before := A_LastError
		_CRF_Native(Args)
		A_LastError := Before
		return { Value: 0 }
	}
	Record := Map("allocation", DllCall("Kernel32\GlobalAlloc", "UInt", 0x42, "UPtr", 8, "Ptr"),
		"allocation_unknown", false, "allocation_locked", true)
	DllCall("Kernel32\GlobalLock", "Ptr", Record["allocation"], "Ptr")
	A_LastError := 5
	Outcome := _CRF_With(Map("GlobalUnlock", (Args, *) => _Unlock(Args)), () => _CB_PlainFreeAllocation(Record))
	AssertEqual(0, Outcome.Err)
	AssertTrue(Outcome.Value, "nor is it when a failed paste frees its block")
}
Test("plain paste faults: an error left by an earlier call is not this one's (plain-faults)",
	_CPF_AnEarlierErrorIsNotThisUnlocks)

_CPF_ARefusedClearOwnsNoChange() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		CB_SetOwnershipObserverActive(true)
		Record := _CB_PlainRetain(Capture)
		Outcome := _CRF_With(Map("EmptyClipboard", (*) => { Value: 0 }), () => _CB_PlainNativeMutationCAS(Record, "payload"))
		AssertTrue(Outcome.Value == Record, "the attempt answers its record")
		AssertEqual(0, Record["changed"], "a clipboard that refused to be emptied did not change")
		AssertEqual(0, CBClipboardOwner.pending.Length, "so no change of it is the driver's")
		AssertEqual(16, Record["bytes"], "seven characters and their terminator")
		AssertTrue(_CB_PlainFreeAllocation(Record))
		AssertEqual("original", CB_Read())
	}
}
Test("plain paste faults: a clipboard that refuses to be emptied did not change (plain-faults)",
	_CPF_ARefusedClearOwnsNoChange)

_CPF_ARefusedTransferPublishesNothing() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Outcome := _CPF_Write(Capture, Map("SetClipboardData", (Args, Nth) => Nth == 1 ? { Value: 0 } : 0))
		AssertEqual(0, Outcome.Err)
		AssertFalse(Outcome.Value, "an emptied clipboard is no publication")
		AssertEqual(0, Outcome.Sequence)
		_CPF_AssertGivenBack("a refused transfer")
	}
	_CBT_WithCapture(_Alone)
	_Alone(Token, Capture) {
		Record := _CB_PlainRetain(Capture)
		Numbers := []
		Outcome := _CRF_With(Map("SetClipboardData", (*) => { Value: 0 },
			"GetClipboardSequenceNumber", (Args, *) => _CPF_Kept(Numbers, Args)),
			() => _CB_PlainNativeMutationCAS(Record, "payload"))
		AssertTrue(Outcome.Value == Record)
		AssertEqual(1, _CRF_Asked(Outcome.Names, "SetClipboardData"), "a text that is not there gets no private mark")
		AssertEqual(Numbers[Numbers.Length], Record["mutation_sequence"], "the emptied clipboard is known by its number")
		AssertEqual(0, Record["allocation_unknown"], "a refusal answered leaves no doubt")
		AssertTrue(_CB_PlainFreeAllocation(Record))
	}
}
Test("plain paste faults: a refused transfer publishes nothing (plain-faults)", _CPF_ARefusedTransferPublishesNothing)

_CPF_APublicationIsKnownByWhatWindowsAnswered() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Record := _CB_PlainRetain(Capture)
		Record["reader_refused"] := true
		Seen := [], Numbers := []
		Previous := Critical("Off")
		try Outcome := _CRF_With(Map("SetClipboardData", (Args, Nth) => (_CRF_Native(Args), { Value: Nth == 1 ? 4321 : 1 }),
			"EmptyClipboard", (*) => (Seen.Push(A_IsCritical), 0),
			"GetClipboardSequenceNumber", (Args, *) => _CPF_Kept(Numbers, Args)), () => _CB_PlainNativeMutationCAS(Record, "payload"))
		finally Critical(Previous)
		AssertTrue(Outcome.Value == Record)
		AssertEqual(0, Record["failure"])
		AssertEqual(4321, Record["expected_handle"], "the block is the one Windows answered with")
		AssertEqual(0, Record["allocation"], "it is no longer the driver's to free")
		AssertEqual(0, Record["allocation_unknown"])
		AssertEqual(0, Record["reader_refused"], "an earlier refusal is over")
		AssertEqual(Numbers[Numbers.Length], Record["mutation_sequence"], "it carries the number read inside the lease")
		AssertTrue(Seen[1], "the clipboard is emptied uninterrupted")
	}
}
Test("plain paste faults: a publication is known by the block and number Windows answered (plain-faults)",
	_CPF_APublicationIsKnownByWhatWindowsAnswered)

_CPF_ARetiredRecordOpensNothing() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Record := _CB_PlainRetain(Capture)
		CBClipboardOwner.restore_debt := 0
		for Step in [() => _CB_PlainNativeMutationCAS(Record, "payload"), () => _CB_PlainAuthenticate(Record)] {
			Outcome := _CRF_With(Map(), Step)
			AssertEqual(0, _CRF_Asked(Outcome.Names, "OpenClipboard"), "step " . A_Index . " of a retired paste")
			if A_Index == 1
				AssertTrue(Outcome.Value == Record, "the attempt answers its record")
		}
		AssertFalse(Outcome.Value)
		AssertTrue(_CB_PlainFreeAllocation(Record))
	}
	_CBT_WithCapture(_Raised)
	_Raised(Token, Capture) {
		Record := _CB_PlainRetain(Capture)
		Give := (Value, *) => { Value: Value }
		for Holder, Reason in Map(A_ScriptHwnd, "held by this window", 0, "free but refused") {
			Outcome := _CRF_With(Map("GetOpenClipboardWindow", Give.Bind(Holder), "OpenClipboard", Give.Bind(0)),
				() => _CB_PlainNativeMutationCAS(Record, "payload"))
			AssertTrue(Outcome.Value == Record, Reason . ": the attempt answers its record")
			AssertEqual(0, Record["changed"], Reason)
			AssertEqual(0, Record["failure"], Reason . ": a refusal is no failure")
		}
		Outcome := _CRF_With(Map("OpenClipboard", _CRF_Raise), () => _CB_PlainNativeMutationCAS(Record, "payload"))
		AssertTrue(Outcome.Value == Record, "a raised step answers its record too: " . _NIL_Join(Outcome.Names))
		AssertTrue(Record["failure"] is Error, "and is its failure")
		AssertEqual("injected", Record["failure"].Message)
		AssertTrue(_CB_PlainFreeAllocation(Record))
	}
}
Test("plain paste faults: a retired paste opens nothing, a refused one says it (plain-faults)",
	_CPF_ARetiredRecordOpensNothing)





; ======================================
; ======================================
; ======= 3/ The authentication ========
; ======================================
; ======================================

_CPF_AnUnacknowledgedCloseProvesNothing() {
	for Close in [(Args) => (_CRF_Native(Args), { Value: 0 }), (Args) => (_CRF_Native(Args), _CRF_Raise())]
		_CBT_WithCapture(_Body.Bind(Close, A_Index == 2))
	_Body(Close, Raised, Token, Capture) {
		Record := _CBT_PublishedRecord(Capture)
		Record["reader_refused"] := true
		Outcome := _CRF_With(Map("CloseClipboard", (Args, *) => Close(Args)), () => _CB_PlainAuthenticate(Record))
		AssertTrue(Outcome.Value is Integer && Outcome.Value == 0, "a lease nobody saw closed proves nothing")
		AssertEqual(1, Record["lease_unknown"])
		AssertEqual(Raised ? "injected" : 0, Raised ? Record["failure"].Message : Record["failure"], "a close that raised says why")
		AssertEqual(0, Record["reader_refused"], "no reader refused anything")
	}
	_CBT_WithCapture(_Whole)
	; The publication's own close is acknowledged, the authentication's is not.
	_Whole(Token, Capture) {
		Outcome := _CPF_Write(Capture, Map("CloseClipboard", (Args, Nth) => Nth == 2 ? (_CRF_Native(Args), { Value: 0 }) : 0))
		AssertFalse(Outcome.Value, "so the paste is not made")
		AssertEqual(0, Outcome.Sequence)
		_CPF_AssertGivenBack("an unseen close")
	}
}
Test("plain paste faults: a close Windows does not confirm proves nothing (plain-faults)",
	_CPF_AnUnacknowledgedCloseProvesNothing)

_CPF_AReadThatRaisesIsKept() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Record := _CBT_PublishedRecord(Capture)
		Outcome := _CRF_With(Map("GetClipboardOwner", _CRF_Raise), () => _CB_PlainAuthenticate(Record))
		AssertTrue(Outcome.Value is Integer && Outcome.Value == 0, "a reading that raised proves nothing")
		AssertTrue(Record["failure"] is Error, "and is the paste's failure")
		AssertEqual("injected", Record["failure"].Message)
		AssertEqual(0, Record["lease_unknown"], "its lease was closed all the same")
		_CBT_AssertReleased("the clipboard is free")
	}
}
Test("plain paste faults: a proof that raises says why and closes its lease (plain-faults)", _CPF_AReadThatRaisesIsKept)

_CPF_AnotherBlockIsNotAdopted() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Record := _CBT_PublishedRecord(Capture)
		Record["allocation_unknown"] := true, Record["published"] := false
		Record["allocation"] := 777, Record["expected_handle"] := 777
		AssertFalse(_CB_PlainAuthenticate(Record))
		AssertEqual(777, Record["allocation"], "a block not found on the clipboard is still in doubt")
		AssertEqual(1, Record["allocation_unknown"])
		AssertEqual(0, Record["published"])
		Record["allocation"] := 0, Record["allocation_unknown"] := false
	}
}
Test("plain paste faults: a block in doubt is adopted only when it is there (plain-faults)", _CPF_AnotherBlockIsNotAdopted)

_CPF_ARecordRetiredInTheLeaseIsNotRead() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Record := _CBT_PublishedRecord(Capture)
		Outcome := _CRF_With(Map("OpenClipboard", (Args, *) => _Retire(Args)), () => _CB_PlainAuthenticate(Record))
		AssertTrue(Outcome.Value is Integer && Outcome.Value == 0)
		AssertEqual(0, _CRF_Asked(Outcome.Names, "GetClipboardData"), "a retired paste reads nothing")
		_CBT_AssertReleased("and holds nothing")
	}
	_Retire(Args) {
		CBClipboardOwner.restore_debt := 0
		return { Value: _CRF_Native(Args) }
	}
}
Test("plain paste faults: a paste retired inside its lease reads nothing (plain-faults)",
	_CPF_ARecordRetiredInTheLeaseIsNotRead)

_CPF_AProofComesTooLateForARetiredPaste() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Late(Self, Record) {
			Proven := Func.Prototype.Call.Call(Self, Record)
			AssertTrue(Proven, "control: the publication is proven")
			CBClipboardOwner.restore_debt := 0
			return Proven
		}
		Sequence := 0, Answer := 1
		_MWT_Override(_CB_PlainAuthenticate, Late, () => Answer := CB_WritePlainSnapshot(Capture, "payload", &Sequence))
		AssertFalse(Answer, "a paste retired since its proof is not admitted")
		AssertEqual(0, Sequence)
	}
}
Test("plain paste faults: a proof does not revive a retired paste (plain-faults)",
	_CPF_AProofComesTooLateForARetiredPaste)

_CPF_EachLeaseHasItsOwnWait() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Starts := [], Sequence := 0, Slept := 40
		Slow(Self, Record, Text) {
			Func.Prototype.Call.Call(Self, Record, Text)
			Sleep(Slept)
		}
		Asked(Self, Record, Started) {
			Starts.Push(Started)
			return Func.Prototype.Call.Call(Self, Record, Started)
		}
		Paste() => CB_WritePlainSnapshot(Capture, "payload", &Sequence)
		Refuse(Self, Record) => false
		_MWT_Override(_CB_PlainNativeMutationCAS, Slow, () => _MWT_Override(_CB_PlainReaderRetryAllowed, Asked,
			() => _MWT_Override(_CB_PlainAuthenticate, Refuse, Paste)))
		AssertEqual(2, Starts.Length, "one question for each lease")
		AssertTrue(Starts[2] - Starts[1] >= Slept // 2, "the second wait starts when the second lease is asked")
	}
}
Test("plain paste faults: each lease has its own wait (plain-faults)", _CPF_EachLeaseHasItsOwnWait)

; The pauses of a paste whose reader leaves after two more tries, in the lease
; that writes ("write") or in the one that proves ("proof").
_CPF_PausesOfALease(Lease) {
	Outcome := { Pauses: [], Writes: 0, Proofs: 0 }
	_CBT_WithCapture(_Body)
	return Outcome
	_Body(Token, Capture) {
		Sequence := 0, Asked := 0
		Write(Self, Record, Text) {
			Outcome.Writes += 1
			if Lease == "proof"
				Func.Prototype.Call.Call(Self, Record, Text)
		}
		Refuse(Self, Record) {
			Outcome.Proofs += 1
			return false
		}
		; The proof is only asked once the write has had its own answer, a no.
		Again(*) => ++Asked > (Lease == "proof" ? 1 : 0) && Asked <= (Lease == "proof" ? 3 : 2)
		Paste() => CB_WritePlainSnapshot(Capture, "payload", &Sequence)
		Outcome.Pauses := _CBB_Pauses(() => _MWT_Override(_CB_PlainNativeMutationCAS, Write,
			() => _MWT_Override(_CB_PlainReaderRetryAllowed, Again,
				() => _MWT_Override(_CB_PlainAuthenticate, Refuse, Paste))))
	}
}

_CPF_EachTryIsPausedBefore() {
	Written := _CPF_PausesOfALease("write")
	AssertEqual(3, Written.Writes, "control: the write is tried twice more")
	AssertEqual("10,10", _NIL_Join(Written.Pauses), "one pause before each new write")
	Proven := _CPF_PausesOfALease("proof")
	AssertEqual(1, Proven.Writes, "control: the write is over at once")
	AssertTrue(Proven.Proofs >= 3, "control: the proof is tried twice more")
	AssertEqual("10,10", _NIL_Join(Proven.Pauses), "one pause before each new proof")
}
Test("plain paste faults: a reader is given 10 ms before each new try (plain-faults)", _CPF_EachTryIsPausedBefore)
