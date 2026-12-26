; tests/unit/updater/engine/test_background_cadence.ahk

; ==============================================================================
; MODULE: Background Cadence Tests
; DESCRIPTION:
; The timer behind the check nobody asked for. One timer at a time, one check
; per due date, nothing during a pause or a change of channel, and never a
; schedule that stops without a word in the log.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk

; Runs Fn(Timer, Clock, Asked) on an isolated check record.
; Timer keeps the armed callbacks, Asked the requests sent to GitHub.
_TBCad_With(Fn, Doubles := []) {
	Asked := []
	Timer := { Calls: 0, Delays: [], Pending: [], Answer: 1, Refuses: 0 }
	All := [[Updater_IsLocalSource, () => false], [Updater_CurrentVersion, () => "1.0.0"],
		[_Updater_FetchLatestJsonAsync, (Channel, Request, OnJson) => Asked.Push([Channel, Request, OnJson])]]
	All.Push(Doubles*)
	_TBGC_With((Store, Clock, Seen) => Fn(Timer, Clock, Asked),
		Map("seed", "7f3a9c21e5b04d68", "last_check_at", 1699999000), All)
}

; A scheduler that answers Timer.Answer, or fails to disarm when Refuses is set.
_TBCad_Scheduler(Timer) => (TimerFn, DelayMs) => _TBCad_Schedule(Timer, TimerFn, DelayMs)
_TBCad_Schedule(Timer, TimerFn, DelayMs) {
	_UCSch_Schedule(Timer, TimerFn, DelayMs)
	Answer := DelayMs == 0 ? (Timer.Refuses is Error ? Timer.Refuses : !Timer.Refuses) : Timer.Answer
	if Answer is Error
		throw Answer
	return Answer
}

_TBCad_Start(Timer) => Updater_StartBackgroundChecks(_TBCad_Scheduler(Timer))





; ===========================================
; ===========================================
; ======= 1/ Starting and stopping it =======
; ===========================================
; ===========================================

_TBCad_Starts() {
	_TBCad_With(Check)
	Check(Timer, Clock, Asked) {
		global UPDATER_CHECK_INTERVAL
		Answer := "unset"
		Log(Source?) => UpdaterLog_Of(() => Answer := Updater_StartBackgroundChecks(_TBCad_Scheduler(Timer), Source?))
		AssertEqual("[DEBUG] [Updater] Local source — background checks disabled.`n", Log(true))
		AssertEqual(true, Answer)
		UPDATER_CHECK_INTERVAL := 0
		AssertEqual("[DEBUG] [Updater] Check interval is 0 (never) — background checks disabled.`n", Log())
		AssertEqual(true, Answer)
		AssertEqual(0, Timer.Calls)
		UPDATER_CHECK_INTERVAL := 1
		_Updater_CheckState()
		Started := Log()
		AssertTrue(RegExMatch(Started, "^\[INFO\] \[Updater\] Background update checks armed \(every 1 s; next evaluation in 1 s, \w+\)\.\n$"), Started)
		AssertEqual(true, Answer)
		AssertEqual(1000, Timer.Delays[1])
		AssertEqual("[DEBUG] [Updater] Background checks already running — ignoring start.`n", Log())
		AssertEqual(true, Answer)
		AssertEqual(1, Timer.Pending.Length, "one timer at a time")
		Stopped := UpdaterLog_Of(() => Answer := Updater_StopBackgroundChecks())
		AssertEqual("[TRACE] [Updater] Stopping background update checks…`n[DONE] [Updater] Background update checks stopped.`n", Stopped)
		AssertEqual(true, Answer)
		AssertEqual(0, Timer.Pending.Length)
		AssertEqual("", UpdaterLog_Of(() => Answer := Updater_StopBackgroundChecks()), "there is nothing left to stop")
		AssertEqual(true, Answer)
	}
}
Test("updater cadence: the automatic check starts once and stops when asked", _TBCad_Starts)

_TBCad_RefusedStart() {
	_TBCad_With(Check)
	Check(Timer, Clock, Asked) {
		Answer := "unset"
		Log() => UpdaterLog_Of(() => Answer := _TBCad_Start(Timer))
		_Updater_CheckState()
		Stop := "[TRACE] [Updater] Stopping background update checks…`n[DONE] [Updater] Background update checks stopped.`n"
		for Pair in [[0, "the scheduler refused the timer"], [Error("no timers left"), "no timers left"]] {
			Timer.Answer := Pair[1]
			AssertEqual(Stop . "[ERROR] [Updater] Could not arm the background update timer: " . Pair[2] . ".`n", Log())
			AssertEqual(false, Answer)
			AssertEqual(0, Timer.Pending.Length)
		}
		Timer.Answer := 1
		Boundary := _Updater_BeginAsyncAdmissionBoundary("channel switch")
		AssertEqual("[DEBUG] [Updater] Background checks refused during channel replacement.`n", Log())
		AssertEqual(false, Answer)
		_Updater_EndAsyncAdmissionBoundary(Boundary)
		Log()
		AssertEqual(true, Answer, "a refusal leaves the next start free")
	}
}
Test("updater cadence: a timer that cannot be armed is reported", _TBCad_RefusedStart)

