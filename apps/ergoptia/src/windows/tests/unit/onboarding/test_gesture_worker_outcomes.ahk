; tests/unit/onboarding/test_gesture_worker_outcomes.ahk

; ==============================================================================
; MODULE: Onboarding Gesture Worker Outcome Tests
; DESCRIPTION:
; The wizard registers touchpad gestures through one elevated worker that writes
; its own result. The page must report success only for that result, one worker
; at a time, and a worker that left nothing behind is a failure.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\support\long_temp.ahk





; =================================
; =================================
; ======= 1/ Fixtures =============
; =================================
; =================================

_OGW_Path(Suffix) {
	static Sequence := 0
	Sequence += 1
	return TestLongTemp() . "\ergopti-gesture-worker-" . A_ScriptHwnd . "-" . A_TickCount . "-" . Sequence . Suffix
}

_OGW_Job(Epoch, Pid, Extra*) {
	Job := Map("epoch", Epoch, "pid", Pid, "script", "", "result", _OGW_Path(".result"),
		"done", 0, "starting", false)
	loop Extra.Length // 2
		Job[Extra[A_Index * 2 - 1]] := Extra[A_Index * 2]
	return Job
}

; Runs Body with the given job installed, restoring the driver's own afterwards.
_OGW_With(Job, Body) {
	global _OnboardingGestureJob
	Saved := _OnboardingGestureJob
	_OnboardingGestureJob := Job
	try Body()
	finally {
		_OnboardingGestureJob := Saved
		try FileDelete(Job["result"])
		if Job["script"] != ""
			try FileDelete(Job["script"])
	}
}





; =================================
; =================================
; ======= 2/ Result ===============
; =================================
; =================================

_OGW_ResultText(Content) {
	Path := _OGW_Path(".result")
	if Content != "absent"
		FileAppend(Content, Path, "UTF-8-RAW")
	try return _Onboarding_ReadGestureAutoResult(Path)
	finally try FileDelete(Path)
}

_OGW_Results() {
	for Good in ["0", " 0 "]
		AssertTrue(_OGW_ResultText(Good), "the success token is success")
	for Bad in ["1", "00x", "", "-0x1", "0.5", "failed", "1`nNo Precision Touchpad HID device found."]
		AssertFalse(_OGW_ResultText(Bad), Bad)
	AssertFalse(_OGW_ResultText("absent"), "a missing result is never success")
}
Test("onboarding gesture: only the worker's success token is success (onboarding-gesture-result)", _OGW_Results)





; =================================
; =================================
; ======= 3/ Polling ==============
; =================================
; =================================

_OGW_PollDelivers() {
	for Outcome in [["0", true], ["1", false]] {
		Seen := []
		Script := _OGW_Path(".ps1")
		Job := _OGW_Job(4, 1, "script", Script, "done", (Ok) => Seen.Push(Ok))
		FileAppend("x", Script)
		FileAppend("x", Job["result"] . ".stage")
		FileAppend(Outcome[1], Job["result"], "UTF-8-RAW")
		_OGW_With(Job, () => _Onboarding_PollGestureAuto(4))
		AssertEqual(1, Seen.Length, "the wizard is told once")
		AssertEqual(Outcome[2], Seen[1])
		AssertEqual(0, Job["pid"])
		AssertEqual(0, Job["done"])
		for Left in [Script, Job["result"], Job["result"] . ".stage"]
			AssertFalse(FileExist(Left), "the worker files are removed")
	}
}
Test("onboarding gesture: a published result is delivered and cleaned up (onboarding-gesture-poll)",
	_OGW_PollDelivers)

