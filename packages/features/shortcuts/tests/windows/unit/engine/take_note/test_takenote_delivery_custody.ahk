; tests/unit/shortcuts/engine/take_note/test_takenote_delivery_custody.ahk

; ==============================================================================
; MODULE: TakeNote Delivery Custody Tests
; DESCRIPTION:
; The deferred note job: which window and tab receive the note, and that a job
; revoked, suspended, expired or refused at any step does nothing further. The
; OS boundary is the journaled fake of the admission tests.
; ==============================================================================

#Requires AutoHotkey v2.0+

_TNDC_Test(Name, Body) {
	Test("take note job: " . Name . " (takenote-delivery)", _TNW_Isolated.Bind(Body))
}

; The port calls of a poll, without the lifecycle probes between them.
_TNDC_Effects(Ops) {
	Kept := []
	for Name in Ops.Journal
		if Name != "IsSuspended" && Name != "NowTick"
			Kept.Push(Name)
	return _TNW_Joined(Kept)
}

; Requests the note, then forgets the request's own port calls.
_TNDC_Queue(Ops, Append := true) {
	global _TakeNotePending
	Id := TakeNoteRequest(false, "C:\A", Append, Ops)
	Ops.Journal := [], Ops.Delays := [], Ops.Timers := [], Ops.CriticalSeen := []
	return Id
}

_TNDC_Bindings() {
	global _TakeNoteDocumentWindows
	Text := ""
	for Key, Path in _TakeNoteDocumentWindows
		Text .= Key . "=" . Path . ";"
	return Text
}

_TNDC_NewNote() => _TNW_Ops(Map("FindWindow", [0, 4242]))

_TNDC_NewNoteIsOpenedAndStarted() {
	global _TakeNotePending
	Ops := _TNDC_NewNote()
	Id := _TNDC_Queue(Ops)
	_TakeNotePoll(Id)
	AssertEqual("FileExists,CreateEmptyFile,FindWindow,Launch,FindWindow,SelectedTab,Activate,IsActive,"
		. "IsExactWindow,Maximize,IsActive,IsExactWindow,SelectedTab,SendFinal", _TNDC_Effects(Ops))
	AssertEqual("^{End}{Enter}", Ops.Keys)
	AssertEqual("4242|=c:\a\notes.txt;", _TNDC_Bindings(), "the window now stands for this note")
	AssertEqual(0, _TakeNotePending.Count)
	AssertEqual(0, Ops.Errors.Length)
	for Seen in Ops.CriticalSeen
		AssertEqual(0, Seen, "the OS boundary is called interruptible")
}
_TNDC_Test("a new note is created, opened, focused and started on a fresh line", _TNDC_NewNoteIsOpenedAndStarted)

_TNDC_OpenNoteGetsNoInput() {
	Ops := _TNW_Ops(Map("FindWindow", 4242, "FileExists", true))
	_TakeNotePoll(_TNDC_Queue(Ops))
	AssertEqual("FileExists,FindWindow,SelectedTab,FindWindow,SelectedTab,Activate,IsActive,IsExactWindow,"
		. "Maximize,IsActive,IsExactWindow,SelectedTab", _TNDC_Effects(Ops), "an open note is only shown")
	Ops := _TNDC_NewNote()
	_TakeNotePoll(_TNDC_Queue(Ops, false))
	Assert(InStr(_TNDC_Effects(Ops), "Launch"), "SETUP: the note was launched")
	AssertFalse(InStr(_TNDC_Effects(Ops), "SendFinal"), "a gesture that wants no newline types nothing")
}
_TNDC_Test("only a note this job opened may receive the newline", _TNDC_OpenNoteGetsNoInput)

_TNDC_Bind(Key, Path := "c:\a\notes.txt") {
	global _TakeNoteDocumentWindows
	_TakeNoteDocumentWindows[Key] := Path
}

