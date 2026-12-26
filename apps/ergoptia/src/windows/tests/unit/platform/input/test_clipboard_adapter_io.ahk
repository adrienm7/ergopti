; tests/unit/platform/input/test_clipboard_adapter_io.ahk

; ==============================================================================
; MODULE: Clipboard Adapter Reads, Writes And Locks
; DESCRIPTION:
; The adapter's answers on the real clipboard: what is published, what a receipt
; may claim, and what a held lock refuses. The incoming clipboard is restored.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body on the real clipboard from an idle registry and restores it after.
_CBT_WithClipboard(Body) {
	_CBT_Isolate(_Body)
	_Body() {
		Original := CB_SaveAll()
		AssertFalse(Original is String, "setup: the incoming clipboard must be snapshotted")
		try Body.Call()
		finally {
			CBClipboardOwner.observer_active := false
			AssertTrue(CB_RestoreAll(Original), "the incoming clipboard must be restored")
		}
	}
}

; Publishes raw formats, given as [format, Buffer] pairs, owned by Hwnd.
_CBT_PublishRaw(Hwnd, Formats) {
	AssertTrue(CB_OpenClipboardWithin(Hwnd), "setup: publication lock")
	try {
		AssertTrue(DllCall("User32\EmptyClipboard", "Int"))
		for Pair in Formats {
			Handle := DllCall("Kernel32\GlobalAlloc", "UInt", 0x42, "UPtr", Pair[2].Size, "Ptr")
			Pointer := DllCall("Kernel32\GlobalLock", "Ptr", Handle, "Ptr")
			DllCall("Kernel32\RtlMoveMemory", "Ptr", Pointer, "Ptr", Pair[2], "UPtr", Pair[2].Size)
			DllCall("Kernel32\GlobalUnlock", "Ptr", Handle)
			AssertTrue(DllCall("User32\SetClipboardData", "UInt", Pair[1], "Ptr", Handle, "Ptr") != 0)
		}
	} finally DllCall("User32\CloseClipboard", "Int")
}

_CBT_Format(Name) {
	return DllCall("User32\RegisterClipboardFormatW", "Str", Name, "UInt")
}

_CBT_TextRoundTrip() {
	_CBT_WithClipboard(_Body)
	_Body() {
		CB_SetOwnershipObserverActive(true)
		Before := CB_GetSequenceNumber()
		AssertTrue(CB_Write("first value"))
		AssertTrue(CB_GetSequenceNumber() > Before)
		AssertEqual("first value", CB_Read())
		Saved := CB_Save()
		AssertEqual("first value", Saved)
		All := CB_SaveAll()
		AssertTrue(All is ClipboardAll)
		AssertTrue(CB_Restore("second value"))
		AssertEqual("second value", CB_Read())
		AssertTrue(CB_Restore(""))
		AssertEqual("", CB_Read())
		AssertEqual("", CB_Save())
		AssertTrue(CB_RestoreAll(All))
		AssertEqual("first value", CB_Read())
		Records := CBClipboardOwner.pending.Length
		AssertEqual(4, Records, "every adapter assignment reserves one notification")
		AssertFalse(CB_Restore("__CB_SAVE_ERROR__"))
		AssertFalse(CB_RestoreAll("__CB_SAVE_ERROR__"))
		AssertEqual("first value", CB_Read(), "a failed snapshot never overwrites the clipboard")
		AssertEqual(Records, CBClipboardOwner.pending.Length)
	}
}
Test("clipboard adapter: text and snapshot writes round-trip (clipboard-io)", _CBT_TextRoundTrip)

_CBT_DisplayReasons() {
	_CBT_WithClipboard(_Body)
	_Body() {
		Reason := "stale"
		AssertTrue(CB_Write("shown"))
		AssertEqual("shown", CB_ReadForDisplay(&Reason))
		AssertEqual("", Reason)
		AssertTrue(CB_Write(""))
		AssertEqual("", CB_ReadForDisplay(&Reason))
		AssertEqual("empty", Reason)
		Text := Buffer(StrPut("secret", "UTF-16"), 0)
		StrPut("secret", Text, "UTF-16")
		for Name in CB_TRANSIENT_FORMAT_NAMES {
			_CBT_PublishRaw(A_ScriptHwnd, [[13, Text], [_CBT_Format(Name), Buffer(4, 0)]])
			AssertEqual("", CB_ReadForDisplay(&Reason), "marked content is never shown: " . Name)
			AssertEqual("concealed", Reason)
		}
	}
}
Test("clipboard adapter: display reads explain what they withhold (clipboard-io)", _CBT_DisplayReasons)

