; tests/unit/keyboard/engine/tap_hold/test_home_row_input_modifiers.ahk

; ==============================================================================
; MODULE: The modifiers and letters the home row sends on Windows
; DESCRIPTION:
; Which key each finger holds, what a key struck around it is sent under, and the
; real press and release of a modifier through the tap-hold ledger, down to the
; edges Windows would get. The world is test_home_row.ahk's (_THR_With).
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Under what it is =======
; ===================================
; ===================================

; Each finger's key, its modifier, the name the keyboard state has for it and its symbol.
_THHI_Fingers() => [["SC01E", "LWin", "LWin", "#"], ["SC01F", "LAlt", "Alt", "!"],
	["SC020", "LCtrl", "Ctrl", "^"], ["SC021", "LShift", "Shift", "+"]]

_THHI_EachFinger() {
	global _THR_ON
	Limit := TimingsGet("tap_hold", "home_row_hotkey_backlog_ms")
	Body(World) {
		for Index, Finger in _THHI_Fingers() {
			Key := Finger[1], At := Index * 10000
			_THR_Play(World, ["down", At, Key], ["tick", At + 250])
			World["held"][Finger[3]] := true
			World["log"] := ""
			AssertEqual("SC016v", _THR_Play(World, ["down", At + 300, "SC016"]),
				Finger[2] . " of the home row stays for the key it is for")
			AssertEqual("SC016^ yield -" . Finger[2], _THR_Play(World, ["up", At + 340, "SC016"], ["up", At + 400, Key]))
			World["held"].Delete(Finger[3])
			World["now"] := 1000 + At + 400 + Limit
			HomeRowKey(Finger[4] . "$SC016")
			AssertEqual("SC016v", _THR_Play(World), Finger[2] . " just let go was none of the hand's")
			_THR_Play(World, ["up", At + 420 + Limit, "SC016"])
			World["now"] := 1000 + At + 401 + Limit
			World["log"] := ""
			HomeRowKey(Finger[4] . "$SC016")
			AssertEqual("{Blind}" . Finger[4] . "{SC016 down}", World["log"], "a moment later it is")
			_THR_Play(World, ["up", At + 440 + Limit, "SC016"])
		}
	}
	_THHI_With(_THR_ON, Body)
}
Test("home row input: each finger holds its modifier, and only its own presses are left out (home-row-own-modifier)", _THHI_EachFinger)

; A Shift of the hand that follows the home row's own is seen held, not guessed.
_THHI_HandShiftRightAfter() {
	global _THR_ON
	Body(World) {
		_THR_Play(World, ["down", 0, "SC021"], ["down", 40, "SC016"], ["up", 80, "SC016"], ["up", 120, "SC021"])
		World["held"]["Shift"] := true, World["now"] := 1140, World["log"] := ""
		HomeRowKey("*$SC016")
		AssertEqual("{Blind}{SC016 down}", World["log"], "the letter keeps the Shift the hand holds now")
	}
	_THHI_With(_THR_ON, Body)
}
Test("home row input: a Shift of the hand just after the home row's counts (home-row-own-release)", _THHI_HandShiftRightAfter)

; The wait for the emulation is taken once, by the first edge after a letter.
_THHI_OneWaitPerLetter() {
	global _THR_ON
	_THHI_With(_THR_ON, (World) => (
		_THR_Play(World, ["down", 0, "SC021"], ["up", 50, "SC021"]),
		AssertEqual("yield +LShift -LShift",
			_THR_Play(World, ["down", 1000, "SC021"], ["tick", 1250], ["click", 1300], ["up", 1350, "SC021"]))))
}
Test("home row input: a modifier waits for the letters before it once (home-row-send)", _THHI_OneWaitPerLetter)

_THHI_YieldRunsTheOthers() {
	global _HomeRowYield
	Ran := 0
	SetTimer(() => Ran += 1, -1)
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	; A timer needs its time to be due, which one short wait may not cover.
	while (!Ran && A_TickCount < Deadline)
		_HomeRowYield.Call()
	AssertEqual(1, Ran, "what the last letter started runs during the wait")
}
Test("home row input: the wait before a modifier lets the emulation type (home-row-send)", _THHI_YieldRunsTheOthers)

