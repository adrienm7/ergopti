; tests/unit/platform/clipboard/test_clipboard_refused_calls.ahk

; ==============================================================================
; MODULE: Clipboard Refused Calls
; DESCRIPTION:
; What the clipboard adapter answers when one call is refused: whose window holds
; the lock, a private mark that cannot be made, a read or a write while another
; window holds the clipboard, the kinds of picture, and the bounds of a search.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ The holder =======
; =============================
; =============================

; Windows' answers for a holder window of process Pid, 0 for a window already gone.
_CRC_Holder(Hwnd, Pid) {
	Owner(Args, *) {
		if Pid {
			Ref := Args[5]
			%Ref% := Pid
		}
		return { Value: 0 }
	}
	return Map("GetOpenClipboardWindow", (*) => { Value: Hwnd }, "GetWindowThreadProcessId", Owner)
}

_CRC_WhoHoldsTheLock() {
	; [window, process, a foreign reader holds it, a later attempt may pass]
	for Who in [[0, 0, false, true], [0x99, 4242, true, true], [0x99, 1, true, true], [0x99, 0, false, true]] {
		Answers := _CRC_Holder(Who[1], Who[2]), Label := "window " . Who[1] . " of process " . Who[2]
		AssertEqual(Who[3], _CRF_With(Answers, _CB_ForeignReaderHolds).Value, Label . ": a foreign reader")
		AssertEqual(Who[4], _CRF_With(Answers, _CB_RefusalMayPass).Value, Label . ": worth another attempt")
	}
	for Ask in [_CB_ForeignReaderHolds, _CB_RefusalMayPass, () => _CB_DescribeClipboardWindow(0)] {
		Outcome := _CRF_With(_CRC_Holder(0, 0), Ask)
		AssertEqual(0, _CRF_Asked(Outcome.Names, "GetWindowThreadProcessId"), "no window has no process, question " . A_Index)
		AssertEqual(0, _CRF_Asked(Outcome.Names, "GetCurrentProcessId"), "nor is it compared, question " . A_Index)
	}
	Outcome := _CRF_With(_CRC_Holder(0x99, 4242), CB_DescribeClipboardHolder)
	AssertEqual(0, Outcome.Value["own"], "another process's window is not this one's")
	AssertEqual(4242, Outcome.Value["pid"])
	AssertContains(Outcome.Value["summary"], "own_process=no")
	Told := 0
	_MWT_Override(ProcessGetName, _CRC_Unnamed, () => Told := _CRF_With(_CRC_Holder(0x99, 4242), CB_DescribeClipboardHolder))
	AssertContains(Told.Value["summary"], "process=pid 4242 (name unavailable: no such process) own")
}
_CRC_Unnamed(*) {
	throw Error("no such process.")
}
Test("clipboard refused calls: the holder of the lock is told apart by its process (refused-calls)",
	_CRC_WhoHoldsTheLock)





; =====================================
; =====================================
; ======= 2/ Private payloads =========
; =====================================
; =====================================

_CRC_AnUnknownMarkHidesTheText() {
	_CBT_WithClipboard(_Body)
	_Body() {
		AssertTrue(CB_Write("maybe a secret"))
		Reason := ""
		Outcome := _CRF_With(Map("RegisterClipboardFormatW", (*) => { Value: 0 }), () => CB_ReadForDisplay(&Reason))
		AssertEqual("", Outcome.Value, "a text that may be private is not shown")
		AssertEqual("unreadable", Reason)
	}
}
Test("clipboard refused calls: a text whose privacy cannot be read is not shown (refused-calls)",
	_CRC_AnUnknownMarkHidesTheText)

_CRC_ARefusedMarkSaysWhy() {
	_CBT_WithClipboard(_Body)
	_Body() {
		Outcome := _CRF_With(Map("SetClipboardData", (Args, Nth) => Nth == 2 ? _CPF_Refuse() : 0),
			() => CB_WriteTextWithReceipt("payload"))
		AssertFalse(Outcome.Value)
		AssertEqual(1, _MWT_Count(Outcome.Lines, "[ERROR] [Clipboard]",
			"The transient text publication failed: " . RTrim(OSError(5).Message, ".")), "with Windows' own reason")
	}
}
Test("clipboard refused calls: a refused private mark says Windows' reason (refused-calls)", _CRC_ARefusedMarkSaysWhy)

