; tests/unit/updater/engine/test_pause_notices.ahk

; ==============================================================================
; MODULE: Notices Kept During A Pause Tests
; DESCRIPTION:
; What the end of a pause shows: one notice for each install the pause stopped,
; none of them lost when another pause or a refused notification comes in
; between, and then the menu whose drawing was put off.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\fresh_requests.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\function_double.ahk

; Queues one notice for each request number.
_UpdPau_Queue(Numbers*) {
	global _UpdaterPendingManualPauseNoticeIds
	_UpdaterPendingManualPauseNoticeIds := Map()
	List := []
	for Number in Numbers
		List.Push({RequestId: Number, Generation: Number * 10})
	_Updater_RestoreManualPauseNotices(List, 1)
}

; The requests still waiting, as "number:generation" joined by blanks.
_UpdPau_Waiting() {
	global _UpdaterPendingManualPauseNoticeIds, _UpdaterPendingManualPauseNoticeCount
	Text := ""
	for Number, Generation in _UpdaterPendingManualPauseNoticeIds
		Text .= (Text == "" ? "" : " ") . Number . ":" . Generation
	AssertEqual(_UpdaterPendingManualPauseNoticeIds.Count, _UpdaterPendingManualPauseNoticeCount)
	return Text
}





; ==============================
; ==============================
; ======= 1/ The notices =======
; ==============================
; ==============================

_UpdPau_Told() {
	Result := "unset"
	Log(Notify, Suspended := unset) => UpdaterLog_Of(() => Result := Updater_OnSuspendResume(Notify, Suspended?))
	Notices := UpdaterNotices()
	AssertEqual("", Log(Notices))
	AssertFalse(Result, "nothing waits")
	_UpdPau_Queue(1, 2)
	AssertEqual("1:10 2:20", _UpdPau_Waiting())
	AssertEqual("", Log(Notices, true))
	AssertFalse(Result, "the pause is still on")
	Suspend(1)
	AssertEqual("", Log(Notices))
	Suspend(0)
	AssertEqual("1:10 2:20", _UpdPau_Waiting())
	AssertEqual(0, Notices.Seen.Length)
	AssertEqual("[INFO] [Updater] Surfaced 2 manual update request(s) cancelled by suspend.`n", Log(Notices))
	AssertTrue(Result)
	AssertEqual("", _UpdPau_Waiting())
	AssertEqual(2, Notices.Seen.Length)
	AssertEqual("warning|" . t("updater.title_update") . "|" . t("script_control.paused"), Notices.Seen[2])
	_UpdPau_Queue(3)
	Shown := UpdaterNotices()
	UpdaterDouble_During([NotifierSend, Shown], () => Log(0))
	AssertEqual(1, Shown.Seen.Length, "the desktop shows it")
	_Updater_RestoreManualPauseNotices([{RequestId: 1, Generation: 10}], 1)
	_Updater_RestoreManualPauseNotices([{RequestId: 1, Generation: 99}, {RequestId: 2, Generation: 20}], 1)
	AssertEqual("1:10 2:20", _UpdPau_Waiting(), "a request waits once")
}
Test("Pause notices: the end of a pause tells each stopped install (pause-notices)",
	() => UpdaterRequests_Fresh(_UpdPau_Told))

; Two ends of a pause close together: the notices are shown by one of them.
_UpdPau_TwoEnds() {
	Notices := UpdaterNotices(), Seen := {Outer: "unset", Inner: "unset"}
	_UpdPau_Queue(1)
	Meanwhile(Key) {
		t.DeleteProp("Call")
		Seen.Inner := Updater_OnSuspendResume(Notices, false)
		return Key
	}
	Log := UpdaterLog_Of(() => UpdaterDouble_During([t, Meanwhile], () => Seen.Outer := Updater_OnSuspendResume(Notices, false)))
	AssertEqual("[INFO] [Updater] Surfaced 1 manual update request(s) cancelled by suspend.`n", Log)
	AssertEqual(true, Seen.Inner)
	AssertEqual(false, Seen.Outer, "nothing was left to show")
	AssertEqual(1, Notices.Seen.Length)
}
Test("Pause notices: two ends of a pause show each notice once (pause-notices)",
	() => UpdaterRequests_Fresh(_UpdPau_TwoEnds))

_UpdPau_Interrupted() {
	global _UpdaterPauseGeneration
	Seen := 0, Stop := 2
	PauseAt(*) {
		Seen += 1
		if Seen == Stop
			_UpdaterPauseGeneration += 1
	}
	_UpdPau_Queue(1, 2, 3)
	AssertFalse(Updater_OnSuspendResume(PauseAt, false), "another pause stops the notices")
	AssertEqual("3:30", _UpdPau_Waiting(), "the ones not shown wait for its end")
	Seen := 0, Stop := 1
	AssertEqual("[INFO] [Updater] Surfaced 1 manual update request(s) cancelled by suspend.`n",
		UpdaterLog_Of(() => AssertTrue(Updater_OnSuspendResume(PauseAt, false))), "the last one was shown")
	AssertEqual("", _UpdPau_Waiting())
	_UpdPau_Queue(1, 2)
	Seen := 0
	SuspendNow(*) {
		Seen += 1
		Suspend(1)
	}
	AssertFalse(Updater_OnSuspendResume(SuspendNow))
	Suspend(0)
	AssertEqual(1, Seen)
	AssertEqual("2:20", _UpdPau_Waiting())
}
Test("Pause notices: another pause in between loses none of them (pause-notices)",
	() => UpdaterRequests_Fresh(_UpdPau_Interrupted))

