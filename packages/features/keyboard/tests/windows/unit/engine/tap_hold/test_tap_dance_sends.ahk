; tests/unit/keyboard/engine/tap_hold/test_tap_dance_sends.ahk

; ==============================================================================
; MODULE: What a tap dance sends to Windows
; DESCRIPTION:
; Drives the tap dance (tap_hold/engine/tap_dance.ahk) with the driver's own
; sender, key ledger and layer, and reads the keystrokes that would reach
; Windows: the key each one types, what its hold presses, and that a key
; configured again, touched with another one or paused leaves nothing down.
; Only the clock, the keyboard's state and the final Send are the test's.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ A world to run in =======
; ====================================
; ====================================

; Runs Body(World) with the driver's TapHold replaced by Keys, nothing held,
; no hand on the keyboard, and each keystroke recorded into World["log"].
; World: "now" the clock, "held" the keys down, "prior" the last key pressed.
_THTD_Live(Keys, Body, Seconds := 0.2) {
	global TapHold, LayerEnabled, TAP_MIN_DURATION_MS, TAP_HOLD_LONE_TAP_MAX_MS, _AHK_SendBatch
	global _TapHoldModifierIsHeld, _TapHoldKeyIsDown, _TapHoldPriorKeyRead, _TapDanceTickNow, _TapDanceKeyIsUp
	global _TH_TapHoldTrackState, _TH_AltGrPresses, _TH_LastTapHoldCancelReason, _TIMER_ADAPTER_REGISTRY
	Timers := _TIMER_ADAPTER_REGISTRY.Clone()
	Saved := [TapHold, LayerEnabled, TAP_MIN_DURATION_MS, TAP_HOLD_LONE_TAP_MAX_MS, _AHK_SendBatch,
		_TapHoldModifierIsHeld, _TapHoldKeyIsDown, _TapHoldPriorKeyRead, _TapDanceTickNow, _TapDanceKeyIsUp,
		_TH_TapHoldTrackState, _TH_AltGrPresses, _TH_LastTapHoldCancelReason, HookDispatcher._last_wheel_tick]
	World := Map("now", 0, "log", "", "held", Map(), "prior", "")
	try {
		TapHold := Map("keys", Keys, "time_activation_seconds", Seconds)
		LayerEnabled := false, TAP_MIN_DURATION_MS := 0, TAP_HOLD_LONE_TAP_MAX_MS := 0
		_TH_TapHoldTrackState := Map(), _TH_AltGrPresses := Map(), HookDispatcher._last_wheel_tick := 0
		_AHK_SendBatch := (Text) => (World["log"] .= (World["log"] == "" ? "" : " ") . Text, 0)
		_TapHoldModifierIsHeld := (Name) => World["held"].Has(Name)
		_TapHoldKeyIsDown := (Name, Mode := "") => World["held"].Has(Name)
		_TapHoldPriorKeyRead := () => World["prior"]
		_TapDanceTickNow := () => World["now"]
		_TapDanceKeyIsUp := (Name) => !World["held"].Has(Name)
		Body.Call(World)
	} finally {
		TapHoldReleaseSyntheticKeys()
		for Handle in _THTD_TimersSince(Timers)
			TimerCancel(Handle)
		TapHold := Saved[1], LayerEnabled := Saved[2], TAP_MIN_DURATION_MS := Saved[3]
		TAP_HOLD_LONE_TAP_MAX_MS := Saved[4], _AHK_SendBatch := Saved[5], _TapHoldModifierIsHeld := Saved[6]
		_TapHoldKeyIsDown := Saved[7], _TapHoldPriorKeyRead := Saved[8], _TapDanceTickNow := Saved[9]
		_TapDanceKeyIsUp := Saved[10], _TH_TapHoldTrackState := Saved[11], _TH_AltGrPresses := Saved[12]
		_TH_LastTapHoldCancelReason := Saved[13], HookDispatcher._last_wheel_tick := Saved[14]
	}
}

; The timers armed since Before, a copy of the timer registry.
_THTD_TimersSince(Before) {
	global _TIMER_ADAPTER_REGISTRY
	Added := []
	for Id, Handle in _TIMER_ADAPTER_REGISTRY
		if !Before.Has(Id)
			Added.Push(Handle)
	return Added
}

