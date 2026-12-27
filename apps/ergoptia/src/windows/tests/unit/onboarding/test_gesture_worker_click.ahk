; tests/unit/onboarding/test_gesture_worker_click.ahk

; ==============================================================================
; MODULE: Onboarding Gesture Click Tests
; DESCRIPTION:
; What a click on the wizard's gesture button does in every state it can find:
; an idle slot, a worker still starting, running, finished or gone, a paused
; driver, a refused launch. Run in a private child whose machine ports are
; passive; the slot's own rules are checked in this process.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\support\long_temp.ahk





; ====================================
; ====================================
; ======= 1/ Clicks in a child =======
; ====================================
; ====================================

; Runs one scenario of the fixture and requires exactly these lines.
_OGC_Expect(Mode, Lines) {
	global _DriverDir
	static Serial := 0
	Folder := TestLongTemp() . "\ergopti-gesture-click-" . A_ScriptHwnd . "-" . A_TickCount . "-" . ++Serial
	DirCreate(Folder)
	try {
		Script := Folder . "\subject.ahk", Output := Folder . "\out.txt"
		FileAppend("#Requires AutoHotkey v2.0`n#NoTrayIcon`n#Warn All, Off`n"
			. "#Include " . _DriverDir . "\onboarding\ui\gesture_registration.ahk`n"
			. "#Include " . _DriverDir . "\tests\fixtures\onboarding\gesture_click_body.ahk`n", Script, "UTF-8")
		EnvSet("ERGOPTI_TEST_SETTLE_MS", TEST_NATIVE_SETTLE_TIMEOUT_MS)
		RunWait(A_ComSpec . ' /c ""' . A_AhkPath . '" /ErrorStdOut=UTF-8 "' . Script . '" ' . Mode
			. ' > "' . Output . '" 2>&1"', , "Hide")
		Said := RTrim(StrReplace(FileRead(Output, "UTF-8"), "`r", ""), "`n")
	} finally DirDelete(Folder, true)
	Expected := ""
	for Line in Lines
		Expected .= (A_Index > 1 ? "`n" : "") . Line
	AssertEqual(Expected, Said, Mode)
}

_OGC_Files() {
	_OGC_Expect("Files", ["idle: started=1 written=1 launched=1 told=nothing",
		"worker=.ps1 EFBBBF2320C3A9 stale=no", "told=1", "left.ps1=no", "left.result=no", "left.result.stage=no"])
}
Test("onboarding gesture click: the worker gets a marked UTF-8 script and leaves no file (onboarding-gesture-click)",
	_OGC_Files)

_OGC_Refusals() {
	_OGC_Expect("Refusals", ["logged Could not arm gesture auto-config completion: timings unreadable.",
		"no timing: started=0 written=1 launched=0 told=nothing", "logged Could not write gesture PS script.",
		"no script: started=0 written=2 launched=0 told=nothing",
		"logged Gesture auto-config launch failed: elevation refused.",
		"refused prompt: started=0 written=3 launched=1 told=nothing", "left script=no",
		"next click: started=1 written=4 launched=2 told=nothing"])
}
Test("onboarding gesture click: a refused start says why and the next click starts (onboarding-gesture-click)",
	_OGC_Refusals)

_OGC_Isolated() {
	_OGC_Expect("Isolated", ["isolated: started=1 written=1 launched=0 told=1"])
}
Test("onboarding gesture click: an isolated profile asks for no elevation (onboarding-gesture-click)", _OGC_Isolated)

_OGC_Earlier() {
	_OGC_Expect("Earlier", ["starting: started=0 written=0 launched=0 told=nothing",
		"running: started=0 written=0 launched=0 told=nothing", "running: polls armed=0",
		"logged Gesture auto-config result missing.", "vanished: started=1 written=1 launched=1 told=0",
		"finished: started=1 written=1 launched=1 told=1"])
}
Test("onboarding gesture click: an earlier worker is waited for, or reported before the next (onboarding-gesture-click)",
	_OGC_Earlier)

