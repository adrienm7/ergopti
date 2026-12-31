; tests/meta/gestures/test_click_hold_transaction.ahk

; ==============================================================================
; MODULE: Gesture Click-Hold Transaction Meta Test
; DESCRIPTION:
; What the keyboard watcher of a click hold does when it is stopped, refused or
; shared. The press, its rollback and its release run in
; test_gesture_click_hold, in the gestures package.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================================
; ====================================================
; ======= 1/ Watcher ownership ========================
; ====================================================
; ====================================================

_GCHT_AbsentHoldsAcknowledgeRelease() {
	global GestureLeftClickHeld, GestureRightClickHeld, GestureKeyboardHook
	SavedLeft := GestureLeftClickHeld
	SavedRight := GestureRightClickHeld
	SavedHook := GestureKeyboardHook
	try {
		GestureLeftClickHeld := false
		GestureRightClickHeld := false
		GestureKeyboardHook := 0
		AssertTrue(GestureReleaseLeftClick(),
			"an absent left hold must acknowledge terminal release")
		AssertTrue(GestureReleaseRightClick(),
			"an absent right hold must acknowledge terminal release")
	} finally {
		GestureLeftClickHeld := SavedLeft
		GestureRightClickHeld := SavedRight
		GestureKeyboardHook := SavedHook
	}
}
Test("gestures: absent click holds acknowledge idempotent release (gesture-click-release-debt)",
	_GCHT_AbsentHoldsAcknowledgeRelease)

class _GCHT_RefusingKeyboardHook {
	__New() {
		this.StopCalls := 0
		this.InProgress := false
	}

	Stop() {
		this.StopCalls += 1
		throw Error("injected stop refusal")
	}
}

class _GCHT_AcceptingKeyboardHook {
	__New() {
		this.StopCalls := 0
		this.InProgress := false
	}

	Stop() {
		this.StopCalls += 1
	}
}

_GCHT_KeyboardStopRefusalRetainsExactOwner() {
	global GestureKeyboardHook
	SavedHook := GestureKeyboardHook
	RefusingHook := _GCHT_RefusingKeyboardHook()
	GestureKeyboardHook := RefusingHook
	try {
		AssertFalse(GestureStopKeyboardWatcher(),
			"a refused InputHook stop must remain non-terminal")
		AssertEqual(1, RefusingHook.StopCalls,
			"the exact keyboard watcher must receive one stop attempt")
		AssertTrue(GestureKeyboardHook == RefusingHook,
			"a refused stop must retain the exact live hook for retry")
	} finally {
		GestureKeyboardHook := SavedHook
	}
}
Test("gestures: keyboard watcher stop refusal retains the exact owner (gesture-keywatcher-stop-debt)",
	_GCHT_KeyboardStopRefusalRetainsExactOwner)

_GCHT_KeyboardStopSuccessRetiresExactOwner() {
	global GestureKeyboardHook
	SavedHook := GestureKeyboardHook
	AcceptingHook := _GCHT_AcceptingKeyboardHook()
	GestureKeyboardHook := AcceptingHook
	try {
		AssertTrue(GestureStopKeyboardWatcher(),
			"an accepted InputHook stop must acknowledge terminal cleanup")
		AssertEqual(1, AcceptingHook.StopCalls)
		AssertEqual(0, GestureKeyboardHook,
			"only an accepted stop may retire the exact hook owner")
	} finally {
		GestureKeyboardHook := SavedHook
	}
}
Test("gestures: accepted keyboard watcher stop retires the exact owner (gesture-keywatcher-stop-debt)",
	_GCHT_KeyboardStopSuccessRetiresExactOwner)

_GCHT_ActiveWatcherIsShared() {
	global GestureKeyboardHook
	SavedHook := GestureKeyboardHook
	Hook := _GCHT_AcceptingKeyboardHook()
	Hook.InProgress := true
	try {
		GestureKeyboardHook := Hook
		AssertTrue(GestureStartKeyboardWatcher())
		AssertTrue(GestureKeyboardHook == Hook, "an active observer keeps its exact owner")
		AssertEqual(0, Hook.StopCalls, "another held button must not remove the existing release path")
	} finally GestureKeyboardHook := SavedHook
}
Test("gestures: active click watcher is shared (gesture-shared-active-watcher)", _GCHT_ActiveWatcherIsShared)