; Plays [op, at, key] events and returns the keystrokes they sent. "tick" runs
; the one timer now, as if it had just fired.
_THTD_Press(World, Events*) {
	for Event in Events {
		World["now"] := Event[2]
		switch Event[1] {
			case "down":
				World["prior"] := GetKeyName(Format("SC{:03X}", _TapHoldScanCodeOf(Event[3])))
				TapDanceKeyDown(Event[3])
			case "up": TapDanceKeyUp(Event[3])
			case "other": TapDanceInterrupt()
			case "tick":
				Armed := _TapDanceState()["timer"]
				if IsObject(Armed)
					TimerCancel(Armed)
				_TapDanceTick()
			default: throw ValueError("Unknown tap-dance test event.", -1, Event[1])
		}
	}
	Sent := World["log"]
	World["log"] := ""
	return Sent
}

; How long the dance waits before it decides alone, in ms, "" for no wait.
_THTD_WaitMs() {
	Armed := _TapDanceState()["timer"]
	return Armed ? -Armed["Interval"] : ""
}

_THTD_Names(Names) {
	Text := ""
	for Name in Names
		Text .= (Text == "" ? "" : "+") . Name
	return Text
}

; The field of a tap or a hold after Count - 1 taps, in a key's configuration.
_THTD_TapField(Count) => TapDanceTapFields()[Count - 1]
_THTD_HoldField(Count) => TapDanceHoldFields()[Count - 1]





; =================================
; =================================
; ======= 2/ The key itself =======
; =================================
; =================================

; Each key a dance can be set on, with only a double tap set: what one tap sends,
; and what a long press holds. "" when Windows gets the physical press itself.
_THTD_EveryKeyIsStillItself() {
	Rows := [["escape", "{Blind}{Escape}", ""], ["tab", "{Blind}{Tab}", ""], ["caps_lock", "{Blind}{CapsLock}", ""],
		["space", "{Blind}{Space}", ""], ["enter", "{Blind}{Enter}", ""], ["context_menu", "{Blind}{AppsKey}", ""],
		["backspace", "{Blind}{BackSpace}", ""], ["delete", "{Blind}{Delete}", ""],
		["win", "{Blind}{LWin}", "LWin"], ["left_alt", "{Blind}{LAlt}", "LAlt"],
		["left_shift", "", "itself"], ["left_ctrl", "", "itself"], ["right_shift", "", "itself"], ["right_ctrl", "", "itself"]]
	Names := Map("left_shift", "LShift", "left_ctrl", "LCtrl", "right_shift", "RShift", "right_ctrl", "RCtrl")
	for Row in Rows {
		KeyId := Row[1], Tap := Row[2], Hold := Row[3]
		Body(World) {
			AssertTrue(TapDanceSupports(KeyId), KeyId . " can have a tap dance")
			AssertEqual(Hold == "itself", TapDanceKeyEligible(KeyId, true), KeyId . ": whether Windows gets its press")
			AssertEqual(Hold != "itself", TapDanceKeyEligible(KeyId), KeyId . ": or the driver takes it")
			Sent := _THTD_Press(World, ["down", 0, KeyId], ["up", 60, KeyId], ["tick", 261])
			Pressed := Hold == "" || Hold == "itself" ? "" : "{" . Hold . " Down} {Blind}{" . A_MenuMaskKey . "} {" . Hold . " Up} "
			AssertEqual(Pressed . Tap, Sent, KeyId . ": one tap")
			_THTD_Press(World, ["down", 1000, KeyId], ["other", 1100])
			AssertEqual(Hold == "" || Hold == "itself" ? "" : Hold, _THTD_Names(TapDanceHeldKeys(KeyId)), KeyId . ": held")
			_THTD_Press(World, ["up", 1900, KeyId])
			AssertEqual("", _THTD_Names(TapDanceHeldKeys(KeyId)), KeyId . ": let go")
		}
		_THTD_Live(Map(KeyId, Map(_THTD_TapField(2), "enter")), Body)
		if Names.Has(KeyId)
			AssertEqual(Names[KeyId], TapDanceNativeKeyName(KeyId))
	}
	AssertEqual(Rows.Length, _TapDanceKeyNames().Count, "every key a dance can be set on is above")
}
Test("tap dance: every key with a double tap still types and holds itself (tap-dance-native)", _THTD_EveryKeyIsStillItself)

