; tests/unit/platform/input/text_sender/test_text_sender_output_guards.ahk

; ==============================================================================
; MODULE: TextSender refusals, clipboard guards and what it reports
; DESCRIPTION:
; What a caller and the log learn when an output is refused, fails or is
; superseded, and what a queued clipboard injection keeps or gives back.
; ==============================================================================

#Requires AutoHotkey v2.0



; Runs Body and returns the log lines it wrote. Hook, when given, sees each line
; as it is written, which is how a test acts in the middle of an injection.
_INTS_LogOf(Body, Hook := 0) {
	global _LOGGER_TEST_SINK, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT, LOGGER_MIN_LEVEL
	State := _TLOG_CaptureLoggerState(), SavedSink := _LOGGER_TEST_SINK
	Lines := []
	try {
		LOGGER_MIN_LEVEL := "DEBUG", _LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		_LoggerRefreshFastFlags()
		LoggerSetTestSink((Line) => (Lines.Push(Line), Hook ? Hook.Call(Line) : 0))
		Body.Call()
	} finally {
		_LOGGER_TEST_SINK := SavedSink
		_TLOG_RestoreLoggerState(State)
	}
	Text := ""
	for Line in Lines
		Text .= Line . "`n"
	return Text
}

_INTS_Result(Results, Ok, ErrorMessage) {
	Results.Push(Map("ok", Ok, "error", ErrorMessage))
}

_INTS_Record(Sent, Keys) {
	Sent.Push(Keys)
}

_INTS_Fail(*) {
	throw Error("injected send failure")
}

; Runs Body with both send seams replaced; returns what reached the batch seam.
_INTS_WithSender(Body, Batch := 0) {
	global _AHK_SendBatch, _AHK_SendText
	SavedBatch := _AHK_SendBatch, SavedText := _AHK_SendText
	Sent := []
	try {
		_AHK_SendBatch := Batch ? Batch : _INTS_Record.Bind(Sent)
		_AHK_SendText := _INTS_Record.Bind(Sent)
		Body.Call()
	} finally {
		_AHK_SendBatch := SavedBatch, _AHK_SendText := SavedText
	}
	return Sent
}

_INTS_DiagnosticState() {
	Saved := ClipboardAll()
	try {
		A_Clipboard := "abc"
		SendInput("{LCtrl down}{LShift down}")
		State := _TextSenderReadClipboardDiagnosticState()
		Hwnd := WinExist("A")
		AssertEqual(Hwnd, State["hwnd"])
		AssertEqual(Hwnd ? WinGetPID("ahk_id " . Hwnd) : 0, State["pid"])
		AssertEqual(3, State["logical"], "Ctrl counts 1 and Shift 2")
		AssertEqual(3, State["clipboard_units"])
		Bare := _TextSenderReadClipboardDiagnosticState(() => 0)
		AssertEqual(0, Bare["pid"], "no active window, no process")
		AssertEqual("", Bare["process_name"])
	} finally {
		SendInput("{LShift up}{LCtrl up}")
		A_Clipboard := Saved
	}
	Text := _INTS_LogOf(() => _TextSenderTryClipboardDiagnostic("write-ready", 5, 0, 7, 18))
	AssertContains(Text, "primitive_returned=-1", "nothing was attempted yet")
}
Test("text sender: the clipboard diagnostic reports the target and held modifiers", _INTS_DiagnosticState)

_INTS_RightAltIsAlt() {
	Sent := _INTS_WithSender(() => (TextPressKey("a", ["ralt"]), TextPressKey("a", "ralt")))
	AssertEqual(2, Sent.Length)
	AssertEqual("!{a}", Sent[1])
	AssertEqual("!{a}", Sent[2])
}
Test("text sender: a named right Alt modifier sends Alt", _INTS_RightAltIsAlt)

_INTS_UnusableKeysAreLogged() {
	Sent := []
	Text := _INTS_LogOf(() => Sent := _INTS_WithSender(() => TextPressKey("Tab", ["bogus"])))
	AssertEqual("{Tab}", Sent[1], "the bare key is still pressed")
	AssertContains(Text, "is empty after normalization")
	Text := _INTS_LogOf(() => AssertEqual(false, TextPressKey("", "Down")))
	AssertContains(Text, "with an empty Key")
	Text := _INTS_LogOf(() => _INTS_WithSender(
		() => AssertEqual(false, TextPressKeyFed("Space")), _INTS_Fail))
	AssertContains(Text, "fed key press failed")
}
Test("text sender: a key it cannot send is reported under its own name", _INTS_UnusableKeysAreLogged)

