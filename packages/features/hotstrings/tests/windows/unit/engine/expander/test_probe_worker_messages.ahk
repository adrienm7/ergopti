; tests/unit/hotstrings/engine/expander/test_probe_worker_messages.ahk

; ==============================================================================
; MODULE: Messages of the Probe Worker
; DESCRIPTION:
; What the driver believes of a message another process sends it: that a worker is
; ready, the answer to the question under way, the caret that moved. Anything
; malformed, too long, late or from another window changes nothing; an answer is
; used only for the field, and the text, it was asked about.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ The raw message =======
; ==================================
; ==================================

; Sends the driver Text as another process would; Bytes says how long it claims to
; be, its end mark included.
_HUW_Send(Hwnd, Tag, Text, Bytes := "", Receiver := A_ScriptHwnd) {
	Data := Buffer(2 * StrLen(Text) + 2, 0), Message := Buffer(3 * A_PtrSize, 0)
	StrPut(Text, Data, "UTF-16")
	NumPut("UPtr", Tag, Message, 0), NumPut("UInt", Bytes == "" ? Data.Size : Bytes, Message, A_PtrSize), NumPut("Ptr", Data.Ptr, Message, 2 * A_PtrSize)
	return _HUW_Ask(UIASW_OnCopyData, Hwnd, Message.Ptr, 0x4A, Receiver)
}

_HUW_Reads() {
	Desk := _HUW_Desk(), Heard := (Name) => (Args*) => (Desk.Calls.Push(Name . " " . _HUI_Join(Args)), 1)
	_HUW_With(Desk, () => _HUI_With([[UIASW_OnWorkerReady, Heard("ready")], [_UIASW_OnCaretPush, Heard("caret")]], Body))
	Body() {
		global UIASW_CARET_PUSH_TAG, UIASW_CARET_PUSH_MAX_BYTES
		AssertSameText("1", _HUW_Send(42, 0, "713"))
		AssertSameText("ready 42|713|74|" . A_ScriptHwnd, _HUW_Told(Desk))
		AssertSameText("1", _HUW_Send(42, 0, "713", 6))
		AssertSameText("ready 42|71|74|" . A_ScriptHwnd, _HUW_Told(Desk), "nothing is read past what it says")
		Padded := Format("{:31}", 7)
		AssertSameText("1", _HUW_Send(42, 0, Padded))
		AssertSameText("ready 42|7|74|" . A_ScriptHwnd, _HUW_Told(Desk), "64 bytes at most")
		AssertSameText("0", _HUW_Send(42, 0, Padded . " ", 65))
		AssertSameText("0", _HUW_Send(42, 0, "seven"), "no number")
		AssertSameText("0", _HUW_Send(42, 0, "7", 1), "no whole character")
		AssertSameText("0", _HUW_Send(42, 0, "7", , A_ScriptHwnd + 1), "sent to another window")
		AssertSameText("0", _HUW_Ask(UIASW_OnCopyData, 42, 0, 0x4A, A_ScriptHwnd), "no message")
		Empty := Buffer(3 * A_PtrSize, 0)
		NumPut("UInt", 8, Empty, A_PtrSize)
		AssertSameText("0", _HUW_Ask(UIASW_OnCopyData, 42, Empty.Ptr, 0x4A, A_ScriptHwnd), "no text")
		AssertSameText("", _HUW_Told(Desk))
		AssertSameText("1", _HUW_Send(42, UIASW_CARET_PUSH_TAG, "abc"))
		AssertSameText("1", _HUW_Send(42, UIASW_CARET_PUSH_TAG, "abc", 6))
		AssertSameText("1", _HUW_Send(42, UIASW_CARET_PUSH_TAG, "abc", 2), "an empty text is a text")
		AssertSameText("caret 42|abc / caret 42|ab / caret 42|", _HUW_Told(Desk))
		Longest := _HUW_Long(UIASW_CARET_PUSH_MAX_BYTES // 2 - 1)
		AssertSameText("1", _HUW_Send(42, UIASW_CARET_PUSH_TAG, Longest))
		AssertSameText("caret 42|" . Longest, _HUW_Told(Desk))
		AssertSameText("0", _HUW_Send(42, UIASW_CARET_PUSH_TAG, Longest . "1", UIASW_CARET_PUSH_MAX_BYTES + 1))
		AssertSameText("", _HUW_Told(Desk), "too long to be a caret")
	}
}
Test("probe worker: a message is read within its size (probe-worker-messages)", _HUW_Reads)

_HUW_Answers() {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		State := Desk.State, Got := 0
		End(Status, Context, Result) {
			Got := Result
			Desk.Calls.Push("told " . Status)
		}
		Good := "ok`n11`n22`nsome`ntext"
		_HUW_Running(Desk)
		AssertSameText("0", _HUW_Send(42, 3, Good), "nothing was asked")
		_HUW_Pending(Desk, End)
		AssertSameText("0", _HUW_Send(43, 3, Good), "another window")
		AssertSameText("0", _HUW_Send(42, 2, Good), "an earlier question")
		AssertSameText("0", _HUW_Send(42, 3, "nonsense"))
		AssertSameText("", _HUW_Told(Desk))
		AssertTrue(IsObject(State.pending), "the question is still asked")
		AssertSameText("1", _HUW_Send(42, 3, Good))
		AssertSameText("timer 0 / told ok", _HUW_Told(Desk))
		AssertSameText("ok|11|22|some`ntext", _HUI_Join([Got["Status"], Got["Hwnd"], Got["Control"], Got["Text"]]))
		AssertTrue(IsObject(State.handle) && State.worker_generation == 7, "the worker is kept")
		_HUW_Pending(Desk, End)
		AssertSameText("1", _HUW_Send(42, 3, Good, 2 * StrLen(Good)))
		AssertSameText("some`ntex", Got["Text"], "read within its size")
		Head := "ok`n1`n2`n", Longest := Head . _HUW_Long(20000 - 1 - StrLen(Head))
		_HUW_Pending(Desk, End)
		AssertSameText("0", _HUW_Send(42, 3, Longest . "1", 40001), "40000 bytes at most")
		AssertSameText("1", _HUW_Send(42, 3, Longest))
		AssertEqual(20000 - 1 - StrLen(Head), StrLen(Got["Text"]))
		AssertEqual(0, Desk.Peeked, "no other thread can end the question while it is looked up")
	}
}
Test("probe worker: an answer ends the question it answers (probe-worker-messages)", _HUW_Answers)

