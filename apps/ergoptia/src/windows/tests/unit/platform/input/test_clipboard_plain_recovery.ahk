; tests/unit/platform/input/test_clipboard_plain_recovery.ahk

; ==============================================================================
; MODULE: Plain Paste Publication Recovery
; DESCRIPTION:
; A publication that was not acknowledged must be authenticated before anything
; is restored. Each case builds one retained record at a chosen stage over a
; genuine publication and states whether it restores, waits or gives up.
; ==============================================================================

#Requires AutoHotkey v2.0

; Retains the genuine record, then publishes "payload" as its own mutation.
_CBT_PublishedRecord(Capture) {
	Record := _CB_PlainRetain(Capture)
	Record["mutation_id"] := _CB_BeginOwnedMutation()
	Text := Buffer(StrPut("payload", "UTF-16"), 0)
	StrPut("payload", Text, "UTF-16")
	_CBT_PublishRaw(A_ScriptHwnd, [[13, Text]])
	AssertTrue(CB_OpenClipboardWithin(A_ScriptHwnd))
	Record["expected_handle"] := DllCall("User32\GetClipboardData", "UInt", 13, "Ptr")
	DllCall("User32\CloseClipboard", "Int")
	Record["bytes"] := Text.Size
	Record["changed"] := true
	Record["published"] := true
	Record["phase"] := "recovering"
	Record["mutation_sequence"] := CB_GetSequenceNumber()
	return Record
}

; Runs Attempt again while a program of the desktop reads the clipboard. The driver
; makes one attempt and says so in the record; its caller tries again, as here.
_CBT_PastReaders(Record, Attempt) {
	global TEST_NATIVE_SETTLE_TIMEOUT_MS
	Started := A_TickCount, Attempts := Record["attempts"]
	loop {
		Answer := Attempt.Call(Record)
		if Answer || !Record["reader_refused"] || TickElapsed(Started) >= TEST_NATIVE_SETTLE_TIMEOUT_MS
			return Answer
		Sleep(10)
		Record["attempts"] := Attempts
	}
}

_CBT_Authenticate(Record) => _CBT_PastReaders(Record, _CB_PlainAuthenticate)

_CBT_RetryDebt(Record) => _CBT_PastReaders(Record, _CB_PlainRetryDebt)

_CBT_AuthenticateExactPublication() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Record := _CBT_PublishedRecord(Capture)
		for Pair in [["bytes", 4096], ["expected_handle", 12345], ["mutation_id", 0]] {
			Saved := Record[Pair[1]]
			Record[Pair[1]] := Pair[2]
			AssertFalse(_CBT_Authenticate(Record), "a mismatched " . Pair[1] . " is not ours")
			AssertEqual(0, Record["auth_sequence"])
			Record[Pair[1]] := Saved
		}
		Record["changed"] := false
		AssertFalse(_CBT_Authenticate(Record), "an unchanged clipboard is never claimed")
		Record["changed"] := true
		AssertTrue(_CBT_Authenticate(Record))
		AssertEqual(CB_GetSequenceNumber(), Record["auth_sequence"])
		AssertEqual(1, Record["restoration_right"])
		AssertEqual(0, Record["lease_unknown"])
		_CBT_AssertLockFree()
	}
}
Test("plain paste recovery: only the exact publication authenticates (plain-recovery)", _CBT_AuthenticateExactPublication)

_CBT_AuthenticateAdoptsLostTransfer() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Record := _CBT_PublishedRecord(Capture)
		Record["published"] := false
		Record["allocation_unknown"] := true
		Record["allocation"] := Record["expected_handle"]
		AssertTrue(_CBT_Authenticate(Record))
		AssertEqual(0, Record["allocation"], "a handle found on the clipboard was transferred")
		AssertEqual(1, Record["published"])
		AssertEqual(0, Record["allocation_unknown"])
	}
}
Test("plain paste recovery: a transfer without acknowledgement is adopted (plain-recovery)", _CBT_AuthenticateAdoptsLostTransfer)

_CBT_AuthenticateEmptyGeneration() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Record := _CB_PlainRetain(Capture)
		Record["mutation_id"] := _CB_BeginOwnedMutation()
		_CBT_PublishRaw(A_ScriptHwnd, [])
		Record["changed"] := true
		AssertFalse(_CBT_Authenticate(Record), "no recorded generation, no claim")
		Record["mutation_sequence"] := CB_GetSequenceNumber()
		AssertTrue(_CBT_Authenticate(Record), "our own emptied clipboard may be restored")
		Text := Buffer(4, 0)
		_CBT_PublishRaw(A_ScriptHwnd, [[13, Text]])
		Record["mutation_sequence"] := CB_GetSequenceNumber()
		AssertFalse(_CBT_Authenticate(Record), "a filled clipboard is not the empty one")
	}
}
Test("plain paste recovery: only the owned empty generation is claimed (plain-recovery)", _CBT_AuthenticateEmptyGeneration)

