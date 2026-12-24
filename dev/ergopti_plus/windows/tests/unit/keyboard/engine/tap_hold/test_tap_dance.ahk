; tests/unit/keyboard/engine/tap_hold/test_tap_dance.ahk

; ==============================================================================
; MODULE: The tap dance as the Windows driver runs it
; DESCRIPTION:
; The decision machine is held by the shared corpus
; (tests/meta/keyboard/tap_hold/test_corpus_tap_dance.ahk). This file drives the runtime
; around it (tap_hold/engine/tap_dance.ahk) with a clock and senders of its own:
; what is pressed, released and tapped, in which order, for the presses that
; went wrong before it: a Shift tapped then held for a capital, a key whose
; configuration changed under the finger, a pause in the middle of a hold.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ A world to run in =======
; ====================================
; ====================================

; Runs Body(World) with the driver's TapHold replaced by Keys and every port of
; the dance recording into World["log"]. Whatever happens, all is restored.
_TTD_With(Keys, Body) {
	global TapHold, LayerEnabled, _TapHoldModifierIsHeld
	global _TapDanceTickNow, _TapDanceKeyIsUp, _TapDancePressKeys, _TapDanceReleaseKeys, _TapDanceTapSink, _TapDancePressTouched
	Saved := [TapHold, LayerEnabled, _TapHoldModifierIsHeld, _TapDanceTickNow, _TapDanceKeyIsUp,
		_TapDancePressKeys, _TapDanceReleaseKeys, _TapDanceTapSink, _TapDancePressTouched]
	World := Map("now", 0, "log", "", "held", Map(), "touched", false)
	Log := (Text) => World["log"] .= (World["log"] == "" ? "" : " ") . Text
	try {
		TapDanceReleaseAll()
		TapHold := Map("keys", Keys, "time_activation_seconds", 0.2)
		LayerEnabled := false
		_TapHoldModifierIsHeld := (Name) => World["held"].Has(Name)
		_TapDanceTickNow := () => World["now"]
		_TapDanceKeyIsUp := (Key) => !World["held"].Has(Key)
		_TapDancePressKeys := (Names, Owner) => (Log.Call("+" . _TTD_Join(Names)), true)
		_TapDanceReleaseKeys := (Names, Owner) => (Log.Call("-" . _TTD_Join(Names)), true)
		_TapDanceTapSink := (Dance, Slot, ActionId) => Log.Call(ActionId == "" ? "native" : ActionId)
		_TapDancePressTouched := (Dance) => World["touched"]
		Body.Call(World)
	} finally {
		TapDanceReleaseAll()
		TapHold := Saved[1], LayerEnabled := Saved[2], _TapHoldModifierIsHeld := Saved[3]
		_TapDanceTickNow := Saved[4], _TapDanceKeyIsUp := Saved[5], _TapDancePressKeys := Saved[6]
		_TapDanceReleaseKeys := Saved[7], _TapDanceTapSink := Saved[8], _TapDancePressTouched := Saved[9]
	}
}

_TTD_Join(Names) {
	Text := ""
	for Name in Names
		Text .= (Text == "" ? "" : "+") . Name
	return Text
}

; Runs the dance's timer now. It has fired then, so the real one must not follow.
_TTD_FireTimer() {
	Armed := _TapDanceState()["timer"]
	if Armed
		TimerCancel(Armed)
	_TapDanceTick()
}

; Plays [op, at, key] events and returns what they sent, clearing the log.
_TTD_Play(World, Events*) {
	for Event in Events {
		World["now"] := Event[2]
		switch Event[1] {
			case "down": TapDanceKeyDown(Event[3])
			case "up": TapDanceKeyUp(Event[3])
			case "other": TapDanceInterrupt()
			case "tick": _TTD_FireTimer()
			default: throw ValueError("Unknown tap-dance test event.", -1, Event[1])
		}
	}
	Sent := World["log"]
	World["log"] := ""
	return Sent
}