_TBCad_RefusedStop() {
	_TBCad_With(Check)
	Check(Timer, Clock, Asked) {
		global _UpdaterBackgroundOwner
		Answer := "unset"
		for Pair in [[1, "the scheduler refused to disarm it"], [Error("no timers left"), "no timers left"]] {
			Timer.Refuses := 0
			_TBCad_Start(Timer)
			Timer.Refuses := Pair[1]
			Log := UpdaterLog_Of(() => Answer := Updater_StopBackgroundChecks())
			AssertContains(Log, "[ERROR] [Updater] Could not disarm the background update timer: " . Pair[2] . ".`n")
			AssertEqual(false, Answer)
		}
		; Only the cadence it was asked about is stopped.
		Timer.Refuses := 0
		_TBCad_Start(Timer)
		AssertEqual("", UpdaterLog_Of(() => Answer := Updater_StopBackgroundChecks(false, {})))
		AssertEqual(false, Answer)
		AssertTrue(IsObject(_UpdaterBackgroundOwner))
		AssertEqual(true, Updater_StopBackgroundChecks(false, _UpdaterBackgroundOwner))
		AssertEqual(false, Updater_StopBackgroundChecks(false, {}), "nothing runs any more")
	}
}
Test("updater cadence: a timer that cannot be disarmed is reported", _TBCad_RefusedStop)

; What is already on its way is dropped with the timer, unless it is kept.
_TBCad_StopCancels() {
	Cancelled := 0
	_TBCad_With(Check, [[_Updater_CancelAsyncChecks, (*) => Cancelled += 1]])
	Check(Timer, Clock, Asked) {
		Updater_StopBackgroundChecks(false)
		AssertEqual(0, Cancelled)
		Updater_StopBackgroundChecks()
		AssertEqual(1, Cancelled)
	}
}
Test("updater cadence: stopping drops the request on its way", _TBCad_StopCancels)

; The scheduler of the driver itself, a one-shot of the machine.
_TBCad_RealTimer() {
	Fired := 0
	Tick := (*) => Fired += 1
	AssertEqual(true, _Updater_ScheduleBackgroundTimer(Tick, 1))
	UpdaterWait_Until(() => Fired == 1, "the timer fires")
	Asked := []
	UpdaterDoubles_With([[SetTimer, (Fn, Delay) => Asked.Push(Delay)]], () => (
		_Updater_ScheduleBackgroundTimer(Tick, 250), _Updater_ScheduleBackgroundTimer(Tick, 0)))
	AssertEqual(-250, Asked[1])
	AssertEqual(0, Asked[2], "a delay of 0 deletes the timer")
}
Test("updater cadence: the driver's timer is a one-shot", _TBCad_RealTimer)





; =============================
; =============================
; ======= 2/ Its checks =======
; =============================
; =============================

_TBCad_Asks() {
	_TBCad_With(Check)
	Check(Timer, Clock, Asked) {
		global UPDATER_CHECK_INTERVAL
		UPDATER_CHECK_INTERVAL := 3600
		Handled := []
		_TBCad_Start(Timer)
		First := Timer.Pending.RemoveAt(1)
		AssertEqual("", First.Call())
		AssertEqual(0, Asked.Length, "nothing is due yet")
		AssertEqual(1, Timer.Pending.Length, "the next look is armed")
		AssertEqual(false, First.Call(), "a callback counts once")
		Clock.Now += 86400
		Due := _Updater_ScheduleDecision()
		Log := UpdaterLog_Of(Timer.Pending.RemoveAt(1))
		AssertEqual("[INFO] [Updater] Background update check due (" . Due.Reason . ").`n", Log)
		AssertEqual(UpdateSchedule_Timing()["reevaluate_sec"] * 1000, Timer.Delays[Timer.Delays.Length])
		AssertEqual(1, Asked.Length)
		AssertEqual("main", Asked[1][1])
		AssertEqual("background", Asked[1][2].Origin)
		UpdaterDoubles_With([[_Updater_HandleBackgroundResult, (Arguments*) => Handled.Push(Arguments)]],
			() => (Asked[1][3].Call("{}", Asked[1][2]), Asked[1][3].Call("", Asked[1][2], "ended")))
		AssertEqual("{} 1.0.0 0", Handled[1][1] . " " . Handled[1][2] . " " . Handled[1][4])
		AssertTrue(Handled[1][3] == Asked[1][2])
		AssertEqual("ended", Handled[2][4])
	}
}
Test("updater cadence: a due check asks GitHub once and arms the next look", _TBCad_Asks)