_CRC_AnUnlockableBlockIsNotPublished() {
	_CBT_WithClipboard(_Body)
	_Body() {
		AssertTrue(CB_Write("kept"))
		Seen := [], Previous := Critical("On")
		try {
			Outcome := _CRF_With(Map("GlobalLock", (*) => { Value: 0 }), () => CB_WriteTextWithReceipt("payload"))
			AssertTrue(A_IsCritical != 0, "the caller's own state is kept")
			Critical("Off")
			_CRF_With(Map("EmptyClipboard", (*) => (Seen.Push(A_IsCritical), { Value: 0 })),
				() => CB_WriteTextWithReceipt("payload"))
		} finally Critical(Previous)
		AssertFalse(Outcome.Value)
		AssertEqual(0, _MWT_Count(Outcome.Lines, "[ERROR]"), "a refusal answered is no failure to log")
		AssertTrue(Seen[1] != 0, "the clipboard is emptied uninterrupted")
		AssertEqual("kept", CB_Read())
	}
}
Test("clipboard refused calls: a block that cannot be written publishes nothing (refused-calls)",
	_CRC_AnUnlockableBlockIsNotPublished)





; ======================================
; ======================================
; ======= 3/ A clipboard in use ========
; ======================================
; ======================================

_CRC_AHeldClipboardIsAnswered() {
	_CBT_WithClipboard(_Body)
	_Body() {
		AssertTrue(CB_Write("held"))
		CB_SetOwnershipObserverActive(true)
		_CBT_WhileOtherWindowHolds((Hwnd) => _Held())
		AssertEqual("held", CB_Read())
		_Held() {
			Told := CB_Read()
			AssertTrue(Told is String && Told == "", "a clipboard that cannot be read shows no text")
			for Write in [CB_Write, CB_Restore] {
				Answer := Write("over it")
				AssertTrue(Answer is Integer && Answer == 0, "a write that failed is no success")
				AssertEqual(0, CBClipboardOwner.pending.Length, "and is no change of the driver's")
			}
		}
	}
}
Test("clipboard refused calls: a clipboard in use answers a read and a write (refused-calls)",
	_CRC_AHeldClipboardIsAnswered)

_CRC_APlainTextIsASnapshotToo() {
	_CBT_WithClipboard(_Body)
	_Body() {
		AssertTrue(CB_RestoreAll("a text snapshot"), "only the failed snapshot is refused")
		AssertEqual("a text snapshot", CB_Read())
	}
}
Test("clipboard refused calls: a text is restored as a snapshot (refused-calls)", _CRC_APlainTextIsASnapshotToo)

_CRC_RaisedQueriesAnswerNothing() {
	Outcome := _CRF_With(Map("GetClipboardSequenceNumber", _CRF_Raise), CB_GetSequenceNumber)
	AssertTrue(Outcome.Value is Integer && Outcome.Value == 0, "no sequence")
	Outcome := _CRF_With(Map("IsClipboardFormatAvailable", _CRF_Raise), CB_HasImage)
	AssertTrue(Outcome.Value is Integer && Outcome.Value == 0, "no picture")
	for Present in [2, 8, 17, 3, 9, 18, 13] {
		Outcome := _CRF_With(Map("IsClipboardFormatAvailable",
			((Wanted, Args, *) => { Value: Args[3] == Wanted }).Bind(Present)), CB_HasImage)
		AssertEqual(A_Index <= 3, Outcome.Value != 0, "format " . Present . " alone")
	}
}
Test("clipboard refused calls: a bitmap and both device-independent kinds are pictures (refused-calls)",
	_CRC_RaisedQueriesAnswerNothing)





; ===================================
; ===================================
; ======= 4/ Files and fields =======
; ===================================
; ===================================

