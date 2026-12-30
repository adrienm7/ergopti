; tests/unit/suite/test_critical_double.ahk

; ==============================================================================
; MODULE: Critical Double Tests
; DESCRIPTION:
; What replaces Critical during a test answers that test alone. The late timer of a
; hotstring module once ended a section inside an updater test, was judged as part of
; it, threw outside every test and left 230 tests of the suite unrun.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/core/critical_double.ahk
#Include %A_ScriptDir%/support/updater/chosen_install.ahk

; Runs Double(Fn), where a timer calls Critical while Fn waits between two sections of
; its own.
; @returns {String} What the timer met: "" when nothing refused it.
_TCD_Interrupted(Double) {
	Ran := false, Refusal := ""
	Interrupt() {
		try {
			Previous := Critical("Off")
			Critical("On")
			AssertTrue(A_IsCritical, "the timer reaches the real Critical")
			Critical(Previous)
		} catch Error as Err
			Refusal := Err.Message
		Ran := true
	}
	Body() {
		Critical("On")
		Critical("Off")
		SetTimer(Interrupt, -1)
		TestTimersAwait(Served)
	}
	Served() {
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while !Ran && A_TickCount < Deadline
			Sleep(1)
	}
	try Double.Call(Body)
	finally SetTimer(Interrupt, 0)
	AssertTrue(Ran, "the timer interrupted the function")
	return Refusal
}

_TCD_OwnThreadOnly() {
	Heard := ""
	Answer(Native, This, Asked) {
		Heard .= Asked . " "
		return Native.Call(This, Asked)
	}
	AssertEqual("", _TCD_Interrupted((Fn) => CriticalDouble_During(Answer, Fn)))
	AssertEqual("On Off ", Heard, "the timer's calls are not the test's")
}
Test("critical double: a timer that interrupts the test is not judged (critical-double-timer)", _TCD_OwnThreadOnly)

_TCD_UndividedInstall() {
	AssertEqual("", _TCD_Interrupted(ChosenInstall_Undivided))
}
Test("critical double: an undivided install judges its own sections (critical-double-timer)", _TCD_UndividedInstall)

_TCD_StillJudges() {
	Ends() {
		Critical("Off")
	}
	AssertThrows(() => ChosenInstall_Undivided(Ends), "a section the test ends without beginning it is told")
	AssertEqual(0, A_IsCritical)
	AssertEqual(7, CriticalDouble_During((Native, This, Asked) => 7, () => Critical("On")), "and its answer is the test's")
}
Test("critical double: the test's own thread is still judged (critical-double-timer)", _TCD_StillJudges)
