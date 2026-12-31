; tests/unit/keyboard/engine/tap_hold/test_tap_dance_events.ahk

; ==============================================================================
; MODULE: The events of a tap dance, in order
; DESCRIPTION:
; Several keys, clicks and timers can reach a tap dance
; (tap_hold/engine/tap_dance.ahk) while it is still sending what the previous one
; decided. These tests press them so: each event is judged once, after the one
; before it; an action that fails takes no later key with it; another key, a
; click or the wheel used during a press makes it no tap.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ One event at a time =======
; ======================================
; ======================================

_THTD_Caps(More*) {
	Entry := Map("tap_action", "enter", "hold_modifier", "ctrl", _THTD_TapField(2), "escape")
	if More.Length
		Entry.Set(More*)
	return Entry
}

; Runs Body with the tap of a dance replaced by Tap(Dance, Slot, ActionId).
_THTD_WithTap(Tap, Body) {
	global _TapDanceTapSink
	Saved := _TapDanceTapSink
	try {
		_TapDanceTapSink := Tap
		Body.Call()
	} finally _TapDanceTapSink := Saved
}

; The key is pressed again while its own tap is still being sent.
_THTD_PressedWhileSending() {
	Body(World) {
		Order := ""
		Tap(Dance, Slot, ActionId) {
			Order .= "<" . ActionId
			if (ActionId == "enter") {
				World["now"] := 400, TapDanceKeyDown("caps_lock")
				World["now"] := 460, TapDanceKeyUp("caps_lock")
				Order .= World["log"], World["log"] := ""
				AssertTrue(TapDanceHoldsKeysBack() == false, "the press is not judged yet")
			}
			Order .= ">"
		}
		_THTD_Press(World, ["down", 0, "caps_lock"], ["up", 60, "caps_lock"])
		_THTD_WithTap(Tap, () => _THTD_Press(World, ["tick", 261]))
		AssertEqual("<enter>", Order, "nothing is pressed in the middle of the tap")
		AssertTrue(TapDanceHoldsKeysBack(), "then the second press is counted and waits for another one")
		AssertEqual(201, _THTD_WaitMs(), "from its own release")
		AssertEqual("{Escape}", _THTD_Press(World, ["down", 500, "caps_lock"]), "and a third one makes two taps")
	}
	_THTD_Live(Map("caps_lock", _THTD_Caps()), Body)
}
Test("tap dance: a press made while a tap is sent is judged after it (tap-dance-queue)", _THTD_PressedWhileSending)

_THTD_FailingAction() {
	Body(World) {
		Failing(*) {
			TapDanceKeyDown("caps_lock"), TapDanceKeyUp("caps_lock")
			throw OSError(5)
		}
		_THTD_Press(World, ["down", 0, "caps_lock"], ["up", 60, "caps_lock"])
		_THTD_WithTap(Failing, () => AssertThrows(() => _THTD_Press(World, ["tick", 261]), "the failure is told"))
		World["log"] := ""
		AssertEqual("{LCtrl Down} {LCtrl Up} {Enter}", _THTD_Press(World, ["down", 1000, "caps_lock"], ["up", 1060, "caps_lock"],
			["tick", 1261]), "the next press is heard, and the one made during the failure is gone")
	}
	_THTD_Live(Map("caps_lock", _THTD_Caps()), Body)
}
Test("tap dance: an action that fails leaves the key working (tap-dance-queue)", _THTD_FailingAction)

; No other thread may come between two events of the queue.
_THTD_QueueIsNotInterrupted() {
	Body(World) {
		Queue := []
		Seen := ""
		Queue.DefineProp("Push", {Call: (This, Event) => (Seen .= A_IsCritical ? "+" : "-", Array.Prototype.Push.Call(This, Event))})
		Queue.DefineProp("RemoveAt", {Call: (This, Index) => (Seen .= A_IsCritical ? "+" : "-", Array.Prototype.RemoveAt.Call(This, Index))})
		_TapDanceState()["queue"] := Queue
		_THTD_Press(World, ["down", 0, "caps_lock"], ["up", 60, "caps_lock"])
		AssertEqual("++++", Seen, "each event is written and taken uninterrupted")
		AssertEqual(0, A_IsCritical, "and the thread is given back as it was")
	}
	_THTD_Live(Map("caps_lock", _THTD_Caps()), Body)
}
Test("tap dance: its queue is written and read uninterrupted (tap-dance-queue)", _THTD_QueueIsNotInterrupted)

_THTD_UnknownEvent() {
	Body(World) {
		_THTD_Press(World, ["down", 0, "caps_lock"], ["up", 60, "caps_lock"])
		Told := ""
		try {
			_TapDanceStep(_TapDanceState()["active"], "left")
		} catch ValueError as Refused {
			Told := Refused.What . " | " . Refused.Message . " | " . Refused.Extra
		}
		AssertEqual("_TapDanceRunEvent | Unknown tap-dance event. | left", Told)
	}
	_THTD_Live(Map("caps_lock", _THTD_Caps()), Body)
}
Test("tap dance: an event it does not know is refused by name (tap-dance-queue)", _THTD_UnknownEvent)





; =============================================
; =============================================
; ======= 2/ Another key, another dance =======
; =============================================
; =============================================

