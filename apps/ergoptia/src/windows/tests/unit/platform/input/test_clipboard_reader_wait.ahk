; tests/unit/platform/input/test_clipboard_reader_wait.ahk

; ==============================================================================
; MODULE: Paste Publication Against A Known Clipboard Reader
; DESCRIPTION:
; Windows wakes clipboard readers (explorer.exe, clipboard history) after every
; change. A second owned process holds the real lock the same way, so the
; SendInstant publication and its contention probe meet a reader on demand
; instead of depending on the desktop's. No sequence or holder is forged. The
; TextSend payload is checked for the same transient formats.
; ==============================================================================

#Requires AutoHotkey v2.0

; How long a released reader still holds the lock: long enough for the owner to be
; already waiting for it, whatever the bound is.
global _CRWT_LINGER_MS := 70

_CRWT_Done(State, Code, Output, ErrorText) {
	State.Calls += 1, State.Code := Code, State.Output := Output, State.ErrorText := ErrorText
}

; Tells a reader to let go; it closes the lock HoldMs later.
_CRWT_Release(Reader) {
	if IsObject(Reader) && !FileExist(Reader.Root . "\release")
		FileAppend("", Reader.Root . "\release")
}

; Gives the owner a bound no load can reach while a passing reader lets go: what
; is tested is that the owner waits for the reader, not that both keep time.
_CRWT_WithPatience(Body) {
	global CB_PASTE_READER_WAIT_MS, TEST_NATIVE_SETTLE_TIMEOUT_MS
	Saved := CB_PASTE_READER_WAIT_MS
	CB_PASTE_READER_WAIT_MS := TEST_NATIVE_SETTLE_TIMEOUT_MS
	try return Body.Call()
	finally CB_PASTE_READER_WAIT_MS := Saved
}

; Starts the known reader and returns once it holds the lock.
_CRWT_StartReader(HoldMs) {
	global _DriverDir, TEST_NATIVE_SETTLE_TIMEOUT_MS
	static Serial := 0
	Root := A_Temp . "\ergopti_clipboard_reader_" . A_ScriptHwnd . "_" . ++Serial . "_" . A_TickCount
	FSCreateDirectoryExclusiveStrict(Root)
	Reader := {Root: Root, Calls: 0, Code: -1, Output: "", ErrorText: "", Handle: 0, Hwnd: 0}
	Reader.Handle := ShellRunner_SpawnTreeOwned(A_AhkPath, ["/ErrorStdOut=UTF-8",
		_DriverDir . "\tests\fixtures\clipboard\reader_hold.ahk", Root, String(HoldMs),
		String(TEST_NATIVE_SETTLE_TIMEOUT_MS)], _CRWT_Done.Bind(Reader))
	AssertTrue(Reader.Handle.start(), "the known reader process must start")
	; The reader's own open wait runs inside this one under the same bound, so
	; this one leaves it room to report its own failure first.
	Started := A_TickCount
	while !FileExist(Root . "\held") && Reader.Calls == 0 && TickElapsed(Started) < 2 * TEST_NATIVE_SETTLE_TIMEOUT_MS {
		_SR_TreePoll()
		Sleep(1)
	}
	AssertTrue(FileExist(Root . "\held") != "", "the known reader must hold the lock: " . Reader.Output . Reader.ErrorText)
	Reader.Hwnd := Integer(TestReadPublished(Root . "\held", "UTF-8"))
	return Reader
}

_CRWT_FinishReader(Reader) {
	global TEST_NATIVE_SETTLE_TIMEOUT_MS
	if !IsObject(Reader)
		return
	_CRWT_Release(Reader)
	Started := A_TickCount
	while Reader.Calls == 0 && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS {
		_SR_TreePoll()
		Sleep(10)
	}
	if Reader.Calls == 0
		Reader.Handle.requestTerminate()
	AssertEqual(1, Reader.Handle.terminate(), "the known reader process must retire")
	AssertEqual(0, Reader.Code, "the known reader failed: " . Reader.Output . Reader.ErrorText)
	AssertContains(Reader.Output, "PASS clipboard reader hold")
	DirDelete(Reader.Root, true)
}

