; tests/unit/platform/input/text_sender/test_text_sender_clipboard_routes.ahk

; ==============================================================================
; MODULE: TextSender clipboard queue and choice of a route
; DESCRIPTION:
; Which way a text leaves by itself (typed, pasted or handed to Notepad), how the
; queue of pastes moves on, what happens at each stage a paste can fail at, and
; what the diagnostic records say. The recorders are those of
; test_text_sender_output_guards.ahk; the clock and the clipboard owner are stood
; in for where a test must see what was asked of them.
; What only a driver that just started shows runs in a process of its own,
; fixtures/platform_child_text_sender_fresh.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\platform_child.ahk



; Runs Body with some functions replaced.
; @param Doubles {Array} [function, stand-in] pairs; a stand-in takes the function first.
_TSCR_With(Doubles, Body) {
	try {
		for Double in Doubles
			Double[1].DefineProp("Call", {Call: Double[2]})
		return Body.Call()
	} finally {
		for Double in Doubles
			if Double[1].HasOwnProp("Call")
				Double[1].DeleteProp("Call")
	}
}

; Records every timer asked for, as "name period", and starts none.
_TSCR_Timers(Timers) {
	Note(Self, Callback, Period := 250, *) {
		Timers.Push(Map("fn", Callback, "period", Period))
	}
	return [SetTimer, Note]
}

; Runs Body with an empty, idle queue, and gives the previous one back.
_TSCR_OnIdleQueue(Body) {
	global _TEXT_CLIPBOARD_QUEUE, _TEXT_CLIPBOARD_BUSY, _TEXT_CLIPBOARD_OWNER_TOKEN
	Queue := _TEXT_CLIPBOARD_QUEUE, Busy := _TEXT_CLIPBOARD_BUSY, Owner := _TEXT_CLIPBOARD_OWNER_TOKEN
	try {
		_TEXT_CLIPBOARD_QUEUE := [], _TEXT_CLIPBOARD_BUSY := false, _TEXT_CLIPBOARD_OWNER_TOKEN := 0
		return Body.Call()
	} finally {
		if _TEXT_CLIPBOARD_OWNER_TOKEN
			CB_EndOwnedTransaction(_TEXT_CLIPBOARD_OWNER_TOKEN)
		_TEXT_CLIPBOARD_QUEUE := Queue, _TEXT_CLIPBOARD_BUSY := Busy, _TEXT_CLIPBOARD_OWNER_TOKEN := Owner
	}
}

; Runs Body with Exe as the application in front; "" when nobody can tell which it is.
_TSCR_InFront(Exe, Body) {
	return _TSCR_With([[OutputHostResolve, (*) => Map("Valid", Exe != "", "Exe", Exe)]], Body)
}

; Where TextSend's own choice sends Text when Exe is in front.
; @returns {Map} "route" ("typed", "pasted", "native" or "none"), "text" and "reported".
_TSCR_Route(Exe, Text, Mode := "auto") {
	Native := [], Timers := [], Found := Map("route", "none", "text", "")
	Choose() {
		global _TEXT_CLIPBOARD_QUEUE
		Typed := _INTS_WithSender(() => TextSend(Text, Map("mode", Mode), 0))
		if Typed.Length
			Found["route"] := "typed", Found["text"] := Typed[1]
		else if _TEXT_CLIPBOARD_QUEUE.Length
			Found["route"] := "pasted", Found["text"] := _TEXT_CLIPBOARD_QUEUE[1].Text
		else if Native.Length
			Found["route"] := "native", Found["text"] := Native[1]
	}
	Reported := _INTS_Observed(() => _TSCR_OnIdleQueue(() => _TSCR_InFront(Exe, () => _TSCR_With(
		[_TSCR_Timers(Timers), [_TextSenderQueueNative, (Self, Handed, *) => (Native.Push(Handed), true)]],
		Choose))))
	Found["reported"] := Reported.Length ? Reported[1] : ""
	Found["timers"] := Timers
	return Found
}