_OGC_Paused() {
	_OGC_Expect("Paused", ["paused: started=0 written=0 launched=0 told=nothing", "still paused: told=nothing",
		"resumed: told=1", "resumed: told in all=1"])
}
Test("onboarding gesture click: a paused driver reports once it resumes (onboarding-gesture-click)", _OGC_Paused)

_OGC_SlowPrompt() {
	_OGC_Expect("SlowPrompt", ["slow prompt: started=1 written=1 launched=1 told=nothing", "accepted: told=1",
		"accepted: told in all=1"])
}
Test("onboarding gesture click: a prompt answered late still reports, once (onboarding-gesture-click)", _OGC_SlowPrompt)

_OGC_Overtaken() {
	Lost := ": Onboarding gesture reservation was lost before PID publication. pid=0"
	_OGC_Expect("Overtaken", ["overtaken: started=0 written=0 launched=0 told=nothing", "aborted" . Lost,
		"replaced" . Lost, "unmarked" . Lost])
}
Test("onboarding gesture click: a click overtaken by another never takes its slot (onboarding-gesture-click)",
	_OGC_Overtaken)





; ==================================
; ==================================
; ======= 2/ Slot and result =======
; ==================================
; ==================================

_OGC_WithSlot(Slot, Body) {
	global _OnboardingGestureJob
	Saved := _OnboardingGestureJob
	_OnboardingGestureJob := Slot
	try Body.Call(Slot)
	finally _OnboardingGestureJob := Saved
}

_OGC_OnlyStarting() {
	Armed := []
	Refused(Slot) {
		for Bad in [1, Map("epoch", 4, "starting", false), Map("epoch", 4)] {
			Said := ""
			try _Onboarding_ReserveGestureAuto(Bad, (*) => Armed.Push(1))
			catch TypeError as Err
				Said := Err.Message
			AssertContains(Said, "requires a starting candidate", "case " . A_Index . " names what is missing")
		}
		AssertTrue(_OnboardingGestureJob == Slot, "the slot is not taken")
	}
	_OGC_WithSlot(Map("epoch", 3, "pid", 0, "starting", false), Refused)
	AssertEqual(0, Armed.Length, "no poll is armed for a refused candidate")
}
Test("onboarding gesture slot: only a starting candidate takes it (onboarding-gesture-click)", _OGC_OnlyStarting)

_OGC_Abort() {
	Done := (*) => 0
	_OGC_WithSlot(Map("epoch", 5, "pid", 0, "done", Done, "starting", true), AbortStarting)
	AbortStarting(Slot) {
		_Onboarding_AbortGestureAutoReservation(5)
		AssertEqual(0, Slot["starting"])
		AssertEqual(0, Slot["done"], "an aborted start lets go of the page's callback")
	}
	_OGC_WithSlot(Map("epoch", 5, "pid", 9, "done", Done), KeepRunning)
	KeepRunning(Slot) {
		_Onboarding_AbortGestureAutoReservation(5)
		AssertTrue(Slot["done"] == Done, "a worker past its start keeps its callback")
	}
}
Test("onboarding gesture slot: an abort releases a start and nothing else (onboarding-gesture-click)", _OGC_Abort)

_OGC_ResultLogs() {
	Path := TestLongTemp() . "\ergopti-gesture-click-" . A_ScriptHwnd . "-" . A_TickCount . ".result"
	Lines := _OBLOG_Capture(() => AssertFalse(_Onboarding_ReadGestureAutoResult(Path)))
	AssertEqual(1, _OBLOG_Count(Lines, "Gesture auto-config result missing."))
	FileAppend(" 1603 ", Path, "UTF-8-RAW")
	try Lines := _OBLOG_Capture(() => AssertFalse(_Onboarding_ReadGestureAutoResult(Path)))
	finally FileDelete(Path)
	AssertEqual(1, _OBLOG_Count(Lines, "invalid/failing result: 1603."), "the code the worker left is logged")
}
Test("onboarding gesture result: a missing or failing result is logged (onboarding-gesture-click)", _OGC_ResultLogs)
