; tests/unit/platform/input/test_clipboard_plain_record.ahk

; ==============================================================================
; MODULE: Plain Paste Publication Record
; DESCRIPTION:
; The native plain publication keeps one record from preparation to restore.
; These cases drive its admissions, refusals and recovery on the real clipboard
; through the genuine capture, and state what each stage may still do.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with a genuine paste owner and snapshot over the text "original".
_CBT_WithCapture(Body) {
	_CBT_WithClipboard(_Body)
	_Body() {
		AssertTrue(CB_Write("original"))
		Token := CB_TryBeginPasteTransaction("plain_record_case")
		Capture := 0
		AssertTrue(CB_SavePlainSnapshot(Token, &Capture), "setup: genuine capture")
		Body.Call(Token, Capture)
		CBClipboardOwner.restore_debt := 0
		CBClipboardOwner.active := Map()
		CBClipboardOwner.paste_transaction := 0
	}
}

_CBT_CaptureAdmission() {
	_CBT_Isolate(_Body)
	_Body() {
		Capture := 7
		AssertFalse(CB_SavePlainSnapshot(0, &Capture))
		AssertEqual(0, Capture)
		Generic := CB_TryBeginOwnedTransaction("generic")
		AssertFalse(CB_SavePlainSnapshot(Generic, &Capture), "only the paste owner may capture")
		CB_EndOwnedTransaction(Generic)
		Token := CB_TryBeginPasteTransaction("paste")
		AssertFalse(CB_SavePlainSnapshot(Token + 1, &Capture))
		CBClipboardOwner.restore_debt := Map("kind", "plain_native", "phase", "ready")
		AssertFalse(CB_SavePlainSnapshot(Token, &Capture), "a debt refuses a new capture")
		AssertEqual(0, Capture)
		CBClipboardOwner.restore_debt := 0
		AssertTrue(CB_SavePlainSnapshot(Token, &Capture))
		AssertEqual(Token, Capture["owner_token"])
		AssertEqual("paste", Capture["source"])
		AssertEqual(CB_GetSequenceNumber(), Capture["sequence"])
		AssertEqual(CBClipboardOwner.mutation_id, Capture["mutation_id"])
		AssertTrue(Capture["saved"] is ClipboardAll)
	}
}
Test("plain paste record: only the live paste owner captures (plain-record)", _CBT_CaptureAdmission)

_CBT_WriteRefusals() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Sequence := 8
		for Text in ["", 12, "a" . Chr(0) . "b"] {
			AssertFalse(CB_WritePlainSnapshot(Capture, Text, &Sequence))
			AssertEqual(0, Sequence)
		}
		AssertFalse(CB_WritePlainSnapshot("not a capture", "text", &Sequence))
		AssertFalse(CBClipboardOwner.restore_debt is Map, "a refused request retains nothing")
		AssertTrue(CB_Write("driver wrote meanwhile"))
		AssertFalse(CB_WritePlainSnapshot(Capture, "text", &Sequence), "a driver mutation voids the capture")
		AssertFalse(CBClipboardOwner.restore_debt is Map)
		AssertEqual("driver wrote meanwhile", CB_Read())
	}
}
Test("plain paste record: an unusable request publishes nothing (plain-record)", _CBT_WriteRefusals)

_CBT_ForeignCopyVoidsCapture() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Text := Buffer(StrPut("user copy", "UTF-16"), 0)
		StrPut("user copy", Text, "UTF-16")
		_CBT_PublishRaw(A_ScriptHwnd, [[13, Text]])
		Sequence := 0
		AssertFalse(CB_WritePlainSnapshot(Capture, "payload", &Sequence))
		AssertEqual("user copy", CB_Read(), "a newer user copy wins")
		AssertFalse(CBClipboardOwner.restore_debt is Map, "nothing changed, so nothing is owed")
		AssertEqual(0, CBClipboardOwner.active.Count, "the refused publication releases its owner")
	}
}
Test("plain paste record: a newer copy voids the capture (plain-record)", _CBT_ForeignCopyVoidsCapture)

_CBT_ReadyRecordWaitsForItsCallback() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Sequence := 0
		AssertTrue(CB_WritePlainSnapshot(Capture, "payload " . Chr(0xE9), &Sequence))
		AssertEqual(CB_GetSequenceNumber(), Sequence)
		AssertEqual("payload " . Chr(0xE9), CB_Read())
		Record := CBClipboardOwner.restore_debt
		AssertEqual("ready", Record["phase"])
		AssertEqual(1, Record["published"])
		AssertEqual(0, Record["allocation"], "a transferred handle is no longer ours to free")
		AssertFalse(CB_RetryRestoreDebt(), "a ready record waits for the delayed restore")
		AssertEqual("payload " . Chr(0xE9), CB_Read())
		Saved := Capture["saved"]
		AssertFalse(CB_RestorePlainSnapshotEventually(Saved, Sequence, Token + 1, "case"))
		AssertFalse(CB_RestorePlainSnapshotEventually(CB_SaveAllOther(), Sequence, Token, "case"))
		AssertFalse(CB_RestorePlainSnapshotEventually(Saved, 0, Token, "case"))
		AssertFalse(CB_RestorePlainSnapshotEventually(Saved, Sequence + 1, Token, "case"))
		AssertEqual("plain_native", Record["kind"])
		AssertTrue(CB_RestorePlainSnapshotEventually(Saved, Sequence, Token, "case"))
		AssertEqual("original", CB_Read())
		AssertEqual(0, CBClipboardOwner.active.Count)
		AssertFalse(CB_RestorePlainSnapshotEventually(Saved, Sequence, Token, "case"), "nothing left to restore")
		CB_SaveAllOther() {
			return {}
		}
	}
}
Test("plain paste record: only its exact callback restores it (plain-record)", _CBT_ReadyRecordWaitsForItsCallback)