_TSCR_ChosenRoute() {
	Long := Format("{:01000}", 0)
	; [application in front, text, route, text handed over]
	Rows := [["notepad.exe", "abc", "native", "abc"],
		["editor.exe", "abc", "typed", "abc"],
		["editor.exe", Long, "typed", Long],
		["editor.exe", Long . "0", "pasted", Long . "0"],
		["editor.exe", "a`nb", "pasted", "a`r`nb"],
		["editor.exe", "a`r`nb", "pasted", "a`r`nb"],
		["discord.exe", Format("{:0101}", 0), "pasted", Format("{:0101}", 0)],
		["", Long, "typed", Long],
		["", Long . "0", "pasted", Long . "0"],
		["", "a`nb", "typed", "a`nb"]]
	for Index, Row in Rows {
		Found := _TSCR_Route(Row[1], Row[2])
		AssertEqual(Row[3], Found["route"], "row " . Index)
		AssertEqual(Row[4], Found["text"], "row " . Index)
		AssertEqual(Row[4], Found["reported"], "CapsWord learns of the text, row " . Index)
	}
}
Test("text sender: the application in front decides how a text is sent (text-sender-clipboard-routes)",
	_TSCR_ChosenRoute)

_TSCR_QueuedPaste() {
	Found := _TSCR_Route("editor.exe", "a`nb", "clipboard")
	AssertEqual("a`nb", Found["text"], "a caller that chose the paste gets its own text")
	AssertEqual(1, Found["timers"].Length)
	AssertTrue(Found["timers"][1]["fn"] == _TextSenderStartClipboard, "the paste starts off the keyboard thread")
	Assert(Found["timers"][1]["period"] < 0, "once")
}
Test("text sender: a paste is queued and started once (text-sender-clipboard-routes)", _TSCR_QueuedPaste)

