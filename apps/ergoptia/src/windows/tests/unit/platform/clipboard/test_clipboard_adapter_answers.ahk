; tests/unit/platform/clipboard/test_clipboard_adapter_answers.ahk

; ==============================================================================
; MODULE: Clipboard Adapter Answers
; DESCRIPTION:
; What the adapter answers and releases when a receipt, a bitmap publication or a
; text publication cannot finish: no unproven sequence, no notification left
; reserved, no lease of another caller closed and no loaded bitmap leaked.
; ==============================================================================

#Requires AutoHotkey v2.0

; Publishes Text as CF_UNICODETEXT owned by this script, outside the registry.
_CBA_PublishText(Text) {
	Data := Buffer(StrPut(Text, "UTF-16"), 0)
	StrPut(Text, Data, "UTF-16")
	_CBT_PublishRaw(A_ScriptHwnd, [[13, Data]])
}

_CBA_Fail(*) {
	throw Error("the native query failed")
}

_CBA_EmptyRegistryAnswersNoChange() {
	_CBT_Isolate(_Body)
	_Body() {
		Answer := CB_ConsumeOwnedChange()
		AssertTrue(Answer is Integer, "a user change is not a driver classification")
		AssertEqual(0, Answer)
	}
}
Test("clipboard answers: a change nobody reserved is the user's (clipboard-answers)", _CBA_EmptyRegistryAnswersNoChange)

_CBA_SecretCopiedDuringARead() {
	_CBT_WithClipboard(_Body)
	_Body() {
		AssertTrue(CB_Write("a secret"))
		Checks := { Count: 0 }
		Reason := "", Text := "unset"
		_MWT_Override(_CB_IsConcealed, (Self) => ++Checks.Count > 1,
			() => Text := CB_ReadForDisplay(&Reason))
		AssertEqual("", Text, "a password manager may copy between the check and the read")
		AssertEqual("concealed", Reason)
	}
}
Test("clipboard answers: a secret copied during the read is withheld (clipboard-answers)", _CBA_SecretCopiedDuringARead)

_CBA_PublishedBlockHoldsOnlyTheText() {
	_CBT_WithClipboard(_Body)
	_Body() {
		AssertTrue(CB_WriteTextWithReceipt("sized"))
		AssertTrue(CB_OpenClipboardWithin(A_ScriptHwnd))
		try {
			Handle := DllCall("User32\GetClipboardData", "UInt", 13, "Ptr")
			AssertEqual(12, DllCall("Kernel32\GlobalSize", "Ptr", Handle, "UPtr"),
				"five characters and their terminator")
		} finally DllCall("User32\CloseClipboard", "Int")
	}
}
Test("clipboard answers: a published text takes its own size (clipboard-answers)", _CBA_PublishedBlockHoldsOnlyTheText)

_CBA_RefusedTextKeepsEarlierReservation() {
	_CBT_WithClipboard(_Body)
	_Body() {
		global CB_NATIVE_OPEN_TIMEOUT_MS
		CB_SetOwnershipObserverActive(true)
		SavedId := CBClipboardOwner.mutation_id, SavedBound := CB_NATIVE_OPEN_TIMEOUT_MS
		try {
			; The first reservation of a session carries the number 1.
			CBClipboardOwner.mutation_id := 0
			AssertTrue(CB_Write("first"))
			CB_NATIVE_OPEN_TIMEOUT_MS := 30
			_CBT_WhileOtherWindowHolds((Hwnd) => AssertFalse(CB_WriteTextWithReceipt("refused")))
			AssertEqual(1, CBClipboardOwner.pending.Length, "the refusal reserved nothing and cancels nothing")
		} finally {
			CB_NATIVE_OPEN_TIMEOUT_MS := SavedBound
			CBClipboardOwner.mutation_id := SavedId
		}
	}
}
Test("clipboard answers: a refused publication cancels no earlier one (clipboard-answers)",
	_CBA_RefusedTextKeepsEarlierReservation)

; Releases the lease the publication just took, so EmptyClipboard refuses it.
_CBA_LoseLease(Self) {
	MutationId := Func.Prototype.Call.Call(Self)
	DllCall("User32\CloseClipboard", "Int")
	return MutationId
}