_INTS_Direct(Results, Admission, Text := "etc.", Extra := 0) {
	Opts := Map("mode", "direct", "atomic_input", true, "admission", Admission)
	if Extra
		for Name, Value in Extra
			Opts[Name] := Value
	TextSend(Text, Opts, _INTS_Result.Bind(Results))
}

_INTS_AtomicOutcomes() {
	Results := [], Sent := []
	Text := _INTS_LogOf(() => Sent := _INTS_WithSender(() => _INTS_Direct(Results, (*) => true)))
	AssertEqual("{Text}etc.", Sent[1], "no erase_before erases nothing")
	AssertTrue(Results[1]["ok"])
	Text := _INTS_LogOf(() => _INTS_WithSender(() => _INTS_Direct(Results, _INTS_Fail)))
	AssertContains(Results[2]["error"], "output admission failed: injected send failure")
	Text := _INTS_LogOf(() => _INTS_WithSender(() => _INTS_Direct(Results, (*) => false)))
	AssertFalse(InStr(Text, "direct-mode batch text failed"), "a refusal is not a failure")
	Text := _INTS_LogOf(() => _INTS_WithSender(() => _INTS_Direct(Results, (*) => true), _INTS_Fail))
	AssertContains(Text, "direct-mode batch text failed: injected send failure")
	AssertFalse(Results[4]["ok"])
	Text := _INTS_LogOf(() => _INTS_WithSender(() => _INTS_Direct(Results, (*) => true, "x",
		Map("atomic_commit", _INTS_Fail))))
	AssertContains(Text, "state commit failed after output was emitted: injected send failure")
	AssertTrue(Results[5]["ok"], "emitted text is never reported as absent")
}
Test("text sender: an atomic output reports refusal, failure and commit damage apart",
	_INTS_AtomicOutcomes)

_INTS_RejectedTextKeepsCapsWord() {
	AssertTrue(_CWAO_SurvivesEmit(() => _INTS_WithSender(() => _INTS_Direct([], (*) => false))),
		"a delimiter that was never typed does not end CapsWord")
	AssertFalse(_CWAO_SurvivesEmit(() => _INTS_WithSender(() => _INTS_Direct([], (*) => true))),
		"the typed one does")
}
Test("text sender: a refused output leaves CapsWord on", _INTS_RejectedTextKeepsCapsWord)

_INTS_EmptyModeIsAuto() {
	global _TEXT_CLIPBOARD_QUEUE
	Saved := _TEXT_CLIPBOARD_QUEUE
	Long := Format("{:1001}", "x")
	try {
		_TEXT_CLIPBOARD_QUEUE := []
		Sent := _INTS_WithSender(() => TextSend(Long, Map("mode", ""), 0))
		SetTimer(_TextSenderStartClipboard, 0)
		AssertEqual(0, Sent.Length, "a long text is not typed")
		AssertEqual(1, _TEXT_CLIPBOARD_QUEUE.Length, "it waits for the paste")
	} finally
		_TEXT_CLIPBOARD_QUEUE := Saved
}
Test("text sender: an empty mode chooses the route like auto", _INTS_EmptyModeIsAuto)

; Runs one clipboard injection, letting Hook act on each log line; returns what
; the caller was told, the keys sent and what was logged.
_INTS_Inject(Hook := 0) {
	global _TEXT_CLIPBOARD_GENERATION
	Results := [], Log := [], Sent := []
	Saved := ClipboardAll()
	try {
		Log.Push(_INTS_LogOf(() => Sent := _INTS_WithSender(() => _TextSendClipboard(
			"payload", ClipboardAll(), _INTS_Result.Bind(Results), Map())), Hook))
	} finally {
		; Retire the delayed restore of this injection.
		_TEXT_CLIPBOARD_GENERATION += 1
		Suspend(false)
		A_Clipboard := Saved
	}
	return Map("results", Results, "sent", Sent, "log", Log[1])
}

_INTS_At(Needle, Action, Line) {
	if InStr(Line, Needle)
		Action.Call()
}

_INTS_Supersede() {
	global _TEXT_CLIPBOARD_GENERATION
	_TEXT_CLIPBOARD_GENERATION += 1
}

_INTS_ClipboardGuards() {
	Done := _INTS_Inject()
	AssertTrue(Done["results"][1]["ok"])
	AssertEqual("", Done["results"][1]["error"], "a clean paste reports no damage")
	AssertEqual("^v", Done["sent"][1])
	AssertContains(Done["log"], "erase_before=0", "no option erases nothing")
	Cases := [["clipboard ownership superseded", _INTS_Supersede],
		["clipboard ownership changed before paste", () => A_Clipboard := "user copy"],
		["driver suspended before clipboard paste", () => Suspend(true)]]
	for Index, Sample in Cases {
		Refused := _INTS_Inject(_INTS_At.Bind("write-ready", Sample[2]))
		AssertEqual(1, Refused["results"].Length, Sample[1])
		AssertFalse(Refused["results"][1]["ok"], Sample[1])
		AssertEqual(Sample[1], Refused["results"][1]["error"])
		AssertEqual(0, Refused["sent"].Length, Sample[1] . ": nothing may be pasted")
	}
}
Test("text sender: a paste overtaken or paused never reaches the window", _INTS_ClipboardGuards)