_HUW_Payloads() {
	for Status in ["ok", "empty", "no_text_pattern", "no_url", "denied", "stale", "failed"] {
		Read := UIASW_ParsePayload(Status . "`n123`n45`n")
		AssertSameText(Status . "|123|45|", _HUI_Join([Read["Status"], Read["Hwnd"], Read["Control"], Read["Text"]]))
		AssertEqual(4, Read.Count)
	}
	for Payload in ["", "ok", "ok`n1", "ok`n1`n2", "OK`n1`n2`na", "`n1`n2`na", "maybe`n1`n2`na", "ok`none`n2`na", "ok`n1`ntwo`na", "ok`n`n2`na"]
		AssertSameText("0", UIASW_ParsePayload(Payload) . "", "row " . A_Index)
	AssertSameText("a`n`nb", UIASW_ParsePayload("ok`n1`n2`na`n`nb")["Text"], "a text of several lines")
}
Test("probe worker: an answer names its field before its text (probe-worker-messages)", _HUW_Payloads)

_HUW_CaretTexts() {
	for Row in [["caret`n1`n0`n2`nabc", "0|ab|c|1|0"], ["caret`n0`n1`n3`nabc", "0|abc||0|1"], ["caret`n0`n0`n0`na`nb", "0||a`nb|0|0"], ["caret`n0`n0`n0`n", "0|||0|0"]] {
		Read := UIASW_ParseCaretText(Row[1])
		AssertSameText(Row[2], _HUI_Join([Read["selected"], Read["before"], Read["after"], Read["cut_before"], Read["cut_after"]]))
	}
	Read := UIASW_ParseCaretText("selected")
	AssertTrue(Read.Count == 1 && Read["selected"] == true, "a selection is only named")
	for Payload in ["Selected", "caret`n0`n0`n4`nabc", "caret`n0`n0`nx`nabc", "a caret`n0`n0`n1`nabc"]
		AssertSameText("0", UIASW_ParseCaretText(Payload) . "", "row " . A_Index)
}
Test("probe worker: the text at the caret comes in two halves (probe-worker-messages)", _HUW_CaretTexts)





; ===================================
; ===================================
; ======= 2/ A caret followed =======
; ===================================
; ===================================