_CBT_AuthenticateRefusals() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Record := _CBT_PublishedRecord(Capture)
		_CBT_WhileHeld(A_ScriptHwnd, _Own)
		_CBT_WhileHeld(0, _Windowless)
		AssertFalse(_CB_PlainAuthenticate(Record.Clone()), "a record that is not retained claims nothing")
		AssertEqual(0, Record["auth_sequence"])
		_Own() {
			AssertFalse(_CB_PlainAuthenticate(Record))
			AssertEqual(0, Record["reader_refused"], "an own borrower will not release")
			AssertEqual(A_ScriptHwnd, DllCall("User32\GetOpenClipboardWindow", "Ptr"))
		}
		_Windowless() {
			AssertFalse(_CB_PlainAuthenticate(Record))
			AssertEqual(1, Record["reader_refused"], "a windowless reader may let go")
		}
	}
}
Test("plain paste recovery: a held lock refuses authentication (plain-recovery)", _CBT_AuthenticateRefusals)

_CBT_NewerCopyRetiresTheRight() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Record := _CBT_PublishedRecord(Capture)
		Other := Gui()
		try {
			_CBT_PublishRaw(Other.Hwnd, [[13, Buffer(4, 0)]])
			AssertFalse(_CBT_Authenticate(Record))
			AssertEqual(0, Record["restoration_right"], "another owner's content must survive")
			Before := CB_GetSequenceNumber()
			AssertTrue(_CBT_RetryDebt(Record))
			AssertFalse(CBClipboardOwner.restore_debt is Map)
			AssertEqual(Before, CB_GetSequenceNumber(), "no restore over a newer copy")
		} finally Other.Destroy()
	}
}
Test("plain paste recovery: a newer copy retires the restore right (plain-recovery)", _CBT_NewerCopyRetiresTheRight)

_CBT_RecoveryRestoresOwnedPayload() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Record := _CBT_PublishedRecord(Capture)
		AssertTrue(_CBT_PastReaders(Record, (*) => CB_RetryRestoreDebt()))
		AssertEqual("original", CB_Read())
		AssertEqual("restore", Record["kind"])
		AssertEqual(2, Record["attempts"], "authentication and restore are separate attempts")
		AssertEqual(0, CBClipboardOwner.active.Count)
		AssertFalse(CBClipboardOwner.restore_debt is Map)
	}
}
Test("plain paste recovery: an owned payload is restored (plain-recovery)", _CBT_RecoveryRestoresOwnedPayload)

_CBT_RecoveryWaits() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Record := _CBT_PublishedRecord(Capture)
		Record["expected_handle"] := 12345
		AssertFalse(_CBT_RetryDebt(Record), "an unauthenticated change is kept, not restored")
		AssertEqual(1, Record["attempts"])
		AssertEqual(0, Record["attempting"])
		AssertTrue(CBClipboardOwner.restore_debt == Record)
		AssertEqual("payload", CB_Read())
		Record["attempting"] := true
		AssertFalse(_CBT_RetryDebt(Record), "one recovery at a time")
		AssertEqual(1, Record["attempts"])
		Record["attempting"] := false
		AssertTrue(_CB_PlainRetryDebt(Record.Clone()), "a record that is not retained needs nothing")
		Record["changed"] := false
		Record["allocation_unknown"] := true
		AssertFalse(_CBT_RetryDebt(Record), "an unknown allocation keeps its record")
		AssertTrue(CBClipboardOwner.restore_debt == Record)
		Record["allocation_unknown"] := false
		AssertTrue(_CBT_RetryDebt(Record))
		AssertEqual(0, CBClipboardOwner.active.Count)
	}
}
Test("plain paste recovery: uncertainty keeps the record (plain-recovery)", _CBT_RecoveryWaits)

_CBT_PublisherRevalidates() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Record := _CB_PlainRetain(Capture)
		Record["capture_sequence"] := Capture["sequence"] - 1
		AssertTrue(_CB_PlainNativeMutationCAS(Record, "payload") == Record)
		AssertEqual(0, Record["changed"], "a stale generation is not overwritten")
		AssertEqual(0, Record["mutation_id"])
		AssertEqual("original", CB_Read())
		Allocation := Record["allocation"]
		AssertTrue(Allocation != 0, "the prepared payload is kept for a retry")
		Record["capture_sequence"] := Capture["sequence"]
		Record["capture_mutation"] -= 1
		_CB_PlainNativeMutationCAS(Record, "payload")
		AssertEqual(0, Record["changed"], "a later driver mutation voids the publication")
		AssertEqual(Allocation, Record["allocation"], "a retry reuses the prepared payload")
		_CBT_AssertLockFree()
		AssertTrue(_CB_PlainFreeAllocation(Record))
	}
}
Test("plain paste recovery: the publisher rechecks its generation (plain-recovery)", _CBT_PublisherRevalidates)
