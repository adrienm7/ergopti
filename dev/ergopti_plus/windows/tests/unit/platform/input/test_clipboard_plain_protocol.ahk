; tests/unit/platform/input/test_clipboard_plain_protocol.ahk

; ==============================================================================
; MODULE: Plain Paste Record Protocol
; DESCRIPTION:
; What the plain publication keeps true between its steps. A recording record
; sees each field as it is written, so the state a failure would leave behind is
; read at that moment; a clipboard viewer window stands for the reader Windows
; wakes between the publication and its authentication.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Recording ===========
; ================================
; ================================

; A record that hands every write to OnWrite before keeping it.
class _MWC_Record extends Map {
	OnWrite := 0
	__Item[Key] {
		get => super[Key]
		set {
			if IsObject(this.OnWrite)
				this.OnWrite.Call(Key, value)
			super[Key] := value
		}
	}
}

; Puts a recording copy of the retained record in its place.
_MWC_Recording(Record, OnWrite) {
	Copy := _MWC_Record()
	for Key, Value in Record
		Copy[Key] := Value
	Copy.OnWrite := OnWrite
	if CBClipboardOwner.restore_debt == Record
		CBClipboardOwner.restore_debt := Copy
	return Copy
}

_MWC_AllocationProtocol() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Seen := { Locked: [], AtUnknown: -1, Allocation: 0 }
		Note(Key, Value) {
			if Key == "allocation_locked"
				Seen.Locked.Push(Value)
			if Key == "allocation" && Value
				Seen.Allocation := Value
			if Key == "allocation_unknown" && Value
				Seen.AtUnknown := Record["expected_handle"]
		}
		Record := _MWC_Recording(_CB_PlainRetain(Capture), Note)
		_CB_PlainNativeMutationCAS(Record, "protocol payload")
		AssertEqual("protocol payload", CB_Read())
		AssertEqual(2, Seen.Locked.Length, "the lock is declared while the text is copied, then withdrawn")
		AssertTrue(Seen.Locked[1] && !Seen.Locked[2])
		AssertTrue(Seen.Allocation != 0)
		AssertEqual(Seen.Allocation, Seen.AtUnknown,
			"the handle is known before the transfer whose answer may be lost")
		AssertEqual(0, Record["failure"])
	}
}
Test("plain paste protocol: the record names its lock and its handle in time (plain-protocol)", _MWC_AllocationProtocol)

_MWC_CloseFailureIsKept() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Thrown := Error("the close acknowledgment was lost")
		Note(Key, Value) {
			if Key == "lease_unknown" && !Value
				throw Thrown
		}
		Record := _MWC_Recording(_CB_PlainRetain(Capture), Note)
		_CB_PlainNativeMutationCAS(Record, "payload")
		AssertTrue(Record["failure"] == Thrown, "a failure while closing is the record's failure")
		AssertEqual(1, Record["lease_unknown"], "an unacknowledged close stays unknown")
	}
}
Test("plain paste protocol: a failure while closing is kept (plain-protocol)", _MWC_CloseFailureIsKept)

_MWC_OwnLeaseIsNotBorrowed() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Record := _CB_PlainRetain(Capture)
		_CBT_WhileHeld(A_ScriptHwnd, _Held)
		AssertEqual("original", CB_Read())
		AssertTrue(_CB_PlainFreeAllocation(Record))
		_Held() {
			_CB_PlainNativeMutationCAS(Record, "payload")
			AssertEqual(0, Record["changed"], "the caller's own lease is never written through")
			AssertEqual(0, Record["reader_refused"], "an own borrower will not let go")
			AssertEqual(A_ScriptHwnd, DllCall("User32\GetOpenClipboardWindow", "Ptr"), "nor is it closed")
		}
	}
}
Test("plain paste protocol: a lease on the script window refuses publication (plain-protocol)",
	_MWC_OwnLeaseIsNotBorrowed)

