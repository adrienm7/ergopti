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





; =================================
; =================================
; ======= 5/ A click ==============
; =================================
; =================================

; A click on the gesture button with the registry, the elevation and the timers
; answered by the test; Extra answers for other functions. Returns what ran.
_OGW_Click(Job, Extra := Map(), OnDone := 0, Launch := 0) {
	Ran := []
	; Its second parameter is a variable, which only a replacement with that shape can fill.
	Elevate(This, Script, &Pid) => (Launch ? Launch.Call(Script) : Ran.Push(FileRead(Script, "UTF-8")), Pid := 4321)
	Answers := Map("TouchpadRegistryApply", (*) => true, "TouchpadRegistrySkipsDeviceRestart", (*) => false, "SetTimer", (*) => 0)
	for Name, Answer in Extra
		Answers[Name] := Answer
	Result := { ran: Ran, lines: "", started: "", job: 0 }
	Work() {
		global _OnboardingGestureJob
		GestureRestartRunElevated.DefineProp("Call", { Call: Elevate })
		try Result.lines := CoreCapturedLog(() => _LMDB_Watching(Answers, (Log) => Result.started := _Onboarding_StartGestureAuto(OnDone)))
		finally GestureRestartRunElevated.DeleteProp("Call")
		Result.job := _OnboardingGestureJob
		if Result.job["script"] != ""
			FSDelete(Result.job["script"])
	}
	_OGW_With(Job, Work)
	return Result
}

_OGW_ClickStarts() {
	Click := _OGW_Click(_OGW_Job(3, 0))
	AssertTrue(Click.started)
	AssertEqual("4 4321 0", Click.job["epoch"] . " " . Click.job["pid"] . " " . Click.job["starting"])
	AssertEqual(1, Click.ran.Length, "one elevated worker")
	AssertContains(Click.ran[1], Click.job["result"], "which writes its result where the wizard looks for it")
	; The worker of an earlier click ended: its result is told, then a new one starts.
	for Written in [true, false] {
		Told := []
		Earlier := _OGW_Job(3, Written ? 1 : 999999, "done", (Ok) => Told.Push(Ok))
		if Written
			FileAppend("0", Earlier["result"], "UTF-8-RAW")
		Click := _OGW_Click(Earlier)
		AssertTrue(Click.started, "an ended worker frees the button")
		AssertEqual(1, Told.Length)
		AssertEqual(Written, Told[1], "a worker that left no result failed")
	}
	Paused := _OGW_Job(3, 999999)
	try Click := (Suspend(true), _OGW_Click(Paused))
	finally Suspend(false)
	AssertFalse(Click.started, "a result still waiting for the end of a pause keeps the slot")
	AssertEqual(0, Click.ran.Length)
}
Test("onboarding gesture: a click starts one worker and tells the end of the earlier one (onboarding-gesture-click)", _OGW_ClickStarts)

_OGW_ClickRefused() {
	Private := _OGW_Click(_OGW_Job(3, 0), Map("TouchpadRegistrySkipsDeviceRestart", (*) => true))
	AssertTrue(Private.started, "an isolated profile is done without a worker")
	AssertEqual(0, Private.ran.Length)
	Reserve := _OGW_Click(_OGW_Job(3, 0), Map("_Onboarding_ReserveGestureAuto", (*) => _OGW_Raise("no timer")))
	AssertFalse(Reserve.started)
	AssertEqual(1, CoreCapturedLogCount(Reserve.lines, "[ERROR]", "Could not arm gesture auto-config completion: no timer"))
	Taken := _OGW_Click(_OGW_Job(3, 0), Map("_Onboarding_ReserveGestureAuto", (*) => false))
	AssertFalse(Taken.started, "a slot taken in between starts nothing")
	Full := _OGW_Click(_OGW_Job(3, 0), Map("FSWrite", (*) => false))
	AssertFalse(Full.started)
	AssertEqual(1, CoreCapturedLogCount(Full.lines, "[ERROR]", "Could not write gesture PS script"))
	AssertFalse(Full.job["starting"], "the next click can try again")
	AssertEqual(0, Private.ran.Length + Reserve.ran.Length + Taken.ran.Length + Full.ran.Length, "no worker is ever launched")
	; Another click took the slot while Windows asked for the elevation.
	Lost := _OGW_Click(_OGW_Job(3, 0), , , (Script) => (FSDelete(Script), _OGW_LoseSlot()))
	AssertFalse(Lost.started, "the wizard gets its answer")
	AssertEqual(1, CoreCapturedLogCount(Lost.lines, "[ERROR]", "lost its reservation while its worker started"))
	AssertEqual(0, Lost.job["pid"], "the worker of the other click is not replaced")
}
_OGW_Raise(Why) {
	throw Error(Why)
}
_OGW_LoseSlot() {
	global _OnboardingGestureJob
	_OnboardingGestureJob["starting"] := false
}
Test("onboarding gesture: a click that cannot start says why and frees the button (onboarding-gesture-click)", _OGW_ClickRefused)

_OGW_PollWaits() {
	Armed := []
	Job := _OGW_Job(5, 1, "starting", true)
	_OGW_With(Job, () => _LMDB_Watching(Map("SetTimer", (Fn, Period, *) => Armed.Push(Period)), (Log) => _Onboarding_PollGestureAuto(5)))
	AssertEqual(1, Armed.Length, "a worker still being started is asked again later")
	AssertEqual(-TimingsGet("gestures", "worker_result_poll_ms"), Armed[1])
	AssertEqual(1, Job["pid"])
}
Test("onboarding gesture: a poll during the start only waits (onboarding-gesture-pending)", _OGW_PollWaits)