_INTS_SuspendedBeforeWrite() {
	Saved := ClipboardAll()
	Results := []
	try {
		A_Clipboard := "keep"
		Suspend(true)
		_TextSendClipboard("payload", ClipboardAll(), _INTS_Result.Bind(Results))
		Suspend(false)
		AssertEqual("keep", A_Clipboard, "a paused driver does not touch the clipboard")
		AssertFalse(Results[1]["ok"])
		AssertEqual("driver suspended before clipboard injection", Results[1]["error"])
	} finally {
		Suspend(false)
		A_Clipboard := Saved
	}
}
Test("text sender: a paused driver leaves the clipboard alone", _INTS_SuspendedBeforeWrite)

_INTS_HeldClipboardRefusesTheWrite() {
	Holder := Gui()
	Results := []
	try {
		Assert(DllCall("User32\OpenClipboard", "Ptr", Holder.Hwnd), "another window holds it")
		_TextSendClipboard("payload", "", _INTS_Result.Bind(Results))
	} finally {
		DllCall("User32\CloseClipboard")
		Holder.Destroy()
	}
	AssertFalse(Results[1]["ok"])
	AssertEqual("clipboard write failed", Results[1]["error"])
}
Test("text sender: a clipboard held by another window fails the paste", _INTS_HeldClipboardRefusesTheWrite)

_INTS_RestoreGuards() {
	global _TEXT_CLIPBOARD_GENERATION, _TEXT_CLIPBOARD_OWNER_TOKEN
	Saved := ClipboardAll()
	Restores := []
	try {
		Text := _INTS_LogOf(() => _TextSendRestoreClipboard("snapshot",
			_TEXT_CLIPBOARD_GENERATION, 0, (*) => Restores.Push(1), (*) => 0))
		AssertContains(Text, "restore-skipped-sequence")
		AssertEqual(0, Restores.Length, "an unknown ownership restores nothing")
		; A superseded rollback does nothing, even with no live clipboard owner.
		Owner := _TEXT_CLIPBOARD_OWNER_TOKEN
		_TEXT_CLIPBOARD_OWNER_TOKEN := -1
		try {
			_TextSendForceRestoreClipboard("snapshot", _TEXT_CLIPBOARD_GENERATION - 1)
			AssertThrows(() => _TextSendForceRestoreClipboard("snapshot", _TEXT_CLIPBOARD_GENERATION),
				"a current rollback requires a live owner")
		} finally
			_TEXT_CLIPBOARD_OWNER_TOKEN := Owner
	} finally
		A_Clipboard := Saved
}
Test("text sender: a stale or unowned restore leaves the clipboard", _INTS_RestoreGuards)

_INTS_QueueHeadWaitsForItsTurn() {
	global _TEXT_CLIPBOARD_QUEUE, _TEXT_CLIPBOARD_BUSY
	SavedQueue := _TEXT_CLIPBOARD_QUEUE, SavedBusy := _TEXT_CLIPBOARD_BUSY
	Token := CB_TryBeginOwnedTransaction("output guard test")
	try {
		Assert(Token != 0, "the test must hold the clipboard")
		_TEXT_CLIPBOARD_BUSY := false
		_TEXT_CLIPBOARD_QUEUE := [{Text: "first", Callback: 0, Opts: 0},
			{Text: "second", Callback: 0, Opts: 0}]
		_TextSenderStartClipboard()
		SetTimer(_TextSenderStartClipboard, 0)
		AssertEqual(2, _TEXT_CLIPBOARD_QUEUE.Length, "nothing is dropped")
		AssertEqual("first", _TEXT_CLIPBOARD_QUEUE[1].Text, "and the order is kept")
		AssertFalse(_TEXT_CLIPBOARD_BUSY)
	} finally {
		CB_EndOwnedTransaction(Token)
		_TEXT_CLIPBOARD_QUEUE := SavedQueue, _TEXT_CLIPBOARD_BUSY := SavedBusy
	}
}
Test("text sender: a queued paste waits while another owner holds the clipboard",
	_INTS_QueueHeadWaitsForItsTurn)