_HUW_Follows() {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		State := Desk.State, Follower := (*) => 0
		_HTRR_Refuses("TypeError", "needs a consumer", () => UIASW_FollowCaret(5, 50), "nobody to tell")
		for Wrong in ["50", 1.5, 0, -1]
			_HTRR_Refuses("ValueError", "positive interval", UIASW_FollowCaret.Bind(Follower, Wrong), "no such interval")
		AssertTrue(!IsObject(State.follow_fn) && State.follow_generation == 0)
		AssertSameText("0", _HUW_Ask(UIASW_UnfollowCaret), "nobody follows")
		_HUW_Running(Desk)
		AssertSameText("0", _HUW_Ask(_UIASW_PostFollow), "a worker that was never asked to")
		State.handle := 0
		UIASW_FollowCaret(Follower, 1)
		AssertSameText("", _HUW_Told(Desk), "no worker to tell yet")
		AssertTrue(State.follow_fn == Follower && State.follow_interval_ms == 1 && State.follow_generation == 1)
		AssertSameText("", UIASW_CaretFeed(), "nothing feeds the caret yet")
		_HUW_Running(Desk)
		AssertSameText("7:1", UIASW_CaretFeed())
		UIASW_FollowCaret(Follower, 50)
		AssertSameText("follow 42|2|50", _HUW_Told(Desk))
		AssertSameText("7:2", UIASW_CaretFeed(), "another subscription, another feed")
		AssertSameText("1", _HUW_Ask(UIASW_UnfollowCaret))
		AssertSameText("follow 42|3|0", _HUW_Told(Desk))
		AssertTrue(!IsObject(State.follow_fn) && State.follow_generation == 3)
		AssertSameText("", UIASW_CaretFeed())
		Desk.Follows := 5
		AssertSameText("1", _HUW_Ask(_UIASW_PostFollow))
		Desk.Follows := false, _HUW_Told(Desk)
		AssertSameText("0", _HUW_Ask(_UIASW_PostFollow))
		AssertSameText("follow 42|3|0 / warn", _HUW_Told(Desk), "a refusal is said")
		State.follow_post_fn := (Args*) => (Desk.Calls.Push("port " . _HUI_Join(Args)), true)
		AssertSameText("1", _HUW_Ask(_UIASW_PostFollow))
		AssertSameText("port 42|3|0", _HUW_Told(Desk))
	}
}
Test("probe worker: the caret is followed while someone asks for it (probe-worker-messages)", _HUW_Follows)

_HUW_Pushes() {
	global UIASW_FOLLOW_PROTOCOL_VERSION
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		State := Desk.State, Got := 0, Protocol := UIASW_FOLLOW_PROTOCOL_VERSION, Good := Protocol . "`n3`n-11`n22`n1`n2"
		Worker := _HUW_Running(Desk)
		State.follow_fn := (Caret) => Got := Caret, State.follow_generation := 3
		AssertSameText("1", _HUW_Ask(_UIASW_OnCaretPush, 42, Good))
		AssertTrue(Got.Count == 3 && Got["Hwnd"] == -11 && Got["Control"] == 22 && Got["Text"] == "1`n2")
		AssertSameText("1", _HUW_Ask(_UIASW_OnCaretPush, 42, Protocol . "`n3`n1`n2`n"), "a field without a caret")
		AssertSameText("", Got["Text"])
		Got := 0
		for Payload in ["", Protocol . "`n3`n11`n22", Protocol . "`n3`n11`nx`ntext", "x`n3`n11`n22`ntext", Protocol + 1 . "`n3`n11`n22`ntext", Protocol . "`n2`n11`n22`ntext", Protocol . "`n3`n12345678901234567890`n22`ntext"]
			AssertSameText("0", _HUW_Ask(_UIASW_OnCaretPush, 42, Payload), "row " . A_Index)
		AssertSameText("0", _HUW_Ask(_UIASW_OnCaretPush, 43, Good), "another window")
		Suspend(true)
		try AssertSameText("0", _HUW_Ask(_UIASW_OnCaretPush, 42, Good), "paused")
		finally Suspend(false)
		State.handle := 0
		AssertSameText("0", _HUW_Ask(_UIASW_OnCaretPush, 42, Good), "a worker that is gone")
		State.handle := Worker, Follower := State.follow_fn, State.follow_fn := 0
		AssertSameText("0", _HUW_Ask(_UIASW_OnCaretPush, 42, Good), "nobody follows")
		AssertTrue(Got == 0 && Desk.Calls.Length == 0, "nobody was told")
		State.follow_fn := (*) => _HOR_Throw()
		AssertSameText("0", _HUW_Ask(_UIASW_OnCaretPush, 42, Good))
		AssertSameText("error", _HUW_Told(Desk))
	}
}
Test("probe worker: a caret that moved is told to who follows it (probe-worker-messages)", _HUW_Pushes)





