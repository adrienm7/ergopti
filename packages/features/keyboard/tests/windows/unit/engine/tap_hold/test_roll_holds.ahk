; tests/unit/keyboard/engine/tap_hold/test_roll_holds.ahk

; ==============================================================================
; MODULE: The holds a tap-hold key takes, at key-down or by the releases
; DESCRIPTION:
; TapHoldOwnHoldModifier and TapHoldOwnHoldLayer are what every typing key's
; hotkey calls. They run here with the real waits and the real owners: the key is
; held through the press ledger, and what reaches the system is recorded. A
; typing key presses nothing until it is decided; every other key has its
; modifier or its layer before the first look at the keyboard.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with a key held while HeldFn() says so, and nothing sent to the system.
_THRO_WithHeldKey(HeldFn, Body) {
	global TapHold
	SavedTapHold := TapHold, SavedPort := KS_NativeKeyPressPort()
	_TSUH_Begin(Map(), Map())
	try {
		TapHold := Map("keys", Map("space", Map("hold_modifier", "shift"), "caps_lock", Map("hold_modifier", "ctrl")),
			"inherit_defaults", false)
		KS_NativeKeyPressPort((Sc) => { flags: HeldFn.Call() ? KS_NATIVE_KEY_HIDDEN : 0, sequence: 1 })
		Body.Call()
	} finally {
		KS_NativeKeyPressPort(SavedPort)
		TapHold := SavedTapHold
		_TSUH_End()
	}
}

_THRO_SentText() {
	global _TSUH_Sent
	Text := ""
	for Payload in _TSUH_Sent
		Text .= Payload
	return Text
}

; The key is held until its hold is seen to work, then for one more look.
; @param IsOnFn {Func} Whether the hold is on.
; @param Seen {Array} Receives what each look at the keyboard found.
_THRO_HeldUntilOn(IsOnFn, Seen) {
	Held() {
		Seen.Push(IsOnFn.Call() ? 1 : 0)
		return Seen.Length < 2 || !Seen[Seen.Length - 1]
	}
	return Held
}

_THRO_TypingKeyTakesItsModifierLate() {
	Seen := [], Taps := []
	Body() {
		Result := TapHoldOwnHoldModifier("space", "SC039", "LShift", 0.03, () => Taps.Push("tap"))
		AssertTrue(Result["activated"])
		AssertEqual("hold", Result["decision"])
		AssertFalse(Result["tap"])
		AssertEqual("{LShift Down}{LShift Up}", _THRO_SentText(), "Shift goes down once and comes up with the key")
	}
	_THRO_WithHeldKey(_THRO_HeldUntilOn(() => _TSUH_Count("{LShift Down}") > 0, Seen), Body)
	AssertEqual(0, Seen[1], "Shift is not down while the press is undecided")
	AssertEqual(1, Seen[Seen.Length], "and stays down until Space comes up")
	AssertEqual(0, Taps.Length)
}
Test("tap-hold roll: Space held as Shift presses it past its threshold, until the release", _THRO_TypingKeyTakesItsModifierLate)

_THRO_OtherKeyTakesItsModifierAtOnce() {
	Seen := [], Taps := []
	Body() {
		Result := TapHoldOwnHoldModifier("caps_lock", "SC03A", "LCtrl", 0.2, () => Taps.Push("tap"))
		AssertTrue(Result["activated"])
		AssertTrue(Result["released"], "its Ctrl is proven up")
		AssertEqual("{LCtrl Down}{LCtrl Up}", _THRO_SentText())
	}
	_THRO_WithHeldKey(_THRO_HeldUntilOn(() => _TSUH_Count("{LCtrl Down}") > 0, Seen), Body)
	AssertEqual(1, Seen[1], "Ctrl is down before the first look at the keyboard: the first chord belongs to it")
	AssertEqual(0, Taps.Length, "the caller types the tap of a key that does not roll")
}
Test("tap-hold roll: a key that does not roll has its modifier at key-down", _THRO_OtherKeyTakesItsModifierAtOnce)

_THRO_LayerHolds() {
	global LayerEnabled
	for KeyId, First in Map("space", 0, "caps_lock", 1) {
		Seen := [], Taps := [], Id := KeyId
		Body() {
			global LayerEnabled
			Result := TapHoldOwnHoldLayer(Id, Id == "space" ? "SC039" : "SC03A", 0.03, () => Taps.Push("tap"))
			AssertTrue(Result["activated"], Id)
			AssertFalse(LayerEnabled, Id . ": the layer ends with the key")
			AssertEqual(Id == "space" ? "hold" : "none", Result.Get("decision", "none"), Id)
		}
		_THRO_WithHeldKey(_THRO_HeldUntilOn(() => LayerEnabled, Seen), Body)
		AssertEqual(First, Seen[1], KeyId . ": the layer at the first look at the keyboard")
		AssertEqual(1, Seen[Seen.Length], KeyId . ": the layer until the release")
		AssertEqual(0, Taps.Length, KeyId)
	}
}
Test("tap-hold roll: the layer comes at key-down, or once a typing key is decided", _THRO_LayerHolds)