_CBT_ImageFormats() {
	_CBT_WithClipboard(_Body)
	_Body() {
		AssertTrue(CB_Write("no picture"))
		AssertFalse(CB_HasImage())
		Header := Buffer(44, 0)
		NumPut("UInt", 40, "Int", 1, "Int", 1, "UShort", 1, "UShort", 32, Header)
		for Format in [8, 17] {
			Data := Header
			if Format == 17 {
				Data := Buffer(128, 0)
				NumPut("UInt", 124, "Int", 1, "Int", 1, "UShort", 1, "UShort", 32, Data)
			}
			_CBT_PublishRaw(A_ScriptHwnd, [[Format, Data]])
			AssertTrue(CB_HasImage(), "DIB format " . Format . " is an image")
		}
	}
}
Test("clipboard adapter: bitmap formats are recognised (clipboard-io)", _CBT_ImageFormats)

_CBT_FormatSearch() {
	_CBT_WithClipboard(_Body)
	_Body() {
		Name := "clipboard_adapter_io_field"
		Data := Buffer(64, 0)
		StrPut("alpha", Data, "UTF-16")
		StrPut("Needle Here", Data.Ptr + 12, "UTF-16")
		_CBT_PublishRaw(A_ScriptHwnd, [[_CBT_Format(Name), Data]])
		AssertTrue(CB_FormatContains(Name, "alpha"))
		AssertTrue(CB_FormatContains(Name, "dle He"), "a later run is searched too")
		AssertFalse(CB_FormatContains(Name, "needle"), "the search is case sensitive")
		AssertFalse(CB_FormatContains(Name, "absent"))
		AssertFalse(CB_FormatContains("clipboard_adapter_io_missing", "alpha"))
		_CBT_AssertLockFree("the search releases its lock")
		Full := Buffer(16, 0)
		Loop 8
			NumPut("UShort", Ord("a"), Full, 2 * (A_Index - 1))
		_CBT_PublishRaw(A_ScriptHwnd, [[_CBT_Format(Name), Full]])
		AssertTrue(CB_FormatContains(Name, "aaaaaaaa"), "an unterminated run is read to the end")
		_CBT_WhileOtherWindowHolds((Hwnd) => _Refused(Name))
		_Refused(Field) {
			global CB_NATIVE_OPEN_TIMEOUT_MS
			Saved := CB_NATIVE_OPEN_TIMEOUT_MS
			CB_NATIVE_OPEN_TIMEOUT_MS := 30
			try AssertFalse(CB_FormatContains(Field, "aaaa"), "an unreadable clipboard contains nothing")
			finally CB_NATIVE_OPEN_TIMEOUT_MS := Saved
		}
	}
}
Test("clipboard adapter: a named format is searched run by run (clipboard-io)", _CBT_FormatSearch)

_CBT_Receipts() {
	_CBT_WithClipboard(_Body)
	_Body() {
		CB_SetOwnershipObserverActive(true)
		Sequence := 0
		AssertTrue(CB_WriteTextWithReceipt("receipt text", &Sequence))
		AssertEqual(CB_GetSequenceNumber(), Sequence)
		AssertTrue(Sequence > 0)
		AssertEqual("receipt text", CB_Read())
		_CBT_AssertLockFree()
		Sequence := 9
		AssertTrue(CB_WriteTextWithReceipt("", &Sequence))
		AssertEqual(0, Sequence, "an empty publication is not owned")
		AssertEqual("", CB_Read())
		Receipt := CB_ClearWithReceipt()
		AssertEqual(CB_GetSequenceNumber(), Receipt["sequence"])
		AssertTrue(Receipt["sequence"] > 0)
		AssertEqual(0, DllCall("User32\CountClipboardFormats", "Int"))
		_CBT_AssertLockFree()
		AssertEqual(3, CBClipboardOwner.pending.Length, "each publication reserves one notification")
	}
}
Test("clipboard adapter: receipts name the publication's own sequence (clipboard-io)", _CBT_Receipts)