; Each of these keeps the timer going and asks nothing.
_TBCad_Silent() {
	_TBCad_With(Check)
	Check(Timer, Clock, Asked) {
		_TBCad_Start(Timer)
		Clock.Now += 10 * 86400
		Suspend(1)
		try AssertEqual("", UpdaterLog_Of(Timer.Pending.RemoveAt(1)), "a paused driver is silent")
		finally Suspend(0)
		AssertEqual(1, Timer.Pending.Length)
		UpdaterDoubles_With([[Updater_IsLocalSource, () => true]], Timer.Pending.RemoveAt(1))
		AssertEqual(1, Timer.Pending.Length)
		AssertEqual(0, Asked.Length)
		Owner := _UpdaterBackgroundOwner
		AssertTrue(_Updater_BackgroundMayDispatch(Owner))
		AssertFalse(_Updater_BackgroundMayDispatch({}))
		Boundary := _Updater_BeginAsyncAdmissionBoundary("channel switch")
		AssertFalse(_Updater_BackgroundMayDispatch(Owner), "a change of channel asks nothing")
		_Updater_EndAsyncAdmissionBoundary(Boundary)
		Timer.Pending.RemoveAt(1).Call()
		AssertEqual(1, Asked.Length, "the check runs after the pause")
	}
}
Test("updater cadence: a pause delays the check without stopping its timer", _TBCad_Silent)

_TBCad_ScheduleFails() {
	_TBCad_With(Check)
	Check(Timer, Clock, Asked) {
		_TBCad_Start(Timer)
		Clock.Now += 86400
		Broken(*) {
			throw Error("bad record")
		}
		Log := UpdaterDoubles_With([[_Updater_ScheduleDecision, Broken]], () => UpdaterLog_Of(Timer.Pending.RemoveAt(1)))
		AssertEqual("[ERROR] [Updater] Update-check schedule could not be evaluated: bad record.`n", Log)
		AssertEqual(300000, Timer.Delays[Timer.Delays.Length], "it is looked at again later")
		AssertEqual(1, Timer.Pending.Length)
		AssertEqual(0, Asked.Length)
		Timer.Answer := 0
		Log := UpdaterLog_Of(() => AssertEqual(false, Timer.Pending.RemoveAt(1).Call()))
		AssertContains(Log, "[ERROR] [Updater] Could not re-arm the background update timer: the scheduler refused the timer.`n")
		AssertEqual(0, Asked.Length)
	}
}
Test("updater cadence: a schedule that cannot be read is looked at again", _TBCad_ScheduleFails)





; =============================================
; =============================================
; ======= 3/ What interrupts the arming =======
; =============================================
; =============================================

; A timer that fires while it is being armed is armed again, a few times at most.
_TBCad_FiresWhileArmed() {
	_TBCad_With(Check)
	Check(Timer, Clock, Asked) {
		global UPDATER_BACKGROUND_ARM_MAX_ATTEMPTS
		Early := UPDATER_BACKGROUND_ARM_MAX_ATTEMPTS, Calls := 0
		FiresAtOnce(TimerFn, DelayMs) {
			if DelayMs == 0
				return true
			Calls += 1
			if Calls <= Early
				AssertEqual(false, TimerFn.Call())
			return true
		}
		Log := UpdaterLog_Of(() => AssertEqual(false, Updater_StartBackgroundChecks(FiresAtOnce)))
		AssertEqual(UPDATER_BACKGROUND_ARM_MAX_ATTEMPTS, Calls)
		AssertContains(Log, "[ERROR] [Updater] Could not arm the background update timer: the timer fired each time it was armed.`n")
		Early := UPDATER_BACKGROUND_ARM_MAX_ATTEMPTS - 1, Calls := 0
		AssertEqual(true, Updater_StartBackgroundChecks(FiresAtOnce))
		AssertEqual(UPDATER_BACKGROUND_ARM_MAX_ATTEMPTS, Calls)
		AssertEqual(0, Asked.Length)
	}
}
Test("updater cadence: a timer that fires at once is armed again", _TBCad_FiresWhileArmed)