; The emulation's hotkeys take the replay by its level; paused, no hotkey is left
; to, and the letter goes straight to the application.
_THHI_SendLevels() {
	global _THR_ON
	Body(World) {
		global _HomeRowSendSink, TAPHOLD_ROLL_REPLAY_SEND_LEVEL
		Levels := []
		_HomeRowSendSink := (Keys) => Levels.Push(A_SendLevel)
		Before := A_SendLevel
		_THR_Play(World, ["down", 0, "SC021"], ["up", 50, "SC021"], ["down", 1000, "SC021"])
		Suspend(true)
		try HomeRowReleaseAll()
		finally Suspend(false)
		AssertEqual(3, Levels.Length, "the letter down and up, then the one that waited")
		AssertEqual(TAPHOLD_ROLL_REPLAY_SEND_LEVEL, Levels[1])
		AssertEqual(TAPHOLD_ROLL_REPLAY_SEND_LEVEL, Levels[2])
		AssertEqual(0, Levels[3], "paused, the letter is the system's")
		AssertEqual(Before, A_SendLevel, "the thread gets its own level back")
	}
	_THHI_With(_THR_ON, Body)
}
Test("home row input: a letter is sent at the level the emulation takes (home-row-send)", _THHI_SendLevels)





; ========================================
; ========================================
; ======= 2/ The real modifier key =======
; ========================================
; ========================================

; The ports of the driver, before a test's world stands in for them.
global _THHI_PRESS := _HomeRowPressKey, _THHI_RELEASE := _HomeRowReleaseKey

; Runs Body(World) with the driver's own press and release, whose edges are recorded
; in the world's log instead of sent. World["refuse"] makes Windows refuse them: the
; ledger then owes a release, so it is one of the test's own (_TSUH_Begin), or every
; later test would find that debt.
_THHI_WithRealKeys(Body) {
	global _THR_ON
	Inner(World) {
		global _HomeRowPressKey, _HomeRowReleaseKey, _AHK_SendEvent, _AHK_SendBatch
		global _THHI_PRESS, _THHI_RELEASE
		SavedSend := _AHK_SendEvent
		_TSUH_Begin(Map(), Map())
		World["refuse"] := false
		Edge(Keys) {
			if World["refuse"]
				throw OSError(5)
			World["log"] .= (World["log"] == "" ? "" : " ") . Trim(StrReplace(Keys, "{Blind}"), "{}")
		}
		try {
			_HomeRowPressKey := _THHI_PRESS, _HomeRowReleaseKey := _THHI_RELEASE
			_AHK_SendEvent := Edge, _AHK_SendBatch := Edge
			Body.Call(World)
			HomeRowReleaseAll()
		} finally {
			_AHK_SendEvent := SavedSend
			_TSUH_End()
		}
	}
	_THHI_With(_THR_ON, Inner)
}

_THHI_RealShift() {
	Body(World) {
		AssertEqual("LShift Down", _THR_Play(World, ["down", 0, "SC021"], ["tick", 250]))
		AssertEqual("LShift Up", _THR_Play(World, ["click", 300], ["up", 350, "SC021"]), "what it pressed goes up with the finger")
	}
	_THHI_WithRealKeys(Body)
}
Test("home row input: the modifier is pressed and let go for real (home-row-send)", _THHI_RealShift)

_THHI_RefusedPress() {
	Body(World) {
		World["refuse"] := true
		_THR_Play(World, ["down", 0, "SC021"], ["tick", 250])
		AssertEqual(0, _HomeRowState()["owners"].Count, "a press Windows refused holds nothing")
		World["refuse"] := false, World["log"] := ""
		AssertEqual("", _THR_Play(World, ["click", 300], ["up", 350, "SC021"]), "so its release lifts nothing of the user's")
	}
	_THHI_WithRealKeys(Body)
}
Test("home row input: a refused modifier is not held and its release sends nothing (home-row-send)", _THHI_RefusedPress)

; Alone, the release of Alt opens a menu bar and that of Win the Start menu.
_THHI_MenuMask() {
	Mask := A_MenuMaskKey
	Body(World) {
		for Finger in [["SC01F", "LAlt"], ["SC01E", "LWin"]] {
			At := A_Index * 10000, Up := Finger[2] . " Up"
			_THR_Play(World, ["down", At, Finger[1]], ["tick", At + 250])
			AssertEqual(Mask . " " . Up, _THR_Play(World, ["up", At + 2000, Finger[1]]), Finger[2] . " nothing used is masked")
			_THR_Play(World, ["down", At + 4000, Finger[1]], ["tick", At + 4250])
			AssertEqual(Up, _THR_Play(World, ["click", At + 4300], ["up", At + 6000, Finger[1]]), "a used one needs no mask")
		}
	}
	_THHI_WithRealKeys(Body)
}
Test("home row input: a lone Alt or Win opens no menu when it goes up (home-row-send)", _THHI_MenuMask)