_TTD_Shift() => Map("left_shift", Map("tap_action", "copy", "hold_modifier", "shift",
	TapDanceTapFields()[1], "cut", TapDanceHoldFields()[1], "shift"))
_TTD_Caps() => Map("caps_lock", Map("tap_action", "enter", "hold_modifier", "ctrl",
	TapDanceTapFields()[1], "caps_word", TapDanceHoldFields()[1], "ctrl+shift"))





; ================================
; ================================
; ======= 2/ What it sends =======
; ================================
; ================================

_TTD_ShiftStaysPhysical() {
	_TTD_With(_TTD_Shift(), (World) => (
		AssertTrue(TapDanceKeyEligible("left_shift", true), "the pass-through hotkey takes a Shift that only holds itself"),
		AssertFalse(TapDanceKeyEligible("left_shift", false), "and the one that suppresses the press does not"),
		AssertEqual("copy", _TTD_Play(World, ["down", 0, "left_shift"], ["up", 60, "left_shift"]), "Copy waits for no second tap"),
		AssertEqual("", _TTD_Play(World, ["tick", 261]), "and runs once"),
		AssertEqual("copy cut", _TTD_Play(World, ["down", 1000, "left_shift"], ["up", 1060, "left_shift"],
			["down", 1120, "left_shift"], ["up", 1180, "left_shift"]), "two taps cut, at the second release, after a copy the cut replaces"),
		AssertEqual("copy", _TTD_Play(World, ["down", 2000, "left_shift"], ["up", 2060, "left_shift"],
			["down", 2120, "left_shift"], ["other", 2150], ["up", 2200, "left_shift"]),
			"a tap then Shift+A copies, and the capital is typed under the physical Shift")))
}
Test("tap dance: Left Shift copies, cuts on two and stays Shift (tap-dance-modifier)", _TTD_ShiftStaysPhysical)

_TTD_EarlyOnlyWhenSuperseded() {
	Check(Expected, Taps, Holds, What) {
		Text := ""
		for Count in TapDanceEarlyTaps(Taps, Holds)
			Text .= Count
		AssertEqual(Expected, Text, What)
	}
	Check("1", Map(1, "copy", 2, "cut"), Map(1, "mods:LShift", 2, "mods:LShift"), "Copy then Cut")
	Check("", Map(1, "copy", 2, "cut", 3, "paste"), Map(), "a paste would show the copy")
	Check("", Map(1, "copy", 3, "cut"), Map(), "a count with no tap types the first one again")
	Check("", Map(1, "copy", 2, "cut"), Map(1, "mods:LShift", 2, "mods:LCtrl"), "another hold takes the tap's place")
	Check("", Map(1, "paste", 2, "paste_plain"), Map(), "pasted twice, the text is there twice")
}
Test("tap dance: a tap runs early only when every later one supersedes it (tap-dance-early)", _TTD_EarlyOnlyWhenSuperseded)

_TTD_CapsHoldsAndLetsGo() {
	_TTD_With(_TTD_Caps(), (World) => (
		AssertTrue(TapDanceKeyEligible("caps_lock", false), "a key holding another one is suppressed"),
		AssertEqual("+LCtrl -LCtrl", _TTD_Play(World, ["down", 0, "caps_lock"], ["up", 60, "caps_lock"]), "Ctrl from key-down, up at the release"),
		AssertEqual("enter", _TTD_Play(World, ["tick", 261])),
		AssertEqual("+LCtrl -LCtrl +LCtrl+LShift", _TTD_Play(World, ["down", 1000, "caps_lock"], ["up", 1060, "caps_lock"],
			["down", 1120, "caps_lock"], ["other", 1150]), "a tap then a hold is Ctrl+Shift, from its key-down"),
		AssertEqual("-LCtrl+LShift", _TTD_Play(World, ["up", 1300, "caps_lock"]))))
}
Test("tap dance: CapsLock holds Ctrl, then Ctrl+Shift after one tap (tap-dance-hold)", _TTD_CapsHoldsAndLetsGo)

