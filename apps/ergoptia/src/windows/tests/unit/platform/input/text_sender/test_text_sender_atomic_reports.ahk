; tests/unit/platform/input/text_sender/test_text_sender_atomic_reports.ahk

; ==============================================================================
; MODULE: TextSender atomic outputs, and what each side learns
; DESCRIPTION:
; An atomic output has an admission, a journal and a commit owned by its caller.
; What the caller hears and what the log keeps when one of them refuses or fails,
; and which requests count as atomic. The recorders are those of
; test_text_sender_output_guards.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0



; Sends "x" with the caller's own Hooks (name -> function) as one atomic output.
; @param Batch {Func|0} Stands in for the system's send.
; @returns {Map} "sent" (what went out), "ok", "error" and "log".
_TSAR_Send(Hooks, Batch := 0) {
	Opts := Map("mode", "direct", "atomic_input", true)
	for Name, Hook in Hooks
		Opts[Name] := Hook
	Results := [], Sent := []
	Text := _INTS_LogOf(() => Sent := _INTS_WithSender(
		() => TextSend("x", Opts, _INTS_Result.Bind(Results)), Batch))
	AssertEqual(1, Results.Length, "the caller hears the outcome once")
	return Map("sent", Sent, "ok", Results[1]["ok"], "error", Results[1]["error"], "log", Text)
}

_TSAR_Fails(Message, *) {
	throw Error(Message)
}

_TSAR_WhatIsAtomic() {
	for Name in ["admission", "atomic_prepare", "atomic_journal", "atomic_commit", "commit_failure"] {
		Results := []
		Sent := _INTS_WithSender(TextSend.Bind("x", Map("mode", "direct", Name, (*) => true),
			_INTS_Result.Bind(Results)))
		AssertEqual(0, Sent.Length, Name . " asks for an atomic output, which must be one batch")
		AssertFalse(Results[1]["ok"])
		AssertContains(Results[1]["error"], "requires the batch text mode")
	}
	AssertEqual(false, _TextSenderHasAtomicHooks(0), "no options, no hooks")
	AssertEqual(false, _TextSenderHasAtomicHooks(Map("admission", "text")), "a text is no hook")
	Results := []
	Sent := _INTS_WithSender(TextSend.Bind("x", 0, _INTS_Result.Bind(Results)))
	AssertEqual("x", Sent[1], "a send needs no options")
	AssertTrue(Results[1]["ok"])
	AssertEqual("", Results[1]["error"], "a text that went out has no error")
}
Test("text sender: each hook of a caller makes the output atomic (text-sender-atomic-reports)",
	_TSAR_WhatIsAtomic)

_TSAR_Admission() {
	Done := _TSAR_Send(Map("admission", "not a function", "atomic_commit", (*) => 0))
	AssertEqual(0, Done["sent"].Length, "an admission nobody can ask refuses")
	AssertFalse(Done["ok"])
	AssertEqual("output admission is not callable", Done["error"])
	Done := _TSAR_Send(Map("admission", _TSAR_Fails.Bind("the window is gone")))
	AssertEqual(0, Done["sent"].Length, "nothing is typed into a target nobody could check")
	AssertFalse(Done["ok"])
	AssertEqual("output admission failed: the window is gone", Done["error"])
	Reason := "an earlier refusal"
	AssertTrue(_TextSenderAdmissionCurrent(Map(), &Reason))
	AssertEqual("", Reason, "an admitted output has no reason to be refused")
}
Test("text sender: an output nobody can admit is not typed (text-sender-atomic-reports)", _TSAR_Admission)

_TSAR_CleanOutput() {
	Prepared := []
	Done := _TSAR_Send(Map("admission", (*) => true, "atomic_journal", (Entry) => (Prepared.Push(Entry), true)))
	AssertEqual("{Text}x", Done["sent"][1])
	AssertTrue(Done["ok"])
	AssertEqual("", Done["error"])
	AssertEqual("", Done["log"], "an output with nothing wrong reports nothing")
	AssertEqual(0, Prepared[1], "a journal nobody prepared receives nothing")
}
Test("text sender: a clean atomic output reports nothing (text-sender-atomic-reports)", _TSAR_CleanOutput)

_TSAR_Journal() {
	for Answer in [false, 0, "1", ""] {
		Done := _TSAR_Send(Map("atomic_journal", _TSAR_Answers.Bind(Answer)))
		AssertTrue(Done["ok"], "the text is on screen: it is never sent again")
		AssertEqual("output emitted but journal was invalidated", Done["error"])
		AssertContains(Done["log"], "[WARNING] [TextSender] direct-mode batch text output journal was invalidated")
	}
	Done := _TSAR_Send(Map("atomic_journal", _TSAR_Fails.Bind("no room")))
	AssertTrue(Done["ok"])
	AssertEqual("output emitted but journal commit failed: no room", Done["error"])
	AssertContains(Done["log"], "output journal commit failed after output was emitted: no room")
	AssertFalse(InStr(Done["log"], "invalidated"), "a journal that failed was not refused too")
	Done := _TSAR_Send(Map("atomic_prepare", _TSAR_Fails.Bind("no entry"),
		"atomic_journal", _TSAR_Fails.Bind("must not run")))
	AssertTrue(Done["ok"])
	AssertEqual("output emitted but journal preparation failed: no entry", Done["error"])
	AssertContains(Done["log"], "output journal preparation failed: no entry")
	AssertFalse(InStr(Done["log"], "must not run"), "an entry nobody prepared is not written")
}
_TSAR_Answers(Answer, *) {
	return Answer
}
Test("text sender: a journal that is not written is reported (text-sender-atomic-reports)", _TSAR_Journal)

