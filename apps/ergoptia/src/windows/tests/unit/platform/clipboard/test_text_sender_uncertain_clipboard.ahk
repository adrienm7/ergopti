; tests/unit/platform/input/test_text_sender_uncertain_clipboard.ahk

; ==============================================================================
; MODULE: TextSender with an uncertain clipboard
; DESCRIPTION:
; A clipboard injection types nothing when the clipboard may not hold the text it
; was asked to paste, tells its caller why, and gives the user's copy back. The
; clipboard is held in memory here: on the real one another program may keep the
; lock for a moment, and that moment would decide the result of the test. Also
; how texts asked together wait for each other, and which windows take one by paste.
; ==============================================================================

#Requires AutoHotkey v2.0



; Runs one paste over a clipboard held in memory, which starts with the user's copy.
; What Edit(Clip) returns replaces a part of it: rows of [Function, Answer].
; « later » is what the paste left for a timer.
_TSUC_Paste(Edit := 0, Batch := 0) {
	global _TEXT_CLIPBOARD_GENERATION
	Clip := { Text: "user content", Sequence: 1, Unproven: false, Lost: false }
	Put(Text) => (Clip.Text := Text, Clip.Sequence += 1)
	Write(_, Text, &Sequence := 0) {
		Put(Clip.Lost ? "" : Text)
		Sequence := Clip.Unproven ? 0 : Clip.Sequence
		return true
	}
	; Like the real one, it never covers a copy the user made since.
	Restore(Saved, Sequence, *) => Sequence == Clip.Sequence ? (Put(Saved), true) : true
	Done := Map("results", [], "later", [], "clip", Clip)
	Fakes := [[ClipWait, (*) => Clip.Text != ""], [CB_GetSequenceNumber, (*) => Clip.Sequence], [CB_AwaitPasteReaders, (*) => true],
		[CB_RestoreOwnedAllEventually, Restore], [_TextSenderTryClipboardDiagnostic, (*) => 0],
		[SetTimer, (Fn, Delay := 0, *) => Done["later"].Push([Fn, Delay])]]
	if Edit
		Fakes.Push(Edit(Clip)*)
	CB_WriteTextWithReceipt.DefineProp("Call", { Call: Write })
	try _HUI_With(Fakes, () => Done["sent"] := _INTS_WithSender(() => _TextSendClipboard("payload", "user content",
		_INTS_Result.Bind(Done["results"]), Map()), Batch))
	finally {
		CB_WriteTextWithReceipt.DeleteProp("Call")
		_TEXT_CLIPBOARD_GENERATION += 1
		Suspend(false)
	}
	return Done
}

; What happens between the write and Ctrl+V, the reason the caller hears and what
; the clipboard holds after. Each of these must type nothing: Ctrl+V would paste
; text that is not the one asked for.
_TSUC_NothingIsPastedWhenTheTextIsNotCertain() {
	Meanwhile(Act) => (Clip) => [[CB_AwaitPasteReaders, (*) => (Act(Clip), true)]]
	Supersede(*) {
		global _TEXT_CLIPBOARD_GENERATION += 1
	}
	for Row in [
		["the write cannot be proven", (Clip) => (Clip.Unproven := true, []), "ownership unavailable", ""],
		["the text never arrives", (Clip) => (Clip.Lost := true, []), "did not settle", "user content"],
		["another program reads for too long", (*) => [[CB_AwaitPasteReaders, (*) => false]], "kept the lock", "user content"],
		["a newer paste starts", Meanwhile(Supersede), "superseded", ""],
		["the user copies something", Meanwhile((Clip) => (Clip.Text := "copied meanwhile", Clip.Sequence += 1)), "changed before paste", "copied meanwhile"],
		["the driver was paused already", (*) => (Suspend(true), []), "suspended before clipboard injection", "user content"],
		["the driver is paused", Meanwhile((*) => Suspend(true)), "suspended before clipboard paste", "user content"],
	] {
		Done := _TSUC_Paste(Row[2])
		AssertEqual(0, Done["sent"].Length, Row[1] . ": nothing is typed")
		AssertEqual(1, Done["results"].Length, Row[1] . ": the caller hears it once")
		AssertFalse(Done["results"][1]["ok"], Row[1])
		AssertContains(Done["results"][1]["error"], Row[3], Row[1])
		if Row[4] != ""
			AssertEqual(Row[4], Done["clip"].Text, Row[1] . ": the clipboard")
	}
}
Test("text sender: nothing is pasted when the clipboard may not hold the text",
	_TSUC_NothingIsPastedWhenTheTextIsNotCertain)