_TTD_TouchedPressIsNoTap() {
	Body(World) {
		World["touched"] := true
		AssertEqual("", _TTD_Play(World, ["down", 0, "left_shift"], ["up", 60, "left_shift"], ["tick", 400]),
			"a click or a key under the Shift, seen only by the tracker, makes it a hold")
	}
	_TTD_With(_TTD_Shift(), Body)
}
Test("tap dance: a press used with another key is no tap (tap-dance-activity)", _TTD_TouchedPressIsNoTap)

; The hotkey of a pair suppresses its second key, so the dance of the first one
; heard of nothing and typed its tap after the pair's action.
_TTD_PairUsesTheKey() {
	Body(World) {
		global _TH_PressesTakenByCombination
		try {
			AssertEqual("+LCtrl", _TTD_Play(World, ["down", 0, "caps_lock"]))
			World["now"] := 60
			_KeyCombinationTakeFirstKey("caps_lock", "escape")
			AssertEqual("LCtrl", _TTD_Join(TapDanceHeldKeys("caps_lock")), "the pair's action runs without it")
			AssertEqual("-LCtrl", _TTD_Play(World, ["up", 100, "caps_lock"], ["tick", 400]), "and no tap follows")
			AssertEqual(0, TapDanceHeldKeys("caps_lock").Length)
			_TTD_Play(World, ["down", 1000, "caps_lock"], ["up", 1060, "caps_lock"])
			World["now"] := 1100
			_KeyCombinationTakeFirstKey("left_alt", "escape")
			AssertEqual("enter", _TTD_Play(World), "a tap still waiting runs before the pair")
		} finally {
			for KeyId in ["caps_lock", "left_alt"]
				if _TH_PressesTakenByCombination.Has(KeyId)
					_TH_PressesTakenByCombination.Delete(KeyId)
		}
	}
	_TTD_With(_TTD_Caps(), Body)
}
Test("tap dance: a pair struck under the key is its use (tap-dance-pairs)", _TTD_PairUsesTheKey)

_TTD_BackspaceAtOnce() {
	_TTD_With(Map("backspace", Map(TapDanceTapFields()[1], "ctrl_backspace")), (World) => (
		AssertTrue(TapDanceKeyEligible("backspace"), "a key set by its double tap alone is configured"),
		AssertEqual("native", _TTD_Play(World, ["down", 0, "backspace"]), "the first press deletes at once"),
		AssertEqual("ctrl_backspace", _TTD_Play(World, ["up", 60, "backspace"], ["down", 120, "backspace"], ["up", 170, "backspace"])),
		AssertEqual("native native native", _TTD_Play(World, ["down", 1000, "backspace"], ["down", 1500, "backspace"],
			["down", 1530, "backspace"], ["up", 1550, "backspace"]), "held, it repeats")))
}
Test("tap dance: Backspace never waits and repeats (tap-dance-typing)", _TTD_BackspaceAtOnce)

_TTD_CtrlUnderCapsPastesNothing() {
	Body(World) {
		World["held"]["SC03A"] := true
		AssertEqual("", _TTD_Play(World, ["down", 0, "left_ctrl"], ["up", 60, "left_ctrl"], ["tick", 400]))
	}
	_TTD_With(Map("left_ctrl", Map("tap_action", "paste", "hold_modifier", "ctrl", TapDanceTapFields()[1], "paste_plain")), Body)
}
Test("tap dance: Left Ctrl struck under CapsLock pastes nothing (tap-dance-modifier)", _TTD_CtrlUnderCapsPastesNothing)





; ====================================
; ====================================
; ======= 3/ Never a stuck key =======
; ====================================
; ====================================