_OGW_PollIgnores() {
	Seen := []
	Done := (Ok) => Seen.Push(Ok)
	Stale := _OGW_Job(5, 1, "done", Done)
	FileAppend("0", Stale["result"], "UTF-8-RAW")
	_OGW_With(Stale, () => _Onboarding_PollGestureAuto(4))
	AssertEqual(0, Seen.Length, "a poll of an earlier job says nothing")
	AssertEqual(1, Stale["pid"])
	Idle := _OGW_Job(5, 0, "done", Done)
	_OGW_With(Idle, () => _Onboarding_PollGestureAuto(5))
	AssertEqual(0, Seen.Length, "no worker means nothing to deliver")
	Running := _OGW_Job(5, DllCall("GetCurrentProcessId"), "done", Done)
	_OGW_With(Running, () => _Onboarding_PollGestureAuto(5))
	AssertEqual(0, Seen.Length, "a worker still alive without a result is not finished")
	AssertTrue(Running["pid"] != 0)
	Running["pid"] := 0
	Dead := _OGW_Job(5, 999999, "done", Done)
	_OGW_With(Dead, () => _Onboarding_PollGestureAuto(5))
	AssertEqual(1, Seen.Length, "a worker gone without a result has failed")
	AssertFalse(Seen[1])
}
Test("onboarding gesture: nothing is delivered before the worker ends (onboarding-gesture-pending)",
	_OGW_PollIgnores)

; How often one poll asks to come back later.
_OGW_Waits(Job, Epoch) {
	Asked := []
	Counted(This, Args*) {
		Asked.Push(Args)
		return (Func.Prototype.Call)(This, Args*)
	}
	TimingsGet.DefineProp("Call", { Call: Counted })
	try _OGW_With(Job, () => _Onboarding_PollGestureAuto(Epoch))
	finally TimingsGet.DeleteProp("Call")
	return Asked.Length
}

_OGW_PollStops() {
	Own := DllCall("GetCurrentProcessId")
	AssertEqual(1, _OGW_Waits(_OGW_Job(5, Own), 5), "setup: a worker still alive is asked again")
	AssertEqual(0, _OGW_Waits(_OGW_Job(5, Own), 4), "the poll of a replaced job ends")
	AssertEqual(0, _OGW_Waits(_OGW_Job(5, 0), 5), "without a worker there is nothing to wait for")
	Suspend(true)
	try AssertEqual(0, _OGW_Waits(_OGW_Job(5, 0), 5), "nor while the driver is paused")
	finally Suspend(false)
}
Test("onboarding gesture: a poll ends with its job (onboarding-gesture-poll-ends)", _OGW_PollStops)





; ======================================
; ======================================
; ======= 4/ Reservation ===============
; ======================================
; ======================================

_OGW_Reserves() {
	for Bad in [1, Map(), Map("starting", false)]
		AssertThrows(_Onboarding_ReserveGestureAuto.Bind(Bad), "only a starting job can be reserved")
	Timers := []
	Timer := (Fn, Period) => Timers.Push(Period)
	Candidate := _OGW_Job(7, 0, "starting", true)
	_OGW_With(_OGW_Job(6, 0), Reserve)
	Reserve() {
		global _OnboardingGestureJob
		AssertTrue(_Onboarding_ReserveGestureAuto(Candidate, Timer))
		AssertTrue(_OnboardingGestureJob == Candidate)
		AssertFalse(_Onboarding_ReserveGestureAuto(_OGW_Job(8, 0, "starting", true), Timer),
			"a second worker waits for the first")
		AssertFalse(_Onboarding_StartGestureAuto(0), "a click while starting does nothing")
		_Onboarding_AbortGestureAutoReservation(6)
		AssertTrue(_OnboardingGestureJob["starting"], "another job's abort changes nothing")
		_Onboarding_AbortGestureAutoReservation(7)
		AssertFalse(_OnboardingGestureJob["starting"])
		AssertEqual(0, _OnboardingGestureJob["done"])
	}
	AssertEqual(1, Timers.Length, "one completion poll is armed")
	AssertEqual(-TimingsGet("gestures", "worker_result_poll_ms"), Timers[1])
	Busy := _OGW_Job(9, 1)
	_OGW_With(Busy, () => AssertFalse(_Onboarding_ReserveGestureAuto(_OGW_Job(10, 0, "starting", true), Timer),
		"a running worker keeps the slot"))
}
Test("onboarding gesture: one worker at a time (onboarding-gesture-reservation)", _OGW_Reserves)