_CBT_HeldLockRefusesPublication() {
	_CBT_WithClipboard(_Body)
	_Body() {
		global CB_NATIVE_OPEN_TIMEOUT_MS
		AssertTrue(CB_Write("kept"))
		CB_SetOwnershipObserverActive(true)
		Saved := CB_NATIVE_OPEN_TIMEOUT_MS
		CB_NATIVE_OPEN_TIMEOUT_MS := 30
		try {
			_CBT_WhileOtherWindowHolds(_Held)
		} finally CB_NATIVE_OPEN_TIMEOUT_MS := Saved
		AssertEqual("kept", CB_Read())
		AssertEqual(0, CBClipboardOwner.pending.Length, "a refused publication reserves no notification")
		_Held(Hwnd) {
			Sequence := 4
			AssertFalse(CB_WriteTextWithReceipt("refused", &Sequence))
			AssertEqual(0, Sequence)
			AssertEqual(Hwnd, DllCall("User32\GetOpenClipboardWindow", "Ptr"))
		}
	}
}
Test("clipboard adapter: a held lock refuses the publication cleanly (clipboard-io)", _CBT_HeldLockRefusesPublication)

_CBT_TryOpenContract() {
	_CBT_Isolate(_Body)
	_Body() {
		for Hwnd in [0, "1", 1.5]
			AssertThrows(CB_TryOpenClipboard.Bind(Hwnd), "a lock needs a nonzero window")
		Borrowed := 3
		; One attempt loses to a program of the desktop reading the clipboard then.
		AssertTrue(_CBT_Eventually(() => CB_TryOpenClipboard(A_ScriptHwnd, &Borrowed)))
		AssertEqual(0, Borrowed)
		try {
			AssertFalse(CB_TryOpenClipboard(A_ScriptHwnd, &Borrowed), "a reopen grants no second close")
			AssertEqual(1, Borrowed)
		} finally DllCall("User32\CloseClipboard", "Int")
		_CBT_WhileOtherWindowHolds(_Held)
		_Held(Hwnd) {
			Borrowed := 3
			AssertFalse(CB_TryOpenClipboard(A_ScriptHwnd, &Borrowed))
			AssertEqual(0, Borrowed, "another window's lock is not borrowed")
		}
	}
}
Test("clipboard adapter: one native acquisition grants at most one close (clipboard-io)", _CBT_TryOpenContract)

_CBT_BoundedOpen() {
	_CBT_Isolate(_Body)
	_Body() {
		global CB_NATIVE_OPEN_TIMEOUT_MS
		Refusals := {Count: 0}
		Saved := CB_NATIVE_OPEN_TIMEOUT_MS
		CB_NATIVE_OPEN_TIMEOUT_MS := 80
		try {
			; A program of the desktop may read the clipboard at that instant: asked again.
			Begun := A_TickCount
			loop {
				Refusals.Count := 0
				Opened := CB_OpenClipboardWithin(A_ScriptHwnd, () => Refusals.Count += 1)
				if (Opened && !Refusals.Count) || TickElapsed(Begun) >= TEST_NATIVE_SETTLE_TIMEOUT_MS
					break
				if Opened
					DllCall("User32\CloseClipboard", "Int")
				Sleep(10)
			}
			AssertTrue(Opened)
			AssertEqual(0, Refusals.Count, "a free lock reports no refusal")
			Started := A_TickCount
			AssertFalse(CB_OpenClipboardWithin(A_ScriptHwnd, () => Refusals.Count += 1))
			AssertTrue(TickElapsed(Started) < 80, "a borrowed lock is answered at once")  ; host-bound: only time shows no wait happened
			AssertEqual(1, Refusals.Count)
			DllCall("User32\CloseClipboard", "Int")
			_CBT_WhileOtherWindowHolds(_Held)
		} finally CB_NATIVE_OPEN_TIMEOUT_MS := Saved
		_Held(Hwnd) {
			Started := A_TickCount
			AssertFalse(CB_OpenClipboardWithin(A_ScriptHwnd, () => Refusals.Count += 1))
			AssertTrue(TickElapsed(Started) >= 60, "another holder is waited for up to the bound")
			AssertTrue(TickElapsed(Started) < 900)  ; host-bound: the 80 ms bound, ten times over
			AssertEqual(2, Refusals.Count, "the refusal is reported once per call")
		}
	}
}
Test("clipboard adapter: the native open waits only up to its bound (clipboard-io)", _CBT_BoundedOpen)