; =================================
; =================================
; ======= 3/ The same field =======
; =================================
; =================================

_HUW_SameField() {
	Seen(Hwnd := 11, Control := 22, Epoch := 33) => Map("Hwnd", Hwnd, "Control", Control, "InputEpoch", Epoch)
	Without(Name) {
		Partial := Seen()
		Partial.Delete(Name)
		return Partial
	}
	Matches(Row*) => UIASW_ContextMatches(Row*) . ""
	AssertSameText("1", Matches(Seen(), Seen(, , 1), Seen()))
	AssertSameText("1", Matches(Seen(), Without("InputEpoch"), Seen()), "the worker knows no key")
	for Row in [[0, Seen(), Seen()], [Seen(), 0, Seen()], [Seen(), Seen(), 0], [Seen(0), Seen(0), Seen(0)], [Seen(, 0), Seen(, 0), Seen(, 0)],
			[Seen(), Seen(12), Seen()], [Seen(), Seen(), Seen(12)], [Seen(), Seen(, 23), Seen()], [Seen(), Seen(), Seen(, 23)], [Seen(), Seen(), Seen(, , 34)],
			[Without("InputEpoch"), Seen(), Seen()], [Seen(), Seen(), Without("InputEpoch")]]
		AssertSameText("0", Matches(Row*), "row " . A_Index)
	for Name in ["Hwnd", "Control"]
		for Row in [[Without(Name), Seen(), Seen()], [Seen(), Without(Name), Seen()], [Seen(), Seen(), Without(Name)]]
			AssertSameText("0", Matches(Row*), "without " . Name)
}
Test("probe worker: an answer is for the field and the moment it was asked in (probe-worker-messages)", _HUW_SameField)

_HUW_Consumes() {
	New(More := 0) {
		Taken := { Text: "a text", Hwnd: 11, Control: 22, InputEpoch: 33, CapturedAt: 5, Consumed: false }
		if IsObject(More)
			for Name, Value in More.OwnProps()
				Taken.%Name% := Value
		return Taken
	}
	Use(Taken, Hwnd := 11, Control := 22, Epoch := 33, Elapsed := 100, Most := 100) => UIASW_ConsumeSelectionSnapshot(Taken, Hwnd, Control, Epoch, Elapsed, Most)
	Taken := New()
	AssertSameText("a text", Use(Taken))
	AssertTrue(Taken.Consumed == true)
	AssertSameText("", Use(Taken), "used once")
	AssertSameText("", Use(0), "nothing was taken")
	for Name in ["Text", "Hwnd", "Control", "InputEpoch", "CapturedAt", "Consumed"] {
		Partial := New()
		Partial.DeleteProp(Name)
		AssertSameText("", Use(Partial), "without " . Name)
	}
	for Row in [[New({ Text: "" })], [New({ Text: 5 })], [New(), 12], [New(), , 23], [New(), , , 34], [New(), , , , 101]] {
		AssertSameText("", Use(Row*), "row " . A_Index)
		AssertTrue(Row[1].Consumed == false, "it stays for the field it is of")
	}
}
Test("probe worker: a selection read is used once, where and while it holds (probe-worker-messages)", _HUW_Consumes)





; ===================================
; ===================================
; ======= 4/ The real process =======
; ===================================
; ===================================

_HUW_Command(Words) => '"' . A_AhkPath . '" /force /ErrorStdOut "' . UIASW_WorkerEntryPath() . '"' . Words

_HUW_Process() {
	AssertEqual(2, RunWait(_HUW_Command(""), , "Hide"), "started by hand, it leaves at once")
	Said := "", Pid := 0
	Hear(Hwnd, Message, *) {
		Said .= NumGet(Message, 0, "UPtr") . ":" . StrGet(NumGet(Message, 2 * A_PtrSize, "Ptr"), "UTF-16") . " "
		return 1
	}
	OnMessage(0x4A, Hear, -1)
	try {
		Run(_HUW_Command(" --uia-selection-worker " . A_ScriptHwnd . " 77"), , "Hide", &Pid)
		Started := A_TickCount
		while Said == "" && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(10)
		AssertSameText("0:77 ", Said, "it says that it is ready, and which one it is")
	} finally {
		OnMessage(0x4A, Hear, 0)
		if Pid
			ProcessClose(Pid), ProcessWaitClose(Pid)
	}
}
Test("probe worker: its process says that it is ready (probe-worker-messages)", _HUW_Process)