_MWC_FailedFreesAreLoud() {
	Record := Map("allocation", 0, "allocation_unknown", false, "allocation_locked", true)
	Handle := DllCall("Kernel32\GlobalAlloc", "UInt", 0x42, "UPtr", 8, "Ptr")
	Record["allocation"] := Handle
	Err := _MWT_Thrown(() => _CB_PlainFreeAllocation(Record))
	AssertTrue(Err is OSError, "an unlock Windows refuses is raised")
	AssertEqual(158, Err.Number, "with its code: the block was not locked")
	AssertEqual(Handle, Record["allocation"], "the allocation stays owned")
	AssertEqual(1, Record["allocation_locked"])
	Record["allocation_locked"] := false
	DllCall("Kernel32\GlobalFree", "Ptr", Handle, "Ptr")
	Err := _MWT_Thrown(() => _CB_PlainFreeAllocation(Record))
	AssertTrue(Err is OSError, "a free Windows refuses is raised")
	AssertEqual(Handle, Record["allocation"], "and the record keeps the handle")
}
Test("plain paste protocol: a refused unlock or free keeps the allocation (plain-protocol)", _MWC_FailedFreesAreLoud)





; ===================================
; ===================================
; ======= 2/ A passing reader =======
; ===================================
; ===================================

; Runs Body with a viewer that runs OnDraw once, at the next clipboard change.
_MWC_AtNextChange(OnDraw, Body) {
	State := { Armed: false }
	Viewer(*) {
		if !State.Armed
			return
		State.Armed := false
		OnDraw()
	}
	OnMessage(0x308, Viewer)
	Window := Gui()
	Next := DllCall("User32\SetClipboardViewer", "Ptr", A_ScriptHwnd, "Ptr")
	State.Armed := true
	try Body()
	finally {
		State.Armed := false
		DllCall("User32\ChangeClipboardChain", "Ptr", A_ScriptHwnd, "Ptr", Next)
		OnMessage(0x308, Viewer, 0)
		Window.Destroy()
	}
}

_MWC_AuthenticationOutwaitsAReader() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		global CB_PASTE_READER_WAIT_MS
		SavedWait := CB_PASTE_READER_WAIT_MS, SavedCritical := Critical("Off")
		CB_PASTE_READER_WAIT_MS := TEST_NATIVE_SETTLE_TIMEOUT_MS
		Held := { Took: false }
		Release() {
			DllCall("User32\CloseClipboard", "Int")
		}
		Take() {
			; A reader without a window, gone on a later timer turn.
			Held.Took := DllCall("User32\OpenClipboard", "Ptr", 0, "Int") != 0
			SetTimer(Release, -30)
		}
		Sequence := 0, Answer := { Value: false }
		try {
			_MWC_AtNextChange(Take, () => Answer.Value := CB_WritePlainSnapshot(Capture, "payload", &Sequence))
			AssertTrue(Held.Took, "control: the reader held the clipboard after the publication")
			AssertTrue(Answer.Value, "authentication waits for a reader that lets go")
			AssertTrue(Sequence > 0)
			AssertTrue(CB_RestorePlainSnapshotEventually(Capture["saved"], Sequence, Token, "plain_protocol"))
		} finally {
			CB_PASTE_READER_WAIT_MS := SavedWait
			Critical(SavedCritical)
		}
	}
}
Test("plain paste protocol: authentication outwaits a passing reader (plain-protocol)",
	_MWC_AuthenticationOutwaitsAReader)

_MWC_RefusedPublicationRecovers() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Seen := { Record: 0 }
		Other() {
			Seen.Record := CBClipboardOwner.restore_debt
			Text := Buffer(StrPut("user copy", "UTF-16"), 0)
			StrPut("user copy", Text, "UTF-16")
			Window := Gui()
			try _CBT_PublishRaw(Window.Hwnd, [[13, Text]])
			finally Window.Destroy()
		}
		Sequence := 0, Answer := { Value: true }
		_MWC_AtNextChange(Other, () => Answer.Value := CB_WritePlainSnapshot(Capture, "payload", &Sequence))
		AssertFalse(Answer.Value, "another program replaced the payload before it was authenticated")
		AssertTrue(Seen.Record is Map, "control: the record was retained")
		AssertEqual("recovering", Seen.Record["phase"], "a refused publication hands its record to recovery")
		AssertEqual("user copy", CB_Read())
	}
}
Test("plain paste protocol: a refused publication moves to recovery (plain-protocol)", _MWC_RefusedPublicationRecovers)





; ======================================
; ======================================
; ======= 3/ Atomic sections ===========
; ======================================
; ======================================

