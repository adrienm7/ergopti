; tests/unit/platform/input/test_clipboard_native_failures.ahk

; ==============================================================================
; MODULE: Clipboard When Windows Refuses A Step
; DESCRIPTION:
; What becomes of the user's copy when one native call of the adapter fails: it
; is still on the clipboard, or still owed and tried again, and nothing claims a
; content the driver does not own.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; Runs Body while the native function Name is answered by Answer(Nth, Real), where
; Real makes the genuine call.
_CNF_Native(Name, Answer, Body) => _CNF_Natives(Map(Name, Answer), Body)

; The same for several functions at once: a replacement inside another one would
; make its genuine calls behind the back of the first.
_CNF_Natives(Answers, Body) {
	Addresses := Map(), Counts := Map()
	for Name in Answers
		for Library in ["User32", "Kernel32", "Ole32"]
			if Address := DllCall("GetProcAddress", "Ptr", DllCall("GetModuleHandle", "Str", Library, "Ptr"), "AStr", Name, "Ptr")
				Addresses[Address] := Name
	; A constant name reaches DllCall as its address.
	Route(This, Native, Args*) {
		Real := () => (Func.Prototype.Call)(DllCall, Native, Args*)
		Name := Native is String ? RegExReplace(Native, "^.*\\") : Addresses.Get(Native, "")
		if !Answers.Has(Name)
			return Real.Call()
		return Answers[Name].Call(Counts[Name] := Counts.Get(Name, 0) + 1, Real)
	}
	return _MWT_Override(DllCall, Route, Body)
}
_CNF_Raise(*) {
	throw Error("the native call broke")
}
; Answers Value at each call of the numbers in Nths, the genuine answer at the others.
_CNF_At(Nths, Value) {
	return (Nth, Real) => InStr("," . Nths . ",", "," . Nth . ",") ? Value : Real.Call()
}
; How many changes of its own the driver still awaits after Body, with its watch on.
_CNF_Awaited(Body) {
	Watched := CBClipboardOwner.observer_active, Before := CBClipboardOwner.pending
	CBClipboardOwner.observer_active := true, CBClipboardOwner.pending := []
	try {
		Body.Call()
		return CBClipboardOwner.pending.Length
	} finally CBClipboardOwner.observer_active := Watched, CBClipboardOwner.pending := Before
}
; Closes a lease whose close was refused by the test.
_CNF_CloseLeft() {
	if DllCall("User32\GetOpenClipboardWindow", "Ptr") == A_ScriptHwnd
		DllCall("User32\CloseClipboard", "Int")
}





; =====================================
; =====================================
; ======= 2/ A copy to put back =======
; =====================================
; =====================================

; Whatever an attempt found, a lease it could not give back leaves the copy owed.
_CNF_LeaseNotReleased() {
	for Row in [["the lease refused", 1, true, "OpenClipboard", (Nth, Real) => 0], ["the lease broken", 1, true, "OpenClipboard", _CNF_Raise],
		["the owner unreadable", 1, true, "", _CNF_Raise], ["a newer copy", 501, true, "", (*) => 777], ["a copy nobody dated", 0, true, "", (*) => 777],
		["nothing published", 0, false, "", (*) => 0], ["the copy put back", 501, false, "", (*) => 501], ["the restore broken", 501, false, "", (*) => 501]]
		_CBT_Isolate(Attempt.Bind(Row*))
	Attempt(Why, Expected, Force, Native, Answer) {
		Restore := Why == "the restore broken" ? _CNF_Raise : (*) => true
		Sequence := Native == "" ? (*) => Answer.Call(1, 0) : (*) => 501
		Released := 0
		Refuse(This, Lock) => ++Released == 1 ? false : (Func.Prototype.Call)(_CB_ReleaseRestoreLock, Lock)
		Work() => _MWT_Override(_CB_ReleaseRestoreLock, Refuse,
			() => CB_RestoreOwnedAllEventually("original", Expected, 0, "native_case", true, Force, Restore, Sequence))
		AssertFalse(Native == "" ? Work() : _CNF_Native(Native, Answer, Work), Why)
		Debt := CBClipboardOwner.restore_debt
		AssertTrue(Debt is Map, Why . ": the copy is still owed")
		AssertEqual("original 0", Debt["saved"] . " " . Debt["attempting"], Why . ": and the next attempt may run")
		AssertTrue(Released >= 2, Why . ": the lease is given back at the end")
		_CBT_AssertReleased(Why)
	}
}
Test("clipboard native failures: a lease that is not given back keeps the copy owed (clipboard-native)", _CNF_LeaseNotReleased)