_INTS_UnreadableClipboardIsReported() {
	global _TEXT_CLIPBOARD_QUEUE, _TEXT_CLIPBOARD_BUSY
	SavedQueue := _TEXT_CLIPBOARD_QUEUE, SavedBusy := _TEXT_CLIPBOARD_BUSY
	Holder := Gui()
	Results := []
	try {
		_TEXT_CLIPBOARD_BUSY := false
		_TEXT_CLIPBOARD_QUEUE := [{Text: "first", Callback: _INTS_Result.Bind(Results), Opts: 0}]
		Assert(DllCall("User32\OpenClipboard", "Ptr", Holder.Hwnd), "another window holds it")
		_TextSenderStartClipboard()
		DllCall("User32\CloseClipboard")
		SetTimer(_TextSenderFinishClipboard, 0)
		_TextSenderFinishClipboard()
		AssertEqual(1, Results.Length, "the caller hears of it")
		AssertFalse(Results[1]["ok"])
		AssertEqual("clipboard snapshot failed", Results[1]["error"])
	} finally {
		DllCall("User32\CloseClipboard")
		Holder.Destroy()
		_TEXT_CLIPBOARD_QUEUE := SavedQueue, _TEXT_CLIPBOARD_BUSY := SavedBusy
	}
}
Test("text sender: an unreadable clipboard refuses the paste and tells the caller",
	_INTS_UnreadableClipboardIsReported)

_INTS_ModifierSpellings() {
	Sent := []
	Text := _INTS_LogOf(() => Sent := _INTS_WithSender(() => (TextPressKey("a", 0), TextPressKey("a", "Ctrl Shift"),
		TextPressKey("a", "Ctrl  Shift"))))
	AssertEqual(3, Sent.Length)
	AssertEqual("{a}", Sent[1], "a modifier that is not text adds no modifier")
	AssertEqual(Sent[2], Sent[3], "a doubled space is not a modifier")
	AssertFalse(InStr(Text, "unknown modifier token"), "and neither is reported as an unknown one")
}
Test("text sender: only named modifiers are pressed with a key (text-sender-modifiers)", _INTS_ModifierSpellings)

_INTS_PlainSuccessRunsNoFinalizer() {
	Results := []
	Text := _INTS_LogOf(() => _INTS_WithSender(() => _INTS_Direct(Results, (*) => true)))
	AssertTrue(Results[1]["ok"])
	AssertFalse(InStr(Text, "finalizer failed"), "an injection without a finalizer runs none")
}
Test("text sender: a success without a finalizer reports no finalizer failure (text-sender-finalizer)",
	_INTS_PlainSuccessRunsNoFinalizer)

_INTS_ShiftAlone() {
	try {
		SendInput("{LShift down}")
		AssertEqual(2, _TextSenderReadClipboardDiagnosticState()["logical"], "Shift alone counts 2")
	} finally SendInput("{LShift up}")
}
Test("text sender: the diagnostic names the held modifiers one by one (text-sender-diagnostic)", _INTS_ShiftAlone)

; Runs Body with the typed-output observer recorded; returns what it was told.
_INTS_Observed(Body) {
	Told := []
	CapsWordAutoOffObserveOutput.DefineProp("Call", {Call: (Self, Text) => Told.Push(Text)})
	try Body.Call()
	finally CapsWordAutoOffObserveOutput.DeleteProp("Call")
	return Told
}

_INTS_FailedTextIsNotTyped() {
	global _AHK_SendText
	Saved := _AHK_SendText
	Results := []
	try {
		_AHK_SendText := _INTS_Fail
		Told := _INTS_Observed(() => TextSend("abc", Map(), _INTS_Result.Bind(Results)))
		AssertFalse(Results[1]["ok"])
		AssertEqual(0, Told.Length, "text that never went out is not reported as typed")
		_AHK_SendText := (*) => 0
		Told := _INTS_Observed(() => TextSend("abc", Map(), _INTS_Result.Bind(Results)))
		AssertEqual(1, Told.Length)
		AssertEqual("abc", Told[1])
	} finally _AHK_SendText := Saved
}
Test("text sender: only text that went out is reported as typed (text-sender-report)", _INTS_FailedTextIsNotTyped)

_INTS_EraseAndNoCallback() {
	Sent := []
	Text := _INTS_LogOf(() => Sent := _INTS_WithSender(
		() => (AssertTrue(TextEraseChars(2), "an erase that went out succeeds"), TextSend("x", Map(), 0))))
	AssertEqual("{Backspace}", Sent[1])
	AssertEqual("{Backspace}", Sent[2])
	AssertFalse(InStr(Text, "callback"), "a send with no completion callback reports no callback failure")
}
Test("text sender: an erase succeeds and a send needs no callback (text-sender-erase)", _INTS_EraseAndNoCallback)