_CRWT_RequireIdleOwner() {
	AssertEqual(0, CBClipboardOwner.active.Count, "no other in-process clipboard transaction may run")
	AssertEqual(0, CBClipboardOwner.paste_transaction)
	AssertFalse(CBClipboardOwner.restore_debt is Map)
}

; Waits for the real restore service to put the user's clipboard back.
_CRWT_Settle() {
	Started := A_TickCount
	while (CBClipboardOwner.active.Count || CBClipboardOwner.paste_transaction
			|| CBClipboardOwner.restore_debt is Map) && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS {
		if CBClipboardOwner.restore_debt is Map
			CB_RetryRestoreDebt()
		Sleep(10)
	}
	_CRWT_RequireIdleOwner()
}

; Reads the published text and the DWORD of each transient marker.
_CRWT_ReadPublication() {
	global CB_TRANSIENT_FORMAT_NAMES
	AssertTrue(CB_OpenClipboardWithin(A_ScriptHwnd), "the test must read the publication under its own lock")
	try {
		Handle := DllCall("User32\GetClipboardData", "UInt", 13, "Ptr")
		AssertTrue(Handle != 0, "the publication must hold Unicode text")
		Pointer := DllCall("Kernel32\GlobalLock", "Ptr", Handle, "Ptr")
		try Text := StrGet(Pointer, "UTF-16")
		finally DllCall("Kernel32\GlobalUnlock", "Ptr", Handle)
		Markers := Map()
		for Name in CB_TRANSIENT_FORMAT_NAMES {
			MarkerFormat := DllCall("User32\RegisterClipboardFormatW", "Str", Name, "UInt")
			Data := DllCall("User32\GetClipboardData", "UInt", MarkerFormat, "Ptr")
			Markers[Name] := Data && DllCall("Kernel32\GlobalSize", "Ptr", Data, "UPtr") >= 4
				? NumGet(DllCall("Kernel32\GlobalLock", "Ptr", Data, "Ptr"), "UInt") : -1
			if Data
				DllCall("Kernel32\GlobalUnlock", "Ptr", Data)
		}
	} finally DllCall("User32\CloseClipboard", "Int")
	return {Text: Text, Markers: Markers}
}

/** The paste publication outwaits a reader shorter than its bound and marks itself transient. */
_CRWT_PublicationOutwaitsReader() {
	global CB_PASTE_READER_WAIT_MS, CB_TRANSIENT_FORMAT_NAMES
	_CRWT_RequireIdleOwner()
	Payload := "ergopti reader wait " . A_TickCount
	Token := CB_TryBeginPasteTransaction("clipboard_reader_wait_test")
	AssertTrue(Token > 0, "the test must own the real paste transaction")
	Reader := 0, Sequence := 0, Published := false, Captured := 0
	try {
		AssertTrue(CB_SavePlainSnapshot(Token, &Captured), "the real snapshot must bind the current generation")
		Reader := _CRWT_StartReader(_CRWT_LINGER_MS)
		AssertEqual(Reader.Hwnd, DllCall("User32\GetOpenClipboardWindow", "Ptr"),
			"the known reader must still hold the lock when the publication starts")
		_CRWT_Release(Reader)
		Published := _CRWT_WithPatience(() => CB_WritePlainSnapshot(Captured, Payload, &Sequence))
		AssertTrue(Published, "a reader that lets go within the bound must not refuse the paste publication")
		AssertTrue(Sequence > 0, "the outwaited publication must still authenticate its own sequence")
		Publication := _CRWT_ReadPublication()
		AssertEqual(Payload, Publication.Text)
		for Name in CB_TRANSIENT_FORMAT_NAMES
			AssertEqual(0, Publication.Markers[Name], "the transient payload must carry " . Name . " = 0")
	} finally {
		if Published && Sequence
			CB_RestorePlainSnapshotEventually(Captured["saved"], Sequence, Token, "clipboard_reader_wait_test")
		else if !CB_HasRestoreDebtForOwner(Token)
			CB_EndOwnedTransaction(Token)
		_CRWT_Settle()
		_CRWT_FinishReader(Reader)
	}
}
Test("Clipboard reader wait: the paste publication outwaits a passing reader (clipboard-reader-wait)",
	_CRWT_PublicationOutwaitsReader)

