; tests/unit/platform/input/test_clipboard_receipt_refusals.ahk

; ==============================================================================
; MODULE: Clipboard Receipt And Failure Answers
; DESCRIPTION:
; What the adapter answers when a step fails between two others: the text and
; clear receipts, the bitmap publication, the snapshot and restore on a held
; clipboard, the search of a named format and the port map.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Text receipts ==========
; ===================================
; ===================================

_MWR_UnterminatedCopyHasNoReceipt() {
	_CBT_WithClipboard(_Body)
	_Body() {
		Text := "unterminated"
		Short() {
			; The same characters in a block without room for a terminator.
			Data := Buffer(2 * StrLen(Text), 0)
			loop parse Text
				NumPut("UShort", Ord(A_LoopField), Data, 2 * (A_Index - 1))
			_CBT_PublishRaw(A_ScriptHwnd, [[13, Data]])
			; Wine ends a text block with a zero where Windows keeps the last
			; character. Put it back, and a zero in the block's alignment slack:
			; only the declared size now tells the copy from a terminated text.
			AssertTrue(CB_OpenClipboardWithin(A_ScriptHwnd))
			Handle := DllCall("User32\GetClipboardData", "UInt", 13, "Ptr")
			AssertEqual(Data.Size, DllCall("Kernel32\GlobalSize", "Ptr", Handle, "UPtr"), "setup: no terminator")
			Pointer := DllCall("Kernel32\GlobalLock", "Ptr", Handle, "Ptr")
			NumPut("UShort", Ord(SubStr(Text, -1)), Pointer, Data.Size - 2)
			NumPut("UShort", 0, Pointer, Data.Size)
			DllCall("Kernel32\GlobalUnlock", "Ptr", Handle)
			DllCall("User32\CloseClipboard", "Int")
		}
		Sequence := 0, Answer := { Value: false }
		_MWC_AtNextChange(Short, () => Answer.Value := CB_WriteTextWithReceipt(Text, &Sequence))
		AssertTrue(Answer.Value, "the publication itself succeeded")
		AssertEqual(0, Sequence, "a shorter block than the publication is not its receipt")
	}
}
Test("clipboard receipts: a replaced, shorter block has no receipt (clipboard-receipts)", _MWR_UnterminatedCopyHasNoReceipt)

; Stands for another program writing while the receipt samples the sequence.
_MWR_StolenLeaseSequence(Self) {
	DllCall("User32\CloseClipboard", "Int")
	Window := Gui()
	try _CBT_PublishRaw(Window.Hwnd, [[13, Buffer(4, 0)]])
	finally Window.Destroy()
	DllCall("User32\OpenClipboard", "Ptr", A_ScriptHwnd, "Int")
	return DllCall("User32\GetClipboardSequenceNumber", "UInt")
}

_MWR_LostOwnershipHasNoReceipt() {
	_CBT_WithClipboard(_Body)
	_Body() {
		Sequence := 0, Answer := { Value: false }
		_MWT_Override(CB_GetSequenceNumber, _MWR_StolenLeaseSequence,
			() => Answer.Value := CB_WriteTextWithReceipt("stolen", &Sequence))
		AssertTrue(Answer.Value)
		AssertEqual(0, Sequence, "a text no longer owned has no receipt")
		Receipt := 0
		_MWT_Override(CB_GetSequenceNumber, _MWR_StolenLeaseSequence, () => Receipt := CB_ClearWithReceipt())
		AssertEqual(0, Receipt["sequence"], "nor has a clear another program wrote over")
		_CBT_AssertReleased("the receipt's lease is released")
	}
}
Test("clipboard receipts: content written over during a receipt is not owned (clipboard-receipts)",
	_MWR_LostOwnershipHasNoReceipt)

_MWR_Fail(*) {
	throw Error("the native lock query failed")
}

_MWR_FailedLockLeavesClearUnowned() {
	_CBT_WithClipboard(_Body)
	_Body() {
		AssertTrue(CB_Write("to clear"))
		Receipt := 0
		Err := _MWT_Thrown(() => _MWT_Override(CB_OpenClipboardWithin, _MWR_Fail, () => Receipt := CB_ClearWithReceipt()))
		AssertEqual(0, Err, "a failed receipt never raises")
		AssertEqual(0, Receipt["sequence"], "the clear is done and unproven")
		AssertEqual("", CB_Read())
	}
}
Test("clipboard receipts: a clear whose lock fails answers an unowned receipt (clipboard-receipts)",
	_MWR_FailedLockLeavesClearUnowned)