_TTD_ReleaseSurvivesAnEdit() {
	Body(World) {
		global TapHold
		AssertEqual("+LCtrl", _TTD_Play(World, ["down", 0, "caps_lock"]))
		TapHold := Map("keys", Map(), "time_activation_seconds", 0.2)
		AssertTrue(TapDanceKeyEligible("caps_lock", false), "the release still belongs to the dance that pressed Ctrl")
		AssertEqual("-LCtrl", _TTD_Play(World, ["other", 30], ["up", 100, "caps_lock"]))
		AssertFalse(TapDanceKeyEligible("caps_lock", false), "and the next press does not")
	}
	_TTD_With(_TTD_Caps(), Body)
}
Test("tap dance: a slot removed under the finger still releases its hold (tap-dance-stuck-key)", _TTD_ReleaseSurvivesAnEdit)

_TTD_PauseForgetsTheDance() {
	Body(World) {
		_TTD_Play(World, ["down", 0, "caps_lock"], ["other", 30])
		TapHoldReleaseSyntheticKeys()
		AssertEqual("", _TapDanceState()["active"], "suspend, reload and exit forget the dance")
		AssertEqual("", _TTD_Play(World, ["up", 100, "caps_lock"], ["tick", 400]), "its late key-up sends nothing")
	}
	_TTD_With(_TTD_Caps(), Body)
}
Test("tap dance: the ledger's release forgets the dance under way (tap-dance-stuck-key)", _TTD_PauseForgetsTheDance)

; A Down Windows refused is not owned: its Up would let go of a key the user, or
; another owner, holds.
_TTD_RefusedDownIsNotOwned() {
	Body(World) {
		global _TapDancePressKeys
		_TapDancePressKeys := (Names, Owner) => false
		AssertEqual("", _TTD_Play(World, ["down", 0, "caps_lock"], ["other", 30]))
		AssertEqual(0, TapDanceHeldKeys("caps_lock").Length, "a refused modifier is not held")
		AssertEqual("", _TTD_Play(World, ["up", 100, "caps_lock"], ["tick", 400]), "so nothing is let go of")
	}
	_TTD_With(_TTD_Caps(), Body)
}
Test("tap dance: a modifier whose press was refused is never released (tap-dance-stuck-key)", _TTD_RefusedDownIsNotOwned)





; ===========================================
; ===========================================
; ======= 4/ When the other keys wait =======
; ===========================================
; ===========================================

_TTD_KeysWaitOnlyForWhatIsTypedFirst() {
	Body(World) {
		_TTD_Play(World, ["down", 0, "left_shift"])
		AssertFalse(TapDanceHoldsKeysBack(), "Shift+A goes straight through")
		_TTD_Play(World, ["up", 60, "left_shift"])
		AssertTrue(TapDanceHoldsKeysBack(), "a key struck now follows the copy")
		_TTD_Play(World, ["down", 120, "left_shift"], ["other", 150])
		AssertFalse(TapDanceHoldsKeysBack(), "the rest of a capitalized word does not wait")
		_TTD_Play(World, ["up", 300, "left_shift"])
	}
	_TTD_With(_TTD_Shift(), Body)
}
Test("tap dance: another key waits only for what is typed before it (tap-dance-interrupt)", _TTD_KeysWaitOnlyForWhatIsTypedFirst)

_TTD_TypingKeyUnderAModifierIsItself() {
	global _ALTGR_KANA_FIXUP
	Body(World) {
		global _ALTGR_KANA_FIXUP
		World["held"]["Alt"] := true
		AssertFalse(TapDanceKeyEligible("tab"), "Alt+Tab is the window switch")
		World["held"].Delete("Alt")
		AssertTrue(TapDanceKeyEligible("tab"))
		_ALTGR_KANA_FIXUP := true
		World["held"][KS_AltGrKeyName()] := true
		AssertFalse(TapDanceKeyEligible("tab"), "AltGr+Tab is the layout's, on a Kana one too")
	}
	Saved := IsSet(_ALTGR_KANA_FIXUP) ? _ALTGR_KANA_FIXUP : false
	try
		_TTD_With(Map("tab", Map(TapDanceTapFields()[1], "copy")), Body)
	finally
		_ALTGR_KANA_FIXUP := Saved
}
Test("tap dance: a typing key under a modifier is the key itself (tap-dance-typing)", _TTD_TypingKeyUnderAModifierIsItself)