_TNDC_BoundTabIsReselected() {
	_TNDC_Bind("77|tab-3")
	Ops := _TNW_Ops(Map("FileExists", true, "FindWindow", 77, "SelectedTab", "tab-3"))
	Hwnds := []
	Ops.DefineProp("SelectTab", {Call: (Self, Hwnd, Tab) => (Hwnds.Push(Hwnd . "/" . Tab), Self._Port("SelectTab", true))})
	_TakeNotePoll(_TNDC_Queue(Ops))
	AssertEqual("77/tab-3", Hwnds[1], "the note's own tab is brought back")
	AssertEqual("FileExists,SelectTab,FindWindow,SelectedTab,Activate,IsActive,IsExactWindow,Maximize,"
		. "IsActive,IsExactWindow,SelectedTab", _TNDC_Effects(Ops), "a reselected tab is neither searched nor relaunched")
	AssertEqual("77|tab-3=c:\a\notes.txt;", _TNDC_Bindings())
}
_TNDC_Test("the tab bound to the note is selected again", _TNDC_BoundTabIsReselected)

_TNDC_ClosedTabIsReopened() {
	_TNDC_Bind("77|tab-3")
	Ops := _TNW_Ops(Map("FileExists", true, "SelectTab", false, "FindWindow", [0, 88], "SelectedTab", ["a", "b"]))
	_TakeNotePoll(_TNDC_Queue(Ops))
	Assert(InStr(_TNDC_Effects(Ops), "SelectTab,FindWindow,Launch"), "a closed tab is opened again")
	_TNDC_Bind("99|")
	Ops := _TNDC_NewNote()
	_TakeNotePoll(_TNDC_Queue(Ops))
	AssertFalse(InStr(_TNDC_Effects(Ops), "SelectTab"), "a classic window has no tab to select")
}
_TNDC_Test("a closed tab is reopened and a classic window has none", _TNDC_ClosedTabIsReopened)

_TNDC_Outcome(Answers, Append := true) {
	global _TakeNotePending
	Ops := _TNW_Ops(Answers)
	Id := _TNDC_Queue(Ops, Append)
	_TakeNotePoll(Id)
	return {Ops: Ops, Id: Id, Pending: _TakeNotePending.Has(Id)}
}

_TNDC_UnfocusedWindowIsAwaited() {
	global _TakeNotePending
	Vectors := [
		[Map("FindWindow", [0, 0]), "Launch,FindWindow,Schedule", "window"],
		[Map("FindWindow", [0, 5], "Activate", false), "Launch,FindWindow,SelectedTab,Activate,Schedule", "focus"],
		[Map("FindWindow", [0, 5], "IsActive", false), "Activate,IsActive,Schedule", "focus"],
		[Map("FindWindow", [0, 5], "IsExactWindow", false), "IsActive,IsExactWindow,Schedule", "focus"],
		[Map("FindWindow", [0, 5], "IsActive", [true, false]), "Maximize,IsActive,Schedule", "focus"],
		[Map("FindWindow", [0, 5], "IsExactWindow", [true, false]), "Maximize,IsActive,IsExactWindow,Schedule", "focus"],
		[Map("FindWindow", [0, 5], "SelectedTab", ["", "other"]), "IsExactWindow,SelectedTab,Schedule", "focus"],
		[Map("FindWindow", [0, 5], "SelectedTab", ["", 0]), "IsExactWindow,SelectedTab,Schedule", "focus"]
	]
	for Vector in Vectors {
		_TakeNotePending := Map()
		Result := _TNDC_Outcome(Vector[1])
		Effects := _TNDC_Effects(Result.Ops)
		AssertEqual(Vector[2], SubStr(Effects, -StrLen(Vector[2])), "the poll ends by rearming")
		Assert(Result.Pending, "the job waits: " . Effects)
		AssertEqual(Vector[3], _TakeNotePending[Result.Id]["waited"], Effects)
		AssertEqual(50, Result.Ops.Delays[1])
		AssertEqual("", _TNDC_Bindings(), "an unproven window is never bound")
		AssertEqual(0, Result.Ops.Errors.Length)
		AssertFalse(InStr(Effects, "SendFinal"))
	}
	_TakeNotePending := Map()
	Result := _TNDC_Outcome(Map("FindWindow", [0, 0, 0]))
	Ops := Result.Ops
	Ops.Journal := []
	_TakeNotePoll(Result.Id)
	AssertEqual("FindWindow,Schedule", _TNDC_Effects(Ops), "a waiting job does not reopen the note")
}
_TNDC_Test("an unfocused or foreign window is awaited and receives nothing", _TNDC_UnfocusedWindowIsAwaited)