_MWR_FailedPublicationAnswersFalse() {
	_CBT_WithClipboard(_Body)
	_Body() {
		AssertTrue(CB_Write("kept"))
		_CBT_WhileOtherWindowHolds((Hwnd) => _Write())
		AssertEqual("kept", CB_Read())
		_Write() {
			global CB_NATIVE_OPEN_TIMEOUT_MS
			Saved := CB_NATIVE_OPEN_TIMEOUT_MS
			CB_NATIVE_OPEN_TIMEOUT_MS := "not a bound"
			Answer := 1
			try Lines := _MWT_Logged(() => Answer := CB_WriteTextWithReceipt("never"))
			finally CB_NATIVE_OPEN_TIMEOUT_MS := Saved
			AssertEqual(0, Answer, "a publication that raised is a failure")
			AssertEqual(1, _MWT_Count(Lines, "[ERROR] [Clipboard]", "The transient text publication failed"))
		}
	}
}
Test("clipboard receipts: a text publication that raises answers false (clipboard-receipts)",
	_MWR_FailedPublicationAnswersFalse)

_MWR_HeldClipboardRefusesSnapshotAndRestore() {
	_CBT_WithClipboard(_Body)
	_Body() {
		AssertTrue(CB_Write("held"))
		CB_SetOwnershipObserverActive(true)
		_CBT_WhileOtherWindowHolds((Hwnd) => _Held())
		AssertEqual("held", CB_Read())
		_Held() {
			Saved := ""
			Lines := _MWT_Logged(() => Saved := CB_SaveAll())
			AssertEqual("__CB_SAVE_ERROR__", Saved)
			AssertEqual(1, _MWT_Count(Lines, "[WARNING] [Clipboard]", "CB_SaveAll failed", "holder: hwnd=0x"),
				"the failure names who holds the clipboard")
			AssertEqual(0, CB_RestoreAll("over the held clipboard"), "a refused restore is not a success")
			AssertEqual(0, CBClipboardOwner.pending.Length, "and reserves no notification")
		}
	}
}
Test("clipboard receipts: a held clipboard refuses the snapshot and the restore (clipboard-receipts)",
	_MWR_HeldClipboardRefusesSnapshotAndRestore)





; =========================================
; =========================================
; ======= 2/ Bitmaps and formats ==========
; =========================================
; =========================================

; A 1x1 24-bit BMP file.
_MWR_Bitmap() {
	Path := A_Temp . "\mwr_" . A_ScriptHwnd . ".bmp"
	Data := Buffer(58, 0)
	NumPut("UShort", 0x4D42, Data, 0)
	NumPut("UInt", 58, Data, 2)
	NumPut("UInt", 54, Data, 10)
	NumPut("UInt", 40, "Int", 1, "Int", 1, "UShort", 1, "UShort", 24, Data, 14)
	File := FileOpen(Path, "w")
	File.RawWrite(Data)
	File.Close()
	return Path
}

_MWR_AssertAdmissionRefused(Path, Admission) {
	Answer := 1
	Lines := _MWT_Logged(() => Answer := CB_WriteBitmapFile(Path, , Admission))
	AssertEqual(0, Answer, "an admission that cannot be called is refused: " . Type(Admission))
	AssertEqual(1, _MWT_Count(Lines, "[ERROR] [Clipboard]", "Bitmap admission must be a callable"))
	AssertEqual("kept", CB_Read())
}

_MWR_UncallableAdmissionIsRefused() {
	_CBT_WithClipboard(_Body)
	_Body() {
		Path := _MWR_Bitmap()
		try {
			AssertTrue(CB_Write("kept"))
			AssertTrue(CB_WriteBitmapFile(Path), "control: the file publishes without admission")
			AssertTrue(CB_Write("kept"))
			for Admission in [5, "0", ""]
				_MWR_AssertAdmissionRefused(Path, Admission)
		} finally FileDelete(Path)
	}
}
Test("clipboard receipts: a bitmap admission must be callable or zero (clipboard-receipts)",
	_MWR_UncallableAdmissionIsRefused)

