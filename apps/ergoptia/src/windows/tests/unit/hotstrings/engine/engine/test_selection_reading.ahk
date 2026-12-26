; tests/unit/hotstrings/engine/engine/test_selection_reading.ahk

; ==============================================================================
; MODULE: Reading the Selection by a Copy
; DESCRIPTION:
; How the driver reads what is selected: the steps of the copy, when it gives the
; text, and every event after which it gives nothing and only restores the
; clipboard.
; ==============================================================================

#Requires AutoHotkey v2.0

; A computer where every step answers and is noted in Calls.
_HSC_Desk() {
	return { Calls: [], Window: 70, Control: 80, Keys: 5, Sequence: 9, Saved: "old", Cleared: true, Ready: false, Text: "selected", Restored: true, Token: 7,
		Timer: 0, Heard: [] }
}

_HSC_With(Desk, Body) {
	global _SelectionCaptureJob
	Saved := _SelectionCaptureJob
	_SelectionCaptureJob := false
	try return _HUI_With([[SetTimer, _HSC_Timer.Bind(Desk)],
		[CB_TryBeginOwnedTransaction, (Name) => (Desk.Calls.Push("begin " . Name), Desk.Token)], [CB_EndOwnedTransaction, (Token) => Desk.Calls.Push("end " . Token)],
		[CB_ExpectOwnedChange, () => (Desk.Calls.Push("expect"), 33)], [CB_CancelExpectedChange, (Id) => Desk.Calls.Push("cancel " . Id)],
		[CB_RestoreOwnedAllEventually, (Clip, Sequence, Token, Name, Clear, Unknown, *) => (Desk.Calls.Push("restore " . _HUI_Join([Clip, Sequence, Token, Name, Clear, Unknown])), Desk.Restored)],
		[ClipWait, (Wait, Any) => (Desk.Calls.Push("probe " . Wait . Any), Desk.Ready)], [WinExist, (Which) => Desk.Window], [WinGetProcessName, (Which) => "app.exe"],
		[LoggerError, (Args*) => Desk.Calls.Push("error")], [LoggerWarn, (Args*) => Desk.Calls.Push("warned")], [LoggerInfo, (Source, Text, Args*) => Desk.Calls.Push("info" . (Args.Length ? " " . Args[1] : ""))],
		[LoggerDebug, (Args*) => Desk.Calls.Push("debug")]], Body)
	finally _SelectionCaptureJob := Saved
}

; Notes the timer of the reading; another timer of the driver may end meanwhile.
_HSC_Timer(Desk, Fn, Delay := 250) {
	Own := Desk.HasOwnProp("Timer") ? Desk.Timer : 0
	if !Delay && Fn != Own
		return
	Desk.Timer := Delay ? Fn : 0
	Desk.Calls.Push("timer " . Delay)
}

_HSC_Ports(Desk, More := 0) {
	Ports := Map("save", () => (Desk.Calls.Push("save"), Desk.Saved), "clear", () => (Desk.Calls.Push("clear"), Desk.Cleared), "send", () => Desk.Calls.Push("copy"),
		"sequence", () => Desk.Sequence, "foreground", () => Desk.Window, "control", () => Desk.Control, "physical_generation", () => Desk.Keys,
		"report_busy", () => Desk.Calls.Push("busy"))
	if IsObject(More)
		for Name, Value in More
			Ports[Name] := Value
	return Ports
}

; What was done since the last call.
_HSC_Told(Desk) {
	Text := _HUI_Join(Desk.Calls, " / ")
	Desk.Calls.Length := 0
	return Text
}

_HSC_Start(Desk, More := 0) => GetSelectionAsync((Text) => Desk.Heard.Push(Text), _HSC_Ports(Desk, More))





; ============================
; ============================
; ======= 1/ The start =======
; ============================
; ============================