_TNDC_RefusalsAreReported() {
	global _TakeNotePending
	for Vector in [["CreateEmptyFile", "note file creation was refused", "CreateEmptyFile"],
		["Launch", "Notepad launch was refused", "Launch"],
		["Maximize", "Notepad maximize was refused", "Maximize"],
		["SendFinal", "final note input was refused", "SendFinal"],
		["Schedule", "poll timer scheduling was refused", "Schedule"]] {
		_TakeNotePending := Map()
		Answers := Map("FindWindow", Vector[1] == "Schedule" ? [0, 0] : [0, 5])
		Ops := _TNW_Ops(Answers)
		Id := _TNDC_Queue(Ops)
		Answers[Vector[1]] := false
		_TakeNotePoll(Id)
		AssertEqual(1, Ops.Errors.Length, Vector[1])
		AssertEqual(Vector[2], Ops.Errors[1])
		AssertEqual(0, _TakeNotePending.Count, "a failed job is retired")
		Ending := Vector[3] . ",ReportError"
		AssertEqual(Ending, SubStr(_TNDC_Effects(Ops), -StrLen(Ending)), "nothing follows the refusal")
		Ops := _TNW_Ops(Answers.Clone())
		if Vector[1] != "Schedule"
			Ops.Answers["FindWindow"] := [0, 5]
		Ops.Answers[Vector[1]] := true
		Id := _TNDC_Queue(Ops)
		Ops.Answers[Vector[1]] := false
		Ops.Hook := _TNW_RevokeOnCall.Bind(Vector[1])
		_TakeNotePoll(Id)
		AssertEqual(0, Ops.Errors.Length, "a revoked job's refusal is nobody's error: " . Vector[1])
	}
	_TakeNotePending := Map()
	Ops := _TNDC_NewNote()
	Id := _TNDC_Queue(Ops)
	Ops.Hook := (Self, Index, Name) => Name == "Activate" ? _TNW_Raise() : 0
	Ops.DefineProp("ReportError", {Call: (Self, Message) => _TNW_Raise()})
	_TakeNotePoll(Id)
	AssertEqual(0, _TakeNotePending.Count, "a failing report does not keep the job")
}
_TNDC_Test("a refused step retires the job with one report", _TNDC_RefusalsAreReported)

; The scenarios whose every port call is then interrupted.
_TNDC_Scenarios() {
	return [
		{Name: "new note", Answers: () => Map("FindWindow", [0, 5]), Bound: false},
		{Name: "open note", Answers: () => Map("FindWindow", 5, "FileExists", true), Bound: false},
		{Name: "bound tab", Answers: () => Map("FindWindow", 5, "SelectedTab", "tab-3"), Bound: true},
		{Name: "closed tab", Answers: () => Map("FindWindow", [0, 5], "SelectTab", false), Bound: true},
		{Name: "waiting", Answers: () => Map("FindWindow", [0, 0]), Bound: false},
		{Name: "unfocused", Answers: () => Map("FindWindow", [0, 5], "IsActive", false), Bound: false},
		{Name: "not activated", Answers: () => Map("FindWindow", [0, 5], "Activate", false), Bound: false}
	]
}

; Runs one scenario, calling Interrupt inside the port call number Cut.
_TNDC_Run(Scenario, Cut, Interrupt) {
	global _TakeNotePending, _TakeNoteDocumentWindows
	_TakeNotePending := Map(), _TakeNoteDocumentWindows := Map()
	if Scenario.Bound
		_TNDC_Bind("5|tab-3")
	Ops := _TNW_Ops(Scenario.Answers.Call())
	Id := _TNDC_Queue(Ops)
	Before := _TNDC_Bindings()
	Ops.Hook := (Self, Index, Name) => Index == Cut ? Interrupt.Call(Self) : 0
	_TakeNotePoll(Id)
	return {Ops: Ops, Before: Before, Pending: _TakeNotePending.Count}
}