_TSAR_Commit() {
	Reset := []
	Done := _TSAR_Send(Map("atomic_commit", _TSAR_Fails.Bind("bad state")))
	AssertTrue(Done["ok"])
	AssertEqual("output emitted but state commit failed: bad state", Done["error"])
	AssertFalse(InStr(Done["log"], "fail-safe"), "without a reset there is no reset to report")
	Done := _TSAR_Send(Map("atomic_commit", _TSAR_Fails.Bind("bad state"),
		"commit_failure", (Reason) => (Reset.Push(Reason), 0)))
	AssertEqual("bad state", Reset[1], "the reset learns why")
	AssertFalse(InStr(Done["log"], "fail-safe"), "a reset that worked is no error")
	Done := _TSAR_Send(Map("atomic_commit", _TSAR_Fails.Bind("bad state"),
		"commit_failure", _TSAR_Fails.Bind("reset refused")))
	AssertContains(Done["log"], "fail-safe reset failed: reset refused")
	Done := _TSAR_Send(Map("atomic_commit", _TSAR_Fails.Bind("bad state"),
		"commit_failure", (*) => _TSAR_Fails.Bind("no window")))
	AssertContains(Done["log"], "fail-safe finalizer failed: no window")
	AssertFalse(InStr(Done["log"], "fail-safe reset failed"))
	; An error that cannot even say what it is still asks for the reset.
	Unreadable(*) {
		Err := Error("unreadable")
		Err.DefineProp("Message", {get: _TSAR_Fails.Bind("no message")})
		throw Err
	}
	Reset := []
	Done := _TSAR_Send(Map("atomic_commit", Unreadable, "commit_failure", (Reason) => (Reset.Push(Reason), 0)))
	AssertEqual("no message", Reset.Length ? Reset[1] : "no reset")
	AssertEqual("output emitted but state commit failed: no message", Done["error"])
}
Test("text sender: a state left behind by an output is reset and reported (text-sender-atomic-reports)",
	_TSAR_Commit)

_TSAR_RefusedByTheSystem() {
	for Reason in ["the hook is busy", ""] {
		Done := _TSAR_Send(Map("admission", (*) => true), _TSAR_Fails.Bind(Reason))
		AssertFalse(Done["ok"])
		AssertEqual(Reason, Done["error"])
		AssertContains(Done["log"], "[ERROR] [TextSender] direct-mode batch text failed: " . Reason)
	}
}
Test("text sender: a text the system refuses is always reported (text-sender-atomic-reports)",
	_TSAR_RefusedByTheSystem)

_TSAR_Callback() {
	Heard := []
	_TextSenderInvokeCallback(_INTS_Result.Bind(Heard))
	AssertEqual(true, Heard[1]["ok"], "a completion is a success unless said otherwise")
	AssertEqual("", Heard[1]["error"])
	Text := _INTS_LogOf(() => _INTS_WithSender(
		() => TextSend("x", Map("mode", "direct"), _TSAR_Fails.Bind("the caller broke"))))
	AssertContains(Text, "[ERROR] [TextSender] completion callback threw: the caller broke")
}
Test("text sender: a caller that fails on the outcome is reported (text-sender-atomic-reports)", _TSAR_Callback)

_TSAR_Erasure() {
	for Row in [[0, "{Text}x"], [1, "{Backspace 1}{Text}x"], [3, "{Backspace 3}{Text}x"]] {
		Done := _TSAR_Send(Map("admission", (*) => true, "erase_before", Row[1]))
		AssertEqual(Row[2], Done["sent"][1], "the erasure and the text are one batch")
	}
	for Count in [-1, "3", 1.5] {
		Done := _TSAR_Send(Map("admission", (*) => true, "erase_before", Count))
		AssertEqual(0, Done["sent"].Length)
		AssertFalse(Done["ok"])
		AssertEqual("erase_before must be a non-negative integer.", Done["error"])
	}
	Done := _TSAR_Send(Map("erase_before", 2))
	AssertEqual(0, Done["sent"].Length, "without an admission the erasure could hit another field")
	AssertFalse(Done["ok"])
	AssertEqual("erasing before the text requires an atomic, admission-guarded output", Done["error"])
}
Test("text sender: an erasure goes with its text or not at all (text-sender-atomic-reports)", _TSAR_Erasure)

_TSAR_Finalizer() {
	Ran := []
	Done := _TSAR_Send(Map("atomic_commit", (*) => (*) => Ran.Push(1)))
	AssertEqual(1, Ran.Length, "what a commit leaves to do is done once")
	AssertEqual("", Done["log"])
	Done := _TSAR_Send(Map("atomic_commit", (*) => _TSAR_Fails.Bind("no window")))
	AssertTrue(Done["ok"], "the text is on screen: it is never sent again")
	AssertContains(Done["log"], "text finalizer failed: no window")
}
Test("text sender: what follows a commit may fail without the text (text-sender-atomic-reports)", _TSAR_Finalizer)