_CNF_LeaseBrokenIsSaid() {
	_CBT_Isolate(_Body)
	_Body() {
		Lines := CoreCapturedLog(() => _CNF_Native("OpenClipboard", _CNF_Raise,
			() => AssertFalse(CB_RestoreOwnedAllEventually("original", 501, 0, "native_case", true, false, (*) => true, (*) => 501))))
		AssertEqual(1, CoreCapturedLogCount(Lines, "[WARNING] [Clipboard]", "Restore debt from native_case could not acquire its native lock: the native call broke"))
		AssertTrue(CB_RetryRestoreDebt(), "the next attempt puts the copy back")
	}
}
Test("clipboard native failures: a lease that breaks is said and tried again (clipboard-native)", _CNF_LeaseBrokenIsSaid)

_CNF_CloseRefused() {
	_CBT_Isolate(_Body)
	_Body() {
		for Answer in [(*) => 0, _CNF_Raise] {
			AssertTrue(CB_OpenClipboardWithin(A_ScriptHwnd))
			Lock := { Opened: true, Released: false, PreviousCritical: Critical("On") }
			try {
				AssertFalse(_CNF_Native("CloseClipboard", Answer, () => _CB_ReleaseRestoreLock(Lock)))
				AssertFalse(Lock.Released, "a lease Windows did not close is not said closed")
				AssertTrue(_CB_ReleaseRestoreLock(Lock), "the next attempt closes it")
				_CBT_AssertReleased("the lease is closed")
			} finally _CNF_CloseLeft()
		}
	}
}
Test("clipboard native failures: a close that fails is not taken for one (clipboard-native)", _CNF_CloseRefused)





; ==================================
; ==================================
; ======= 3/ The plain paste =======
; ==================================
; ==================================

; One native step fails while the text to paste is published: the paste is refused
; and the user's own copy is back at once.
_CNF_PlainSteps() {
	Fail6() {
		(Func.Prototype.Call)(DllCall, "Kernel32\SetLastError", "UInt", 6)
		return 0
	}
	for Row in [["no memory", "GlobalAlloc", _CNF_At("1", 0), true], ["no access to it", "GlobalLock", _CNF_At("1", 0), true],
		["its unlock", "GlobalUnlock", (Nth, Real) => Nth == 1 ? Fail6() : Real.Call(), true], ["the clipboard not emptied", "EmptyClipboard", _CNF_At("1", 0), false],
		["the owner unreadable", "GetClipboardOwner", (Nth, Real) => Nth == 1 ? _CNF_Raise() : Real.Call(), true],
		["a close that breaks", "CloseClipboard", (Nth, Real) => Nth == 1 ? (Real.Call(), _CNF_Raise()) : Real.Call(), true]]
		_CBT_WithCapture(Paste.Bind(Row*))
	Paste(Why, Name, Answer, Raises, Token, Capture) {
		Sequence := 7, Answered := "", Thrown := 0
		Awaited := _CNF_Awaited(() => Thrown := _MWT_Thrown(() => _CNF_Native(Name, Answer,
			() => Answered := CB_WritePlainSnapshot(Capture, "payload", &Sequence))))
		try {
			AssertEqual(Raises, Thrown is Error, Why . " is " . (Raises ? "raised" : "a refusal"))
			if !Raises {
				AssertFalse(Answered, Why)
				AssertEqual(0, Awaited, Why . ": no change is awaited, a copy made next is the user's")
			}
			if Why == "no memory"
				AssertTrue(Thrown is MemoryError, "a lack of memory is told as one")
			AssertEqual(0, Sequence, Why . ": nothing may be pasted")
			CB_RetryRestoreDebt()
			AssertEqual("original", CB_Read(), Why . ": the copy of the user is there")
			AssertFalse(CBClipboardOwner.restore_debt is Map, Why . ": and nothing is owed")
		} finally _CNF_CloseLeft()
	}
}
Test("clipboard native failures: a paste that cannot be prepared keeps the user's copy (clipboard-native)", _CNF_PlainSteps)