_TNDC_Calls(Scenario) => _TNDC_Run(Scenario, 0, 0).Ops.Journal

; A lookup returns after the tab questions it asked, so a call cut inside it
; ends where that lookup's own entries end.
_TNDC_LastOfCall(Calls, Cut) {
	if Calls[Cut] == "FindWindow"
		while Cut < Calls.Length && Calls[Cut + 1] == "SelectedTab"
			Cut += 1
	return Cut
}

_TNDC_RevocationStopsTheJob() {
	for Scenario in _TNDC_Scenarios() {
		Calls := _TNDC_Calls(Scenario)
		loop Calls.Length {
			Result := _TNDC_Run(Scenario, A_Index, (Ops) => TakeNoteRevokePending())
			Where := Scenario.Name . " revoked in call " . A_Index . " " . Calls[A_Index]
			AssertEqual(_TNDC_LastOfCall(Calls, A_Index), Result.Ops.Journal.Length, Where . ": nothing further happens")
			AssertEqual(0, Result.Pending, Where)
			AssertEqual(0, Result.Ops.Errors.Length, Where)
			if Calls[A_Index] != "SendFinal"
				AssertEqual(Result.Before, _TNDC_Bindings(), Where . ": no window is bound")
		}
	}
}
_TNDC_Test("a job revoked inside any step takes no further step", _TNDC_RevocationStopsTheJob)

; After the interrupted call only the job's own lifecycle probe may still run.
_TNDC_AssertStopped(Result, Cut, Calls, Where) {
	Cut := _TNDC_LastOfCall(Calls, Cut)
	loop Result.Ops.Journal.Length - Cut
		AssertEqual("IsSuspended", Result.Ops.Journal[Cut + A_Index], Where . ": no effect follows")
	Assert(Result.Ops.Journal.Length <= Cut + 1, Where)
	; A job already rearmed is judged by its next timer.
	AssertEqual(Calls[Cut] == "Schedule" ? 1 : 0, Result.Pending, Where . ": the job is retired")
	AssertEqual(0, Result.Ops.Errors.Length, Where)
	if Calls[Cut] != "SendFinal"
		AssertEqual(Result.Before, _TNDC_Bindings(), Where . ": no window is bound")
}

_TNDC_SuspensionStopsTheJob() {
	for Scenario in _TNDC_Scenarios() {
		Calls := _TNDC_Calls(Scenario)
		loop Calls.Length {
			Result := _TNDC_Run(Scenario, A_Index, (Ops) => Suspend(true))
			Suspend(false)
			_TNDC_AssertStopped(Result, A_Index, Calls, Scenario.Name . " suspended in call " . A_Index . " " . Calls[A_Index])
			if Calls[A_Index] != "IsSuspended"
				continue
			Result := _TNDC_Run(Scenario, A_Index, (Ops) => Ops.Answers["IsSuspended"] := true)
			_TNDC_AssertStopped(Result, A_Index, Calls, Scenario.Name . " reported suspended in call " . A_Index)
			AssertEqual(A_Index, Result.Ops.Journal.Length, "a reported suspension asks nothing more")
		}
	}
}
_TNDC_Test("a suspension inside any step stops the job", _TNDC_SuspensionStopsTheJob)

_TNDC_DeadlineStopsTheJob() {
	for Scenario in _TNDC_Scenarios() {
		Calls := _TNDC_Calls(Scenario)
		loop Calls.Length {
			Cut := A_Index
			Result := _TNDC_Run(Scenario, Cut, (Ops) => Ops.Tick += 7000)
			Where := Scenario.Name . " expired in call " . Cut . " " . Calls[Cut]
			Last := _TNDC_LastOfCall(Calls, Cut)
			Assert(Result.Ops.Journal.Length >= Last, Where)
			loop Result.Ops.Journal.Length - Last {
				Name := Result.Ops.Journal[Last + A_Index]
				Assert(Name == "IsSuspended" || Name == "NowTick" || Name == "WarnTimeout", Where . ": then " . Name)
			}
			AssertEqual(Calls[Cut] == "Schedule" ? 1 : 0, Result.Pending, Where)
			; The deadline is met by the next probe; after the last step none runs.
			if Calls[Cut] != "SendFinal" && Calls[Cut] != "Schedule"
				AssertEqual(1, Result.Ops.Warnings.Length, Where)
		}
	}
}
_TNDC_Test("a job past its deadline takes no further step and warns once", _TNDC_DeadlineStopsTheJob)