; The two scans of the layer's hotkeys leave the tap-dance criterion to this test.
_TTD_EveryKeyStandsDownOnAnotherKeysLayer() {
	Body(World) {
		global LayerEnabled
		for KeyId in _TapDanceKeyNames() {
			LayerEnabled := false
			AssertTrue(TapDanceKeyEligible(KeyId) || TapDanceKeyEligible(KeyId, true), KeyId . " has a slot")
			LayerEnabled := true
			AssertFalse(TapDanceKeyEligible(KeyId) || TapDanceKeyEligible(KeyId, true), KeyId . " under another key's layer")
		}
	}
	Keys := Map()
	for KeyId in _TapDanceKeyNames()
		Keys[KeyId] := Map(TapDanceTapFields()[1], "copy")
	_TTD_With(Keys, Body)
}
Test("tap dance: a key stands down while another key holds the layer (tap-dance-layer)", _TTD_EveryKeyStandsDownOnAnotherKeysLayer)





; ====================================
; ====================================
; ======= 5/ The file it reads =======
; ====================================
; ====================================

_TTD_LoaderRefusesOneSlotOnly() {
	Path := A_Temp . "\ergopti_tap_dance_" . A_ScriptHwnd . "_" . A_TickCount . ".toml"
	Second := TapDanceTapFields()[1], Third := TapDanceTapFields()[2]
	Past := "tap_action_" . (TapDanceMaxCount() + 1)
	try {
		FileAppend('[tap_hold.keys.caps_lock]`ntap_action = "enter"`n' . Second . ' = 3`n' . Third . ' = "copy"`n'
			. Past . ' = "cut"`n', Path, "UTF-8-RAW")
		Entry := LoadTapHoldToml(Path)["keys"]["caps_lock"]
		AssertEqual("enter", Entry["tap_action"], "the key keeps its tap")
		AssertFalse(Entry.Has("enabled"), "a slot of the wrong type does not switch the key off")
		AssertFalse(Entry.Has(Second), "it is ignored alone")
		AssertEqual("copy", Entry[Third])
		AssertFalse(Entry.Has(Past), "and a count past the maximum is refused")
	} finally {
		if FileExist(Path)
			FileDelete(Path)
	}
}
Test("tap dance: a bad slot is refused alone when the file is read (tap-dance-config)", _TTD_LoaderRefusesOneSlotOnly)





; =======================================
; =======================================
; ======= 6/ The shipped defaults =======
; =======================================
; =======================================

; Loads the user file Text over the shipped defaults, counting the notices.
_TTD_LoadOverDefaults(Text, Told) {
	global _TapHoldUnknownHoldNotify
	Path := A_Temp . "\ergopti_tap_dance_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1, 999999) . ".toml"
	Saved := _TapHoldUnknownHoldNotify
	_TapHoldUnknownHoldNotify := (Message) => Told.Push(Message)
	try {
		FileAppend(Text, Path, "UTF-8-RAW")
		return LoadTapHoldToml(Path, A_ScriptDir . "\..\..\_shared\tap_hold\data\defaults.toml")["keys"]
	} finally {
		_TapHoldUnknownHoldNotify := Saved
		if FileExist(Path)
			FileDelete(Path)
	}
}