_CBT_HolderDescription() {
	_CBT_Isolate(_Body)
	_Body() {
		Free := 0
		_CBT_Eventually(() => (Free := CB_DescribeClipboardHolder())["hwnd"] == 0)
		AssertEqual(0, Free["hwnd"])
		AssertEqual(0, Free["pid"])
		AssertEqual("", Free["process"])
		AssertEqual(0, Free["own"])
		AssertContains(Free["summary"], "no window holds the lock")
		_CBT_WhileOtherWindowHolds(_Held)
		_Held(Hwnd) {
			Info := CB_DescribeClipboardHolder()
			AssertEqual(Hwnd, Info["hwnd"])
			AssertEqual(DllCall("Kernel32\GetCurrentProcessId", "UInt"), Info["pid"])
			AssertEqual(1, Info["own"])
			AssertEqual(ProcessGetName(Info["pid"]), Info["process"])
			AssertContains(Info["summary"], "own_process=yes")
			AssertContains(Info["summary"], Format("hwnd=0x{:X}", Hwnd))
			AssertContains(Info["summary"], "data owner ")
		}
		Nothing := _CB_DescribeClipboardWindow(0)
		AssertEqual("none", Nothing["label"])
		Gone := Gui()
		DeadHwnd := Gone.Hwnd
		Gone.Destroy()
		Dead := _CB_DescribeClipboardWindow(DeadHwnd)
		AssertEqual("unknown (window gone)", Dead["label"])
		AssertEqual(0, Dead["own"])
	}
}
Test("clipboard adapter: the lock holder is identified (clipboard-io)", _CBT_HolderDescription)

_CBT_OwnHoldersNeverDelayPaste() {
	_CBT_Isolate(_Body)
	_Body() {
		AssertTrue(_CB_RefusalMayPass(), "a free lock may be taken")
		AssertTrue(_CBT_Eventually(() => !_CB_ForeignReaderHolds()))
		AssertTrue(CB_AwaitPasteReaders())
		_CBT_WhileOtherWindowHolds(_Window)
		_CBT_WhileHeld(0, _Windowless)
		_Window(Hwnd) {
			AssertFalse(_CB_ForeignReaderHolds(), "an own window is not a foreign reader")
			AssertFalse(_CB_RefusalMayPass(), "a caller lower on this stack will not release")
			Started := A_TickCount
			AssertTrue(CB_AwaitPasteReaders())
			AssertTrue(TickElapsed(Started) < CB_PASTE_READER_WAIT_MS)  ; host-bound: only time shows no wait happened
		}
		_Windowless() {
			AssertTrue(_CB_RefusalMayPass(), "a windowless holder may let go")
			AssertFalse(_CB_ForeignReaderHolds())
		}
	}
}
Test("clipboard adapter: own lock holders are not waited as readers (clipboard-io)", _CBT_OwnHoldersNeverDelayPaste)

; Closes a publication lock taken by this case and returns the receipt.
_CBT_CloseReceipt(Mutated, Transferred) {
	AssertTrue(CB_OpenClipboardWithin(A_ScriptHwnd), "setup: publication lock")
	Opened := true
	Receipt := _CB_CloseBitmapPublication(&Opened, Mutated, Transferred)
	AssertEqual(0, Opened, "the lease is always released")
	_CBT_AssertLockFree()
	return Receipt
}

_CBT_BitmapReceipt() {
	_CBT_WithClipboard(_Body)
	_Body() {
		_CBT_PublishRaw(A_ScriptHwnd, [])
		AssertEqual(0, _CBT_CloseReceipt(false, 0), "an unmutated clipboard is not claimed")
		AssertEqual(CB_GetSequenceNumber(), _CBT_CloseReceipt(true, 0),
			"our own emptied clipboard is claimed when no bitmap transferred")
		AssertEqual(0, _CBT_CloseReceipt(true, 12345), "a bitmap that is not there is not claimed")
		AssertTrue(CB_Write("filled"))
		AssertEqual(0, _CBT_CloseReceipt(true, 0), "a filled clipboard is not the emptied one")
		Other := Gui()
		try {
			_CBT_PublishRaw(Other.Hwnd, [])
			AssertEqual(0, _CBT_CloseReceipt(true, 0), "another owner's clipboard is not claimed")
		} finally Other.Destroy()
	}
}
Test("clipboard adapter: a bitmap receipt needs the exact publication (clipboard-io)", _CBT_BitmapReceipt)