_HSC_Starts() {
	global SELECTION_CAPTURE_POLL_MS
	Desk := _HSC_Desk()
	_HSC_With(Desk, Body)
	Body() {
		global _SelectionCaptureJob
		AssertTrue(_HSC_Start(Desk) == true)
		Seen := _HSC_Told(Desk)
		AssertTrue(Seen == "begin selection_capture / save / clear / expect / copy / timer " . SELECTION_CAPTURE_POLL_MS, Seen)
		Job := _SelectionCaptureJob
		for Field, Value in Map("physical_generation", 5, "foreground", 70, "control", 80, "clipboard", "old", "clear_sequence", 9, "owned_sequence", 9,
				"owner_token", 7, "expected_change", 33, "timeout_ms", 0, "is_selection", 0, "on_empty", 0, "starting", false, "mutated", true)
			AssertTrue(Job[Field] == Value, Field . " is " . Job[Field])
		AssertTrue(_HSC_Start(Desk) == true, "a newer request takes its place")
		AssertTrue(InStr(_HSC_Told(Desk), "timer 0 / info superseded / cancel 33 / restore old|9|7|selection_capture_superseded|1|0 / begin selection_capture") == 1)
		AssertFalse(_SelectionCaptureJob == Job)
		GetSelectionCancel()
		AssertTrue(_HSC_Told(Desk) == "timer 0 / info cancelled / cancel 33 / restore old|9|7|selection_capture_cancelled|1|0")
		AssertFalse(IsObject(_SelectionCaptureJob))
		GetSelectionCancel()
		AssertTrue(_HSC_Told(Desk) == "", "nothing left to cancel")
		Desk.Cleared := Map("sequence", 12)
		AssertTrue(_HSC_Start(Desk) && _SelectionCaptureJob["clear_sequence"] == 12 && _SelectionCaptureJob["owned_sequence"] == 12, "the clipboard names its own change")
		GetSelectionCancel()
		AssertEqual(0, Desk.Heard.Length)
	}
}
Test("selection reading: the clipboard is saved, cleared, then the copy is asked (selection-reading)", _HSC_Starts)

_HSC_StartRefused() {
	for Wrong in [5, "text"]
		_HTRR_Refuses("TypeError", "requires a callback", () => GetSelectionAsync(5), "nobody to answer")
	_HTRR_Refuses("TypeError", "on_empty option", () => GetSelectionAsync((*) => 0, Map("on_empty", 5)), "a wrong option")
	Rollback := " / restore old|9|7|selection_capture_rollback|1|1"
	for Row in [["Token", 0, "begin selection_capture / error"], ["Control", 0, "error"], ["Control", "80", "error"],
			["Saved", "__CB_SAVE_ERROR__", "begin selection_capture / save / busy / end 7"], ["Cleared", false, "begin selection_capture / save / clear / error / end 7"]] {
		Desk := _HSC_Desk()
		Desk.%Row[1]% := Row[2]
		AssertTrue(_HSC_With(Desk, _HSC_Start.Bind(Desk)) == false)
		Seen := _HSC_Told(Desk)
		AssertTrue(Seen == Row[3], Row[1] . ": " . Seen)
	}
	Suspend(true)
	try AssertTrue(_HSC_With(Desk := _HSC_Desk(), _HSC_Start.Bind(Desk)) == false && _HSC_Told(Desk) == "", "nothing is read while paused")
	finally Suspend(false)
}
Test("selection reading: a copy that cannot start touches nothing it does not restore (selection-reading)", _HSC_StartRefused)

; Something changes while the step Step runs: the rest is not done.
_HSC_LeftDuringStart() {
	Undo := " / restore old|9|7|selection_capture_rollback|1|1"
	for Row in [["begin selection_capture", "begin selection_capture / end 7"], ["save", "begin selection_capture / save / end 7"],
			["clear", "begin selection_capture / save / clear" . Undo], ["copy", "begin selection_capture / save / clear / expect / copy / cancel 33" . Undo],
			["timer 15", "begin selection_capture / save / clear / expect / copy / timer 15 / timer 0 / cancel 33" . Undo]]
		for Field in ["Window", "Control", "Keys"] {
			Desk := _HSC_Desk()
			Desk.Calls.DefineProp("Push", { Call: _HTX_LeaveAt.Bind(Desk, Row[1], Field) })
			Desk.DefineProp("Sequence", { Value: 9 })
			AssertTrue(_HSC_With(Desk, _HSC_Start.Bind(Desk)) == false)
			Seen := _HSC_Told(Desk)
			AssertTrue(Seen == Row[2], Field . " at " . Row[1] . ": " . Seen)
		}
}
Test("selection reading: a key or another window during the start stops it (selection-reading)", _HSC_LeftDuringStart)





; =============================
; =============================
; ======= 2/ The answer =======
; =============================
; =============================

