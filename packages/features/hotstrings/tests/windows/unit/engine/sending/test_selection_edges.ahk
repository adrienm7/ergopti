; tests/unit/hotstrings/engine/sending/test_selection_edges.ahk

; ==============================================================================
; MODULE: Edges of Reading the Selection
; DESCRIPTION:
; What happens to a reading of the selection when it is canceled, paused or
; replaced in the middle of a step, what the log says of each end, and what is
; asked of the computer when the caller gives nothing.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with the log lines of Desk kept whole in the returned list.
_HSG_Log(Desk, Body) {
	Lines := []
	Say(Level) => (Module, Words, Values*) => Lines.Push(Level . " " . Module . ": " . Format(Words, Values*))
	_HSC_With(Desk, () => _HUI_With([[LoggerDebug, Say("debug")], [LoggerWarn, Say("warn")], [LoggerError, Say("error")], [LoggerInfo, Say("info")]], Body))
	return _HUI_Join(Lines)
}

; Starts a reading on Desk, then ends it as a ready copy with Text and Ends.
_HSG_Ready(Desk, Ends := 0, More := 0) {
	_HSC_With(Desk, Body)
	Body() {
		global _SelectionCaptureJob
		AssertTrue(_HSC_Start(Desk, More) == true)
		_HSC_Told(Desk)
		Job := _SelectionCaptureJob
		Context(*) {
			if IsObject(Ends)
				Ends.Call()
			return Map("foreground", 70, "control", 80, "physical_generation", 5)
		}
		_SelectionCaptureFinish(Job, "text", true, "ready", , , Context)
		AssertExact("", Job["clipboard"], "the saved clipboard is let go")
	}
	return _HUI_Join(Desk.Heard)
}





; ============================
; ============================
; ======= 1/ The start =======
; ============================
; ============================

; A caller that gives nothing gets the real clipboard, keys and window.
_HSG_Defaults() {
	Desk := _HSC_Desk(), Done := []
	Note(Name, Answer) => (Args*) => (Done.Push(Name), Answer)
	_HSC_With(Desk, () => _HUI_With([[CB_SaveAll, Note("save", "old")], [CB_ClearWithReceipt, Note("clear", Map("sequence", 9))], [_SelectionSendCopy, Note("copy", 0)],
		[_SelectionCaptureForeground, () => 70], [WIGetFocusedControlToken, () => 80], [KS_GetPhysicalInputGeneration, () => 5]], Body))
	Body() {
		global _SelectionCaptureJob, _SelectionCaptureNextId
		Before := _SelectionCaptureNextId
		AssertTrue(GetSelectionAsync((Text) => 0) == true)
		AssertExact("save|clear|copy", _HUI_Join(Done))
		AssertEqual(Before + 1, _SelectionCaptureJob["id"])
		GetSelectionCancel()
		AssertEqual(Before + 2, _SelectionCaptureNextId, "a canceled reading never shares its number")
	}
}
Test("selection edges: a caller that gives nothing reads the computer (selection-edges)", _HSG_Defaults)

_HSG_Refusals() {
	Failed := "error hotstring_engine: GetSelectionAsync could not start: "
	for Row in [["Control", 0, "selection capture focus unavailable"], ["Token", 0, "clipboard transaction busy"], ["Cleared", false, "clipboard clear failed"]] {
		Desk := _HSC_Desk()
		Desk.%Row[1]% := Row[2]
		AssertExact(Failed . Row[3], _HSG_Log(Desk, () => AssertTrue(_HSC_Start(Desk) == false)))
	}
	; A key pressed while the field is asked: the clipboard is not even taken.
	Desk := _HSC_Desk()
	Seen := _HSC_With(Desk, () => _HSC_Start(Desk, Map("control", () => (Desk.Keys += 1, 80))))
	AssertTrue(Seen == false)
	AssertExact("", _HSC_Told(Desk), "nothing is touched")
	; The clipboard was cleared, but its number cannot be read: it is given back.
	Desk := _HSC_Desk(), Timers := []
	Watch() {
		global _SelectionCaptureJob
		Timers.Push(_SelectionCaptureJob["timer"])
		return "old"
	}
	Seen := _HSC_With(Desk, () => _HSC_Start(Desk, Map("sequence", _HOR_Throw, "save", Watch)))
	AssertTrue(Seen == false)
	AssertExact("begin selection_capture / clear / error / restore old|0|7|selection_capture_rollback|1|1", _HSC_Told(Desk))
	AssertExact("0", _HUI_Join(Timers), "no clock runs before the copy")
}
Test("selection edges: the log says why a reading did not start (selection-edges)", _HSG_Refusals)