; Starts Request as the head of the queue, with the paste itself stood in for.
; @returns {Map} "told" (the caller's outcomes), "pasted", "timers", "busy", "log".
_TSCR_Start(Request, Doubles := []) {
	Told := [], Pasted := [], Timers := [], Seen := Map()
	Request.Callback := _INTS_Result.Bind(Told)
	Paste(Self, Text, Saved, Callback, Opts) {
		global _TEXT_CLIPBOARD_BUSY, _TEXT_CLIPBOARD_OWNER_TOKEN
		Pasted.Push(Text)
		Seen["busy"] := _TEXT_CLIPBOARD_BUSY, Seen["owner"] := _TEXT_CLIPBOARD_OWNER_TOKEN
		Seen["driver_paste"] := CB_IsDriverPasteActive(), Seen["saved"] := Type(Saved)
	}
	Run() {
		global _TEXT_CLIPBOARD_QUEUE, _TEXT_CLIPBOARD_BUSY
		_TEXT_CLIPBOARD_QUEUE.Push(Request)
		_TextSenderStartClipboard()
		Seen["left"] := _TEXT_CLIPBOARD_QUEUE.Length
	}
	Seen["log"] := _INTS_LogOf(() => _TSCR_OnIdleQueue(() => _TSCR_With(
		[_TSCR_Timers(Timers), [_TextSendClipboard, Paste], Doubles*], Run)))
	Seen["told"] := Told, Seen["pasted"] := Pasted, Seen["timers"] := Timers
	return Seen
}

_TSCR_StartsThePaste() {
	Done := _TSCR_Start({Text: "abc", Opts: Map("admission", (*) => true)})
	AssertEqual("abc", Done["pasted"][1])
	AssertTrue(Done["busy"], "a second paste waits for this one")
	Assert(Done["owner"] != 0, "the paste owns the clipboard")
	AssertTrue(Done["driver_paste"], "the driver's own paste hides from its own paste actions")
	AssertEqual("ClipboardAll", Done["saved"], "every format of the user's copy is kept")
	AssertEqual(0, Done["told"].Length, "the outcome belongs to the paste")
	Done := _TSCR_Start({Text: "abc", Opts: Map("admission", (*) => false)})
	AssertEqual(0, Done["pasted"].Length, "the window changed while the text waited")
	AssertFalse(Done["told"][1]["ok"])
	AssertEqual("output admission rejected", Done["told"][1]["error"])
	AssertTrue(Done["timers"][1]["fn"] == _TextSenderFinishClipboard, "the queue moves on")
}
Test("text sender: the head of the queue is pasted if still admitted (text-sender-clipboard-routes)",
	_TSCR_StartsThePaste)

_TSCR_StartWaits() {
	global CB_RESTORE_RETRY_MS
	Done := _TSCR_Start({Text: "abc", Opts: 0}, [[CB_TryBeginOwnedTransaction, (*) => 0]])
	AssertEqual(0, Done["pasted"].Length)
	AssertEqual(1, Done["left"], "the text keeps its place")
	AssertEqual(1, Done["timers"].Length)
	AssertTrue(Done["timers"][1]["fn"] == _TextSenderStartClipboard)
	AssertEqual(-CB_RESTORE_RETRY_MS, Done["timers"][1]["period"], "it is tried again once")
	Done := _TSCR_Start({Text: "abc", Opts: 0}, [[CB_SaveAll, (*) => "__CB_SAVE_ERROR__"]])
	AssertEqual(0, Done["pasted"].Length, "a copy that cannot be kept is not replaced")
	AssertEqual("clipboard snapshot failed", Done["told"][1]["error"])
	AssertContains(Done["log"], "clipboard snapshot failed - skipping clipboard injection")
	Timers := []
	_TSCR_OnIdleQueue(() => _TSCR_With([_TSCR_Timers(Timers)], _TSCR_StartWhileBusy.Bind(Timers)))
}
_TSCR_StartWhileBusy(Timers) {
	global _TEXT_CLIPBOARD_QUEUE, _TEXT_CLIPBOARD_BUSY
	_TextSenderStartClipboard()
	AssertFalse(_TEXT_CLIPBOARD_BUSY, "an empty queue starts nothing")
	_TEXT_CLIPBOARD_BUSY := true
	_TEXT_CLIPBOARD_QUEUE.Push({Text: "abc", Callback: 0, Opts: 0})
	_TextSenderStartClipboard()
	AssertEqual(1, _TEXT_CLIPBOARD_QUEUE.Length, "a paste under way is waited for")
	AssertEqual(0, Timers.Length)
}
Test("text sender: a paste that cannot start waits or gives up aloud (text-sender-clipboard-routes)",
	_TSCR_StartWaits)

_TSCR_QueueMovesOn() {
	Timers := [], Told := []
	_TSCR_OnIdleQueue(() => _TSCR_With([_TSCR_Timers(Timers)], Finish))
	Finish() {
		global _TEXT_CLIPBOARD_QUEUE, _TEXT_CLIPBOARD_BUSY, _TEXT_CLIPBOARD_OWNER_TOKEN
		_TextSenderClipboardCompleted(_INTS_Result.Bind(Told))
		AssertEqual(true, Told[1]["ok"], "a completion is a success unless said otherwise")
		AssertEqual("", Told[1]["error"])
		AssertTrue(Timers[1]["fn"] == _TextSenderFinishClipboard)
		AssertEqual(-170, Timers[1]["period"], "the next paste waits until the copy is back")
		_TEXT_CLIPBOARD_BUSY := true
		_TextSenderFinishClipboard()
		AssertFalse(_TEXT_CLIPBOARD_BUSY)
		AssertEqual(1, Timers.Length, "an empty queue starts nothing")
		_TEXT_CLIPBOARD_QUEUE.Push({Text: "abc", Callback: 0, Opts: 0})
		_TextSenderFinishClipboard()
		AssertEqual(2, Timers.Length)
		AssertTrue(Timers[2]["fn"] == _TextSenderStartClipboard, "the next text starts")
		AssertEqual(-1, Timers[2]["period"], "at once, and once")
		Token := CB_TryBeginOwnedTransaction("text_sender", true)
		_TEXT_CLIPBOARD_OWNER_TOKEN := Token
		_TextSenderFinishClipboard()
		AssertEqual(false, CB_EndOwnedTransaction(Token), "the clipboard is free again")
	}
}
Test("text sender: the queue moves to the next text (text-sender-clipboard-routes)", _TSCR_QueueMovesOn)

_TSCR_FinishWaitsForTheCopy() {
	global CB_RESTORE_RETRY_MS
	Timers := []
	_TSCR_OnIdleQueue(() => _TSCR_With([_TSCR_Timers(Timers), [CB_HasRestoreDebtForOwner, (*) => true]], Finish))
	Finish() {
		global _TEXT_CLIPBOARD_OWNER_TOKEN
		_TEXT_CLIPBOARD_OWNER_TOKEN := CB_TryBeginOwnedTransaction("text_sender", true)
		_TextSenderFinishClipboard()
	}
	AssertEqual(1, Timers.Length)
	AssertEqual(-CB_RESTORE_RETRY_MS, Timers[1]["period"], "it comes back once to see")
}
Test("text sender: the queue waits for the user's copy to be back (text-sender-clipboard-routes)",
	_TSCR_FinishWaitsForTheCopy)

; One paste with some stages stood in for: what the caller hears, the log, the
; user's copy at the end and the timers asked for.
_TSCR_Paste(Opts, Doubles := [], Hook := 0, Batch := 0) {
	Timers := []
	Done := _TSCR_With([_TSCR_Timers(Timers), Doubles*], () => _TSPE_Owned("payload", Opts, Hook, Batch))
	Done["timers"] := Timers
	return Done
}

_TSCR_FailedStages() {
	NoReceipt(Self, Text, &Sequence) {
		A_Clipboard := Text, Sequence := 0
		return true
	}
	; [what fails, the caller's reason, the report, whether the user's copy comes back]
	Rows := [[[CB_WriteTextWithReceipt, (Self, Text, &Sequence) => (Sequence := 0, false)],
			"clipboard write failed", "[ERROR] [TextSender] TextSend: clipboard write failed", true],
		[[CB_WriteTextWithReceipt, NoReceipt],
			"clipboard ownership unavailable", "clipboard sequence is unavailable", false],
		[[ClipWait, (*) => false],
			"clipboard did not settle", "clipboard did not settle within 0.2", true],
		[[CB_AwaitPasteReaders, (*) => false],
			"clipboard reader kept the lock", "a clipboard reader kept the lock (", true]]
	for Row in Rows {
		Done := _TSCR_Paste(0, [Row[1]])
		AssertEqual(1, Done["results"].Length, Row[2])
		AssertEqual(false, Done["results"][1]["ok"], Row[2])
		AssertEqual(Row[2], Done["results"][1]["error"])
		AssertContains(Done["log"], Row[3])
		AssertEqual(0, Done["sent"].Length, Row[2] . ": nothing is pasted")
		AssertEqual(Row[4] ? "user content" : "payload", Done["clipboard"], Row[2])
	}
}
Test("text sender: each stage of a paste can fail aloud (text-sender-clipboard-routes)", _TSCR_FailedStages)

_TSCR_OvertakenPaste() {
	Done := _TSCR_Paste(0, , _INTS_At.Bind("write-ready", () => Suspend(true)))
	Suspend(false)
	AssertEqual("user content", Done["clipboard"], "a pause gives the copy back")
	Done := _TSCR_Paste(0, , _INTS_At.Bind("write-ready", _INTS_Supersede))
	AssertContains(Done["log"], "restore-skipped-generation", "the newer paste owns the copy")
	Done := _TSCR_Paste(0, , _INTS_At.Bind("write-ready", () => A_Clipboard := "user copy"))
	AssertContains(Done["log"], "[WARNING] [TextSender] TextSend: clipboard ownership changed before paste")
	AssertEqual("user copy", Done["clipboard"])
}
Test("text sender: an overtaken paste leaves the right copy (text-sender-clipboard-routes)", _TSCR_OvertakenPaste)

_TSCR_PasteOutcomes() {
	Atomic := Map("admission", (*) => true, "erase_before", 3)
	Before := _TEXT_CLIPBOARD_GENERATION
	Done := _TSCR_Paste(Atomic)
	AssertContains(Done["log"], "generation=" . (Before + 1) . ",", "the pastes are numbered one by one")
	AssertEqual("{Backspace 3}^v", Done["sent"][1], "the erasure and the paste are one batch")
	AssertTrue(Done["results"][1]["ok"])
	AssertEqual("", Done["results"][1]["error"])
	AssertContains(Done["log"], "write-ready: mode=clipboard")
	AssertContains(Done["log"], "erase_before=3")
	AssertContains(Done["log"], "primitive_returned=1", "the paste went out")
	AssertFalse(InStr(Done["log"], "send-refused"))
	Done := _TSCR_Paste(Map("admission", (*) => true, "atomic_commit", _TSAR_Fails.Bind("bad state")))
	AssertTrue(Done["results"][1]["ok"])
	AssertEqual("output emitted but state commit failed: bad state", Done["results"][1]["error"])
	AssertContains(Done["log"], "clipboard paste state commit failed")
	; [options, the caller's reason, the report]
	Rows := [[Map("admission", (*) => true), "injected send failure", "clipboard paste failed: injected send failure"],
		[0, "clipboard paste failed", "clipboard paste failed for '^v'"]]
	for Row in Rows {
		Done := _TSCR_Paste(Row[1], , , _INTS_Fail)
		AssertEqual(false, Done["results"][1]["ok"])
		AssertEqual(Row[2], Done["results"][1]["error"])
		AssertContains(Done["log"], Row[3])
		AssertContains(Done["log"], "Clipboard injection send-refused:")
		AssertContains(Done["log"], "primitive_returned=0")
		AssertFalse(InStr(Done["log"], "erase_before=1"), "no option erases nothing")
		AssertEqual("user content", Done["clipboard"], "a paste that did not go out gives the copy back")
	}
}
Test("text sender: a paste tells its caller how it ended (text-sender-clipboard-routes)", _TSCR_PasteOutcomes)

_TSCR_FirstPaste() {
	PlatformChildExpect("text_sender_fresh.ahk", "fresh", "pastes 0")
}
Test("text sender: a fresh driver has pasted nothing (text-sender-clipboard-routes)", _TSCR_FirstPaste)

_TSCR_CopyComesBack() {
	global _TEXT_CLIPBOARD_OWNER_TOKEN
	Paste := _TEXT_CLIPBOARD_GENERATION + 1
	Done := _TSCR_Paste(0)
	AssertEqual("payload", Done["clipboard"], "the window reads the text first")
	AssertEqual(1, Done["timers"].Length)
	AssertEqual(-150, Done["timers"][1]["period"], "then the copy comes back, once")
	Given := []
	_TSCR_With([[_TextSendRestoreClipboard, (Self, Args*) => Given.Push(Args)]], Done["timers"][1]["fn"])
	AssertEqual(1, Given.Length, "the timer gives one copy back")
	AssertTrue(Given[1][1] is ClipboardAll, "that of the user")
	AssertEqual(Paste, Given[1][2], "for this paste")
	AssertTrue(Given[1][3] > 0, "under the number the clipboard gave it")
	Asked := []
	Restore(Self, Args*) {
		Asked.Push(Args)
		return Asked.Length == 1
	}
	Text := _INTS_LogOf(() => _TSCR_With([[CB_RestoreOwnedAllEventually, Restore]], Give))
	Give() {
		global _TEXT_CLIPBOARD_GENERATION
		_TextSendRestoreClipboard("copy", _TEXT_CLIPBOARD_GENERATION, 7)
		_TextSendRestoreClipboard("copy", _TEXT_CLIPBOARD_GENERATION, 7)
		_TextSendForceRestoreClipboard("copy", _TEXT_CLIPBOARD_GENERATION)
	}
	AssertEqual("copy", Asked[1][1])
	AssertEqual(7, Asked[1][2], "a newer copy of the user is recognized by its number")
	AssertEqual("text_sender", Asked[1][4])
	AssertEqual(false, Asked[1][5], "the queue keeps the clipboard until it moves on")
	AssertEqual(false, Asked[1][6])
	AssertContains(Text, "Clipboard injection restore-owner-settled:")
	AssertContains(Text, "Clipboard injection restore-owner-pending:")
	AssertFalse(InStr(Text, "payload_units=1"), "a restore injects nothing")
	AssertFalse(InStr(Text, "erase_before=1"), "and erases nothing")
	AssertEqual(0, Asked[3][2], "a rollback without a number says so")
	AssertEqual("text_sender_force", Asked[3][4])
	AssertEqual(false, Asked[3][5])
	AssertEqual(true, Asked[3][6])
}
Test("text sender: the user's copy comes back after the paste (text-sender-clipboard-routes)", _TSCR_CopyComesBack)

_TSCR_DiagnosticReadings() {
	State := _TextSenderReadClipboardDiagnosticState(() => 0)
	AssertEqual("", State["window_class"], "no window, no class")
	AssertEqual("", State["control_class"])
	Held := ["Ctrl", "Alt"]
	Read() {
		return _TSCR_With([[GetKeyState, (Self, Key, Mode := "") => Mode == "P" && _TSCR_Has(Held, Key)],
			[CB_Read, (*) => 0]], () => _TextSenderReadClipboardDiagnosticState(() => 0))
	}
	State := Read()
	AssertEqual(5, State["physical"], "Ctrl counts 1 and Alt 4")
	AssertEqual(0, State["logical"])
	AssertEqual(-1, State["clipboard_units"], "a clipboard without text has no length")
	Held := ["Shift"]
	AssertEqual(2, Read()["physical"], "Shift counts 2")
}
_TSCR_Has(List, Wanted) {
	for Item in List
		if (Item == Wanted)
			return true
	return false
}
Test("text sender: the diagnostic reads fingers, window and clipboard (text-sender-clipboard-routes)",
	_TSCR_DiagnosticReadings)

_TSCR_DiagnosticDefaults() {
	Told := [], Timers := []
	State := Map("sequence", 1, "hwnd", 0, "pid", 0, "process_name", "", "window_class", "", "control_class", "",
		"logical", 0, "physical", 0, "clipboard_units", 0, "observed_tick", 0)
	_TextSenderClipboardDiagnostic("stage", 1, 0, 2, 3, , () => State, (Module, Text) => Told.Push(Text))
	AssertContains(Told[1], "primitive_returned=-1", "nothing was attempted yet")
	InCritical() {
		Previous := Critical("On")
		try _TextSenderClipboardDiagnostic("stage", 1, 0, 2, 3, , () => State, (Module, Text) => Told.Push(Text))
		finally Critical(Previous)
	}
	_TSCR_With([_TSCR_Timers(Timers)], InCritical)
	AssertEqual(1, Told.Length, "no window is read while the keyboard waits")
	AssertEqual(1, Timers.Length)
	Timers[1]["fn"].Call()
	AssertEqual(2, Told.Length, "the record comes later")
}
Test("text sender: a diagnostic waits for the keyboard to be free (text-sender-clipboard-routes)",
	_TSCR_DiagnosticDefaults)

_TSCR_FailedDiagnostic() {
	Timers := []
	Broken := [_TextSenderReadClipboardDiagnosticState, (*) => _TSAR_Fails("no window")]
	Record := () => _TextSenderTryClipboardDiagnostic("stage", 1, 0, 2, 3)
	InCritical() {
		Previous := Critical("On")
		try Record.Call()
		finally Critical(Previous)
	}
	Text := _INTS_LogOf(() => _TSCR_With([Broken], Record))
	AssertContains(Text, "[WARNING] [TextSender] Clipboard diagnostic stage failed (Error)")
	AssertEqual("", _INTS_LogOf(() => _TSCR_With([Broken, _TSCR_Timers(Timers)], InCritical)))
	AssertEqual(1, Timers.Length, "it is asked again off the critical section")
	Assert(Timers[1]["period"] < 0, "once")
	Text := _INTS_LogOf(() => _TSCR_With([Broken], Timers[1]["fn"]))
	AssertContains(Text, "Clipboard diagnostic stage failed (Error)", "a later failure is contained too")
	Text := _INTS_LogOf(() => _TSCR_With([[SetTimer, (*) => _TSAR_Fails("no timer")]], InCritical))
	AssertEqual("", Text, "nothing is written while the keyboard waits")
}
Test("text sender: a diagnostic that fails never stops an output (text-sender-clipboard-routes)",
	_TSCR_FailedDiagnostic)

_TSCR_Primitives() {
	PlatformChildExpect("text_sender_fresh.ahk", "primitives", "SendText a", "Send {b} in Event mode",
		"Send {b}{d} in Input mode", "mode Event", "SendEvent {c}", "InputHook L1 I1", "factory a hook", "GetKeyState LShift", "down 1")
}
Test("text sender: each output of a started driver reaches its own call (text-sender-clipboard-routes)",
	_TSCR_Primitives)

_TSCR_Alone() {
	PlatformChildExpect("text_sender_fresh.ahk", "alone", "host 0", "pastes 0", "pastes 0", "pastes 0", "pastes 1")
}
Test("text sender: without the hotstrings only a long text is pasted (text-sender-clipboard-routes)", _TSCR_Alone)