_THRO_ShortPressIsTyped() {
	Taps := []
	Body() {
		for Own in [TapHoldOwnHoldModifier.Bind("space", "SC039", "LShift", 0.2), TapHoldOwnHoldLayer.Bind("space", "SC039", 0.2)] {
			Result := Own.Call(() => Taps.Push("tap"))
			AssertEqual("tap", Result["decision"])
			AssertFalse(Result["activated"])
			AssertFalse(Result["tap"], "the tap is typed: the caller types nothing more")
			AssertEqual(A_Index, Taps.Length)
		}
		AssertEqual("", _THRO_SentText())
	}
	_THRO_WithHeldKey(() => false, Body)
}
Test("tap-hold roll: a typing key let go at once is typed and holds nothing", _THRO_ShortPressIsTyped)

; Two hotkeys of one key can overlap: the second never doubles the first's Shift.
_THRO_HoldAlreadyOwnedIsNotDoubled() {
	Body() {
		global _TH_ModifierOwners
		First := TapHoldNewOwner()
		_TH_ModifierOwners["space"] := First
		TapHoldOwnHoldModifier("space", "SC039", "LShift", 0.03, () => 0)
		AssertEqual("", _THRO_SentText(), "the modifier of a press already held is not pressed again")
		AssertTrue(_TH_ModifierOwners["space"] == First, "and stays the first press's")
	}
	Looks := []
	_THRO_WithHeldKey(() => (Looks.Push(1), Looks.Length < 12), Body)
}
Test("tap-hold roll: a key whose modifier another press owns presses nothing", _THRO_HoldAlreadyOwnedIsNotDoubled)

_THRO_RefusedModifierIsNotHeld() {
	global _AHK_SendBatch, _TH_OwnedModifiers
	_TSUH_Begin(Map(), Map())
	try {
		Owner := TapHoldNewOwner(), Owner.KeyId := "space"
		AssertEqual(true, _TapHoldRollPressModifier("space", "LShift", Owner))
		AssertEqual("LShift", _TH_OwnedModifiers["space"], "a pressed hold is published, so AltGr can take its LCtrl back")
		AssertEqual("{LShift Down}", _THRO_SentText())
		AssertTrue(TapHoldSyntheticKeyUp("LShift", Owner))
		_TH_OwnedModifiers.Clear()

		Dropped := _THRO_StaleOwner(), Dropped.KeyId := "space"
		AssertEqual(false, _TapHoldRollPressModifier("space", "LShift", Dropped))
		; An owner that ended, still named as retracted, would be published again.
		Ended := TapHoldNewOwner(), Ended.KeyId := "space", Ended.Closed := true, Ended.Retracted := true
		_TH_ModifierOwners["space"] := Ended
		AssertEqual(false, _TapHoldRollPressModifier("space", "LShift", Ended), "a hold given back is not pressed again")
		_TH_ModifierOwners.Clear()
		AssertFalse(_TH_OwnedModifiers.Has("space"))
	} finally _TSUH_End()
}
Test("tap-hold roll: a modifier that could not be pressed is not a hold", _THRO_RefusedModifierIsNotHeld)

; Typed while still down: the wait goes on, by bounded steps, until the key is up.
_THRO_WaitsForATypedKeyToComeUp() {
	global STUCK_MODIFIER_RELEASE_TIMEOUT_SEC
	Asked := []
	Answer(KeyName, Seconds) {
		Asked.Push(KeyName . ":" . Seconds)
		return Asked.Length > 3
	}
	_TapHoldRollWaitUp("SC039", Answer)
	AssertEqual(1, Asked.Length, "a key that is up ends the wait, though its release was never seen")
	AssertEqual("SC039:" . STUCK_MODIFIER_RELEASE_TIMEOUT_SEC, Asked[1])
	WasSuspended := A_IsSuspended
	try {
		Suspend(true)
		_TapHoldRollWaitUp("SC039", Answer)
	} finally Suspend(WasSuspended)
	AssertEqual(1, Asked.Length, "a paused driver waits for nothing")
}
Test("tap-hold roll: a key typed while down is waited for until it is up", _THRO_WaitsForATypedKeyToComeUp)

_THRO_WaitsAgainWhileTheKeyIsDown() {
	Asked := []
	Answer(KeyName, Seconds) {
		Asked.Push(Seconds)
		return Asked.Length == 3
	}
	try {
		SendEvent("{Blind}{XButton2 down}")
		Sleep(20)
		if !GetKeyState("XButton2", "P")
			TestNotExecuted("This host does not count an injected mouse button as physically down: run it under Wine.")
		_TapHoldRollWaitUp("XButton2", Answer)
	} finally SendEvent("{Blind}{XButton2 up}")
	AssertEqual(3, Asked.Length, "a key held past the bound is waited for again, or its repeats would reach the text")
}
Test("tap-hold roll: a key held past the bounded wait is waited for again", _THRO_WaitsAgainWhileTheKeyIsDown)