_CBA_UnemptiedClipboardReservesNothing() {
	_CBT_WithClipboard(_Body)
	_Body() {
		AssertTrue(CB_Write("kept"))
		CB_SetOwnershipObserverActive(true)
		Answer := { Text: 1, Bitmap: 1 }
		_MWT_Override(_CB_BeginOwnedMutation, _CBA_LoseLease,
			() => Answer.Text := CB_WriteTextWithReceipt("never"))
		AssertEqual(0, Answer.Text)
		AssertEqual(0, CBClipboardOwner.pending.Length, "a clipboard never emptied has no change to own")
		Handle := 0, Sequence := 0
		_MWT_Override(_CB_BeginOwnedMutation, _CBA_LoseLease,
			() => Answer.Bitmap := _MWT_Thrown(() => _CB_PublishLoadedBitmap(&Handle, &Sequence, 0)))
		AssertContains(Answer.Bitmap.Message, "EmptyClipboard failed")
		AssertEqual(0, CBClipboardOwner.pending.Length)
		AssertEqual("kept", CB_Read())
	}
}
Test("clipboard answers: a clipboard never emptied reserves no change (clipboard-answers)",
	_CBA_UnemptiedClipboardReservesNothing)

_CBA_EmptiedClipboardKeepsItsReservation() {
	_CBT_WithClipboard(_Body)
	_Body() {
		AssertTrue(CB_Write("gone"))
		CB_SetOwnershipObserverActive(true)
		Handle := 0, Sequence := 0
		AssertContains(_MWT_Thrown(() => _CB_PublishLoadedBitmap(&Handle, &Sequence, 0)).Message,
			"SetClipboardData(CF_BITMAP) failed")
		AssertEqual(1, CBClipboardOwner.pending.Length, "the clipboard was emptied: that change is the driver's")
	}
}
Test("clipboard answers: an emptied clipboard stays the driver's change (clipboard-answers)",
	_CBA_EmptiedClipboardKeepsItsReservation)

_CBA_RefusedAdmissionOwnsNothing() {
	_CBT_WithClipboard(_Body)
	_Body() {
		_CBT_PublishRaw(A_ScriptHwnd, [])
		CB_SetOwnershipObserverActive(true)
		Handle := 0, Sequence := 9
		AssertEqual(0, _CB_PublishLoadedBitmap(&Handle, &Sequence, () => 0))
		AssertEqual(0, Sequence, "a refused publication owns no generation, even of an empty clipboard")
		AssertEqual(0, CBClipboardOwner.pending.Length)
	}
}
Test("clipboard answers: a refused admission owns no sequence (clipboard-answers)", _CBA_RefusedAdmissionOwnsNothing)

; The lock query fails while a caller lower on the stack holds the lease.
_CBA_FailedAcquisitionClosesNothing() {
	_CBT_WithClipboard(_Body)
	_Body() {
		AssertTrue(CB_OpenClipboardWithin(A_ScriptHwnd))
		try {
			Handle := 0, Sequence := 0
			Err := _MWT_Override(CB_OpenClipboardWithin, _CBA_Fail,
				() => _MWT_Thrown(() => _CB_PublishLoadedBitmap(&Handle, &Sequence, 0)))
			AssertContains(Err.Message, "the native query failed")
			AssertEqual(A_ScriptHwnd, DllCall("User32\GetOpenClipboardWindow", "Ptr"),
				"a lease this call never took is not closed")
		} finally DllCall("User32\CloseClipboard", "Int")
	}
}
Test("clipboard answers: a failed acquisition closes no lease (clipboard-answers)", _CBA_FailedAcquisitionClosesNothing)

_CBA_FailedReceiptClosesNothing() {
	_CBT_WithClipboard(_Body)
	_Body() {
		Calls := { Count: 0 }
		Second(Self, Hwnd, *) {
			if ++Calls.Count == 1
				return Func.Prototype.Call.Call(Self, Hwnd)
			Func.Prototype.Call.Call(Self, Hwnd)
			throw Error("the receipt's lease could not be taken")
		}
		try {
			Answer := { Value: 0 }
			_MWT_Override(CB_OpenClipboardWithin, Second, () => Answer.Value := CB_WriteTextWithReceipt("held"))
			AssertEqual(1, Answer.Value)
			AssertEqual(A_ScriptHwnd, DllCall("User32\GetOpenClipboardWindow", "Ptr"),
				"a lease the receipt was never granted is not closed")
		} finally DllCall("User32\CloseClipboard", "Int")
	}
}
Test("clipboard answers: a receipt closes only the lease it was granted (clipboard-answers)",
	_CBA_FailedReceiptClosesNothing)