; The keys Windows sends as several (AltGr, Copilot) take none, nor does an unknown one.
_THTD_WhichKeysTakeOne() {
	for KeyId in ["alt_gr", "copilot", "f5", ""]
		AssertFalse(TapDanceSupports(KeyId), "'" . KeyId . "' takes no tap dance")
}
Test("tap dance: only a key Windows sends as one can have one (tap-dance-native)", _THTD_WhichKeysTakeOne)





; ===================================
; ===================================
; ======= 3/ What a tap sends =======
; ===================================
; ===================================

_THTD_LaterTaps() {
	Body(World) {
		global _LLM_Menu
		Tap(Count, At) {
			Events := []
			Loop Count
				Events.Push(["down", At + A_Index * 80, "caps_lock"], ["up", At + A_Index * 80 + 40, "caps_lock"])
			return _THTD_Press(World, Events*) . _THTD_Press(World, ["tick", At + Count * 80 + 300])
		}
		AssertEqual("{Enter}", Tap(1, 0), "one tap")
		AssertEqual("{Escape}", Tap(2, 1000), "two taps")
		AssertEqual("", Tap(3, 2000), "three taps, set to nothing")
		AssertEqual("{Enter}{Enter}{Enter}{Enter}", StrReplace(Tap(4, 3000), " "), "four taps without an action type the first one four times")
		Saved := _LLM_Menu["enabled"]
		try {
			_LLM_Menu["enabled"] := false
			AssertEqual("{Blind}{CapsLock}", Tap(5, 4000), "an AI action while the AI is off leaves the key itself")
		} finally _LLM_Menu["enabled"] := Saved
	}
	_THTD_Live(Map("caps_lock", Map("tap_action", "enter", _THTD_TapField(2), "escape", _THTD_TapField(3), "none",
		_THTD_TapField(5), "llm_correct")), Body)
}
Test("tap dance: each number of taps sends its own action (tap-dance-taps)", _THTD_LaterTaps)

; A Shift Windows gets itself was typed already: its lone tap sends nothing more,
; an action of its own still runs.
_THTD_TapsOfAPhysicalShift() {
	Body(World) {
		AssertEqual("", _THTD_Press(World, ["down", 0, "left_shift"], ["up", 60, "left_shift"], ["tick", 261]))
		AssertEqual("{Escape}", _THTD_Press(World, ["down", 1000, "left_shift"], ["up", 1060, "left_shift"],
			["down", 1120, "left_shift"], ["up", 1180, "left_shift"], ["tick", 1400]))
		AssertEqual("", _THTD_Names(TapDanceHeldKeys("left_shift")), "the driver presses no second Shift")
	}
	_THTD_Live(Map("left_shift", Map("hold_modifier", "shift", _THTD_TapField(2), "escape")), Body)
}
Test("tap dance: a Shift Windows got is not typed a second time (tap-dance-native)", _THTD_TapsOfAPhysicalShift)

; What is sent while the user's own key is tapped is known as that key's; the
; press was judged a tap already, so a letter rolled over it takes nothing away.
_THTD_TapsAreTheUsersKey() {
	global _AHK_SendBatch, _TH_TapHoldTrackState
	Body(World) {
		global _AHK_SendBatch, _TH_TapHoldTrackState
		During := []
		_AHK_SendBatch := (Text) => (During.Push(Text . " by '" . TapHoldTapInDispatch() . "'"), 0)
		_TH_TapHoldTrackState["enter"] := Map("down", true, "down_at", A_TickCount, "canceled_by_activity", true,
			"cancel_reason", "another key during hold")
		_THTD_Press(World, ["down", 0, "enter"], ["up", 60, "enter"], ["tick", 261])
		_THTD_Press(World, ["down", 1000, "enter"], ["up", 1060, "enter"], ["down", 1100, "enter"], ["up", 1160, "enter"])
		AssertEqual(2, During.Length)
		AssertEqual("{Blind}{Enter} by 'enter'", During[1], "the key's own tap")
		AssertEqual("{Escape} by ''", During[2], "an action of the dance")
	}
	_THTD_Live(Map("enter", Map(_THTD_TapField(2), "escape")), Body)
}
Test("tap dance: a tap judged as one is sent, as the user's own key (tap-dance-roll)", _THTD_TapsAreTheUsersKey)