_TNDC_ProbesGuardDirectCalls() {
	global _TakeNotePending
	Ops := _TNW_Ops()
	Id := _TNDC_Queue(Ops)
	Job := _TakeNotePending[Id]
	AssertEqual(false, _TakeNoteAbortIfUnavailable(Id, Job), "a current job inside its deadline goes on")
	Ops.Tick := 1000 + 6999
	AssertEqual(false, _TakeNoteAbortIfUnavailable(Id, Job))
	AssertEqual(true, _TakeNoteReschedule(Id, Job))
	AssertEqual(50, Ops.Delays[1])
	Ops.Tick := 1000 + 7000
	AssertEqual(false, _TakeNoteReschedule(Id, Job), "an expired job is not rearmed")
	AssertEqual(1, Ops.Delays.Length)
	AssertEqual(1, Ops.Warnings.Length)
	Ops.Journal := []
	AssertEqual(true, _TakeNoteAbortIfUnavailable(Id, Job), "a retired job is unavailable")
	AssertEqual(0, Ops.Journal.Length, "and asks the OS nothing")
	Ops := _TNW_Ops(Map("Schedule", false))
	Ops.Answers["Schedule"] := true
	Id := _TNDC_Queue(Ops)
	Ops.Answers["Schedule"] := false
	Ops.Hook := _TNW_RevokeOnCall.Bind("Schedule")
	AssertEqual(false, _TakeNoteReschedule(Id, _TakeNotePending[Id]), "a revoked job's refused timer is silent")
}
_TNDC_Test("the availability probe keeps a current job and retires the others", _TNDC_ProbesGuardDirectCalls)

_TNDC_InterruptedBeforeThePoll() {
	global _TakeNotePending
	for Waiting in [false, true] {
		for Cause in ["suspended", "expired"] {
			_TakeNotePending := Map()
			Ops := _TNW_Ops(Map("FindWindow", [0, 0]))
			Id := _TNDC_Queue(Ops)
			if Waiting
				_TakeNotePoll(Id)
			Ops.Journal := []
			if Cause == "suspended"
				Ops.Answers["IsSuspended"] := true
			else
				Ops.Tick += 7000
			_TakeNotePoll(Id)
			AssertEqual(Cause == "expired" ? "WarnTimeout" : "", _TNDC_Effects(Ops),
				"a job " . Cause . " before its timer does no work")
			AssertEqual(0, _TakeNotePending.Count)
		}
	}
}
_TNDC_Test("a timer that fires after suspension or deadline does no work", _TNDC_InterruptedBeforeThePoll)

_TNDC_UnprovenTabNeverSettles() {
	Settle := TimingsGet("ui", "take_note_tab_settle_ms")
	for Vector in [[0, true], ["t1", false]] {
		Ops := _TNW_Ops(Map("SelectedTab", Vector[1]))
		Job := _TNDC_Job(Ops, Vector[2])
		AssertEqual(false, _TakeNoteWindowAdmits(Job, 3))
		Ops.Tick += 10 * Settle
		AssertEqual(false, _TakeNoteWindowAdmits(Job, 3), "waiting proves neither an unread tab nor an unlaunched one")
		AssertEqual("untouched", Job["tab"])
	}
}
_TNDC_Test("time alone never admits an unread or unlaunched tab", _TNDC_UnprovenTabNeverSettles)

