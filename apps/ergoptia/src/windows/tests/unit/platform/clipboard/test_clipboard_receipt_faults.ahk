; tests/unit/platform/clipboard/test_clipboard_receipt_faults.ahk

; ==============================================================================
; MODULE: Clipboard Receipt Faults
; DESCRIPTION:
; A publication or a clear answers the sequence it owns, and none as soon as one
; proof is missing: the lease, the owner, a single mutation and a confirmed close
; are each lost in turn, for a text and for a clear alike.
; ==============================================================================

#Requires AutoHotkey v2.0

; The two operations that answer a receipt: each returns [made, sequence].
_CPR_Operations() {
	Text() {
		Sequence := 77
		Made := CB_WriteTextWithReceipt("payload", &Sequence)
		return [Made, Sequence]
	}
	Clear() {
		Receipt := CB_ClearWithReceipt()
		; Only the sequence: a caller reads nothing else.
		return [Receipt is Map && Receipt.Count == 1, Receipt is Map ? Receipt["sequence"] : -1]
	}
	return Map("a text", Text, "a clear", Clear)
}

; Runs both operations with Prepare(Answers, State) having set what goes wrong
; once the sequence was read, and asserts neither owns a sequence.
_CPR_NeitherIsOwned(Why, Fault) {
	for Name, Operation in _CPR_Operations()
		_CBT_WithClipboard(_Body.Bind(Name, Operation))
	_Body(Name, Operation) {
		State := { Read: 0 }
		Sequence(Self) {
			State.Read += 1
			return Func.Prototype.Call.Call(Self)
		}
		Outcome := 0
		_MWT_Override(CB_GetSequenceNumber, Sequence, () => Outcome := _CRF_With(Fault(State), Operation))
		_CRF_CloseForReal()
		AssertEqual(0, Outcome.Err, Name . ": " . Why . " is answered")
		AssertTrue(Outcome.Value[1], Name . " was made all the same: " . Why)
		AssertTrue(Outcome.Value[2] is Integer && Outcome.Value[2] == 0, Name . " owns no sequence: " . Why)
	}
}

; Answers Value once the sequence was read, and lets Windows answer before.
_CPR_After(State, Value) {
	return (*) => State.Read ? { Value: Value } : 0
}

_CPR_EachMissingProofIsNoReceipt() {
	_CPR_NeitherIsOwned("a lease lost since", (State) => Map("GetOpenClipboardWindow", _Once.Bind(State)))
	_CPR_NeitherIsOwned("a lease lost before its close", (State) => Map("GetOpenClipboardWindow", _Later.Bind(State)))
	_CPR_NeitherIsOwned("another owner since", (State) => Map("GetClipboardOwner", _CPR_After(State, 0x99)))
	_CPR_NeitherIsOwned("another change of the driver", (State) => Map("GetClipboardOwner", _Change.Bind(State)))
	_CPR_NeitherIsOwned("a close Windows does not confirm",
		(State) => Map("CloseClipboard", (Args, *) => State.Read ? (_CRF_Native(Args), { Value: 0 }) : 0))
	_CPR_NeitherIsOwned("a close that raises", (State) => Map("CloseClipboard", (*) => State.Read ? _CRF_Raise() : 0))
	_CPR_NeitherIsOwned("no number", (State) => Map("GetClipboardSequenceNumber", (*) => { Value: 0 }))
	; Only the first look after the sequence finds another window.
	_Once(State, *) {
		if State.Read != 1
			return 0
		State.Read := 2
		return { Value: 0x99 }
	}
	; The first look finds the lease, the one before the close does not.
	_Later(State, *) {
		if State.Read
			State.Read += 1
		return State.Read == 3 ? { Value: 0x99 } : 0
	}
	_Change(State, *) {
		if State.Read == 1
			State.Read := 2, CB_ExpectOwnedChange()
		return 0
	}
}
Test("clipboard receipt faults: each missing proof leaves the change unowned (receipt-faults)",
	_CPR_EachMissingProofIsNoReceipt)

; A lease this process holds already, answered as refused or raised.
_CPR_ALeaseNotGrantedIsNotUsed() {
	for Raised in [false, true] {
		for Name, Operation in _CPR_Operations()
			_CBT_WithClipboard(_Body.Bind(Raised, Name, Operation))
	}
	_Body(Raised, Name, Operation) {
		Asked := { N: 0, Last: Name == "a text" ? 2 : 1 }
		Hold(Self, Hwnd, *) {
			Opened := Func.Prototype.Call.Call(Self, Hwnd)
			if ++Asked.N < Asked.Last
				return Opened
			if Raised
				throw Error("injected")
			return false
		}
		Answer := 0
		_MWT_Override(CB_OpenClipboardWithin, Hold, () => Answer := Operation())
		Held := DllCall("User32\GetOpenClipboardWindow", "Ptr")
		_CRF_CloseForReal()
		AssertTrue(Answer[1], Name . " was made")
		AssertEqual(0, Answer[2], Name . ": a lease not granted proves nothing")
		AssertEqual(A_ScriptHwnd, Held, Name . ": nor is it closed")
	}
}
Test("clipboard receipt faults: a lease that was not granted is neither used nor closed (receipt-faults)",
	_CPR_ALeaseNotGrantedIsNotUsed)