_CBA_ReceiptFailuresHaveNoSequence() {
	_CBT_WithClipboard(_Body)
	_Body() {
		Sequence := 0, Answer := { Value: 0 }
		_MWT_Override(CB_GetSequenceNumber, _CBA_Fail,
			() => Answer.Value := CB_WriteTextWithReceipt("unproven", &Sequence))
		AssertEqual(1, Answer.Value, "the text is published")
		AssertEqual(0, Sequence, "a receipt that raised proves nothing")
		Same(Self) {
			; Another text of the same length, written while the receipt is taken.
			_CBA_PublishText("abcdef")
		}
		_MWC_AtNextChange(() => Same(0), () => CB_WriteTextWithReceipt("stolen", &Sequence))
		AssertEqual("abcdef", CB_Read())
		AssertEqual(0, Sequence, "other content of the same length is not the publication")
	}
}
Test("clipboard answers: an unproven text receipt has no sequence (clipboard-answers)", _CBA_ReceiptFailuresHaveNoSequence)

_CBA_RefilledClipboardIsNotTheClear() {
	_CBT_WithClipboard(_Body)
	_Body() {
		AssertTrue(CB_Write("to clear"))
		Receipt := 0
		_MWC_AtNextChange(() => _CBA_PublishText("written after"), () => Receipt := CB_ClearWithReceipt())
		AssertEqual("written after", CB_Read())
		AssertEqual(0, Receipt["sequence"], "a clipboard that holds a format is not the cleared one")
	}
}
Test("clipboard answers: a refilled clipboard has no clear receipt (clipboard-answers)", _CBA_RefilledClipboardIsNotTheClear)

_CBA_HeldClipboardSaveAndRestore() {
	_CBT_WithClipboard(_Body)
	_Body() {
		AssertTrue(CB_Write("held"))
		_CBT_WhileOtherWindowHolds((Hwnd) => _Held())
		AssertEqual("held", CB_Read())
		_Held() {
			Saved := "", Restored := 1
			Lines := _MWT_Logged(() => Saved := CB_Save())
			AssertEqual("__CB_SAVE_ERROR__", Saved)
			AssertEqual(1, _MWT_Count(Lines, "[WARNING] [Clipboard]", "CB_Save failed"))
			Restored := CB_Restore("over the held clipboard")
			AssertEqual(0, Restored, "a refused restore is not a success")
		}
	}
}
Test("clipboard answers: a held clipboard refuses the text snapshot (clipboard-answers)", _CBA_HeldClipboardSaveAndRestore)

_CBA_BitmapFailuresAreNamed() {
	_CBT_WithClipboard(_Body)
	_Body() {
		global CB_NATIVE_OPEN_TIMEOUT_MS
		Path := _MWR_Bitmap()
		Saved := CB_NATIVE_OPEN_TIMEOUT_MS
		try {
			Lines := _MWT_Logged(() => CB_WriteBitmapFile(Path . ".missing"))
			AssertEqual(1, _MWT_Count(Lines, "[ERROR] [Clipboard]", "LoadImageW could not load the staged bitmap"))
			CB_NATIVE_OPEN_TIMEOUT_MS := 30
			_CBT_WhileOtherWindowHolds((Hwnd) => _Refused())
		} finally {
			CB_NATIVE_OPEN_TIMEOUT_MS := Saved
			FileDelete(Path)
		}
		_Refused() {
			Lines := _MWT_Logged(() => CB_WriteBitmapFile(Path))
			AssertEqual(1, _MWT_Count(Lines, "[ERROR] [Clipboard]", "OpenClipboard failed"))
		}
	}
}
Test("clipboard answers: each bitmap failure is named (clipboard-answers)", _CBA_BitmapFailuresAreNamed)

_CBA_UnpublishedBitmapIsDeleted() {
	_CBT_WithClipboard(_Body)
	_Body() {
		Path := _MWR_Bitmap()
		Loaded := { Handle: 0, Raise: false }
		Keep(Self, &Handle, &Sequence, Admission) {
			Loaded.Handle := Handle
			if Loaded.Raise
				throw Error("publication refused")
			return false
		}
		try {
			for Raise in [false, true] {
				Loaded.Raise := Raise
				_MWT_Override(_CB_PublishLoadedBitmap, Keep, () => CB_WriteBitmapFile(Path))
				AssertTrue(Loaded.Handle != 0, "setup: the bitmap was loaded")
				AssertEqual(0, DllCall("Gdi32\GetObjectType", "Ptr", Loaded.Handle, "UInt"),
					"a bitmap the clipboard never took is deleted, raised: " . Raise)
			}
		} finally FileDelete(Path)
	}
}
Test("clipboard answers: an unpublished bitmap is deleted (clipboard-answers)", _CBA_UnpublishedBitmapIsDeleted)