_HSG_Replaced() {
	; Canceled while the first questions are asked: nothing starts.
	Desk := _HSC_Desk()
	_HSC_With(Desk, Canceled)
	Canceled() {
		global _SelectionCaptureJob
		AssertTrue(_HSC_Start(Desk, Map("physical_generation", () => (GetSelectionCancel(), 5))) == false)
		AssertExact("", _HSC_Told(Desk))
		AssertTrue(_SelectionCaptureJob == false)
	}
	; A pause: the reading under way is not replaced by one that cannot start.
	Desk := _HSC_Desk()
	_HSC_With(Desk, Paused)
	Paused() {
		global _SelectionCaptureJob
		_HSC_Start(Desk)
		First := _SelectionCaptureJob
		_HSC_Told(Desk)
		Suspend(true)
		try AssertTrue(_HSC_Start(Desk) == false)
		finally Suspend(false)
		AssertTrue(_SelectionCaptureJob == First && _HSC_Told(Desk) == "")
		; What an older reading gives up is not the newer one's.
		Older := First.Clone()
		Older["owner_token"] := 0, Older["expected_change"] := 0, Older["timer"] := 0
		_SelectionCaptureAbortStart(Older, 0, 0)
		AssertTrue(_SelectionCaptureJob == First, "the newer reading goes on")
		_SelectionCaptureAbortStart(First, 0, 0)
		AssertTrue(_SelectionCaptureJob == false)
	}
}
Test("selection edges: a reading is replaced only by one that starts (selection-edges)", _HSG_Replaced)

_HSG_StillCurrent() {
	Desk := _HSC_Desk()
	_HSC_With(Desk, Body)
	Body() {
		global _SelectionCaptureJob, _SelectionCaptureNextId
		_HSC_Start(Desk)
		Job := _SelectionCaptureJob
		AssertTrue(_SelectionCaptureStartCurrent(Job) == true)
		Suspend(true)
		try AssertTrue(_SelectionCaptureStartCurrent(Job) == false, "not while paused")
		finally Suspend(false)
		_SelectionCaptureNextId += 1
		AssertTrue(_SelectionCaptureStartCurrent(Job) == false, "not after a newer request")
		_SelectionCaptureNextId -= 1
		_SelectionCaptureJob := false
		AssertTrue(_SelectionCaptureStartCurrent(Job) == false, "not once it ended")
	}
}
Test("selection edges: a reading holds until a pause, its end or a newer one (selection-edges)", _HSG_StillCurrent)





; ==========================
; ==========================
; ======= 2/ The end =======
; ==========================
; ==========================

_HSG_Polls() {
	Desk := _HSC_Desk()
	Desk.Ready := true
	Seen := _HUI_With([[_SelectionClipboardSequence, () => 12]], () => _HSC_Turn(Desk, 0, Map("is_selection", () => false)))
	AssertExact("probe 01 / timer 0 / cancel 33 / restore old|12|7|selection_capture_ready|1|0 heard «»", Seen,
		"a copy that arrived is read at the next turn")
	Saved := ClipboardAll()
	try {
		A_Clipboard := "copied by the test"
		Desk := _HSC_Desk()
		Desk.Ready := true
		AssertContains(_HSC_Turn(Desk, 0), "heard «copied by the test»", "from the clipboard")
	} finally A_Clipboard := Saved
	; The window in front is asked by name.
	Desk := _HSC_Desk()
	Fronts := [[WinExist, (Which := "") => Which == "A" ? 70 : 0]]
	AssertTrue(_HSC_With(Desk, () => _HUI_With(Fronts, () => _SelectionCaptureForeground())) == 70)
	AssertTrue(_HSC_With(Desk, () => _HUI_With(Fronts, () => _SelectionCaptureCurrentContext(Map("generation_fn", () => 4))["foreground"])) == 70)
	Seen := _HUI_With([[TickElapsed, (Since) => 0]], () => _HSC_With(Desk, Front))
	Front() {
		global _SelectionCaptureJob
		_HSC_Start(Desk)
		_HSC_Told(Desk)
		_HUI_With(Fronts, () => _SelectionCapturePoll(_SelectionCaptureJob))
		return _HSC_Told(Desk)
	}
	AssertExact("probe 01", Seen, "the same window: it waits on")
}
Test("selection edges: a copy that arrived is read once (selection-edges)", _HSG_Polls)

_HSG_TooLate() {
	global GET_SELECTION_TIMEOUT_SEC
	Wait(More) {
		Desk := _HSC_Desk()
		return _HUI_With([[TickElapsed, (Since) => 60000]], () => _HSG_Log(Desk, Turn))
		Turn() {
			global _SelectionCaptureJob
			_HSC_Start(Desk, More)
			_SelectionCapturePoll(_SelectionCaptureJob)
		}
	}
	AssertExact("warn hotstring_engine: GetSelectionAsync timed out after " . GET_SELECTION_TIMEOUT_SEC . "s; returning no selection.", Wait(0))
	AssertExact("debug hotstring_engine: GetSelectionAsync timed out after 0.25s; returning no selection.", RegExReplace(Wait(Map("timeout_ms", 250)), "0+(?=s;)"))
}
Test("selection edges: a copy that never comes is logged with its delay (selection-edges)", _HSG_TooLate)