_CRC_APictureKeepsItsSize() {
	Loaded := []
	Outcome := _CRF_With(Map("LoadImageW", (Args, *) => (Loaded := [Args[3], Args[5], Args[7], Args[9], Args[11], Args[13]],
		{ Value: 0 })), () => CB_WriteBitmapFile("C:\staged.bmp"))
	AssertFalse(Outcome.Value)
	AssertEqual("0,C:\staged.bmp,0,0,0,16", _NIL_Join(Loaded), "a bitmap, of the size its file has")
}
Test("clipboard refused calls: a staged picture is loaded at its own size (refused-calls)", _CRC_APictureKeepsItsSize)

_CRC_AFailedPictureIsFreedBeforeTheLog() {
	Path := _MWR_Bitmap(), Order := []
	Freed := _MSC_Target("gdi32", "DeleteObject")
	Refuse := (*) => _CRF_Raise()
	try _MWT_Override(LoggerError, (*) => Order.Push("log"), () => _MWT_Override(_CB_PublishLoadedBitmap, Refuse,
		() => _MSC_Recorded(DllCall, () => CB_WriteBitmapFile(Path), (Args) => _MSC_Is(Args, Freed) ? Order.Push("free") : 0)))
	finally FileDelete(Path)
	AssertEqual("free,log", _NIL_Join(Order), "the picture is released once, before anything can fail in the log")
}
Test("clipboard refused calls: a picture that failed is freed before it is logged (refused-calls)",
	_CRC_AFailedPictureIsFreedBeforeTheLog)

_CRC_ARefusedPictureCancelsNoOther() {
	_CBT_WithClipboard(_Body)
	_Body() {
		CB_SetOwnershipObserverActive(true)
		Path := _MWR_Bitmap(), SavedId := CBClipboardOwner.mutation_id
		try {
			; The first reservation of a session carries the number 1.
			CBClipboardOwner.mutation_id := 0
			AssertTrue(CB_Write("first"))
			AssertFalse(CB_WriteBitmapFile(Path, , () => 0), "an admission that says no")
			_MWT_Override(CB_OpenClipboardWithin, (*) => false, () => AssertFalse(CB_WriteBitmapFile(Path)))
			AssertEqual(1, CBClipboardOwner.pending.Length, "the refusal reserved nothing and cancels nothing")
		} finally {
			CBClipboardOwner.mutation_id := SavedId
			FileDelete(Path)
		}
	}
}
Test("clipboard refused calls: a refused picture cancels no earlier change (refused-calls)",
	_CRC_ARefusedPictureCancelsNoOther)

; A second run cut by the end of the field, with more text behind it in memory.
_CRC_ASearchStopsWithTheField() {
	_CBT_WithClipboard(_Body)
	_Body() {
		Name := "clipboard_refused_calls_field"
		Data := Buffer(64, 0)
		StrPut("abcd", Data, "UTF-16")
		StrPut("xxxxxxxxxxxneedle", Data.Ptr + 10, "UTF-16")
		_CBT_PublishRaw(A_ScriptHwnd, [[_CBT_Format(Name), Data]])
		AssertTrue(CB_FormatContains(Name, "needle"), "control: the whole field holds it")
		; Windows says the field ends after 16 characters, before the word.
		Outcome := _CRF_With(Map("GlobalSize", (*) => { Value: 32 }), () => CB_FormatContains(Name, "needle"))
		AssertFalse(Outcome.Value, "a run is read to the end of the field, not beyond")
		Outcome := _CRF_With(Map("GlobalSize", (*) => { Value: 32 }), () => CB_FormatContains(Name, "xxx"))
		AssertTrue(Outcome.Value, "and up to it")
		Outcome := _CRF_With(Map("GlobalSize", (*) => { Value: 0 }), () => CB_FormatContains(Name, ""))
		AssertEqual(0, Outcome.Err, "a field without content is not searched at all")
		AssertFalse(Outcome.Value)
	}
}
Test("clipboard refused calls: a search stops where the field does (refused-calls)", _CRC_ASearchStopsWithTheField)

_CRC_ALockNeedsAWindow() {
	Err := _MWT_Thrown(() => CB_TryOpenClipboard(0))
	AssertTrue(Err is ValueError)
	AssertEqual("An independent clipboard lock requires a nonzero HWND.", Err.Message)
}
Test("clipboard refused calls: a lock without a window is named (refused-calls)", _CRC_ALockNeedsAWindow)