; ======================================
; ======================================
; ======= 4/ What a hold presses =======
; ======================================
; ======================================

; A typing key takes its hold when the delay passes, whatever kind it is.
_THTD_HoldsOfATypingKey() {
	global LayerEnabled
	Hold(World, Count, At) {
		Loop Count - 1
			_THTD_Press(World, ["down", At, "space"], ["up", At + 40, "space"]), At += 80
		AssertEqual("", _THTD_Press(World, ["down", At, "space"], ["tick", At + 200]), "nothing before the delay has passed")
		AssertEqual("", _THTD_Names(TapDanceHeldKeys("space")), "nothing is held yet")
		return _THTD_Press(World, ["tick", At + 201])
	}
	Body(World) {
		global LayerEnabled
		AssertEqual("{LShift Down}", Hold(World, 1, 0), "held")
		AssertEqual("LShift", _THTD_Names(TapDanceHeldKeys("space")))
		AssertEqual("{LShift Up}", _THTD_Press(World, ["up", 500, "space"]))
		AssertEqual("", Hold(World, 2, 1000), "held after a tap: the layer")
		AssertTrue(LayerEnabled, "the navigation layer is on while the key is held")
		AssertEqual("", _THTD_Names(TapDanceHeldKeys("space")), "a layer presses no key")
		AssertEqual("", _THTD_Press(World, ["up", 1500, "space"]))
		AssertFalse(LayerEnabled, "and off when it comes up")
		AssertEqual("{Escape}", Hold(World, 3, 2000), "held after two taps: an action, once")
		AssertEqual("", _THTD_Press(World, ["down", 2600, "space"], ["up", 2700, "space"], ["tick", 3000]))
	}
	_THTD_Live(Map("space", Map("hold_modifier", "shift", _THTD_HoldField(2), " nav ", _THTD_HoldField(3), "escape")), Body)
}
Test("tap dance: a hold presses its modifier, opens its layer or runs its action (tap-dance-hold)", _THTD_HoldsOfATypingKey)

; Holding again after a tap what the key holds anyway keeps the tap: it runs
; first. Another hold takes its place.
_THTD_TheOrdinaryHoldAgain() {
	global LayerEnabled
	Check(Entry, Sent, Layer, What) {
		Body(World) {
			global LayerEnabled
			_THTD_Press(World, ["down", 0, "caps_lock"], ["up", 60, "caps_lock"], ["down", 120, "caps_lock"])
			Text := _THTD_Press(World, ["other", 150])
			AssertEqual(Sent, Text, What)
			AssertEqual(Layer, LayerEnabled, What . ": the layer")
		}
		Entry["tap_action"] := "enter", Entry[_THTD_TapField(2)] := "escape"
		_THTD_Live(Map("caps_lock", Entry), Body)
	}
	After := _THTD_HoldField(2)
	Check(Map("hold_layer", "nav", After, "nav"), "{Enter}", true, "the layer, set as a layer and as a hold")
	Check(Map("hold_modifier", " nav ", After, "nav"), "{Enter}", true, "the layer, written with spaces")
	Check(Map("hold_layer", "nav", After, "layer:nav"), "", false, "an action is never the layer, whatever its name")
	Check(Map("hold_layer", "nav", After, "escape"), "{Escape}", false, "an action instead of the layer")
	Check(Map("hold_modifier", "ctrl+shift", After, "ctrl+shift"), "{LCtrl Up} {LShift Up} {Enter} {LCtrl Down} {LShift Down}",
		false, "Ctrl+Shift again")
	Check(Map("hold_modifier", "ctrl+shift", After, "shift+ctrl"), "{LShift Up} {LCtrl Up} {Enter} {LShift Down} {LCtrl Down}",
		false, "Ctrl+Shift, in the other order")
	Check(Map("hold_modifier", "ctrl+shift", After, "ctrl"), "", false, "Ctrl alone is another hold")
	Check(Map("hold_modifier", "ctrl", After, "ctrl+hyper"), "", false, "a modifier misspelled presses none of the others")
	Check(Map("hold_modifier", "ctrl", After, "+"), "", false, "a hold that names nothing presses nothing")
}
Test("tap dance: a tap before the key's ordinary hold is kept (tap-dance-ordinary-hold)", _THTD_TheOrdinaryHoldAgain)