_CBA_ProbeBitmapDeletion() {
	Path := _MWR_Bitmap()
	Notes := "", Bad := 0
	try {
		loop 300 {
			Handle := DllCall("User32\LoadImageW", "Ptr", 0, "Str", Path, "UInt", 0, "Int", 0, "Int", 0, "UInt", 0x10, "Ptr")
			Before := DllCall("User32\GetGuiResources", "Ptr", -1, "UInt", 0, "UInt")
			Deleted := DllCall("Gdi32\DeleteObject", "Ptr", Handle, "Int")
			After := DllCall("User32\GetGuiResources", "Ptr", -1, "UInt", 0, "UInt")
			Kind := DllCall("Gdi32\GetObjectType", "Ptr", Handle, "UInt")
			Info := Buffer(32, 0)
			Size := DllCall("Gdi32\GetObjectW", "Ptr", Handle, "Int", 32, "Ptr", Info, "Int")
			Again := DllCall("Gdi32\DeleteObject", "Ptr", Handle, "Int")
			if A_Index <= 3 || Kind != 0 {
				Bad += Kind != 0
				if Bad < 12
					Notes .= Format("#{} h={:X} del={} gdi={}>{} type={} obj={} w={} again={} | ", A_Index, Handle, Deleted, Before, After, Kind, Size, NumGet(Info, 4, "Int"), Again)
			}
		}
	} finally FileDelete(Path)
	AssertEqual("none", "bad=" . Bad . " " . Notes, "probe (clipboard-answers)")
}
Test("clipboard answers: probe of bitmap deletion (clipboard-answers)", _CBA_ProbeBitmapDeletion)

_CBA_CloseKeepsCriticalOfItsCaller() {
	_CBT_WithClipboard(_Body)
	_Body() {
		PreviousCritical := Critical("Off")
		try {
			AssertTrue(CB_OpenClipboardWithin(A_ScriptHwnd))
			Opened := true
			_CB_CloseBitmapPublication(&Opened, false, 0)
			AssertEqual(0, A_IsCritical, "the publication's Critical ends with it")
		} finally Critical(PreviousCritical)
	}
}
Test("clipboard answers: closing a publication restores Critical (clipboard-answers)", _CBA_CloseKeepsCriticalOfItsCaller)

_CBA_FailedProbeIsBusy() {
	_CBT_Isolate(_Body)
	_Body() {
		Answer := { Value: 0 }
		_MWT_Override(CB_TryOpenClipboard, _CBA_Fail, () => Answer.Value := CB_IsBusy())
		AssertEqual(1, Answer.Value, "a clipboard that cannot be probed is not free")
	}
}
Test("clipboard answers: a failed probe answers busy (clipboard-answers)", _CBA_FailedProbeIsBusy)

_CBA_FormatSearchReadsEachRun() {
	_CBT_WithClipboard(_Body)
	_Body() {
		Name := "clipboard_adapter_answers_field"
		Data := Buffer(64, 0)
		StrPut("alpha", Data, "UTF-16")
		StrPut("Needle", Data.Ptr + 12, "UTF-16")
		_CBT_PublishRaw(A_ScriptHwnd, [[_CBT_Format(Name), Data]])
		AssertTrue(CB_FormatContains(Name, "Needle"), "a later run is read from its first character")
		Locks := { Count: 0 }
		Count(Self, Hwnd, *) {
			Locks.Count += 1
			return Func.Prototype.Call.Call(Self, Hwnd)
		}
		_MWT_Override(CB_OpenClipboardWithin, Count,
			() => AssertFalse(CB_FormatContains("clipboard_adapter_answers_absent", "alpha")))
		AssertEqual(0, Locks.Count, "an absent format is answered without taking the clipboard")
	}
}
Test("clipboard answers: a format search reads each run whole (clipboard-answers)", _CBA_FormatSearchReadsEachRun)

_CBA_UnnamedHolderIsStillIdentified() {
	Window := Gui()
	try {
		Pid := DllCall("Kernel32\GetCurrentProcessId", "UInt")
		Info := 0
		_MWT_Override(ProcessGetName, _CBA_Fail, () => Info := _CB_DescribeClipboardWindow(Window.Hwnd))
		AssertEqual("pid " . Pid . " (name unavailable: the native query failed)", Info["label"])
		AssertEqual("", Info["process"])
	} finally Window.Destroy()
}
Test("clipboard answers: a holder whose name cannot be read keeps its number (clipboard-answers)",
	_CBA_UnnamedHolderIsStillIdentified)
