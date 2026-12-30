; tests/unit/platform/input/text_sender/test_text_sender_paste_endings.ahk

; ==============================================================================
; MODULE: TextSender paste endings and their records
; DESCRIPTION:
; How a clipboard injection ends when it cannot paste: the user's clipboard comes
; back and the caller hears why. Also what the diagnostic records say at each
; stage, that a pending snapshot is retried, and what a sustained press leaves in
; its transaction. The recorders are those of test_text_sender_output_guards.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0



; Runs one clipboard injection which holds the clipboard owner, as the FIFO
; does, and reports what happened before anything else could restore.
_TSPE_Owned(Text, Opts, Hook := 0, Batch := 0) {
	global _TEXT_CLIPBOARD_OWNER_TOKEN, _TEXT_CLIPBOARD_GENERATION
	Results := [], Sent := [], Log := [], After := [""]
	Saved := ClipboardAll()
	PreviousOwner := _TEXT_CLIPBOARD_OWNER_TOKEN
	Token := 0
	try {
		A_Clipboard := "user content"
		Token := CB_TryBeginOwnedTransaction("text_sender", true)
		Assert(Token != 0, "the test must hold the clipboard")
		_TEXT_CLIPBOARD_OWNER_TOKEN := Token
		Snapshot := ClipboardAll()
		Run() {
			Sent := _INTS_WithSender(() => _TextSendClipboard(Text, Snapshot,
				_INTS_Result.Bind(Results), Opts), Batch)
			After[1] := A_Clipboard
		}
		Log.Push(_INTS_LogOf(Run, Hook))
	} finally {
		_TEXT_CLIPBOARD_GENERATION += 1
		if Token
			CB_EndOwnedTransaction(Token)
		_TEXT_CLIPBOARD_OWNER_TOKEN := PreviousOwner
		A_Clipboard := Saved
	}
	return Map("results", Results, "sent", Sent, "log", Log[1], "clipboard", After[1])
}

_TSPE_RefusedPasteTellsTheCaller() {
	Opts := Map("admission", (*) => false)
	Done := _TSPE_Owned("payload", Opts)
	AssertEqual(1, Done["results"].Length, "the caller always hears the outcome")
	AssertFalse(Done["results"][1]["ok"])
	AssertContains(Done["results"][1]["error"], "admission rejected")
	AssertEqual("user content", Done["clipboard"])
}
Test("text sender: a paste refused at the last moment tells the caller and restores",
	_TSPE_RefusedPasteTellsTheCaller)

_TSPE_SentPasteIsRecorded() {
	Done := _TSPE_Owned("payload", Map())
	AssertTrue(Done["results"][1]["ok"])
	AssertContains(Done["log"], "Clipboard injection send-returned:")
}
Test("text sender: an emitted paste is recorded under its own stage", _TSPE_SentPasteIsRecorded)

_TSPE_SkippedRestoreCountsNoText() {
	global _TEXT_CLIPBOARD_GENERATION
	for Stage, Args in Map("restore-skipped-generation", [_TEXT_CLIPBOARD_GENERATION - 1, 42],
			"restore-skipped-sequence", [_TEXT_CLIPBOARD_GENERATION, 0]) {
		Text := _INTS_LogOf(_TSPE_Restore.Bind(Args[1], Args[2]))
		AssertContains(Text, "Clipboard injection " . Stage . ":")
		AssertContains(Text, "payload_units=0, erase_before=0",
			Stage . " injects and erases nothing")
	}
}
_TSPE_Restore(Generation, Sequence) {
	_TextSendRestoreClipboard("snapshot", Generation, Sequence, (*) => true, (*) => 0)
}
Test("text sender: a skipped restore records no payload", _TSPE_SkippedRestoreCountsNoText)

; A debt keeps the FIFO busy; once it is paid, the next request must start with
; no one calling the finisher again.
_TSPE_PendingSnapshotIsRetried() {
	global _TEXT_CLIPBOARD_OWNER_TOKEN, _TEXT_CLIPBOARD_BUSY, _TEXT_CLIPBOARD_QUEUE
	AssertEqual(0, CBClipboardOwner.active.Count, "fixture refuses a live clipboard owner")
	PreviousQueue := _TEXT_CLIPBOARD_QUEUE
	Token := 0
	try {
		_TEXT_CLIPBOARD_QUEUE := []
		Token := CB_TryBeginOwnedTransaction("text_sender", true)
		_TEXT_CLIPBOARD_OWNER_TOKEN := Token
		_TEXT_CLIPBOARD_BUSY := true
		CBClipboardOwner.restore_debt := Map("owner_token", Token)
		_TextSenderFinishClipboard()
		AssertTrue(_TEXT_CLIPBOARD_BUSY, "a pending snapshot keeps the queue")
		CBClipboardOwner.restore_debt := 0
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while _TEXT_CLIPBOARD_BUSY && A_TickCount < Deadline
			Sleep(10)
		AssertFalse(_TEXT_CLIPBOARD_BUSY, "the finisher comes back by itself")
		AssertEqual(0, _TEXT_CLIPBOARD_OWNER_TOKEN)
	} finally {
		SetTimer(_TextSenderFinishClipboard, 0)
		CBClipboardOwner.restore_debt := 0
		if Token
			CB_EndOwnedTransaction(Token)
		_TEXT_CLIPBOARD_OWNER_TOKEN := 0
		_TEXT_CLIPBOARD_BUSY := false
		_TEXT_CLIPBOARD_QUEUE := PreviousQueue
	}
}
Test("text sender: the queue comes back to a snapshot it could not yet restore",
	_TSPE_PendingSnapshotIsRetried)

_TSPE_PhysicalMaskFollowsTheKeys() {
	try {
		SendInput("{LCtrl down}{LShift down}")
		Expected := (GetKeyState("Ctrl", "P") ? 1 : 0) + (GetKeyState("Shift", "P") ? 2 : 0)
			+ (GetKeyState("Alt", "P") ? 4 : 0)
		AssertEqual(Expected, _TextSenderReadClipboardDiagnosticState()["physical"],
			"Ctrl counts 1, Shift 2 and Alt 4")
	} finally SendInput("{LShift up}{LCtrl up}")
}
Test("text sender: the diagnostic counts physical modifiers as it counts logical ones",
	_TSPE_PhysicalMaskFollowsTheKeys)

_TSPE_SustainedPressReportsNoRollback() {
	Transaction := {}
	Held := []
	_INTS_WithSender(() => Held.Push(TextPressKey(["LShift"], "Down", true, Transaction)))
	AssertTrue(Held[1])
	AssertEqual(1, Transaction.SentKeys.Length)
	Assert(Transaction.HasOwnProp("RollbackFailedKeys"), "the owner reads this list after every Down")
	AssertEqual(0, Transaction.RollbackFailedKeys.Length)
	AssertEqual("", Transaction.FailedKey)
}
Test("text sender: a sustained press that succeeds owes no release",
	_TSPE_SustainedPressReportsNoRollback)