; The transaction ends while Windows is asked: its record writes and claims nothing more.
_CNF_PlainSuperseded() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Record := _CB_PlainRetain(Capture)
		Leave(Nth, Real) {
			Answer := Real.Call()
			CBClipboardOwner.restore_debt := 0
			return Answer
		}
		_CNF_Native("OpenClipboard", Leave, () => _CB_PlainNativeMutationCAS(Record, "payload"))
		AssertEqual("original 0", CB_Read() . " " . Record["changed"], "an ended transaction publishes nothing")
		CBClipboardOwner.restore_debt := Record
		Asked := []
		_CB_PlainFreeAllocation(Record)
		_CNF_Natives(Map("GlobalUnlock", Leave, "OpenClipboard", (Nth, Real) => (Asked.Push(1), Real.Call())),
			() => _CB_PlainNativeMutationCAS(Record, "payload"))
		AssertEqual("original 0", CB_Read() . " " . Asked.Length, "ended while its text is prepared, it does not even open the clipboard")
		CBClipboardOwner.restore_debt := Record
		AssertFalse(_CNF_Native("OpenClipboard", Leave, () => _CB_PlainAuthenticate(Record)))
		AssertFalse(_CB_PlainAuthenticate(Record), "nor claims what is there")
		AssertTrue(_CB_PlainRetryDebt(Record), "and it has nothing left to try")
		_CBT_AssertReleased("no lease is kept")
		AssertTrue(_CB_PlainFreeAllocation(Record))
		; It ends while a retry looks at the clipboard, then while it gives its memory back.
		for Step in [_CB_PlainAuthenticate, _CB_PlainFreeAllocation] {
			Record["phase"] := "recovering", Record["attempting"] := false, Record["changed"] := true, Record["auth_sequence"] := 5
			CBClipboardOwner.restore_debt := Record
			AssertTrue(_MWT_Override(Step, (*) => (CBClipboardOwner.restore_debt := 0, true), () => _CB_PlainRetryDebt(Record)))
			AssertEqual("plain_native", Record["kind"])
		}
	}
}
Test("clipboard native failures: an ended paste neither writes nor claims (clipboard-native)", _CNF_PlainSuperseded)

; A lease nobody confirmed closed, or a retry that breaks, keeps the copy owed.
_CNF_PlainUnsure() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Record := _CB_PlainRetain(Capture)
		_CB_PlainNativeMutationCAS(Record, "payload")
		Record["phase"] := "recovering"
		try AssertFalse(_CNF_Native("CloseClipboard", (*) => 0, () => _CB_PlainRetryDebt(Record)))
		finally _CNF_CloseLeft()
		AssertTrue(CBClipboardOwner.restore_debt == Record, "the copy is still owed")
		AssertEqual(0, Record["attempting"])
		Thrown := _MWT_Thrown(() => _MWT_Override(_CB_PlainFreeAllocation, _CNF_Raise, () => _CB_PlainRetryDebt(Record)))
		AssertTrue(Thrown is Error && Thrown == Record["failure"], "what broke is told")
		AssertTrue(CBClipboardOwner.restore_debt == Record && !Record["attempting"], "and the next attempt may run")
		AssertTrue(_CB_PlainRetryDebt(Record))
		AssertEqual("original", CB_Read())
	}
}
Test("clipboard native failures: an unsure paste keeps the user's copy owed (clipboard-native)", _CNF_PlainUnsure)

_CNF_NoCapture() {
	_CBT_Isolate(_Body)
	_Body() {
		Token := CB_TryBeginPasteTransaction("native_case"), Capture := 7
		AssertFalse(_CNF_Native("GetClipboardSequenceNumber", (*) => 0, () => CB_SavePlainSnapshot(Token, &Capture)))
		AssertEqual(0, Capture, "a copy that cannot be dated is not taken over")
	}
}
Test("clipboard native failures: an undated clipboard is not captured (clipboard-native)", _CNF_NoCapture)





; ========================================
; ========================================
; ======= 4/ Texts read or written =======
; ========================================
; ========================================

_CNF_TextNotWritten() {
	_CBT_WithClipboard(_Body)
	_Body() {
		AssertTrue(CB_Write("mine"))
		for Name in ["GlobalAlloc", "GlobalLock", "EmptyClipboard"] {
			Sequence := 7
			AssertFalse(_CNF_Native(Name, _CNF_At("1", 0), () => CB_WriteTextWithReceipt("payload", &Sequence)), Name)
			AssertEqual("mine 0", CB_Read() . " " . Sequence, Name . ": the clipboard keeps what it held")
			_CBT_AssertReleased(Name)
		}
		AssertFalse(_CNF_Native("SetClipboardData", _CNF_At("1", 0), () => CB_WriteTextWithReceipt("payload")), "a text Windows refuses")
		_CBT_AssertReleased("a text Windows refuses")
		; A marker Windows refuses: the text would stay in the clipboard history.
		Freed := []
		Refuse(Nth, Real) {
			if Nth != 2
				return Real.Call()
			(Func.Prototype.Call)(DllCall, "Kernel32\SetLastError", "UInt", 6)
			return 0
		}
		Free(Nth, Real) => (Freed.Push(Nth), Real.Call())
		Lines := CoreCapturedLog(() => AssertFalse(
			_CNF_Natives(Map("GlobalFree", Free, "SetClipboardData", Refuse), () => CB_WriteTextWithReceipt("payload"))))
		AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [Clipboard]", "The transient text publication failed: (6)"), "with the reason of Windows")
		AssertEqual(1, Freed.Length, "the memory of the refused marker is given back")
	}
}
Test("clipboard native failures: a text that cannot be published leaves the clipboard (clipboard-native)", _CNF_TextNotWritten)