/** The TextSend payload (LLM, diagnostics) carries the same transient formats as the paste transport. */
_CRWT_TextReceiptMarksTransient() {
	global CB_TRANSIENT_FORMAT_NAMES
	_CRWT_RequireIdleOwner()
	Saved := CB_SaveAll()
	AssertFalse(Saved is String, "the test must snapshot the user's clipboard first")
	try {
		Payload := "ergopti text receipt " . A_TickCount
		Sequence := 0
		AssertTrue(CB_WriteTextWithReceipt(Payload, &Sequence), "the TextSend publication must succeed")
		AssertTrue(Sequence > 0, "the TextSend publication must authenticate its own sequence")
		Publication := _CRWT_ReadPublication()
		AssertEqual(Payload, Publication.Text)
		for Name in CB_TRANSIENT_FORMAT_NAMES
			AssertEqual(0, Publication.Markers[Name], "the TextSend payload must carry " . Name . " = 0")
		AssertEqual(Sequence, CB_GetSequenceNumber(), "reading the markers must not change the receipt")
	} finally AssertTrue(CB_RestoreAll(Saved), "the user's clipboard must be restored")
}
Test("Clipboard reader wait: the TextSend payload is marked transient (clipboard-reader-wait)",
	_CRWT_TextReceiptMarksTransient)

/** A reader holding past the bound still refuses the publication, within the bound. */
_CRWT_PublicationRefusesLongReader() {
	global CB_PASTE_READER_WAIT_MS
	_CRWT_RequireIdleOwner()
	Token := CB_TryBeginPasteTransaction("clipboard_reader_wait_test")
	AssertTrue(Token > 0, "the test must own the real paste transaction")
	Reader := 0, Sequence := 0, Published := false, Captured := 0
	try {
		AssertTrue(CB_SavePlainSnapshot(Token, &Captured), "the real snapshot must bind the current generation")
		Reader := _CRWT_StartReader(0)
		Started := A_TickCount
		Published := CB_WritePlainSnapshot(Captured, "ergopti long reader", &Sequence)
		Elapsed := TickElapsed(Started)
		AssertFalse(Published, "a reader holding past the bound must refuse the publication")
		AssertEqual(0, Sequence)
		AssertTrue(Elapsed >= CB_PASTE_READER_WAIT_MS, "the refusal must come after the bound (" . Elapsed . " ms)")
		AssertEqual(Reader.Hwnd, DllCall("User32\GetOpenClipboardWindow", "Ptr"),
			"the refusal must come before the reader lets go")
	} finally {
		if Published && Sequence
			CB_RestorePlainSnapshotEventually(Captured["saved"], Sequence, Token, "clipboard_reader_wait_test")
		else if !CB_HasRestoreDebtForOwner(Token)
			CB_EndOwnedTransaction(Token)
		_CRWT_FinishReader(Reader)
		_CRWT_Settle()
	}
}
Test("Clipboard reader wait: a reader past the bound refuses the publication in time (clipboard-reader-wait)",
	_CRWT_PublicationRefusesLongReader)

/** The contention probe answers idle once a passing reader closes, busy for a long one. */
_CRWT_BusyProbeOutwaitsReader() {
	global CB_PASTE_READER_WAIT_MS
	_CRWT_RequireIdleOwner()
	Reader := _CRWT_StartReader(_CRWT_LINGER_MS)
	try {
		AssertEqual(Reader.Hwnd, DllCall("User32\GetOpenClipboardWindow", "Ptr"),
			"the known reader must still hold the lock when the probe starts")
		_CRWT_Release(Reader)
		AssertFalse(_CRWT_WithPatience(CB_IsBusy), "a reader that lets go within the bound must not send SendInstant down the clipboard-free path")
	} finally _CRWT_FinishReader(Reader)
	Reader := _CRWT_StartReader(0)
	try {
		AssertTrue(CB_IsBusy(), "a reader holding past the bound keeps the clipboard busy")
		AssertEqual(Reader.Hwnd, DllCall("User32\GetOpenClipboardWindow", "Ptr"),
			"the probe must answer before the reader lets go")
	} finally _CRWT_FinishReader(Reader)
}
Test("Clipboard reader wait: the contention probe outwaits a passing reader (clipboard-reader-wait)",
	_CRWT_BusyProbeOutwaitsReader)