_UpdPau_Failures() {
	Result := "unset"
	Seen := 0
	SecondFails(*) {
		Seen += 1
		if Seen == 2
			throw Error("no desktop")
	}
	_UpdPau_Queue(1, 2, 3)
	Log := UpdaterLog_Of(() => Result := Updater_OnSuspendResume(SecondFails, false))
	AssertEqual("[ERROR] [Updater] Could not surface the paused-request terminal: no desktop.`n", Log)
	AssertFalse(Result)
	AssertEqual("2:20 3:30", _UpdPau_Waiting(), "a notice that failed is shown again later")
	Untranslated(*) {
		throw Error("no text")
	}
	Log := UpdaterLog_Of(() => UpdaterDouble_During([t, Untranslated],
		() => Result := Updater_OnSuspendResume(UpdaterNotices(), false)))
	AssertEqual("[ERROR] [Updater] Could not resolve paused-request notification text: no text.`n", Log)
	AssertFalse(Result)
	AssertEqual("2:20 3:30", _UpdPau_Waiting())
	Notices := UpdaterNotices()
	Refused := "[WARNING] [Updater] Install refused while suspended: the self-update stops at a pause.`n"
	AssertEqual(Refused, UpdaterLog_Of(() => Result := _Updater_RefuseInstallWhileSuspended(Notices)))
	AssertFalse(Result)
	AssertEqual("warning|" . t("updater.title_update") . "|" . t("script_control.paused"), Notices.Seen[1])
	AssertEqual(Refused, UpdaterDouble_During([NotifierSend, Notices], () => UpdaterLog_Of(_Updater_RefuseInstallWhileSuspended)))
	AssertEqual(2, Notices.Seen.Length)
	Log := UpdaterLog_Of(() => Result := _Updater_RefuseInstallWhileSuspended(UpdaterNotices(Error("no desktop"))))
	AssertEqual("[ERROR] [Updater] Could not surface the paused install refusal: no desktop.`n", Log)
	AssertFalse(Result)
}
Test("Pause notices: a notice that cannot be shown is logged and kept (pause-notices)",
	() => UpdaterRequests_Fresh(_UpdPau_Failures))





; ===========================
; ===========================
; ======= 2/ The menu =======
; ===========================
; ===========================

; Runs Fn while the tray menu's drawing answers Answer; returns the calls made.
_UpdPau_Drawing(Answer, Fn) {
	Calls := []
	Draw(Authorize, Worker, Queued) {
		Calls.Push({Authorize: Authorize, Worker: Worker, Queued: Queued})
		if Answer is Error
			throw Answer
		return Answer
	}
	UpdaterDouble_During([RebuildTrayMenu, Draw], Fn)
	return Calls
}

_UpdPau_Menu() {
	global _UpdaterMenuRebuildPending
	Result := "unset"
	Authorize := () => true, Worker := () => true
	Calls := _UpdPau_Drawing(1, () => Result := _Updater_RebuildMenu(Authorize, Worker))
	AssertTrue(Result)
	AssertEqual(ObjPtr(Authorize), ObjPtr(Calls[1].Authorize))
	AssertEqual(ObjPtr(Worker), ObjPtr(Calls[1].Worker))
	AssertFalse(Calls[1].Queued, "a drawing put off is not a drawing done")
	AssertFalse(_UpdaterMenuRebuildPending)
	Calls := _UpdPau_Drawing(1, _Updater_RebuildMenu)
	AssertEqual(0, Calls[1].Authorize)
	AssertEqual(0, Calls[1].Worker)
	_UpdPau_Drawing(0, () => Result := _Updater_RebuildMenu())
	AssertFalse(Result)
	AssertTrue(_UpdaterMenuRebuildPending)
	_UpdaterMenuRebuildPending := false
	Log := UpdaterLog_Of(() => _UpdPau_Drawing(Error("no menu"), () => Result := _Updater_RebuildMenu()))
	AssertEqual("[ERROR] [Updater] Updater menu rebuild failed: no menu.`n", Log)
	AssertFalse(Result)
	AssertTrue(_UpdaterMenuRebuildPending, "a menu that was not drawn is drawn after the next pause")
}
Test("Pause notices: a menu that could not be drawn is drawn later (pause-notices)",
	() => UpdaterRequests_Fresh(_UpdPau_Menu))