; Something ends the reading while the clipboard is asked for its number.
_HSG_LeftAtTheNumber() {
	Desk := _HSC_Desk(), Reads := 0
	_HSC_With(Desk, Body)
	Body() {
		global _SelectionCaptureJob
		_HSC_Start(Desk)
		_HSC_Told(Desk)
		Job := _SelectionCaptureJob
		AssertTrue(_SelectionCaptureReadReady(Job, () => (Reads += 1, "text"), () => (Desk.Keys += 1, 10)) == false)
		AssertEqual(0, Reads, "the text is not even read")
		AssertEqual(9, Job["owned_sequence"], "and the copy of another is not taken for its own")
	}
	Lines := _HSG_Log(_HSC_Desk(), () => AssertTrue(_SelectionCaptureProbeSequence(_HOR_Throw) == 0))
	AssertExact("warn hotstring_engine: Selection ownership probe failed: busy.", Lines)
	Lines := _HSG_Log(_HSC_Desk(), () => _HUI_With([[DllCall, _HOR_Throw]], () => AssertTrue(_SelectionClipboardSequence() == 0)))
	AssertExact("error hotstring_engine: GetClipboardSequenceNumber failed: busy", Lines)
}
Test("selection edges: a key pressed before the text is read leaves it unread (selection-edges)", _HSG_LeftAtTheNumber)





; ===============================
; ===============================
; ======= 3/ The delivery =======
; ===============================
; ===============================

_HSG_Delivered() {
	Empty := []
	AssertExact("text", _HSG_Ready(_HSC_Desk(), 0, Map("on_empty", () => Empty.Push("empty"))))
	AssertEqual(0, Empty.Length, "a text that was read is not an empty selection")
	AssertExact("", _HSG_Ready(_HSC_Desk(), GetSelectionCancel), "canceled while the clipboard is given back")
	try AssertExact("", _HSG_Ready(_HSC_Desk(), () => Suspend(true)), "paused meanwhile")
	finally Suspend(false)
	Desk := _HSC_Desk()
	Desk.Calls.DefineProp("Push", { Call: _HSG_PauseAt.Bind("restore old|9|7|selection_capture_ready|1|0") })
	Asked := 0
	try AssertExact("", _HSG_Ready(Desk, () => Asked += 1), "paused as the clipboard comes back")
	finally Suspend(false)
	AssertEqual(0, Asked, "and nothing more is asked")
	; A reading that was canceled does not pass for an empty selection.
	Desk := _HSC_Desk()
	_HSC_With(Desk, () => (_HSC_Start(Desk, Map("on_empty", () => Empty.Push("empty"))), GetSelectionCancel()))
	AssertEqual(0, Empty.Length)
}
Test("selection edges: a text is given only to the one who still waits (selection-edges)", _HSG_Delivered)

_HSG_PauseAt(Step, This, Call) {
	Array.Prototype.Push.Call(This, Call)
	if Call == Step
		Suspend(true)
}

_HSG_Notices() {
	Holder := [CB_DescribeClipboardHolder, () => Map("summary", "someone", "process", "")]
	Lines := _HSG_Log(_HSC_Desk(), () => _HUI_With([Holder, [NotifierSend, _HOR_Throw]], _SelectionReportClipboardBusy))
	AssertExact("warn hotstring_engine: GetSelectionAsync could not snapshot the clipboard; the selection was not read (holder: someone)."
		. "|error hotstring_engine: The busy-clipboard notice could not be shown: busy.", Lines)
	Sent := []
	_HUI_With([[SendEvent, (Keys) => Sent.Push(Keys)]], _SelectionSendCopy)
	AssertExact("^c", _HUI_Join(Sent))
}
Test("selection edges: a clipboard in use is logged, its notice too when it fails (selection-edges)", _HSG_Notices)





; =========================================
; =========================================
; ======= 4/ Replaced within a step =======
; =========================================
; =========================================

; Runs Body on a started reading of Desk whose observer ports count their calls.
_HSG_Started(Desk, Body, More := 0) {
	Asked := { Count: 0 }
	Ports := Map("control", () => (Asked.Count += 1, Desk.Control), "physical_generation", () => (Asked.Count += 1, Desk.Keys))
	if IsObject(More)
		for Name, Value in More
			Ports[Name] := Value
	_HSC_With(Desk, Started)
	Started() {
		global _SelectionCaptureJob
		AssertTrue(_HSC_Start(Desk, Ports) == true)
		_HSC_Told(Desk)
		Asked.Count := 0
		Body(_SelectionCaptureJob, Asked)
	}
}