; Starts a reader that opens the lock when the clipboard changes to Payload,
; as explorer.exe or cbdhsvc do after every write, and returns once it listens.
_CRWT_StartWokenReader(Payload, HoldMs) {
	global _DriverDir, TEST_NATIVE_SETTLE_TIMEOUT_MS
	static Serial := 0
	Root := A_Temp . "\ergopti_clipboard_woken_" . A_ScriptHwnd . "_" . ++Serial . "_" . A_TickCount
	FSCreateDirectoryExclusiveStrict(Root)
	FileAppend(Payload, Root . "\payload", "UTF-8-RAW")
	Reader := {Root: Root, Calls: 0, Code: -1, Output: "", ErrorText: "", Handle: 0, Hwnd: 0}
	Reader.Handle := ShellRunner_SpawnTreeOwned(A_AhkPath, ["/ErrorStdOut=UTF-8",
		_DriverDir . "\tests\fixtures\clipboard\update_reader.ahk", Root, String(HoldMs),
		String(TEST_NATIVE_SETTLE_TIMEOUT_MS)], _CRWT_Done.Bind(Reader))
	AssertTrue(Reader.Handle.start(), "the woken reader process must start")
	Started := A_TickCount
	while !FileExist(Root . "\ready") && Reader.Calls == 0 && TickElapsed(Started) < 2 * TEST_NATIVE_SETTLE_TIMEOUT_MS {
		_SR_TreePoll()
		Sleep(1)
	}
	AssertTrue(FileExist(Root . "\ready") != "", "the woken reader must listen: " . Reader.Output . Reader.ErrorText)
	return Reader
}

; Waits until the woken reader reports that it holds the lock.
_CRWT_AwaitWokenHold(Reader) {
	global TEST_NATIVE_SETTLE_TIMEOUT_MS
	Started := A_TickCount
	while !FileExist(Reader.Root . "\held") && Reader.Calls == 0 && TickElapsed(Started) < 2 * TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(1)
	AssertTrue(FileExist(Reader.Root . "\held") != "", "the write must wake the reader: " . Reader.Output . Reader.ErrorText)
	Reader.Hwnd := Integer(TestReadPublished(Reader.Root . "\held", "UTF-8"))
}

_CRWT_FinishWokenReader(Reader) {
	global TEST_NATIVE_SETTLE_TIMEOUT_MS
	if !IsObject(Reader)
		return
	_CRWT_Release(Reader)
	Started := A_TickCount
	while Reader.Calls == 0 && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS {
		_SR_TreePoll()
		Sleep(10)
	}
	if Reader.Calls == 0
		Reader.Handle.requestTerminate()
	AssertEqual(1, Reader.Handle.terminate(), "the woken reader process must retire")
	AssertEqual(0, Reader.Code, "the woken reader failed: " . Reader.Output . Reader.ErrorText)
	AssertContains(Reader.Output, "PASS clipboard update reader")
	DirDelete(Reader.Root, true)
}

; One raw open, as an Edit control pastes: no retry.
_CRWT_SingleOpen() {
	if !DllCall("User32\OpenClipboard", "Ptr", A_ScriptHwnd, "Int")
		return false
	AssertTrue(DllCall("User32\CloseClipboard", "Int"), "the single open must close its own lock")
	return true
}