_UpdPau_MenuAfterPause() {
	global _UpdaterMenuRebuildPending, _UpdaterPauseGeneration
	Drawn := 0
	Worker(*) {
		Drawn += 1
		return 1
	}
	Draw(Authorize, Work, *) => Authorize.Call() ? Work.Call() : 0
	Body() {
		AssertFalse(Updater_OnSuspendResume(0, false, Worker), "no drawing waits")
		_Updater_MarkMenuRebuildPending()
		AssertFalse(Updater_OnSuspendResume(0, true, Worker), "the pause is still on")
		Suspend(1)
		AssertFalse(Updater_OnSuspendResume(0, , Worker))
		AssertFalse(Updater_OnSuspendResume(0, false, Worker), "a pause in force refuses the drawing itself")
		Suspend(0)
		AssertTrue(_UpdaterMenuRebuildPending)
		AssertEqual(0, Drawn)
		AssertTrue(Updater_OnSuspendResume(0, false, Worker))
		AssertEqual(1, Drawn)
		AssertFalse(_UpdaterMenuRebuildPending)
		_UpdPau_Queue(1)
		_Updater_MarkMenuRebuildPending()
		AssertTrue(Updater_OnSuspendResume(UpdaterNotices(), false, Worker))
		AssertEqual(2, Drawn, "the menu follows the notices")
		for Generation in [_UpdaterPauseGeneration + 1, String(_UpdaterPauseGeneration)] {
			_UpdaterMenuRebuildPending := false
			AssertFalse(_Updater_RunMenuRebuildForGeneration(Generation, Worker), "a drawing asked before another pause")
			AssertTrue(_UpdaterMenuRebuildPending)
		}
		Automatic := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_BACKGROUND, false)
		AssertTrue(_Updater_RunMenuRebuildForRequest(Automatic, Worker))
		_UpdaterPauseGeneration += 1
		_UpdaterMenuRebuildPending := false
		AssertFalse(_Updater_RunMenuRebuildForRequest(Automatic, Worker))
		AssertTrue(_UpdaterMenuRebuildPending)
		AssertEqual(3, Drawn)
	}
	UpdaterDouble_During([RebuildTrayMenu, Draw], Body)
}
Test("Pause notices: the menu put off by a pause is drawn at its end (pause-notices)",
	() => UpdaterRequests_Fresh(_UpdPau_MenuAfterPause))

_UpdPau_Schedule() {
	global _UpdaterMenuRebuildPending, _UpdaterPauseGeneration
	Timers := []
	Arm(Callback, Period := 250, *) => Timers.Push({Callback: Callback, Period: Period})
	Automatic := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_BACKGROUND, false)
	Body() {
		_Updater_MarkMenuRebuildPending()
		AssertTrue(Updater_OnSuspendResume(0, false))
		AssertTrue(_Updater_ScheduleMenuRebuildForRequest(Automatic))
		AssertTrue(_Updater_ScheduleMenuRebuildForRequest(Automatic, 70))
		AssertEqual("-50 -50 -70", Timers[1].Period . " " . Timers[2].Period . " " . Timers[3].Period, "each runs once")
	}
	UpdaterDouble_During([SetTimer, Arm], Body)
	AssertFalse(_UpdaterMenuRebuildPending)
	AssertEqual(2, _UpdPau_Drawing(1, () => (Timers[1].Callback.Call(), Timers[2].Callback.Call())).Length)
	_UpdaterPauseGeneration += 1
	AssertEqual(0, _UpdPau_Drawing(1, () => (Timers[1].Callback.Call(), Timers[2].Callback.Call())).Length)
	for Schedule in [() => _Updater_ScheduleMenuRebuildForRequest(Automatic),
		() => _Updater_ScheduleMenuRebuildForGeneration(_UpdaterPauseGeneration - 1)] {
		_UpdaterMenuRebuildPending := false
		AssertFalse(Schedule.Call(), "too late to draw")
		AssertTrue(_UpdaterMenuRebuildPending)
	}
	NoTimer(*) {
		throw Error("no timer")
	}
	Manual := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false)
	for Words, Schedule in Map("the updater menu rebuild", () => _Updater_ScheduleMenuRebuildForRequest(Manual),
		"the lifecycle-owned updater menu rebuild", () => _Updater_ScheduleMenuRebuildForGeneration(_UpdaterPauseGeneration)) {
		_UpdaterMenuRebuildPending := false
		AssertEqual("[ERROR] [Updater] Could not schedule " . Words . ": no timer.`n",
			_UpdPau_LogWithout(NoTimer, Schedule))
		AssertTrue(_UpdaterMenuRebuildPending)
	}
}

; What a refused schedule logs, whose answer must be false.
_UpdPau_LogWithout(NoTimer, Schedule) => UpdaterDouble_During([SetTimer, NoTimer],
	() => UpdaterLog_Of(() => AssertFalse(Schedule.Call())))
Test("Pause notices: a menu is drawn a moment later unless a pause comes first (pause-notices)",
	() => UpdaterRequests_Fresh(_UpdPau_Schedule))