; Starts a reading, applies Change, runs one turn of its timer; what it did.
_HSC_Turn(Desk, Change, More := 0) {
	return _HSC_With(Desk, Body)
	Body() {
		global _SelectionCaptureJob
		AssertTrue(_HSC_Start(Desk, More) == true)
		_HSC_Told(Desk)
		Job := _SelectionCaptureJob
		if IsObject(Change)
			Change.Call(Job)
		_SelectionCapturePoll(Job)
		return _HSC_Told(Desk) . (IsObject(_SelectionCaptureJob) ? " waiting" : "") . (Desk.Heard.Length ? " heard «" . _HUI_Join(Desk.Heard) . "»" : "")
	}
}

_HSC_Turns() {
	Back(Reason, Sequence := 9) => "timer 0 / info " . Reason . " / cancel 33 / restore old|" . Sequence . "|7|selection_capture_" . Reason . "|1|0"
	AssertTrue(_HSC_Turn(_HSC_Desk(), 0) == "probe 01 waiting", "nothing copied yet")
	for Row in [["Window", "foreground changed"], ["Control", "focused control changed"], ["Keys", "superseded by input"]] {
		Desk := _HSC_Desk()
		Seen := _HSC_Turn(Desk, _HSC_Change.Bind(Desk, Row[1]))
		AssertTrue(Seen == Back(Row[2]), Row[1] . ": " . Seen)
	}
	Seen := _HSC_Turn(_HSC_Desk(), (Job) => Suspend(true))
	Suspend(false)
	AssertTrue(Seen == Back("suspended"), Seen)
	; The time a copy may take, and a caller that waits less.
	Late := Round(GET_SELECTION_TIMEOUT_SEC * 1000)
	Ended := " / timer 0 / cancel 33 / restore old|9|7|selection_capture_timeout|1|0"
	Clock := 0
	At(Elapsed, More := 0) => _HUI_With([[TickElapsed, (Started) => Elapsed]], () => _HSC_Turn(_HSC_Desk(), 0, More))
	AssertTrue(At(Late - 1) == "probe 01 waiting")
	AssertTrue(At(Late) == "probe 01 / warned" . Ended, At(Late))
	AssertTrue(At(99, Map("timeout_ms", 100)) == "probe 01 waiting")
	Empty := []
	AssertTrue(At(100, Map("timeout_ms", 100, "on_empty", () => Empty.Push("empty"))) == "probe 01 / debug" . Ended)
	AssertEqual(1, Empty.Length, "a caller may ask to know that nothing was selected")
	Desk := _HSC_Desk()
	Desk.Restored := false
	Seen := _HUI_With([[TickElapsed, (Started) => Late]], () => _HSC_Turn(Desk, 0, Map("on_empty", () => Empty.Push("empty"))))
	AssertTrue(Seen == "probe 01 / warned" . Ended . " / error" && Empty.Length == 1, "but not before the clipboard is back: " . Seen)
}
Test("selection reading: it waits for the copy until something else happens (selection-reading)", _HSC_Turns)

_HSC_Change(Desk, Field, *) {
	Desk.%Field% += 1
}

; A reading that is ready, with Read answering for the clipboard.
_HSC_Ready(Desk, Read, More := 0, Sequences := 0) {
	return _HSC_With(Desk, Body)
	Body() {
		global _SelectionCaptureJob
		AssertTrue(_HSC_Start(Desk, More) == true)
		_HSC_Told(Desk)
		Job := _SelectionCaptureJob, Turn := 0
		Answer := _SelectionCaptureReadReady(Job, Read, IsObject(Sequences) ? () => Sequences[Turn += 1].Call() : () => 10, , (Owner) => Map("foreground", Desk.Window, "control", Desk.Control, "physical_generation", Desk.Keys))
		return Answer . " " . _HSC_Told(Desk) . (Desk.Heard.Length ? " heard «" . _HUI_Join(Desk.Heard) . "»" : "")
	}
}