/** The paste chord waits out a reader the payload write woke, so the target's single open succeeds. */
_CRWT_PasteGateOutwaitsWokenReader() {
	global CB_PASTE_READER_WAIT_MS
	_CRWT_RequireIdleOwner()
	Payload := "ergopti woken reader " . A_TickCount
	Saved := CB_SaveAll()
	AssertFalse(Saved is String, "the test must snapshot the user's clipboard first")
	Reader := 0
	try {
		Reader := _CRWT_StartWokenReader(Payload, _CRWT_LINGER_MS)
		Sequence := 0
		AssertTrue(CB_WriteTextWithReceipt(Payload, &Sequence), "the payload publication must succeed")
		_CRWT_AwaitWokenHold(Reader)
		; This is the race: a Ctrl+V sent now meets the reader, and the target's
		; single open fails, so the paste is lost.
		AssertFalse(_CRWT_SingleOpen(), "the woken reader must hold the lock right after the write")
		_CRWT_Release(Reader)
		AssertTrue(_CRWT_WithPatience(CB_AwaitPasteReaders), "a reader that lets go within the bound must not refuse the paste")
		AssertTrue(DllCall("User32\GetOpenClipboardWindow", "Ptr") != Reader.Hwnd,
			"the paste chord must only follow the woken reader's close")
		AssertTrue(_CRWT_SingleOpen(), "the target's single open must succeed once the gate returns")
		AssertEqual(Sequence, CB_GetSequenceNumber(), "the reader must not change the payload")
	} finally {
		AssertTrue(CB_RestoreAll(Saved), "the user's clipboard must be restored")
		_CRWT_FinishWokenReader(Reader)
	}
}
Test("Clipboard reader wait: the paste chord outwaits a reader woken by the write (clipboard-reader-wait)",
	_CRWT_PasteGateOutwaitsWokenReader)

/** A woken reader holding past the bound refuses the paste within the bound. */
_CRWT_PasteGateRefusesLongWokenReader() {
	global CB_PASTE_READER_WAIT_MS
	_CRWT_RequireIdleOwner()
	Payload := "ergopti long woken reader " . A_TickCount
	Saved := CB_SaveAll()
	AssertFalse(Saved is String, "the test must snapshot the user's clipboard first")
	Reader := 0
	try {
		Reader := _CRWT_StartWokenReader(Payload, 0)
		AssertTrue(CB_WriteTextWithReceipt(Payload), "the payload publication must succeed")
		_CRWT_AwaitWokenHold(Reader)
		Started := A_TickCount
		AssertFalse(CB_AwaitPasteReaders(), "a reader holding past the bound must refuse the paste chord")
		Elapsed := TickElapsed(Started)
		AssertTrue(Elapsed >= CB_PASTE_READER_WAIT_MS - 20, "the refusal must come after the bound (" . Elapsed . " ms)")
		AssertEqual(Reader.Hwnd, DllCall("User32\GetOpenClipboardWindow", "Ptr"),
			"the refusal must come before the reader lets go")
	} finally {
		_CRWT_FinishWokenReader(Reader)
		AssertTrue(CB_RestoreAll(Saved), "the user's clipboard must be restored")
	}
}
Test("Clipboard reader wait: a woken reader past the bound refuses the paste chord (clipboard-reader-wait)",
	_CRWT_PasteGateRefusesLongWokenReader)

; The hosted desktop has programs that read each new clipboard content: the two
; cases of run 52206065209 (2026-12-28) that took one for their own failure.
_CRWT_ReaderIsNotOurLease() {
	Reader := 0
	try {
		_MWC_AuthenticationCloseFailureIsKept(Read)
		_CRWT_FinishReader(Reader)
		Reader := _CRWT_StartReader(_CRWT_LINGER_MS)
		_CBT_AssertReleased("the clipboard another program has open is not held by this one")
	} finally _CRWT_FinishReader(Reader)
	Read() {
		Reader := _CRWT_StartReader(_CRWT_LINGER_MS)
		_CRWT_Release(Reader)
	}
}
Test("clipboard reader wait: a program reading beside a case is not its failure (clipboard-reader-wait)", _CRWT_ReaderIsNotOurLease)