_CBT_HeldLockRefusesWrite() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		global CB_PASTE_READER_WAIT_MS
		Sequence := 0, Elapsed := 0
		_CBT_WhileOtherWindowHolds((Hwnd) => _Write())
		AssertTrue(Elapsed < CB_PASTE_READER_WAIT_MS, "an own holder is not retried")  ; host-bound: only time shows no retry
		AssertFalse(CBClipboardOwner.restore_debt is Map, "an unchanged clipboard owes nothing")
		AssertEqual("original", CB_Read())
		Token2 := CB_TryBeginPasteTransaction("second")
		Capture2 := 0
		AssertTrue(CB_SavePlainSnapshot(Token2, &Capture2))
		_CBT_WhileHeld(0, _Write2)
		AssertTrue(Elapsed >= CB_PASTE_READER_WAIT_MS, "a windowless reader is retried to the bound")
		AssertFalse(CBClipboardOwner.restore_debt is Map)
		_Write() {
			Started := A_TickCount
			AssertFalse(CB_WritePlainSnapshot(Capture, "payload", &Sequence))
			Elapsed := TickElapsed(Started)
		}
		_Write2() {
			Started := A_TickCount
			AssertFalse(CB_WritePlainSnapshot(Capture2, "payload", &Sequence))
			Elapsed := TickElapsed(Started)
		}
	}
}
Test("plain paste record: a held lock refuses without debt (plain-record)", _CBT_HeldLockRefusesWrite)

_CBT_ReaderRetryBound() {
	_CBT_Isolate(_Body)
	_Body() {
		global CB_PASTE_READER_WAIT_MS
		Token := CB_TryBeginPasteTransaction("retry_bound")
		Record := Map("owner_token", Token, "reader_refused", true, "lease_unknown", false, "failure", 0)
		CBClipboardOwner.restore_debt := Record
		AssertTrue(_CB_PlainReaderRetryAllowed(Record, A_TickCount))
		AssertFalse(_CB_PlainReaderRetryAllowed(Record, A_TickCount - CB_PASTE_READER_WAIT_MS))
		for Pair in [["reader_refused", false], ["lease_unknown", true], ["failure", Error("x")]] {
			Saved := Record[Pair[1]]
			Record[Pair[1]] := Pair[2]
			AssertFalse(_CB_PlainReaderRetryAllowed(Record, A_TickCount), "no retry with " . Pair[1])
			Record[Pair[1]] := Saved
		}
		Other := Record.Clone()
		AssertFalse(_CB_PlainReaderRetryAllowed(Other, A_TickCount), "a retired record is not retried")
		AssertTrue(_CB_PlainRecordCurrent(Record))
		CBClipboardOwner.paste_transaction := 0
		AssertFalse(_CB_PlainRecordCurrent(Record), "a record needs its paste slot")
		CBClipboardOwner.paste_transaction := Token
		CBClipboardOwner.active.Delete(Token)
		AssertFalse(_CB_PlainRecordCurrent(Record), "a record needs its live owner")
		First := Error("first")
		_CB_PlainFailure(Record, First)
		_CB_PlainFailure(Record, Error("second"))
		AssertTrue(Record["failure"] == First, "the first failure is the reported one")
	}
}
Test("plain paste record: retries need a current refused record (plain-record)", _CBT_ReaderRetryBound)

_CBT_RetainRevalidates() {
	_CBT_WithCapture(_Body)
	_Body(Token, Capture) {
		Stale := Capture.Clone()
		Stale["mutation_id"] -= 1
		AssertEqual(0, _CB_PlainRetain(Stale))
		Foreign := Capture.Clone()
		Foreign["owner_token"] += 1
		AssertEqual(0, _CB_PlainRetain(Foreign))
		Record := _CB_PlainRetain(Capture)
		AssertTrue(Record is Map)
		AssertTrue(CBClipboardOwner.restore_debt == Record)
		AssertEqual("preparing", Record["phase"])
		AssertEqual(Capture["sequence"], Record["capture_sequence"])
		AssertEqual(0, _CB_PlainRetain(Capture), "one record at a time")
		AssertFalse(CB_RetryRestoreDebt(), "a preparing record is not recovered under its writer")
		AssertEqual(0, Record["attempts"])
	}
}
Test("plain paste record: retention revalidates the capture (plain-record)", _CBT_RetainRevalidates)

_CBT_FreeAllocation() {
	Record := Map("allocation", 0, "allocation_unknown", true, "allocation_locked", false)
	AssertFalse(_CB_PlainFreeAllocation(Record), "an unknown transfer is never freed")
	Record["allocation_unknown"] := false
	AssertTrue(_CB_PlainFreeAllocation(Record))
	Record["allocation"] := DllCall("Kernel32\GlobalAlloc", "UInt", 0x42, "UPtr", 8, "Ptr")
	AssertTrue(DllCall("Kernel32\GlobalLock", "Ptr", Record["allocation"], "Ptr") != 0)
	Record["allocation_locked"] := true
	AssertTrue(_CB_PlainFreeAllocation(Record))
	AssertEqual(0, Record["allocation"])
	AssertEqual(0, Record["allocation_locked"])
	Record["allocation"] := DllCall("Kernel32\GlobalAlloc", "UInt", 0x42, "UPtr", 8, "Ptr")
	AssertTrue(_CB_PlainFreeAllocation(Record), "an unlocked allocation is freed directly")
	AssertEqual(0, Record["allocation"])
}
Test("plain paste record: only an owned allocation is freed (plain-record)", _CBT_FreeAllocation)
