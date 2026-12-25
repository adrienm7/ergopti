; tests/unit/onboarding/test_gesture_worker_start.ahk

; ==============================================================================
; MODULE: Onboarding Gesture Worker Start Tests
; DESCRIPTION:
; What a click on the wizard's gesture button starts, in a private child whose
; registry and elevation ports are passive: a refused write, a refused launch,
; and one running worker that reports once.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\support\long_temp.ahk





; ==================================
; ==================================
; ======= 1/ Child scenarios =======
; ==================================
; ==================================

; Runs one scenario of the fixture and returns what it printed.
_OGWS_Run(Mode) {
	global _DriverDir
	static Serial := 0
	Folder := TestLongTemp() . "\ergopti-gesture-start-" . A_ScriptHwnd . "-" . A_TickCount . "-" . ++Serial
	DirCreate(Folder)
	try {
		Script := Folder . "\subject.ahk", Output := Folder . "\out.txt"
		FileAppend("#Requires AutoHotkey v2.0`n#Warn All, Off`n"
			. "#Include " . _DriverDir . "\onboarding\ui\gesture_registration.ahk`n"
			. "#Include " . _DriverDir . "\tests\fixtures\onboarding\gesture_start_body.ahk`n", Script, "UTF-8")
		EnvSet("ERGOPTI_TEST_SETTLE_MS", TEST_NATIVE_SETTLE_TIMEOUT_MS)
		RunWait(A_ComSpec . ' /c ""' . A_AhkPath . '" /ErrorStdOut=UTF-8 "' . Script . '" ' . Mode
			. ' > "' . Output . '" 2>&1"', , "Hide")
		return StrReplace(FileRead(Output, "UTF-8"), "`r", "")
	} finally DirDelete(Folder, true)
}

_OGWS_Refused() {
	Said := _OGWS_Run("refused")
	AssertContains(Said, "started=0`nlaunches=0`n", "nothing elevated runs when the values were not written")
	AssertContains(Said, "the touchpad values were not backed up and written", "the refusal is logged")
}
Test("onboarding gesture: an unwritten registry refuses and says why (onboarding-gesture-start)", _OGWS_Refused)

_OGWS_LaunchFails() {
	Said := _OGWS_Run("launch-fails")
	AssertContains(Said, "first=0`nsecond=0`nlaunches=2`n", "a refused launch fails and the next click tries again")
}
Test("onboarding gesture: a refused elevation fails and frees the slot (onboarding-gesture-start)", _OGWS_LaunchFails)

_OGWS_Running() {
	Said := _OGWS_Run("running")
	AssertContains(Said, "first=1`nearly=0`n", "a stale result never answers for a new worker")
	AssertContains(Said, "second=0`n", "a click while the worker runs starts nothing")
	AssertContains(Said, "delivered=1,1`nafter=1`n", "the worker reports success once and polling stops")
}
Test("onboarding gesture: one started worker reports once (onboarding-gesture-start)", _OGWS_Running)
