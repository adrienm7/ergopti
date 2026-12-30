; tests/unit/keyboard/engine/tap_hold/test_tap_dance_altgr.ahk

; ==============================================================================
; MODULE: AltGr, another key and a pause under a tap dance
; DESCRIPTION:
; On a layout with AltGr, Windows starts each AltGr press with an LCtrl nobody
; pressed, which a tap dance set on Left Ctrl takes for its own key. These tests
; press AltGr that way and read the keystrokes: AltGr gets its Ctrl, the dance
; types nothing. Then the ways a press is found to be no tap (a letter, a click,
; the wheel, a key a hotkey took), read by the driver's own tracker, and what a
; pause forgets (tap_hold/engine/tap_dance.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================================
; ===============================================
; ======= 1/ AltGr on a dancing Left Ctrl =======
; ===============================================
; ===============================================

; AltGr's press, as Windows sends it: LCtrl, then AltGr, both let go together.
; @returns {Array} What was sent as AltGr arrived, and as it was let go.
_THTD_AltGr(World, At, AsAltGr := true) {
	_THTD_Press(World, ["down", At, "left_ctrl"])
	World["now"] := At + 1
	AssertTrue(TapDanceLendLCtrlToAltGr(AsAltGr), "the dance held AltGr's Ctrl")
	Arrived := _THTD_Press(World)
	return [Arrived, _THTD_Press(World, ["up", At + 100, "left_ctrl"], ["tick", At + 900])]
}

_THTD_AltGrGetsItsCtrl() {
	Body(World) {
		Press := _THTD_AltGr(World, 0)
		AssertEqual("{LShift Up} {LCtrl Down}", Press[1], "the Shift the key holds goes up, AltGr gets its Ctrl")
		AssertEqual("{LCtrl Up}", Press[2], "until it is let go, and nothing is typed")
		AssertEqual("{LShift Down} {LShift Up} {Enter}", _THTD_Press(World, ["down", 2000, "left_ctrl"], ["up", 2060, "left_ctrl"],
			["tick", 2261]), "the next Left Ctrl is the dance's again")
		_THTD_Press(World, ["down", 3000, "left_ctrl"], ["up", 3060, "left_ctrl"], ["down", 3120, "left_ctrl"])
		World["now"] := 3130
		AssertTrue(TapDanceLendLCtrlToAltGr(true))
		AssertEqual("{Enter} {LCtrl Down}", RegExReplace(_THTD_Press(World), "\{LShift \w+\} ?"), "a tap made just before is typed before AltGr")
		AssertEqual("", _THTD_Press(World, ["down", 3400, "left_ctrl"], ["down", 3430, "left_ctrl"]), "its repeats are AltGr's")
		AssertTrue(TapDanceKeyEligible("left_ctrl"), "and its release is still heard")
		AssertEqual("{LCtrl Up}", _THTD_Press(World, ["up", 3500, "left_ctrl"], ["tick", 3900]))
	}
	_THTD_Live(Map("left_ctrl", Map("tap_action", "enter", "hold_modifier", "shift", _THTD_TapField(2), "escape",
		_THTD_HoldField(2), "shift")), Body)
}
Test("tap dance: AltGr gets the Ctrl a dance took from it (tap-dance-altgr)", _THTD_AltGrGetsItsCtrl)

; The AltGr key can be set to hold something else: it needs no Ctrl then.
_THTD_AltGrThatIsNotAltGr() {
	Body(World) {
		Press := _THTD_AltGr(World, 0, false)
		AssertEqual("{LShift Up}", Press[1], "no Ctrl is pressed for it")
		AssertEqual("", Press[2], "so none is let go of")
		_THTD_Press(World, ["down", 1000, "left_ctrl"])
		AssertTrue(TapDanceLendLCtrlToAltGr(false))
		World["log"] := ""
		AssertEqual("", _THTD_Press(World, ["down", 1500, "left_ctrl"], ["up", 1600, "left_ctrl"]), "nor by its repeats")
	}
	_THTD_Live(Map("left_ctrl", Map("tap_action", "enter", "hold_modifier", "shift", _THTD_TapField(2), "escape")), Body)
}
Test("tap dance: an AltGr set to something else is given no Ctrl (tap-dance-altgr)", _THTD_AltGrThatIsNotAltGr)

; A Left Ctrl that is always itself reached Windows: AltGr has it already.
_THTD_AltGrOnAPhysicalCtrl() {
	Body(World) {
		AssertFalse(TapDanceLendLCtrlToAltGr(true), "no dance yet")
		_THTD_Press(World, ["down", 0, "left_ctrl"], ["up", 60, "left_ctrl"], ["tick", 900])
		AssertFalse(TapDanceLendLCtrlToAltGr(true), "nor a press")
		Press := _THTD_AltGr(World, 1000)
		AssertEqual("", Press[1] . Press[2], "nothing is sent, and AltGr is no tap of Left Ctrl")
		AssertEqual("{Enter}", _THTD_Press(World, ["down", 3000, "left_ctrl"], ["up", 3060, "left_ctrl"], ["tick", 3261]))
	}
	_THTD_Live(Map("left_ctrl", Map("tap_action", "enter", "hold_modifier", "ctrl", _THTD_TapField(2), "escape")), Body)
}
Test("tap dance: AltGr uses the Left Ctrl Windows got (tap-dance-altgr)", _THTD_AltGrOnAPhysicalCtrl)

; A Left Ctrl that opens the layer, and Shift after a tap: whatever AltGr or a
; pause interrupted, the next long press opens the layer.
_THTD_LayerAfterAltGr() {
	global LayerEnabled
	Body(World) {
		global LayerEnabled
		Layer(At) {
			_THTD_Press(World, ["down", At, "left_ctrl"], ["tick", At + 201])
			Opened := LayerEnabled
			_THTD_Press(World, ["up", At + 300, "left_ctrl"])
			return Opened && !LayerEnabled
		}
		_THTD_AltGr(World, 0)
		AssertTrue(Layer(1000), "after AltGr")
		AssertEqual("{LShift Down} {LShift Up}", _THTD_Press(World, ["down", 1500, "left_ctrl"], ["up", 1560, "left_ctrl"],
			["down", 1620, "left_ctrl"], ["other", 1640], ["up", 1700, "left_ctrl"]), "a tap then Shift+key")
		AssertTrue(Layer(1800), "after that Shift")
		_THTD_Press(World, ["down", 2000, "left_ctrl"], ["up", 2060, "left_ctrl"], ["down", 2120, "left_ctrl"])
		Suspend(true)
		try TapDanceLendLCtrlToAltGr(true)
		finally Suspend(false)
		_THTD_Press(World, ["up", 2200, "left_ctrl"])
		AssertTrue(Layer(3000), "after an AltGr struck as the driver paused")
		_THTD_Press(World, ["down", 4000, "left_ctrl"], ["up", 4060, "left_ctrl"], ["down", 4120, "left_ctrl"])
		TapDanceReleaseAll()
		AssertTrue(Layer(5000), "after a pause")
	}
	_THTD_Live(Map("left_ctrl", Map("hold_layer", "nav", _THTD_HoldField(2), "shift")), Body)
}
Test("tap dance: Left Ctrl opens its layer again after AltGr or a pause (tap-dance-altgr)", _THTD_LayerAfterAltGr)

; The hold after a tap is an action here: nothing is down to let go of.
_THTD_ActionHoldAfterAPause() {
	Body(World) {
		_THTD_Press(World, ["down", 0, "space"], ["tick", 201])
		TapDanceReleaseAll()
		World["log"] := ""
		AssertEqual("{Escape}", _THTD_Press(World, ["down", 1000, "space"], ["up", 1060, "space"], ["down", 1120, "space"],
			["tick", 1321], ["up", 1400, "space"], ["tick", 1700]))
	}
	_THTD_Live(Map("space", Map("hold_modifier", "shift", _THTD_HoldField(2), "escape")), Body)
}
Test("tap dance: a hold that runs an action still does after a pause (tap-dance-pause)", _THTD_ActionHoldAfterAPause)

; Left Ctrl ends a roll of letters, as a typed key does. AltGr's own does not.
_THTD_CtrlInTheTypedStream() {
	global _TH_AltGrPresses
	Body(World) {
		global _TH_AltGrPresses
		Last(Reset := true) {
			Text := GetLastSentCharacterAt(-1)
			if Reset
				_LSCResetFrom(["a"])
			return Text
		}
		Last()
		_THTD_Press(World, ["down", 0, "left_ctrl"], ["up", 60, "left_ctrl"])
		AssertEqual("LControl", Last(), "Left Ctrl")
		_THTD_Press(World, ["down", 1000, "caps_lock"], ["up", 1060, "caps_lock"])
		AssertEqual("a", Last(), "another key says nothing of it")
		_THTD_Press(World, ["down", 2000, "left_ctrl"])
		_TH_AltGrPresses["left_ctrl"] := true
		_THTD_Press(World, ["down", 2030, "left_ctrl"], ["down", 2040, "caps_lock"], ["up", 2050, "caps_lock"], ["up", 2060, "left_ctrl"])
		AssertEqual("a", Last(), "AltGr's own Ctrl")
		_TH_AltGrPresses["left_ctrl"] := true
		_THTD_Press(World, ["down", 3000, "left_ctrl"], ["up", 3060, "left_ctrl"])
		AssertEqual("LControl", Last(), "a Left Ctrl after an AltGr whose release was lost")
		TapDanceKeyUp("right_ctrl")
		AssertEqual("a", Last(), "a key never pressed")
	}
	Entry() => Map("hold_modifier", "ctrl", _THTD_TapField(2), "escape")
	_THTD_Live(Map("left_ctrl", Entry(), "caps_lock", Entry()), Body)
}
Test("tap dance: Left Ctrl ends a roll, AltGr's own does not (tap-dance-altgr)", _THTD_CtrlInTheTypedStream)





; ============================================
; ============================================
; ======= 2/ A press used with another =======
; ============================================
; ============================================

; What the driver's own tracker saw during a press of Caps Lock, with the delay
; and the window of a press alone in force; and why the tap was refused.
_THTD_WhatAPressWasUsedWith() {
	Used(Mark, Lone := 0, Seconds := 0.2, Entry := 0) {
		Told := ""
		Body(World) {
			global TAP_HOLD_LONE_TAP_MAX_MS, _TH_LastTapHoldCancelReason, _TH_PressesTakenByCombination
			TAP_HOLD_LONE_TAP_MAX_MS := Lone
			_THTD_Press(World, ["down", 0, "caps_lock"])
			Mark.Call(World)
			_THTD_Press(World, ["up", 60, "caps_lock"])
			Told := (_THTD_Press(World, ["tick", 9999]) == "" ? "no tap" : "tap") . " | " . _TH_LastTapHoldCancelReason
			if _TH_PressesTakenByCombination.Has("caps_lock")
				_TH_PressesTakenByCombination.Delete("caps_lock")
		}
		_THTD_Live(Map("caps_lock", Entry ? Entry : _THTD_Caps()), Body, Seconds)
		return Told
	}
	Wheel(World) {
		global _TH_TapHoldTrackState
		_TH_TapHoldTrackState["caps_lock"] := Map("down", true, "down_at", A_TickCount - 20)
		HookDispatcher._last_wheel_tick := A_TickCount
	}
	Last(Name) => (World) => World["prior"] := Name
	AssertEqual("tap | ", Used((World) => 0), "the key alone")
	AssertEqual("no tap | wheel activity within 250ms", Used(Wheel), "the wheel, a quarter of a second back at least")
	AssertEqual("no tap | wheel activity within 550.0ms", Used(Wheel, 500), "and a tenth more than the longest press alone")
	AssertEqual("no tap | wheel activity within 1100.0ms", Used(Wheel, 500, 1.0), "or than the delay")
	AssertEqual("no tap | another key in the key history during hold", Used(Last("c")), "a key a hotkey took")
	AltGrHold := (Held) => Map("tap_action", "enter", "hold_modifier", Held, _THTD_TapField(2), "escape")
	AssertEqual("tap | ", Used(Last(GetKeyName("SC01D")), , , AltGrHold("alt_gr")), "the Ctrl Windows adds to the AltGr the key holds")
	AssertEqual("no tap | another key in the key history during hold", Used(Last(GetKeyName("SC01D")), , , AltGrHold("shift")),
		"a Ctrl under a key that holds Shift")
	AssertEqual("no tap | another key in the key history during hold",
		Used(Last(GetKeyName("SC01D")), , , Map("tap_action", "enter", "hold_layer", "nav", _THTD_TapField(2), "escape")),
		"a Ctrl under a key that opens the layer")
	AssertEqual("no tap | another key in the key history during hold",
		Used(Last("c"), , , Map("tap_action", "enter", _THTD_TapField(2), "escape")), "a key under one that holds nothing")
}
Test("tap dance: the wheel or a key a hotkey took makes a press no tap (tap-dance-activity)", _THTD_WhatAPressWasUsedWith)

; A letter, a click or the wheel seen while a dance is under way. It is judged a
; moment later, outside the hook that saw it.
_THTD_SeenWhileUnderWay() {
	Body(World) {
		global _TIMER_ADAPTER_REGISTRY
		; Something is used; the hook that sees it returns the timer it armed.
		See(KeyId := "") {
			Before := _TIMER_ADAPTER_REGISTRY.Clone()
			TapDanceOnActivity(KeyId)
			return _THTD_TimersSince(Before)
		}
		Judge(Armed) {
			AssertEqual(1, Armed.Length, "one judgment is due")
			AssertEqual(-1, Armed[1]["Interval"], "at once")
			Callback := Armed[1]["UserCallback"]
			TimerCancel(Armed[1])
			Callback.Call()
			return _THTD_Press(World)
		}
		_THTD_Press(World, ["down", 0, "caps_lock"], ["up", 60, "caps_lock"])
		AssertEqual(0, See("caps_lock").Length, "the key itself is no other key")
		AssertTrue(TapDanceHoldsKeysBack(), "its tap still waits")
		Armed := See()
		AssertEqual("", _THTD_Press(World), "nothing is sent from the hook itself")
		AssertEqual("{Enter}", Judge(Armed), "a letter after a tap: the tap goes out at once")
		_THTD_Press(World, ["down", 1000, "caps_lock"])
		Armed := See("tab")
		AssertEqual("{LCtrl Up}", _THTD_Press(World, ["up", 1060, "caps_lock"], ["tick", 1900]), "a key let go before it was judged is no tap either")
		_THTD_Press(World, ["down", 2000, "caps_lock"], ["up", 2060, "caps_lock"])
		AssertEqual("", Judge(Armed), "its late judgment says nothing of the next press")
		AssertEqual("{Enter}", _THTD_Press(World, ["tick", 2261]), "which taps")
		AssertEqual(0, See().Length, "nothing under way, nothing to judge")
		AssertEqual("{LCtrl Down} {LCtrl Up} {Escape}", _THTD_Press(World, ["down", 3000, "caps_lock"], ["up", 3060, "caps_lock"],
			["down", 3120, "caps_lock"], ["up", 3180, "caps_lock"]), "a key struck with nothing under way does not count")
	}
	_THTD_Live(Map("caps_lock", _THTD_Caps()), Body)
}
Test("tap dance: a letter or a click ends the wait, once (tap-dance-activity)", _THTD_SeenWhileUnderWay)

; Another tap-hold key is taken by its own hotkey, which tells the dance.
_THTD_AnotherTapHoldKey() {
	Body(World) {
		_THTD_Press(World, ["down", 0, "caps_lock"], ["up", 60, "caps_lock"])
		TapDanceOnSuppressedKey("tab")
		AssertEqual("{Enter}", _THTD_Press(World), "what waits is typed before that key's own hold")
		_THTD_Press(World, ["down", 1000, "caps_lock"])
		TapDanceOnSuppressedKey("tab")
		AssertTrue(_TapDanceState()["active"]["touched"], "under a Ctrl already down, it is a use of the key")
		AssertEqual(201, _THTD_WaitMs(), "judged in a moment, not in the hotkey")
		AssertEqual("{LCtrl Up}", _THTD_Press(World, ["up", 1060, "caps_lock"], ["tick", 1900]))
		TapDanceOnSuppressedKey("tab")
		AssertEqual("", _THTD_Press(World), "nothing under way, nothing to say")
	}
	_THTD_Live(Map("caps_lock", _THTD_Caps()), Body)
}
Test("tap dance: another tap-hold key is told to the dance (tap-dance-activity)", TestTimersHeld.Bind(_THTD_AnotherTapHoldKey))





; ====================================
; ====================================
; ======= 3/ What a pause ends =======
; ====================================
; ====================================

_THTD_PauseEndsEverything() {
	Body(World) {
		_THTD_Press(World, ["down", 0, "caps_lock"])
		Armed := _TapDanceState()["timer"]
		AssertEqual("LCtrl", _THTD_Names(TapDanceHeldKeys("caps_lock")))
		TapHoldReleaseSyntheticKeys()
		AssertEqual("{LCtrl Up}", _THTD_Press(World), "Ctrl goes up once")
		AssertEqual("", _THTD_Names(TapDanceHeldKeys("caps_lock")), "and is held no more")
		AssertTrue(Armed["Fired"], "its timer will not fire")
		AssertEqual("", _THTD_WaitMs())
		AssertFalse(TapDanceHoldsKeysBack())
		AssertEqual("", _THTD_Press(World, ["up", 100, "caps_lock"], ["tick", 900]), "its late release types nothing")
		_THTD_Press(World, ["down", 1000, "caps_lock"], ["up", 1060, "caps_lock"])
		TapDanceReleaseAll()
		AssertEqual("{LCtrl Down} {LCtrl Up} {Enter}", _THTD_Press(World, ["down", 1120, "caps_lock"], ["up", 1180, "caps_lock"],
			["tick", 1381]), "a tap made before the pause is not the first of two")
		_THTD_AltGr(World, 2000)
	}
	_THTD_Live(Map("caps_lock", _THTD_Caps(), "left_ctrl", Map("hold_modifier", "shift", _THTD_TapField(2), "escape")), Body)
}
Test("tap dance: a pause lets go of everything and starts the count again (tap-dance-pause)", _THTD_PauseEndsEverything)

; A pause as AltGr holds the dance's Ctrl, and one in the middle of a tap.
_THTD_PauseUnderAltGr() {
	Body(World) {
		_THTD_Press(World, ["down", 0, "left_ctrl"])
		AssertTrue(TapDanceLendLCtrlToAltGr(true))
		TapDanceReleaseAll()
		World["log"] := ""
		AssertEqual("{LShift Down}", _THTD_Press(World, ["down", 1000, "left_ctrl"]), "Left Ctrl is the dance's again")
		_THTD_Press(World, ["up", 1060, "left_ctrl"])
		Taps := 0
		Tap(*) {
			Taps += 1
			TapDanceKeyDown("left_ctrl"), TapDanceKeyUp("left_ctrl")
			TapDanceReleaseAll()
		}
		_THTD_WithTap(Tap, () => _THTD_Press(World, ["tick", 1261]))
		AssertEqual(1, Taps)
		AssertEqual("", _THTD_Press(World, ["tick", 1900]), "the press made before the pause is forgotten")
		AssertFalse(TapDanceHoldsKeysBack())
	}
	_THTD_Live(Map("left_ctrl", Map("tap_action", "enter", "hold_modifier", "shift", _THTD_TapField(2), "escape")), Body)
}
Test("tap dance: a pause under AltGr or in the middle of a tap forgets the press (tap-dance-pause)", _THTD_PauseUnderAltGr)