; A live-owner table that notes whether each admission check ran under Critical.
class _MWC_Owners extends Map {
	Seen := []
	Has(Key) {
		this.Seen.Push(A_IsCritical)
		return super.Has(Key)
	}
}

_MWC_CaptureChecksAreAtomic() {
	_CBT_Isolate(_Body)
	_Body() {
		Token := CB_TryBeginPasteTransaction("atomic_capture")
		Owners := _MWC_Owners()
		Owners[Token] := CBClipboardOwner.active[Token]
		CBClipboardOwner.active := Owners
		Owners.Seen := []
		SavedCritical := Critical("Off")
		try {
			Capture := 0
			AssertTrue(CB_SavePlainSnapshot(Token, &Capture))
			AssertEqual(0, A_IsCritical, "the caller's state is restored")
		} finally Critical(SavedCritical)
		Checks := 0
		for State in Owners.Seen {
			Checks += 1
			AssertTrue(State != 0, "admission check " . Checks . " cannot be interrupted")
		}
		AssertTrue(Checks >= 2, "control: ownership is checked before and after the snapshot")
	}
}
Test("plain paste protocol: both capture admissions run uninterrupted (plain-protocol)", _MWC_CaptureChecksAreAtomic)

_MWC_RearmIsAtomic() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Seen := { State: -1 }
		Note(Key, Value) {
			if Key == "attempting" && !Value
				Seen.State := A_IsCritical
		}
		Record := _CBT_PublishedRecord(Capture)
		Record["expected_handle"] := 12345
		Record := _MWC_Recording(Record, Note)
		SavedCritical := Critical("Off")
		try {
			AssertFalse(_CB_PlainRetryDebt(Record), "control: an unauthenticated change is kept")
			AssertTrue(Seen.State != -1 && Seen.State != 0, "the record is re-armed uninterrupted")
			AssertEqual(0, A_IsCritical)
		} finally Critical(SavedCritical)
	}
}
Test("plain paste protocol: a kept record is re-armed uninterrupted (plain-protocol)", _MWC_RearmIsAtomic)

_MWC_UnarmableRetryIsReported() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		global CB_RESTORE_RETRY_MS
		Record := _CBT_PublishedRecord(Capture)
		Record["expected_handle"] := 12345
		Saved := CB_RESTORE_RETRY_MS
		CB_RESTORE_RETRY_MS := "not a delay"
		try Err := _MWT_Thrown(() => _CB_PlainRetryDebt(Record))
		finally CB_RESTORE_RETRY_MS := Saved
		AssertTrue(Err is TypeError, "a retry that cannot be armed is not silent")
		AssertTrue(Record["retry_failure"] == Err)
		AssertTrue(Record["failure"] == Err, "it is also the record's failure")
		AssertEqual(0, Record["attempting"])
		AssertTrue(CBClipboardOwner.restore_debt == Record, "the record is kept")
	}
}
Test("plain paste protocol: a retry that cannot be armed is raised (plain-protocol)", _MWC_UnarmableRetryIsReported)





; ========================================
; ========================================
; ======= 4/ Refused steps ===============
; ========================================
; ========================================

_MWC_HeldClipboardIsNotCaptured() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		_CBT_WhileOtherWindowHolds((Hwnd) => _Held())
		_Held() {
			Refused := 7
			AssertEqual(0, CB_SavePlainSnapshot(Token, &Refused), "a snapshot that fails is no capture")
			AssertEqual(0, Refused)
		}
	}
}
Test("plain paste protocol: a failed snapshot is no capture (plain-protocol)", _MWC_HeldClipboardIsNotCaptured)

_MWC_PublicationIsAtomic() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Seen := { Changed: -1 }
		Note(Key, Value) {
			if Key == "changed" && Value
				Seen.Changed := A_IsCritical
		}
		Record := _MWC_Recording(_CB_PlainRetain(Capture), Note)
		SavedCritical := Critical("Off")
		try {
			_CB_PlainNativeMutationCAS(Record, "payload")
			AssertTrue(Seen.Changed > 0, "the clipboard changes under an uninterrupted lease")
			AssertEqual(0, A_IsCritical)
		} finally Critical(SavedCritical)
	}
}
Test("plain paste protocol: the lease is held uninterrupted (plain-protocol)", _MWC_PublicationIsAtomic)

