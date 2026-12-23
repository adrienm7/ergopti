; tests/unit/core/lifecycle/engine/shutdown/test_key_release.ahk

; ==============================================================================
; MODULE: Key Release Of An Accepted Exit Tests
; DESCRIPTION:
; Typing through a reload lost keys: one struck while the previous driver tore down
; waited for its thread, and the teardown for the key (hosted Windows, 2026-12-23). These tests pin the release and
; that what the exit still saves does not take it for the user's pause. Its place in
; the exit is in test_onexit_terminal_order.ahk, and the check « typing through a
; Windows reload » types through real ones.
; ==============================================================================

#Requires AutoHotkey v2.0

; Releases with recorded steps, in a driver already suspended or not.
_KRX_Release(State, Suspended) {
	Steps := []
	Took := ExitKeyRelease(State, () => Steps.Push("answer"),
		(Value) => Steps.Push(Value ? "suspend" : "lift"), () => Suspended)
	Text := ""
	for Step in Steps
		Text .= (A_Index == 1 ? "" : ",") . Step
	return { took: Took, steps: Text }
}

_KRX_ReleasesOnce() {
	State := ExitKeyReleaseNew()
	AssertFalse(ExitKeyReleaseHoldsSuspend(State), "nothing is released before an exit is accepted")
	First := _KRX_Release(State, false)
	AssertEqual("answer,suspend,answer", First.steps,
		"the key already asked about is answered, also when it asked while the hotkeys were lifted")
	AssertTrue(First.took)
	AssertTrue(ExitKeyReleaseHoldsSuspend(State), "the suspension is the exit's own")
	AssertEqual("", _KRX_Release(State, true).steps, "a second call does nothing")
	AssertTrue(ExitKeyReleaseHoldsSuspend(State), "and forgets nothing")
}
Test("exit key release: suspends once and answers the keyboard hook (exit-key-release)", _KRX_ReleasesOnce)

_KRX_KeepsAPause() {
	State := ExitKeyReleaseNew()
	Paused := _KRX_Release(State, true)
	AssertEqual("answer,answer", Paused.steps, "a paused driver is suspended already")
	AssertFalse(ExitKeyReleaseHoldsSuspend(State), "a driver quit while paused stays paused for what it saves")
}
Test("exit key release: a pause stays a pause (exit-key-release)", _KRX_KeepsAPause)

_KRX_LetsKeysThrough() {
	Asked := []
	AssertTrue(ExitKeysLetThrough(() => (Asked.Push("remove"), true)), "the hooks are gone")
	AssertFalse(ExitKeysLetThrough(() => false), "a hook that stays is said")
	ExitKeysServeAgain((Install) => Asked.Push("install " . Install))
	AssertEqual("remove", Asked[1])
	AssertEqual("install 0", Asked[2],
		"a refused exit asks AutoHotkey for the hooks its hotkeys need, and forces none")
}
Test("exit key release: an exit takes no key, a refused one serves them again (exit-key-release)", _KRX_LetsKeysThrough)

_KRX_ServesTheKeyInHand() {
	State := ExitKeyReleaseNew()
	AssertFalse(ExitKeysMustServeFirst(() => false, State), "nothing waits")
	Waits := 0
	loop 10
		Waits += ExitKeysMustServeFirst(() => true, State)
	AssertEqual(3, Waits, "typing cannot hold a reload back for ever")
}
Test("exit key release: a key already taken is served first, a few times at most (exit-key-release)", _KRX_ServesTheKeyInHand)

_KRX_SeesAQueuedHotkey() {
	static AHK_HOTSTRING := 0x401, PM_REMOVE := 1, Msg := Buffer(A_PtrSize == 8 ? 48 : 28, 0)
	PreviousCritical := Critical("On")
	try {
		AssertFalse(_ExitKeysQueued(), "no hotkey is queued")
		; To the thread, with no window: nothing can dispatch it.
		DllCall("User32\PostThreadMessageW", "UInt", DllCall("Kernel32\GetCurrentThreadId", "UInt"),
			"UInt", AHK_HOTSTRING, "Ptr", 0, "Ptr", 0)
		AssertTrue(_ExitKeysQueued(), "a queued one is seen")
		AssertTrue(_ExitKeysQueued(), "and stays queued")
	} finally {
		DllCall("User32\PeekMessageW", "Ptr", Msg, "Ptr", -1, "UInt", AHK_HOTSTRING,
			"UInt", AHK_HOTSTRING, "UInt", PM_REMOVE, "Int")
		Critical(PreviousCritical)
	}
}
Test("exit key release: a hotkey the hook posted is seen in the queue (exit-key-release)", _KRX_SeesAQueuedHotkey)

; How often the last drain of the system events treated the driver as paused.
_KRX_DrainPauses() {
	Counted := { pauses: 0 }
	SavedOwner := KLWatch.system_events
	KLWatch.system_events := { Stopping: false, LastFailure: "",
		Pause: (*) => Counted.pauses += 1, Stop: (*) => true, Drain: (*) => true }
	try _KL_Watchers_SystemDrain(true)
	finally KLWatch.system_events := SavedOwner
	return Counted.pauses
}

_KRX_TheExitStillSaves() {
	State := _ExitKeyReleaseState()
	SavedTook := State["took_suspend"], WasSuspended := A_IsSuspended
	try {
		Suspend(true)
		State["took_suspend"] := false
		AssertTrue(KL_CaptureHeld(), "a pause holds the capture")
		AssertEqual(1, _KRX_DrainPauses(), "and the last drain leaves the paused time out")
		State["took_suspend"] := true
		AssertFalse(KL_CaptureHeld(), "the exit's own suspension is no pause")
		AssertEqual(0, _KRX_DrainPauses(), "an active driver keeps its last moments")
	} finally {
		State["took_suspend"] := SavedTook
		Suspend(WasSuspended)
	}
}
Test("exit key release: the metrics keep the last moments of an active driver (exit-key-release)", _KRX_TheExitStillSaves)
