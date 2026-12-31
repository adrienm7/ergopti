; tests/unit/updater/engine/test_pause_notices.ahk

; ==============================================================================
; MODULE: Menu After A Pause Tests
; DESCRIPTION:
; What the end of a pause does for the updater: the menu whose drawing the pause
; put off is drawn once, unless another pause came in between.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/scripted_request.ahk
#Include %A_ScriptDir%/support/updater/fresh_requests.ahk
#Include %A_ScriptDir%/support/updater/function_double.ahk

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
Test("Menu after a pause: a menu that could not be drawn is drawn later (menu-after-pause)",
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
		AssertFalse(Updater_OnSuspendResume(false, Worker), "no drawing waits")
		_Updater_MarkMenuRebuildPending()
		AssertFalse(Updater_OnSuspendResume(true, Worker), "the pause is still on")
		Suspend(1)
		AssertFalse(Updater_OnSuspendResume(, Worker))
		AssertFalse(Updater_OnSuspendResume(false, Worker), "a pause in force refuses the drawing itself")
		Suspend(0)
		AssertTrue(_UpdaterMenuRebuildPending)
		AssertEqual(0, Drawn)
		AssertTrue(Updater_OnSuspendResume(false, Worker))
		AssertEqual(1, Drawn)
		AssertFalse(_UpdaterMenuRebuildPending)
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
		AssertEqual(2, Drawn)
	}
	UpdaterDouble_During([RebuildTrayMenu, Draw], Body)
}
Test("Menu after a pause: the menu put off by a pause is drawn at its end (menu-after-pause)",
	() => UpdaterRequests_Fresh(_UpdPau_MenuAfterPause))

_UpdPau_Schedule() {
	global _UpdaterMenuRebuildPending, _UpdaterPauseGeneration
	Timers := []
	Arm(Callback, Period := 250, *) => Timers.Push({Callback: Callback, Period: Period})
	Automatic := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_BACKGROUND, false)
	Body() {
		_Updater_MarkMenuRebuildPending()
		AssertTrue(Updater_OnSuspendResume(false))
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
Test("Menu after a pause: a menu is drawn a moment later unless a pause comes first (menu-after-pause)",
	() => UpdaterRequests_Fresh(_UpdPau_Schedule))