; Calls Fn when Desk notes the step Step.
_HSG_At(Desk, Step, Fn) {
	Desk.Calls.DefineProp("Push", { Call: (This, Call) => (Array.Prototype.Push.Call(This, Call), InStr(Call, Step) ? Fn.Call() : 0) })
}

; The reading being replaced gives its clipboard back, and a newer request is made
; meanwhile: the request that replaced it no longer owns the clipboard.
_HSG_NewerDuringTheHandOver() {
	Desk := _HSC_Desk()
	_HSC_With(Desk, Body)
	Body() {
		global _SelectionCaptureJob
		AssertTrue(_HSC_Start(Desk) == true)
		_HSC_Told(Desk)
		_HSG_At(Desk, "selection_capture_superseded", GetSelectionCancel)
		Keys := 0
		AssertTrue(_HSC_Start(Desk, Map("physical_generation", () => (Keys += 1, Desk.Keys))) == false, "the replacing request does not start")
		Told := _HSC_Told(Desk)
		AssertFalse(InStr(Told, "begin selection_capture"), "and takes no clipboard: " . Told)
		AssertExact(0, Keys, "nor asks the keyboard anything")
		AssertFalse(IsObject(_SelectionCaptureJob), "no reading is left under way")
	}
}
Test("selection edges: a request made while the old reading hands over wins (selection-edges)", _HSG_NewerDuringTheHandOver)

; A reading that already ended asks its ports nothing more.
_HSG_EndedAsksNothing() {
	_HSG_Started(_HSC_Desk(), Body)
	Body(Job, Asked) {
		global _SelectionCaptureJob
		AssertTrue(_SelectionCaptureStartCurrent(Job) == true, "control: the reading under way")
		AssertTrue(Asked.Count > 0, "control: its observers were asked")
		Asked.Count := 0
		_SelectionCaptureJob := false
		AssertTrue(_SelectionCaptureStartCurrent(Job) == false)
		_SelectionCapturePoll(Job)
		Sequences := 0
		AssertTrue(_SelectionCaptureReadReady(Job, () => "text", () => (Sequences += 1, 10)) == false, "an ended reading reads nothing")
		AssertExact("0 0", Asked.Count . " " . Sequences, "neither the window, the keys nor the clipboard are asked")
	}
}
Test("selection edges: a reading that ended asks nothing more (selection-edges)", _HSG_EndedAsksNothing)

; The window is asked while another request takes the reading's place.
_HSG_ReplacedWhileAsked() {
	global _SelectionCaptureJob
	Replace := false
	_HSG_Started(_HSC_Desk(), Body, Map("control", () => (Replace ? (_SelectionCaptureJob := false) : 0, 80)))
	Body(Job, Asked) {
		Replace := true
		AssertTrue(_SelectionCaptureStartCurrent(Job) == false, "an observer that ends the reading ends it")
	}
}
Test("selection edges: a reading ended while its window is asked is not current (selection-edges)", _HSG_ReplacedWhileAsked)

; The reading ends while a refusal is logged or while its text is read: it is
; neither finished again nor read further.
_HSG_ReplacedWhileRead() {
	Desk := _HSC_Desk()
	_HSG_Started(Desk, Unknown)
	Unknown(Job, Asked) {
		global _SelectionCaptureJob
		_HSG_At(Desk, "warned", () => _SelectionCaptureJob := false)
		AssertTrue(_SelectionCaptureReadReady(Job, () => "text", () => 0) == false, "no sequence, ended while logged")
		AssertExact("warned", _HSC_Told(Desk), "nothing is given back by an ended reading")
	}
	Desk := _HSC_Desk()
	_HSG_Started(Desk, Changed)
	Changed(Job, Asked) {
		global _SelectionCaptureJob
		Turn := 0
		_HSG_At(Desk, "warned", () => _SelectionCaptureJob := false)
		AssertTrue(_SelectionCaptureReadReady(Job, () => "text", () => (Turn += 1, 9 + Turn)) == false, "the clipboard changed, ended while logged")
		AssertExact("warned", _HSC_Told(Desk), "nothing is given back by an ended reading")
	}
	Desk := _HSC_Desk()
	_HSG_Started(Desk, WhileRead)
	WhileRead(Job, Asked) {
		global _SelectionCaptureJob
		Sequences := 0
		AssertTrue(_SelectionCaptureReadReady(Job, () => (_SelectionCaptureJob := false, "text"), () => (Sequences += 1, 10)) == false)
		AssertExact(1, Sequences, "the clipboard is not asked again once the reading ended")
		AssertExact("", _HSC_Told(Desk))
	}
}
Test("selection edges: a reading ended while its text is read stops there (selection-edges)", _HSG_ReplacedWhileRead)