_HSC_Answers() {
	Back(Reason, Log := " / info " . Reason) => "timer 0" . Log . " / cancel 33 / restore old|10|7|selection_capture_" . Reason . "|1|0"
	Seen := _HSC_Ready(_HSC_Desk(), () => "text")
	AssertTrue(Seen == "1 " . Back("ready", "") . " heard «text»", Seen)
	Seen := _HSC_Ready(_HSC_Desk(), () => "text", Map("is_selection", () => false))
	AssertTrue(Seen == "1 " . Back("ready", "") . " heard «»", "what was copied without a selection is no selection: " . Seen)
	AssertTrue(InStr(_HSC_Ready(_HSC_Desk(), () => "text", Map("is_selection", () => true)), " heard «text»") > 0)
	Seen := _HSC_Ready(_HSC_Desk(), _HOR_Throw)
	AssertTrue(Seen == "1 warned / " . Back("clipboard read failed"), Seen)
	Seen := _HSC_Ready(_HSC_Desk(), () => "text", 0, [() => 10, () => 11])
	AssertTrue(Seen == "1 warned / " . Back("clipboard changed during read"), "another copy meanwhile: " . Seen)
	AssertTrue(_HSC_Ready(_HSC_Desk(), () => "text", 0, [() => 10, () => 0]) == "1 warned / " . Back("clipboard changed during read"))
	for First in [() => 0, _HOR_Throw] {
		Seen := _HSC_Ready(_HSC_Desk(), () => "text", 0, [First])
		AssertTrue(Seen == "1 " . (A_Index == 1 ? "" : "warned / ") . "warned / timer 0 / info clipboard sequence unavailable / cancel 33 / restore old|9|7|selection_capture_clipboard sequence unavailable|1|0", Seen)
	}
	; The window is left while the text is read, or while the clipboard is given back.
	for Field in ["Window", "Control", "Keys"] {
		Desk := _HSC_Desk()
		Seen := _HSC_Ready(Desk, _HSC_ReadAndChange.Bind(Desk, Field))
		AssertTrue(Seen == "0 ", Field . " while reading: " . Seen)
		Desk := _HSC_Desk()
		Desk.Calls.DefineProp("Push", { Call: _HTX_LeaveAt.Bind(Desk, "restore old|10|7|selection_capture_ready|1|0", Field) })
		Seen := _HSC_Ready(Desk, () => "text")
		AssertTrue(Seen == "1 " . Back("ready", "") . " / info" . (Field == "Window" ? " app.exe" : ""), Field . " while restoring: " . Seen)
	}
	Desk := _HSC_Desk()
	Seen := _HSC_With(Desk, () => (GetSelectionAsync(_HOR_Throw, _HSC_Ports(Desk)), _HSC_Told(Desk), _SelectionCaptureReadReady(_SelectionCaptureJob, () => "text", () => 10, , (Job) => Map("foreground", 70, "control", 80, "physical_generation", 5)), _HSC_Told(Desk)))
	AssertTrue(Seen == Back("ready", "") . " / error", "a caller that fails is logged: " . Seen)
}
Test("selection reading: the text is given once, to the window it came from (selection-reading)", _HSC_Answers)

_HSC_ReadAndChange(Desk, Field) {
	Desk.%Field% += 1
	return "text"
}

_HSC_Tools() {
	global TEXT_SENDER_SEND_LEVEL
	Levels := []
	SendLevel(2)
	try _SelectionSendCopy(() => Levels.Push(A_SendLevel))
	finally SendLevel(0)
	AssertTrue(_HUI_Join(Levels) == TEXT_SENDER_SEND_LEVEL, "the copy is the driver's own key")
	Told := []
	Notice(Process) => _HUI_With([[CB_DescribeClipboardHolder, () => Map("summary", "s", "process", Process)], [t, (Key) => Key . (Key == "selection.clipboard_busy" ? " %s" : "")],
		[NotifierSend, (Text, Options) => Told.Push(Text . "|" . Options["title"] . "|" . Options["level"])], [LoggerWarn, (*) => 0]], _SelectionReportClipboardBusy)
	Notice("app.exe"), Notice("")
	AssertTrue(_HUI_Join(Told, ";") == "selection.clipboard_busy app.exe|notify.clipboard|error;selection.clipboard_busy_unknown|notify.clipboard|error", _HUI_Join(Told, ";"))
	AssertTrue(_HUI_With([[WinGetProcessName, _HOR_Throw]], _SelectionForegroundProcess) == "unavailable (busy)")
	AssertTrue(_HUI_With([[WinGetProcessName, (Which) => Which . ".exe"]], _SelectionForegroundProcess) == "A.exe")
	AssertTrue(_SelectionClipboardSequence() == DllCall("GetClipboardSequenceNumber", "uint"))
	AssertTrue(_SelectionCaptureForeground() == WinExist("A"))
	Context := _SelectionCaptureCurrentContext(Map("generation_fn", () => 4))
	AssertTrue(Context.Count == 3 && Context["foreground"] == WinExist("A") && Context["control"] == 0 && Context["physical_generation"] == 4)
	AssertTrue(_SelectionCaptureCurrentContext(Map("generation_fn", () => 4, "control", 5, "control_fn", () => 6))["control"] == 6)
}
Test("selection reading: a busy clipboard is named to the user (selection-reading)", _HSC_Tools)
