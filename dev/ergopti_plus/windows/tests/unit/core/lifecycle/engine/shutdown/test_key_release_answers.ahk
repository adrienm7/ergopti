; tests/unit/core/lifecycle/engine/shutdown/test_key_release_answers.ahk

; ==============================================================================
; MODULE: Key Release Answer Tests
; DESCRIPTION:
; What each step of the key release answers and records: the state a release
; starts from, which waits are counted, and how a real suspension is read. The
; order of the steps is in test_key_release.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_KRA_AReleaseStartsFromNothing() {
	State := ExitKeyReleaseNew()
	AssertEqual(0, State["released"])
	AssertEqual(0, State["took_suspend"])
	AssertEqual(0, State["waits"])
	AssertEqual(0, ExitKeyReleaseHoldsSuspend(State))
	AssertFalse(ExitKeyReleaseNew() == State, "each process and each test has its own")
	AssertTrue(_ExitKeyReleaseState() == _ExitKeyReleaseState(), "a process has one")
}
Test("exit key release: a release starts with nothing done (exit-key-release-answers)", _KRA_AReleaseStartsFromNothing)

_KRA_OnlyAPendingKeyIsCounted() {
	State := ExitKeyReleaseNew(), Asked := 0
	loop 5
		AssertEqual(0, ExitKeysMustServeFirst(() => (Asked += 1, false), State), "no key waits")
	AssertEqual(5, Asked)
	AssertEqual(0, State["waits"], "a look that found no key costs no wait")
	loop 3 {
		AssertEqual(1, ExitKeysMustServeFirst(() => true, State), "wait " . A_Index)
		AssertEqual(A_Index, State["waits"])
	}
	AssertEqual(0, ExitKeysMustServeFirst(() => (Asked += 1, true), State), "the fourth key does not hold the reload")
	AssertEqual(5, Asked, "a spent budget asks nothing any more")
	AssertEqual(3, State["waits"])
}
Test("exit key release: only a key that waits spends the budget (exit-key-release-answers)", _KRA_OnlyAPendingKeyIsCounted)

_KRA_TheRealSuspensionIsRead() {
	WasSuspended := A_IsSuspended
	try {
		for Row in [[true, 0, 0], [false, 1, 1]] {
			Suspend(Row[1])
			AssertEqual(Row[1], _ExitKeyReleaseIsSuspended())
			State := ExitKeyReleaseNew(), Asked := []
			AssertEqual(Row[2], ExitKeyRelease(State, () => 0, (Value) => Asked.Push(Value)))
			AssertEqual(Row[3], Asked.Length, "a paused driver is not suspended again")
			AssertEqual(1, State["released"])
			AssertEqual(Row[2], State["took_suspend"])
			AssertEqual(0, ExitKeyRelease(State, () => Asked.Push("again"), (Value) => Asked.Push(Value)),
				"a release happens once")
			AssertEqual(Row[3], Asked.Length)
		}
	} finally Suspend(WasSuspended)
}
Test("exit key release: the driver's real suspension decides who holds it (exit-key-release-answers)",
	_KRA_TheRealSuspensionIsRead)