_MWR_RefusedBitmapTransferRaises() {
	_CBT_WithClipboard(_Body)
	_Body() {
		Handle := 0, Sequence := 7
		; SetClipboardData answers 0 for a null bitmap.
		Err := _MWT_Thrown(() => _CB_PublishLoadedBitmap(&Handle, &Sequence, 0))
		AssertTrue(Err is Error, "a refused transfer is not a success")
		AssertContains(Err.Message, "SetClipboardData(CF_BITMAP) failed")
		_CBT_AssertReleased("the clipboard is closed again")
	}
}
Test("clipboard receipts: a refused bitmap transfer raises (clipboard-receipts)", _MWR_RefusedBitmapTransferRaises)

_MWR_FailedReopenHasNoSequence() {
	_CBT_WithClipboard(_Body)
	_Body() {
		AssertTrue(CB_OpenClipboardWithin(A_ScriptHwnd))
		Opened := true, Sequence := -1
		_MWT_Override(CB_OpenClipboardWithin, _MWR_Fail,
			() => Sequence := _CB_CloseBitmapPublication(&Opened, true, 1))
		AssertEqual(0, Sequence, "a publication that cannot be reread owns no sequence")
		_CBT_AssertReleased("the clipboard is closed again")
	}
}
Test("clipboard receipts: a bitmap that cannot be reread has no sequence (clipboard-receipts)",
	_MWR_FailedReopenHasNoSequence)

; The format declares its size; what lies behind it is not part of it.
_MWR_SearchStopsAtTheFormatsSize() {
	_CBT_WithClipboard(_Body)
	_Body() {
		Name := "clipboard_receipt_refusals_field"
		Handle := DllCall("Kernel32\GlobalAlloc", "UInt", 0x42, "UPtr", 4096, "Ptr")
		Pointer := DllCall("Kernel32\GlobalLock", "Ptr", Handle, "Ptr")
		StrPut("abc", Pointer, "UTF-16")
		StrPut("beyond", Pointer + 160, "UTF-16")
		DllCall("Kernel32\GlobalUnlock", "Ptr", Handle)
		AssertTrue(CB_OpenClipboardWithin(A_ScriptHwnd))
		DllCall("User32\EmptyClipboard", "Int")
		AssertTrue(DllCall("User32\SetClipboardData", "UInt", _CBT_Format(Name), "Ptr", Handle, "Ptr") != 0)
		DllCall("User32\CloseClipboard", "Int")
		; Shrunk in place once published, the block keeps those bytes past its size.
		AssertTrue(CB_OpenClipboardWithin(A_ScriptHwnd))
		Data := DllCall("User32\GetClipboardData", "UInt", _CBT_Format(Name), "Ptr")
		AssertEqual(Data, DllCall("Kernel32\GlobalReAlloc", "Ptr", Data, "UPtr", 64, "UInt", 0, "Ptr"),
			"setup: the block shrinks in place")
		AssertEqual(64, DllCall("Kernel32\GlobalSize", "Ptr", Data, "UPtr"))
		DllCall("User32\CloseClipboard", "Int")
		AssertTrue(CB_FormatContains(Name, "abc"), "control: the content is read")
		AssertFalse(CB_FormatContains(Name, "beyond"), "nothing past the format's size is searched")
	}
}
Test("clipboard receipts: a format search stops at its size (clipboard-receipts)", _MWR_SearchStopsAtTheFormatsSize)

_MWR_PortMapNamesEveryOperation() {
	Expected := Map("read", CB_Read, "write", CB_Write, "save", CB_Save, "restore", CB_Restore,
		"save_all", CB_SaveAll, "restore_all", CB_RestoreAll, "sequence_number", CB_GetSequenceNumber,
		"has_image", CB_HasImage)
	for Name, Fn in Expected
		AssertTrue(ADAPTER_CLIPBOARD.Has(Name) && ADAPTER_CLIPBOARD[Name] == Fn, "the port's " . Name)
	AssertEqual(Expected.Count, ADAPTER_CLIPBOARD.Count)
	AssertEqual(CB_GetSequenceNumber(), ADAPTER_CLIPBOARD["sequence_number"].Call(), "and the port answers")
}
Test("clipboard receipts: the port map names every operation (clipboard-receipts)", _MWR_PortMapNamesEveryOperation)
