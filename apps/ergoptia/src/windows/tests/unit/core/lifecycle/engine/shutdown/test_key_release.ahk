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
	State := ExitKeyReleaseNew()
	ExitKeysServeAgain(() => Asked.Push("restore too early"), State)
	AssertTrue(ExitKeysLetThrough(() => (Asked.Push("remove"), true), State), "the hooks are gone")
	AssertFalse(ExitKeysLetThrough(() => false, State), "a hook that stays is said")
	ExitKeysServeAgain(() => Asked.Push("restore"), State)
	ExitKeysServeAgain(() => Asked.Push("restore twice"), State)
	AssertEqual(2, Asked.Length, "the hooks come back once, and only after they went")
	AssertEqual("remove", Asked[1])
	AssertEqual("restore", Asked[2])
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

_KRX_TheLastWaitTakesNoOtherKey() {
	State := ExitKeyReleaseNew(), Restored := [], Removed := []
	Remove() {
		Removed.Push(A_Index)
		return true
	}
	Refuse() {
		ExitKeysLetThrough(Remove, State)
		ExitKeysMustServeFirst(() => true, State)
		ExitKeysServeAgain(() => Restored.Push(A_Index), State)
	}
	loop 2
		Refuse()
	AssertEqual(2, Restored.Length, "a wait puts the hooks back, so the keys stay in order")
	Refuse()
	AssertEqual(2, Restored.Length, "the last wait leaves them out: nothing would wait for another key")
	AssertTrue(ExitKeysLetThrough(Remove, State), "the last request finds them out")
	AssertEqual(3, Removed.Length, "and does not touch them: that would put them back for a moment")
	ExitKeysLetThrough(Remove, State)
	AssertEqual(4, Removed.Length, "the end of the exit removes what the teardown installed")
	ExitKeysServeAgain(() => Restored.Push("refused"), State)
	AssertEqual(3, Restored.Length, "an exit refused for good serves the keys again")
}
Test("exit key release: no key is taken after the last wait (exit-key-release)", _KRX_TheLastWaitTakesNoOtherKey)
Test("exit key release: a key already taken is served first, a few times at most (exit-key-release)", _KRX_ServesTheKeyInHand)

_KRX_SeesAKeyBeingServed() {
	AssertTrue(ExitMayInterruptKey(() => 80), "a key struck just before may still be served")
	AssertFalse(ExitMayInterruptKey(() => 60000), "nobody types")
}
Test("exit key release: input just before an exit may still be served (exit-key-release)", _KRX_SeesAKeyBeingServed)

_KRX_TheGuardLeavesTheHooksOut() {
	State := _ExitKeyReleaseState()
	Saved := State["let_through"]
	try {
		State["let_through"] := false
		AssertFalse(ExitKeysAreOut(), "a driver that serves the keys has its hooks")
		State["let_through"] := true
		AssertTrue(_KeyboardHookGuardInputBusy(), "the guard installs no hook between two requests of an exit")
	} finally State["let_through"] := Saved
}
Test("exit key release: the hook guard waits while an exit has the hooks out (exit-key-release)", _KRX_TheGuardLeavesTheHooksOut)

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