; Expansions go through the clipboard in Notepad alone: an editor whose name looks
; like it, or a window that is not known for sure, keeps its own way.
_TSUC_OnlyNotepadTakesTextByPaste() {
	for Row in [["Notepad.exe", true, true], ["notepad++.exe", true, false], ["notepads.exe", true, false],
			["WINWORD.EXE", true, false], ["Notepad.exe", false, false]]
		AssertEqual(Row[3] ? 1 : 0, OutputHostTakesTextByPaste(Map("Valid", Row[2], "Exe", Row[1])) ? 1 : 0,
			Row[1] . (Row[2] ? "" : ", not known for sure"))
}
Test("text sender: only Notepad takes an expansion by paste", _TSUC_OnlyNotepadTakesTextByPaste)

; A paste Windows refuses is told to the caller, and the user's copy comes back.
_TSUC_RefusedPasteIsTold() {
	Done := _TSUC_Paste(0, _TSUC_Refuse)
	AssertEqual(1, Done["results"].Length)
	AssertFalse(Done["results"][1]["ok"])
	AssertContains(Done["results"][1]["error"], "clipboard paste failed")
	AssertEqual("user content", Done["clip"].Text)
}
_TSUC_Refuse(*) {
	throw Error("Windows refused the keys")
}
Test("text sender: a paste Windows refuses is told and gives the clipboard back", _TSUC_RefusedPasteIsTold)

; The application reads the clipboard after Ctrl+V: the user's copy comes back
; once it had the time, never at once, and never over a newer copy.
_TSUC_CopyComesBackAfterThePaste() {
	global TEXT_CLIPBOARD_RESTORE_DELAY_MS, _TEXT_CLIPBOARD_GENERATION
	for Newer in ["", "copied meanwhile"] {
		Done := _TSUC_Paste()
		AssertTrue(Done["results"][1]["ok"])
		AssertEqual("^v", _HUI_Join(Done["sent"]))
		AssertEqual("payload", Done["clip"].Text, "the application still has the text to read")
		AssertEqual(1, Done["later"].Length, "one restore waits")
		AssertEqual(-TEXT_CLIPBOARD_RESTORE_DELAY_MS, Done["later"][1][2], "for the time an application needs")
		if Newer != ""
			Done["clip"].Text := Newer, Done["clip"].Sequence += 1
		; The restore is due before any other paste starts.
		_TEXT_CLIPBOARD_GENERATION -= 1
		try _HUI_With([[CB_RestoreOwnedAllEventually, (Saved, Sequence, *) => Sequence == Done["clip"].Sequence ? (Done["clip"].Text := Saved, true) : true],
			[_TextSenderTryClipboardDiagnostic, (*) => 0]], Done["later"][1][1])
		finally _TEXT_CLIPBOARD_GENERATION += 1
		AssertEqual(Newer != "" ? Newer : "user content", Done["clip"].Text)
	}
}
Test("text sender: the user's copy comes back after the paste, not at once", _TSUC_CopyComesBackAfterThePaste)

; Texts asked together are pasted one by one, in their order, each with its own
; options: a second paste over the first would type its text twice and lose one.
_TSUC_OneTextAtATime() {
	global _TEXT_CLIPBOARD_QUEUE, _TEXT_CLIPBOARD_BUSY, _TEXT_CLIPBOARD_OWNER_TOKEN
	AssertEqual(0, CBClipboardOwner.active.Count, "fixture refuses a live clipboard owner")
	Saved := [_TEXT_CLIPBOARD_QUEUE, _TEXT_CLIPBOARD_BUSY, _TEXT_CLIPBOARD_OWNER_TOKEN]
	Pasted := [], Told := [], Timers := [], Done := 0
	Paste(Text, Copy, Callback, Opts) => (Pasted.Push(Text . "/" . Opts["for"]), Done := Callback)
	Body() {
		global _TEXT_CLIPBOARD_QUEUE := [], _TEXT_CLIPBOARD_BUSY := false, _TEXT_CLIPBOARD_OWNER_TOKEN := 0
		for Text in ["one", "two"]
			_TEXT_CLIPBOARD_QUEUE.Push({ Text: Text, Opts: Map("for", Text),
				Callback: ((Name, Ok, *) => Told.Push(Name . (Ok ? " ok" : " lost"))).Bind(Text) })
		_TextSenderStartClipboard()
		_TextSenderStartClipboard()
		AssertEqual("one/one", _HUI_Join(Pasted, " "), "the second waits for the end of the first")
		AssertTrue(_TEXT_CLIPBOARD_BUSY && Timers.Length == 0, "and leaves it alone, without trying again and again")
		Settle()
		AssertEqual("one/one two/two", _HUI_Join(Pasted, " "), "then it is its turn")
		Settle()
		AssertEqual("one ok,two ok", _HUI_Join(Told, ","), "each caller hears of its own text")
		AssertFalse(_TEXT_CLIPBOARD_BUSY, "and the queue is free")
	}
	; The paste ends, then every timer it armed runs.
	Settle() {
		Done.Call(true, "")
		while Timers.Length
			Timers.RemoveAt(1).Call()
	}
	try _HUI_With([[_TextSendClipboard, Paste], [SetTimer, (Fn, *) => Timers.Push(Fn)]], Body)
	finally {
		if _TEXT_CLIPBOARD_OWNER_TOKEN
			CB_EndOwnedTransaction(_TEXT_CLIPBOARD_OWNER_TOKEN)
		_TEXT_CLIPBOARD_QUEUE := Saved[1], _TEXT_CLIPBOARD_BUSY := Saved[2], _TEXT_CLIPBOARD_OWNER_TOKEN := Saved[3]
	}
}
Test("text sender: texts asked together are pasted one by one, in their order", _TSUC_OneTextAtATime)