; Windows gets the press of a Shift or a Ctrl only while the key holds nothing
; but itself: a lone Alt opens a menu, and another hold must not add to it.
_THTD_WhichPressesPass() {
	Passes(KeyId, Entry) {
		Entry[_THTD_TapField(2)] := "escape"
		Body(World) => Result := TapDanceKeyEligible(KeyId, true)
		Result := ""
		_THTD_Live(Map(KeyId, Entry), Body)
		return Result
	}
	After := _THTD_HoldField(2)
	AssertTrue(Passes("left_shift", Map("hold_modifier", "shift", After, "shift")), "Shift, always Shift")
	AssertTrue(Passes("right_ctrl", Map("hold_modifier", "ctrl")), "the right Ctrl, held as itself")
	AssertFalse(Passes("left_shift", Map("hold_modifier", "shift", After, "ctrl")), "Shift, then Ctrl after a tap")
	AssertFalse(Passes("left_shift", Map("hold_modifier", "ctrl")), "a Shift that holds Ctrl")
	AssertFalse(Passes("left_shift", Map("hold_layer", "nav")), "a Shift that opens the layer")
	AssertFalse(Passes("left_alt", Map("hold_modifier", "alt")), "an Alt, always Alt")
	AssertFalse(Passes("space", Map()), "a key that holds nothing")
}
Test("tap dance: only a Shift or a Ctrl that is always itself reaches Windows (tap-dance-native)", _THTD_WhichPressesPass)

; A slot set to nothing leaves CapsWord on, and a native key is judged by the key
; it sends, not as an action.
_THTD_SilentTapsAndCapsWord() {
	Ends(Slot, ActionId) {
		_CWAO_ArmWith(["space", "enter"], Map(), 0, Map())
		try {
			_TapDanceSendTap(Map("key", "caps_lock", "passthrough", false), Slot, ActionId)
			return !CapsWordEnabled
		} finally _CWAO_Reset()
	}
	Body(World) {
		AssertFalse(Ends(2, "none"), "two taps set to nothing")
		AssertFalse(Ends(2, ""), "two taps that type the key itself")
		AssertTrue(Ends(2, "escape"), "two taps that run an action")
	}
	_THTD_Live(Map("caps_lock", _THTD_Caps()), Body)
}
Test("tap dance: a tap that does nothing leaves CapsWord on (tap-dance-taps)", _THTD_SilentTapsAndCapsWord)

; A hold that names no known modifier is asked for as the action it is written as.
_THTD_HoldsThatAreActions() {
	Asked := ""
	Body(World) {
		for Index, Value in ["ctrl+hyper", "+", "escape"] {
			TapHold["keys"]["space"][_THTD_HoldField(2)] := Value
			At := Index * 1000
			_THTD_WithTap((Dance, Slot, ActionId) => Asked .= Slot . ":" . ActionId . " ",
				() => _THTD_Press(World, ["down", At, "space"], ["up", At + 40, "space"], ["down", At + 80, "space"],
					["tick", At + 281], ["up", At + 300, "space"]))
		}
	}
	_THTD_Live(Map("space", Map()), Body)
	AssertEqual("2:ctrl+hyper 2:+ 2:escape ", Asked)
}
Test("tap dance: a hold that is no modifier runs as an action (tap-dance-hold)", _THTD_HoldsThatAreActions)

; A command tapped starts a new word for the hotstrings. A tap set to nothing is
; no command: the word typed around it still expands.
_THTD_SilentTapInAWord() {
	Tap() {
		_THTD_Live(Map("caps_lock", Map("tap_action", "none", _THTD_TapField(2), "escape")),
			(World) => _THTD_Press(World, ["down", 0, "caps_lock"], ["up", 60, "caps_lock"], ["tick", 261]))
	}
	AssertEqual("ax", _HEWR_Run(Map("tap_hold_resets_word", true), Tap, "x"))
}
Test("tap dance: a tap set to nothing leaves the word being typed open (tap-dance-taps)", _THTD_SilentTapInAWord)