_CNF_NoReceipt() {
	_CBT_WithClipboard(_Body)
	_Body() {
		for Row in [["GetClipboardOwner", _CNF_At("1", 0)], ["GlobalLock", _CNF_At("2", 0)], ["CloseClipboard", _CNF_At("2", 0)],
			["CloseClipboard", (Nth, Real) => Nth == 2 ? _CNF_Raise() : Real.Call()]] {
			Sequence := 7
			try AssertTrue(_CNF_Native(Row[1], Row[2], () => CB_WriteTextWithReceipt("payload", &Sequence)), "the text is written")
			finally _CNF_CloseLeft()
			AssertEqual("payload 0", CB_Read() . " " . Sequence, Row[1] . ": but not proved ours")
		}
		for Answer in [(*) => 0, _CNF_Raise] {
			AssertTrue(CB_Write("to clear"))
			Receipt := 0
			try Receipt := _CNF_Native("CloseClipboard", Answer, CB_ClearWithReceipt)
			finally _CNF_CloseLeft()
			AssertEqual(0, Receipt["sequence"], "a clear whose lease is not closed is not proved ours")
			AssertEqual("", CB_Read())
		}
	}
}
Test("clipboard native failures: a text or a clear without proof has no receipt (clipboard-native)", _CNF_NoReceipt)

_CNF_Unreadable() {
	_CBT_WithClipboard(_Body)
	_Body() {
		AssertTrue(CB_Write("mine"))
		_CBT_WhileOtherWindowHolds((*) => AssertEqual("", CB_Read(), "a text another program holds cannot be read"))
		AssertEqual("mine", CB_Read(), "and is there again once it lets go")
		Reason := ""
		AssertEqual("", _CNF_Native("RegisterClipboardFormatW", (*) => 0, () => CB_ReadForDisplay(&Reason)))
		AssertEqual("unreadable", Reason, "a text that may be a secret is not shown")
		AssertEqual(0, _CNF_Native("GetClipboardSequenceNumber", _CNF_Raise, CB_GetSequenceNumber))
		AssertFalse(_CNF_Native("IsClipboardFormatAvailable", _CNF_Raise, CB_HasImage))
		Name := "ergopti-native-" . A_ScriptHwnd, Text := Buffer(12, 0)
		StrPut("field", Text, "UTF-16")
		_CBT_PublishRaw(A_ScriptHwnd, [[_CBT_Format(Name), Text]])
		AssertTrue(CB_FormatContains(Name, "field"))
		AssertFalse(_CNF_Native("GlobalLock", (*) => 0, () => CB_FormatContains(Name, "field")), "a field that cannot be read is not found")
		_CBT_AssertReleased("the lease is closed")
		; Another window of the driver holds the clipboard for longer than AutoHotkey waits.
		Pending := _CNF_Awaited(() => _CBT_WhileOtherWindowHolds((*) => AssertFalse(CB_Write("payload"))))
		AssertEqual(0, Pending, "a copy made next is the user's")
		AssertTrue(CB_FormatContains(Name, "field"), "and nothing replaced it")
	}
}
Test("clipboard native failures: what cannot be read is said empty, never guessed (clipboard-native)", _CNF_Unreadable)

; The picture is published but its last lease is not closed: it is not proved ours.
_CNF_PictureWithoutReceipt() {
	_CBT_WithClipboard(_Body)
	_Body() {
		AssertTrue(CB_Write(""))
		for Nth in [1, 2] {
			AssertTrue(CB_OpenClipboardWithin(A_ScriptHwnd))
			Opened := true
			DllCall("User32\EmptyClipboard", "Int")
			try AssertEqual(0, _CNF_Native("CloseClipboard", _CNF_At(Nth, 0), () => _CB_CloseBitmapPublication(&Opened, true, 0)))
			finally _CNF_CloseLeft()
		}
	}
}
Test("clipboard native failures: a picture whose lease stays open has no receipt (clipboard-native)", _CNF_PictureWithoutReceipt)