; The channel changes, or another start takes over, while the timer is armed.
_TBCad_Displaced() {
	_TBCad_With(Check)
	Check(Timer, Clock, Asked) {
		global _UpdaterBackgroundOwner
		During := 0
		Inner := _TBCad_Scheduler(Timer)
		Scheduler(TimerFn, DelayMs) {
			if DelayMs != 0 && During {
				Run := During, During := 0
				Run()
			}
			return Inner(TimerFn, DelayMs)
		}
		Boundary := 0
		During := () => Boundary := _Updater_BeginAsyncAdmissionBoundary("channel switch")
		Log := UpdaterLog_Of(() => AssertEqual(false, Updater_StartBackgroundChecks(Scheduler)))
		AssertContains(Log, "[ERROR] [Updater] Could not arm the background update timer: a channel replacement closed the timer.`n")
		AssertEqual(0, Timer.Pending.Length)
		AssertFalse(IsObject(_UpdaterBackgroundOwner))
		_Updater_EndAsyncAdmissionBoundary(Boundary)
		; A cadence closed while it is armed is freed whole, its scheduler included.
		Freed := 0
		Owned := {Call: (This, TimerFn, DelayMs) => DelayMs == 0 || !IsObject(Boundary := _Updater_BeginAsyncAdmissionBoundary("channel switch"))}
		Owned.DefineProp("__Delete", {Call: (*) => Freed += 1})
		Updater_StartBackgroundChecks(Owned), Owned := 0
		_Updater_EndAsyncAdmissionBoundary(Boundary)
		AssertEqual(1, Freed, "nothing keeps a closed cadence in memory")
		During := () => (Updater_StopBackgroundChecks(false), _TBCad_Start(Timer))
		Log := UpdaterLog_Of(() => AssertEqual(false, Updater_StartBackgroundChecks(Scheduler)))
		AssertFalse(InStr(Log, "[ERROR]"), "the start that took over is no failure")
		AssertEqual(1, Timer.Pending.Length, "only its timer is left")
		AssertTrue(ObjPtr(Timer.Pending[1]) == ObjPtr(_UpdaterBackgroundOwner.TimerFn))
		Updater_StopBackgroundChecks(false)
		; A stop before the timer exists has nothing to disarm.
		During := 0, Calls := Timer.Calls
		UpdaterDoubles_With([[_Updater_ArmBackgroundOwner, (*) => Updater_StopBackgroundChecks(false) && false]],
			() => AssertEqual(false, _TBCad_Start(Timer)))
		AssertEqual(Calls, Timer.Calls)
		AssertEqual(false, _Updater_ArmBackgroundOwner({}, -1000), "a stopped cadence arms nothing")
	}
}
Test("updater cadence: a change of channel or another start takes the timer over", _TBCad_Displaced)

_TBCad_Wakes() {
	_TBCad_With(Check)
	Check(Timer, Clock, Asked) {
		global _UpdaterBackgroundOwner
		Answer := "unset"
		Wake() => UpdaterLog_Of(() => Answer := _Updater_ReevaluateAfterWake())
		None := "[DEBUG] [Updater] No armed update-check timer to re-evaluate after a wake.`n"
		_Updater_CheckState()
		AssertEqual(None, Wake())
		AssertEqual(false, Answer)
		_TBCad_Start(Timer)
		Clock.Now += 2 * 86400
		Log := Wake()
		AssertEqual(true, Answer)
		AssertTrue(RegExMatch(Log, "^\[INFO\] \[Updater\] Update-check schedule re-evaluated after a wake: next evaluation in 30 s \(\w+\)\.\n$"), Log)
		AssertEqual(1, Timer.Pending.Length)
		_UpdaterBackgroundOwner.Phase := "fired"
		AssertEqual(None, Wake(), "a check already under way arms the next look itself")
		_UpdaterBackgroundOwner.Phase := "armed"
		Timer.Answer := 0
		Cancelled := 0
		UpdaterDoubles_With([[_Updater_CancelAsyncChecks, (*) => Cancelled += 1]], () => Wake())
		AssertEqual(0, Cancelled, "a check on its way is not lost with the timer")
		Timer.Answer := 1, _TBCad_Start(Timer), Timer.Answer := 0
		AssertContains(Wake(), "[ERROR] [Updater] Could not re-arm the background update timer after a wake: the scheduler refused the timer.`n")
		AssertEqual(false, Answer)
	}
}
Test("updater cadence: a wake looks at the schedule without waiting for the timer", _TBCad_Wakes)