_TNDC_UnknownJobPollsNothing() {
	Ops := _TNW_Ops()
	_TNDC_Queue(Ops)
	_TakeNotePoll(999)
	AssertEqual(0, Ops.Journal.Length)
}
_TNDC_Test("a timer of an unknown job does nothing", _TNDC_UnknownJobPollsNothing)

_TNDC_BindingsFollowTheNote() {
	global _TakeNoteDocumentWindows
	AssertEqual(0, _TakeNoteBoundDocument("c:\a\notes.txt"))
	_TNDC_Bind("12|a|b")
	Bound := _TakeNoteBoundDocument("c:\a\notes.txt")
	AssertEqual("12|a|b", Bound.Key)
	AssertEqual(12, Bound.Hwnd)
	Assert(Bound.Hwnd is Integer, "the window handle is a number")
	AssertEqual("a|b", Bound.Tab)
	AssertEqual(0, _TakeNoteBoundDocument("c:\b\notes.txt"))
	_TNDC_Bind("13|x")
	_TNDC_Bind("14|y", "c:\b\notes.txt")
	_TakeNoteBindWindow(15, "t", "c:\a\notes.txt")
	AssertEqual("14|y=c:\b\notes.txt;15|t=c:\a\notes.txt;", _TNDC_Bindings(), "a note keeps one window")
	_TakeNoteDocumentWindows := 0
	Message := ""
	try _TakeNoteBindWindow(1, "", "p")
	catch TypeError as Err
		Message := Err.Message
	AssertContains(Message, "not a Map")
}
_TNDC_Test("a note is bound to one window and tab at a time", _TNDC_BindingsFollowTheNote)

_TNDC_Job(Ops, Launched := true) => Map("ops", Ops, "seen_tabs", Map(), "path_key", "c:\a\notes.txt",
	"launched", Launched, "tab", "untouched")

_TNDC_Admission() {
	Settle := TimingsGet("ui", "take_note_tab_settle_ms")
	Ops := _TNW_Ops(Map("SelectedTab", 0))
	Job := _TNDC_Job(Ops)
	AssertEqual(false, _TakeNoteWindowAdmits(Job, 3), "an unread tab admits nothing")
	AssertEqual("untouched", Job["tab"])
	Job := _TNDC_Job(_TNW_Ops(), false)
	AssertEqual(true, _TakeNoteWindowAdmits(Job, 3), "a classic window stands for the note")
	AssertEqual("", Job["tab"])
	Job := _TNDC_Job(_TNW_Ops(Map("SelectedTab", "t1")), false)
	AssertEqual(false, _TakeNoteWindowAdmits(Job, 3), "a restored tab before the launch is foreign")
	AssertEqual("untouched", Job["tab"])
	Job := _TNDC_Job(_TNW_Ops(Map("SelectedTab", ["t1", "t2"])))
	AssertEqual(false, _TakeNoteWindowAdmits(Job, 3))
	AssertEqual(true, _TakeNoteWindowAdmits(Job, 3), "Notepad switched tabs for the launch")
	AssertEqual("t2", Job["tab"])
	Ops := _TNW_Ops(Map("SelectedTab", "t1"))
	Job := _TNDC_Job(Ops)
	Ops.Tick := 5000
	AssertEqual(false, _TakeNoteWindowAdmits(Job, 3))
	Ops.Tick := 5000 + Settle - 1
	AssertEqual(false, _TakeNoteWindowAdmits(Job, 3), "the delay runs from the first unchanged sight")
	Ops.Tick := 5000 + Settle
	AssertEqual(true, _TakeNoteWindowAdmits(Job, 3))
	AssertEqual("t1", Job["tab"])
	Job := _TNDC_Job(_TNW_Ops(Map("SelectedTab", "t1")), false)
	_TNDC_Bind("3|t1")
	AssertEqual(true, _TakeNoteWindowAdmits(Job, 3), "the tab bound to this note needs no launch")
	_TNDC_Bind("3|t1", "c:\b\notes.txt")
	AssertEqual(false, _TakeNoteWindowAdmits(Job, 3), "another folder's tab never stands for it")
}
_TNDC_Test("a tab is admitted only when it is the note's own", _TNDC_Admission)