_TTD_ShippedDefaults() {
	Head := "[_meta]`nschema_version = 1`n[tap_hold]`ninherit_defaults = true`n"
	Second := TapDanceTapFields()[1], Told := []
	Keys := _TTD_LoadOverDefaults(Head, Told)
	AssertEqual("copy cut shift shift", Keys["left_shift"]["tap_action"] . " " . Keys["left_shift"][Second] . " "
		. Keys["left_shift"]["hold_modifier"] . " " . Keys["left_shift"][TapDanceHoldFields()[1]])
	AssertEqual("paste paste_plain ctrl", Keys["left_ctrl"]["tap_action"] . " " . Keys["left_ctrl"][Second] . " "
		. Keys["left_ctrl"]["hold_modifier"])
	AssertEqual(0, Told.Length, "the shipped defaults raise no warning")
	Keys := _TTD_LoadOverDefaults(Head . '[tap_hold.keys.left_shift]`ntap_action = "enter"`n', Told)
	AssertFalse(TapDanceEntryHasSlot(Keys["left_shift"]), "a Left Shift the user changed does not cut on two")
	Keys := _TTD_LoadOverDefaults(Head . "[tap_hold.keys.left_shift]`n" . Second . ' = ""`n', Told)
	AssertEqual("", TapDanceSlotValue(Keys["left_shift"], Second), "an empty slot switches the shipped one off")
}
Test("tap dance: the shipped Left Shift and Left Ctrl, and their switch off (tap-dance-defaults)", _TTD_ShippedDefaults)

_TTD_RiskyKeyIsTold() {
	Text := "[_meta]`nschema_version = 1`n[tap_hold.keys.enter]`n" . TapDanceTapFields()[1] . ' = "copy"`n'
	Told := []
	_TTD_LoadOverDefaults(Text, Told), _TTD_LoadOverDefaults(Text, Told)
	AssertEqual(1, Told.Length, "one notice per run")
	AssertTrue(TapDanceIsRisky("space") && TapDanceIsRisky("backspace") && !TapDanceIsRisky("left_shift"))
	AssertFalse(TapDanceSupports("alt_gr") || TapDanceSupports("copilot"), "keys Windows sends as several take none")
}
Test("tap dance: a key often pressed several times in a row is told (tap-dance-risk)", _TTD_RiskyKeyIsTold)

; Every tap of a dance ends CapsWord or keeps it, as its own action does. Only the
; first count went through the shared tap dispatch (capsword-tap-dance).
_TTD_SlotsTellCapsWord() {
	Ends(Slot, ActionId, Keys := Map()) {
		global TapHold, _TapCopyTimerFn
		Saved := TapHold, SavedTimer := _TapCopyTimerFn
		; The clipboard check of a copy tap would run in a later test.
		_TapCopyTimerFn := (*) => 0
		TapHold := Map("keys", Map("caps_lock", Map("tap_action", Slot == 1 ? ActionId : "copy")), "time_activation_seconds", 0.2)
		try {
			_CWAO_ArmWith(["space", "enter"], Map(), 0, Keys)
			_TapDanceSendTap(Map("key", "caps_lock", "passthrough", false), Slot, ActionId)
			return !CapsWordEnabled
		} finally {
			_CWAO_Reset()
			TapCopyCheckStop()
			TapHold := Saved, _TapCopyTimerFn := SavedTimer
		}
	}
	for Slot in [1, 2, 3] {
		for ActionId in ["copy", "enter", "escape"]
			AssertTrue(Ends(Slot, ActionId), "tap " . Slot . " that runs " . ActionId . " ends CapsWord")
		for ActionId in ["ctrl_backspace", "backspace", "delete", "one_shot_shift"]
			AssertFalse(Ends(Slot, ActionId), "tap " . Slot . " that runs " . ActionId . " keeps CapsWord")
		AssertFalse(Ends(Slot, "copy", Map("tap_action", 0)), "tap " . Slot . " keeps it with its box unchecked")
		AssertTrue(Ends(Slot, "backspace", Map("deletion", 1)), "tap " . Slot . " that deletes ends it once checked")
	}
}
Test("tap dance: every tap ends CapsWord by its own action (capsword-tap-dance)", _TTD_SlotsTellCapsWord)