; Ctrl+V without formatting: « reader gone, same window, what is sent ».
_TSUC_PlainPasteWaitsForItsWindow() {
	for Row in [[true, true, "^v"], [false, true, ""], [true, false, ""]] {
		Sent := []
		Answer := _HUI_With([[CB_AwaitPasteReaders, ((Gone, *) => Gone).Bind(Row[1])], [_SendInstantTargetCurrent, ((Same, *) => Same).Bind(Row[2])],
			[SendFinalResult, (Keys, *) => (Sent.Push(Keys), true)]], () => _GesturePastePlainSend(Map(), "^v"))
		AssertEqual(Row[3], _HUI_Join(Sent), "case " . A_Index)
		AssertEqual(Row[3] == "" ? 0 : 1, Answer ? 1 : 0, "case " . A_Index . ": the caller knows")
	}
}
Test("plain paste: nothing is sent to another window or while a program reads", _TSUC_PlainPasteWaitsForItsWindow)

; The paste without formatting puts plain text on the clipboard first. When the
; keys are refused, or Windows raises an error, the user's formatted copy must
; come back at once: no later step would do it.
_TSUC_PlainPasteGivesTheCopyBack() {
	_TSUC_PlainPaste("the keys were sent", (*) => true, "plain text")
	_TSUC_PlainPaste("the keys were refused", (*) => false, "formatted copy")
	_TSUC_PlainPaste("Windows raised an error", _TSUC_Refuse, "formatted copy")
}

; Runs the action with Send for its keys. Now is what the clipboard holds right
; after it; the restore that waits runs next.
_TSUC_PlainPaste(What, Send, Now) {
	Clip := { Text: "formatted copy" }, Ends := [], Later := []
	; These two write in their caller's variable: only the call itself can be replaced.
	CB_SavePlainSnapshot.DefineProp("Call", { Call: Save }), CB_WritePlainSnapshot.DefineProp("Call", { Call: Write })
	try _HUI_With([[_SendInstantCaptureAdmittedTarget, (*) => Map()], [_SendInstantTargetCurrent, (*) => true], [WinActive, (*) => 0],
		[CB_TryBeginPasteTransaction, (*) => 7], [CB_HasRestoreDebtForOwner, (*) => false], [CB_EndOwnedTransaction, (Token) => Ends.Push(Token)],
		[CB_Read, (*) => "plain text"], [CB_RestorePlainSnapshotEventually, Restore],
		[SetTimer, (Fn, *) => Later.Push(Fn)], [_GesturePastePlainSend, Send]], GesturePastePlain)
	finally CB_SavePlainSnapshot.DeleteProp("Call"), CB_WritePlainSnapshot.DeleteProp("Call")
	AssertEqual(Now, Clip.Text, What)
	AssertEqual(Later.Length ? 0 : 1, Ends.Length, What . ": the clipboard is free for the next paste")
	CB_RestorePlainSnapshotEventually.DefineProp("Call", { Call: (Self, Args*) => Restore(Args*) })
	try {
		for Fn in Later
			Fn.Call()
	} finally CB_RestorePlainSnapshotEventually.DeleteProp("Call")
	AssertEqual("formatted copy", Clip.Text, What . ": in the end")
	Save(Self, Token, &Capture) => (Capture := Map("saved", Clip.Text), true)
	Write(Self, Captured, Text, &Sequence) => (Clip.Text := Text, Sequence := 42, true)
	Restore(Saved, Sequence, Token, *) => (Sequence == 42 && Token == 7 ? Clip.Text := Saved : 0, true)
}
Test("plain paste: the user's formatted copy always comes back", _TSUC_PlainPasteGivesTheCopyBack)