_THTD_TwoDances() {
	Body(World) {
		_THTD_Press(World, ["down", 0, "caps_lock"], ["up", 60, "caps_lock"])
		AssertEqual("{Enter} {LShift Down}", _THTD_Press(World, ["down", 100, "left_alt"]), "the tap waiting on Caps Lock goes first")
		AssertEqual("{LShift Up}", _THTD_Press(World, ["up", 160, "left_alt"]))
		AssertEqual("{Escape} {LCtrl Down}", _THTD_Press(World, ["down", 200, "caps_lock"]), "and the one waiting on Alt too")
		AssertEqual(201, _THTD_WaitMs(), "the one wait is the last key's")
		AssertEqual("", _THTD_Press(World, ["down", 230, "caps_lock"], ["down", 401, "caps_lock"]), "its repeats change nothing")
		AssertEqual(1, _THTD_WaitMs(), "and it is judged at the first instant left")
	}
	_THTD_Live(Map("caps_lock", _THTD_Caps(), "left_alt",
		Map("tap_action", "escape", "hold_modifier", "shift", _THTD_TapField(2), "enter")), Body)
}
Test("tap dance: a second dancing key ends the first one's wait (tap-dance-two-keys)", TestTimersHeld.Bind(_THTD_TwoDances))

; Which key struck now waits, by what is under way: nothing, a press whose hold
; is pressed already, one that may still be typed, taps that wait.
_THTD_WhoWaits() {
	Body(World) {
		AssertFalse(TapDanceHoldsKeysBack(), "nothing is under way")
		_THTD_Press(World, ["down", 0, "caps_lock"])
		AssertFalse(TapDanceHoldsKeysBack(), "Ctrl is down already")
		_THTD_Press(World, ["up", 60, "caps_lock"], ["down", 120, "caps_lock"])
		AssertTrue(TapDanceHoldsKeysBack(), "Ctrl again after a tap: the tap goes before the key")
		_THTD_Press(World, ["other", 140])
		AssertFalse(TapDanceHoldsKeysBack(), "the press is decided")
		_THTD_Press(World, ["up", 300, "caps_lock"], ["down", 1000, "space"])
		AssertTrue(TapDanceHoldsKeysBack(), "a space not typed yet goes before the letter")
		_THTD_Press(World, ["tick", 1201])
		AssertFalse(TapDanceHoldsKeysBack(), "Space is held as Shift")
		_THTD_Press(World, ["up", 1300, "space"], ["down", 2000, "backspace"], ["up", 2060, "backspace"])
		AssertFalse(TapDanceHoldsKeysBack(), "Backspace deleted already")
	}
	_THTD_Live(Map("caps_lock", _THTD_Caps(_THTD_HoldField(2), "ctrl"), "space",
		Map("hold_modifier", "shift", _THTD_TapField(2), "enter"), "backspace", Map(_THTD_TapField(2), "escape")), Body)
}
Test("tap dance: a key waits only for what is typed before it, for each kind of press (tap-dance-interrupt)", _THTD_WhoWaits)

; Left Ctrl struck under Caps Lock or Left Alt is their chord, and never a tap.
_THTD_CtrlUnderAnotherKey() {
	Taps(KeyId, Held*) {
		Sent := ""
		Body(World) {
			for Name in Held
				World["held"][Name] := true
			_THTD_Press(World, ["down", 0, KeyId], ["up", 60, KeyId])
			Sent := _THTD_Press(World, ["tick", 261])
		}
		_THTD_Live(Map(KeyId, _THTD_Caps()), Body)
		return Sent
	}
	AssertEqual("{Enter}", Taps("left_ctrl"), "alone")
	AssertEqual("", Taps("left_ctrl", "SC03A"), "under Caps Lock")
	AssertEqual("", Taps("left_ctrl", "SC038"), "under Left Alt")
	AssertEqual("{Enter}", Taps("left_ctrl", "SC02A"), "under a Shift")
	AssertEqual("{Enter}", Taps("right_ctrl", "SC038"), "the right Ctrl is part of no such chord")
}
Test("tap dance: Left Ctrl struck under Caps Lock or Alt types nothing (tap-dance-modifier)", _THTD_CtrlUnderAnotherKey)

; Paused, nothing is judged nor asked for.
_THTD_Paused() {
	Body(World) {
		_THTD_Press(World, ["down", 0, "caps_lock"], ["up", 60, "caps_lock"])
		WasSuspended := A_IsSuspended
		Suspend(true)
		try {
			AssertFalse(TapDanceKeyEligible("caps_lock"), "no hotkey takes the key")
			Taps := 0
			_THTD_WithTap((*) => Taps += 1, () => _THTD_Press(World, ["tick", 261], ["down", 300, "caps_lock"],
				["other", 320], ["up", 360, "caps_lock"]))
			AssertEqual(0, Taps, "nor is an action asked for")
		} finally Suspend(WasSuspended)
		AssertTrue(TapDanceKeyEligible("caps_lock"), "resumed, it is taken again")
	}
	_THTD_Live(Map("caps_lock", _THTD_Caps()), Body)
}
Test("tap dance: a paused driver judges no press (tap-dance-pause)", _THTD_Paused)