_MWC_EarlyFailureKeepsTheCallersState() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Note(Key, Value) {
			if Key == "bytes"
				throw Error("failed before the lease")
		}
		Record := _MWC_Recording(_CB_PlainRetain(Capture), Note)
		SavedCritical := Critical("On")
		try {
			_CB_PlainNativeMutationCAS(Record, "payload")
			AssertTrue(A_IsCritical > 0, "the caller stays uninterrupted")
			AssertTrue(Record["failure"] is Error)
		} finally Critical(SavedCritical)
	}
}
Test("plain paste protocol: a failure before the lease leaves the caller's state (plain-protocol)",
	_MWC_EarlyFailureKeepsTheCallersState)

_MWC_RefusedTransferKeepsTheAllocation() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Record := _CB_PlainRetain(Capture)
		; A block already freed: SetClipboardData refuses it.
		Freed := DllCall("Kernel32\GlobalAlloc", "UInt", 0x42, "UPtr", 16, "Ptr")
		DllCall("Kernel32\GlobalFree", "Ptr", Freed, "Ptr")
		Record["allocation"] := Freed
		Record["bytes"] := 16
		_CB_PlainNativeMutationCAS(Record, "payload")
		if Record["published"] && DllCall("User32\IsClipboardFormatAvailable", "UInt", 13)
			TestNotExecuted("This host's SetClipboardData accepts a freed block.")
		AssertEqual(0, Record["published"], "a refused transfer publishes nothing")
		AssertEqual(Freed, Record["allocation"], "and keeps the block on the record")
		AssertEqual(Freed, Record["expected_handle"])
		AssertEqual(0, Record["allocation_unknown"])
		Record["allocation"] := 0
	}
}
Test("plain paste protocol: a refused transfer publishes nothing (plain-protocol)",
	_MWC_RefusedTransferKeepsTheAllocation)

; @param {Func} DuringRead What another program does before the record is read again.
_MWC_AuthenticationCloseFailureIsKept(DuringRead := (*) => 0) {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Thrown := Error("the read lease's close was lost")
		Note(Key, Value) {
			if Key == "lease_unknown" && !Value
				throw Thrown
		}
		Record := _MWC_Recording(_CBT_PublishedRecord(Capture), Note)
		DuringRead.Call()
		_CBT_Authenticate(Record)
		AssertTrue(Record["failure"] == Thrown, "a failure while closing is the record's failure")
		AssertEqual(1, Record["lease_unknown"], "an unacknowledged close stays unknown")
	}
}
Test("plain paste protocol: a failure closing the read lease is kept (plain-protocol)",
	() => _MWC_AuthenticationCloseFailureIsKept())

_MWC_NothingPublishedNothingAuthenticated() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Text := Buffer(StrPut("user copy", "UTF-16"), 0)
		StrPut("user copy", Text, "UTF-16")
		_CBT_PublishRaw(A_ScriptHwnd, [[13, Text]])
		Calls := { N: 0 }
		Count(*) {
			Calls.N += 1
			return false
		}
		Sequence := 0
		_MWT_Override(_CB_PlainAuthenticate, Count,
			() => AssertFalse(CB_WritePlainSnapshot(Capture, "payload", &Sequence)))
		AssertEqual(0, Calls.N, "a publication that changed nothing opens no read lease")
	}
}
Test("plain paste protocol: nothing published is not authenticated (plain-protocol)",
	_MWC_NothingPublishedNothingAuthenticated)

_MWC_RecoveryIsNotReentered() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Seen := { Nested: -1 }
		Note(Key, Value) {
			; Authentication writes this first, inside the running recovery.
			if Key == "reader_refused" && Seen.Nested == -1 {
				Seen.Nested := -2
				Seen.Nested := _CB_PlainRetryDebt(Record)
			}
		}
		Record := _CBT_PublishedRecord(Capture)
		Record["expected_handle"] := 12345
		Record := _MWC_Recording(Record, Note)
		AssertFalse(_CB_PlainRetryDebt(Record))
		AssertEqual(0, Seen.Nested, "a nested recovery is refused")
		AssertEqual(1, Record["attempts"])
	}
}
Test("plain paste protocol: a running recovery refuses a nested one (plain-protocol)", _MWC_RecoveryIsNotReentered)