_CPR_NothingIsReadFromAnothersClipboard() {
	_CBT_WithClipboard(_Body)
	_Body() {
		Sequence := 0
		Outcome := _CRF_With(Map("GetClipboardOwner", (*) => { Value: 0x99 }),
			() => CB_WriteTextWithReceipt("payload", &Sequence))
		AssertTrue(Outcome.Value)
		AssertEqual(0, _CRF_Asked(Outcome.Names, "GetClipboardData"), "a clipboard another program owns is not read")
		Outcome := _CRF_With(Map("GetClipboardData", (*) => { Value: 0 }),
			() => CB_WriteTextWithReceipt("payload", &Sequence))
		AssertTrue(Outcome.Value, "the text is published though it cannot be read back")
		AssertEqual(0, Sequence)
		; The second lock is the one of the text read back.
		Outcome := _CRF_With(Map("GlobalLock", (Args, Nth) => Nth == 2 ? { Value: 0 } : 0),
			() => CB_WriteTextWithReceipt("payload", &Sequence))
		AssertTrue(Outcome.Value, "nor be locked")
		AssertEqual(0, Sequence)
		Answer := 0
		_MWC_AtNextChange(() => _CBA_PublishText("another"), () => Answer := CB_WriteTextWithReceipt("payload", &Sequence))
		AssertTrue(Answer, "it was published though another text took its place")
		AssertEqual(0, Sequence)
		Outcome := _CRF_With(Map(), () => CB_WriteTextWithReceipt("", &Sequence))
		AssertTrue(Outcome.Value)
		AssertEqual(0, _CRF_Asked(Outcome.Names, "OpenClipboard"), "an empty text has no receipt to look for")
	}
}
Test("clipboard receipt faults: only the driver's own text is read back (receipt-faults)",
	_CPR_NothingIsReadFromAnothersClipboard)

; Tells, for each time the driver's change counter is read, whether it could be interrupted.
_CPR_CounterReads(Body) {
	Value := CBClipboardOwner.mutation_id, States := []
	Read(Self) {
		States.Push(A_IsCritical)
		return Value
	}
	Write(Self, New) => Value := New
	CBClipboardOwner.DefineProp("mutation_id", { Get: Read, Set: Write })
	try Body()
	finally CBClipboardOwner.DefineProp("mutation_id", { Value: Value })
	return States
}

_CPR_TheProofIsTakenUninterrupted() {
	for Name, Operation in _CPR_Operations()
		_CBT_WithClipboard(_Body.Bind(Name, Operation))
	_Body(Name, Operation) {
		Previous := Critical("Off")
		try States := _CPR_CounterReads(Operation)
		finally Critical(Previous)
		AssertTrue(States.Length >= 3, "control: the change is counted before and after")
		for State in States
			AssertTrue(State != 0, Name . ": read " . A_Index . " of the change counter cannot be interrupted")
	}
}
Test("clipboard receipt faults: the proof is taken uninterrupted (receipt-faults)", _CPR_TheProofIsTakenUninterrupted)

_CPR_APictureReceipt() {
	_CBT_WithClipboard(_Body)
	_Body() {
		Path := _MWR_Bitmap(), Sequence := 0
		Write := () => CB_WriteBitmapFile(Path, &Sequence)
		try {
			Outcome := _CRF_With(Map("SetClipboardData", _CRF_Raise), Write)
			AssertFalse(Outcome.Value, "a transfer that raises is no publication")
			AssertEqual(CB_GetSequenceNumber(), Sequence, "but the emptied clipboard is the driver's change")
			; An error left by another call is not the count's.
			Outcome := _CRF_With(Map("SetClipboardData", (*) => { Value: 0 },
				"GetClipboardOwner", (Args, *) => ({ Value: _CRF_Native(Args) }, A_LastError := 5, 0),
				"CountClipboardFormats", (*) => { Value: 0 }), Write)
			AssertEqual(CB_GetSequenceNumber(), Sequence, "an emptied clipboard with an older error is still owned")
			Outcome := _CRF_With(Map("CloseClipboard", (*) => { Value: 0 }), Write)
			_CRF_CloseForReal()
			AssertTrue(Sequence is Integer && Sequence == 0, "a publication whose close failed owns no sequence")
			; The close that ends the publication is confirmed, the one after its proof is not.
			Outcome := _CRF_With(Map("CloseClipboard", (Args, Nth) => Nth == 2 ? { Value: 0 } : 0), Write)
			AssertTrue(Outcome.Value, "the picture is published")
			AssertTrue(Sequence is Integer && Sequence == 0, "but its proof was not closed")
			_CBT_AssertReleased("and nothing is held")
			Outcome := _CRF_With(Map(), () => CB_WriteBitmapFile(Path, , 5))
			AssertEqual(0, Outcome.Names.Length, "a refused admission loads, publishes and deletes nothing")
		} finally FileDelete(Path)
	}
}
Test("clipboard receipt faults: a picture owns the change it made, not one unconfirmed (receipt-faults)",
	_CPR_APictureReceipt)
