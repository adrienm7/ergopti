; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_key_combinations.ahk

; ==============================================================================
; MODULE: Key Combinations
; DESCRIPTION:
; « Combinaisons de touches » was three fixed chords on Windows (AltGr+LAlt,
; AltGr+CapsLock, LAlt+CapsLock), each one boolean per action, in one order
; only. It is now every ordered pair of tap-hold keys, the key held first then
; the key struck under it, each with a tap slot and a hold slot, as on macOS
; (keyboard/engine/keys/combinations.ahk). These tests drive that module through its
; seams: no keyboard is hooked and no key is sent.
;
; FEATURES & RATIONALE:
; 1. The order of the two keys is the whole feature, so the criterion is
;    replayed press by press over a fake set of physical keys: a first key
;    already down starts a pair, a key held alone and then joined by another
;    does not, and the repeats of a press a pair took stay with that pair.
; 2. The handler is replayed with recording ports for the holds; the actions
;    run for real, through the catalogue, against the suite's stubs.
; 3. The slots are written to a real config.toml in a temporary folder.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/altgr_probe_ordinary_owner.ahk
#Include test_semantic_scope.ahk





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Runs Body with the given slots in force, the switch of the combinations in
; State, and no press in flight; restores everything afterwards.
_KCT_With(Taps, Holds, Body, GateOn := true) {
	global KeyCombinationTaps, KeyCombinationHolds, _KeyCombinationFirstKeys
	global _KeyCombinationTaken, _KeyCombinationHandled, CategoryEnabled, _OB_ALTGR_PASSTHROUGH
	global _KeyCombinationPressAssignments
	Saved := { Taps: KeyCombinationTaps, Holds: KeyCombinationHolds, Index: _KeyCombinationFirstKeys,
		Taken: _KeyCombinationTaken, Handled: _KeyCombinationHandled,
		HadAssignments: IsSet(_KeyCombinationPressAssignments),
		Assignments: IsSet(_KeyCombinationPressAssignments) ? _KeyCombinationPressAssignments : 0,
		HadGate: CategoryEnabled.Has("KeyCombinations"), Gate: CategoryEnabled.Get("KeyCombinations", true),
		Onboarding: IsSet(_OB_ALTGR_PASSTHROUGH) ? _OB_ALTGR_PASSTHROUGH : false }
	KeyCombinationTaps := Taps
	KeyCombinationHolds := Holds
	_KeyCombinationFirstKeys := _KeyCombinationIndexFirstKeys(Taps, Holds)
	_KeyCombinationTaken := Map()
	_KeyCombinationHandled := Map()
	_KeyCombinationPressAssignments := Map()
	CategoryEnabled["KeyCombinations"] := GateOn
	_OB_ALTGR_PASSTHROUGH := false
	try Body.Call()
	finally {
		KeyCombinationTaps := Saved.Taps
		KeyCombinationHolds := Saved.Holds
		_KeyCombinationFirstKeys := Saved.Index
		_KeyCombinationTaken := Saved.Taken
		_KeyCombinationHandled := Saved.Handled
		if Saved.HadAssignments
			_KeyCombinationPressAssignments := Saved.Assignments
		else
			_KeyCombinationPressAssignments := unset
		if Saved.HadGate
			CategoryEnabled["KeyCombinations"] := Saved.Gate
		else
			CategoryEnabled.Delete("KeyCombinations")
		_OB_ALTGR_PASSTHROUGH := Saved.Onboarding
	}
}

; The live state a key-combination scope publishes, saved and put back by the
; cases that click a scope row.
_KCT_SaveLiveState() {
	global KeyCombinationTaps, KeyCombinationHolds, _KeyCombinationFirstKeys, CategoryEnabled
	global KeyCombinationChords, KeyCombinationChordConfig, _KeyCombinationChordPolicy, _KeyCombinationChordFirsts
	global _KeyCombinationChordsEnabled, GestureActionParameters
	return { taps: KeyCombinationTaps, holds: KeyCombinationHolds, index: _KeyCombinationFirstKeys,
		categories: CategoryEnabled, chords: KeyCombinationChords, config: KeyCombinationChordConfig,
		policy: _KeyCombinationChordPolicy, firsts: _KeyCombinationChordFirsts, enabled: _KeyCombinationChordsEnabled,
		parameters: IsSet(GestureActionParameters) ? GestureActionParameters : unset }
}

_KCT_RestoreLiveState(Saved) {
	global KeyCombinationTaps, KeyCombinationHolds, _KeyCombinationFirstKeys, CategoryEnabled
	global KeyCombinationChords, KeyCombinationChordConfig, _KeyCombinationChordPolicy, _KeyCombinationChordFirsts
	global _KeyCombinationChordsEnabled, GestureActionParameters
	KeyCombinationTaps := Saved.taps, KeyCombinationHolds := Saved.holds, _KeyCombinationFirstKeys := Saved.index
	CategoryEnabled := Saved.categories, KeyCombinationChords := Saved.chords
	KeyCombinationChordConfig := Saved.config, _KeyCombinationChordPolicy := Saved.policy
	_KeyCombinationChordFirsts := Saved.firsts, _KeyCombinationChordsEnabled := Saved.enabled
	GestureActionParameters := Saved.HasOwnProp("parameters") ? Saved.parameters : unset
}

; The kinds of the recorded stub effects, joined by "|".
_KCT_Kinds(Effects) {
	Joined := ""
	for _, Effect in Effects
		Joined .= (Joined == "" ? "" : "|") . Effect.kind
	return Joined
}

; A physical-keys probe over the key ids of Down, counting its calls.
_KCT_Keys(Down, Calls := 0) {
	Held := Map()
	for _, KeyId in Down
		Held[KeyId] := true
	return (KeyId) => ((Calls is Array) ? Calls.Push(KeyId) : 0, Held.Has(KeyId))
}

; Recording ports for KeyCombinationFire. OwnerTap is the "tap" the hold owner
; reports once the second key is up.
_KCT_Ports(Events, OwnerTap := false, OwnerElapsedMs := 50) {
	return Map(
		"own_modifier", (Second, ModKey, Seconds) => (
			Events.Push("modifier:" . Second . ":" . (ModKey is Array ? "combination" : ModKey)),
			Map("tap", OwnerTap, "activated", true, "elapsed_ms", OwnerElapsedMs)),
		"own_layer", (Second, Seconds) => (Events.Push("layer:" . Second),
			Map("tap", OwnerTap, "activated", true, "elapsed_ms", OwnerElapsedMs)),
		"run_tap", (First, Second, ActionId) => Events.Push("tap:" . First . ">" . Second . ":" . ActionId),
		"take_first", (First, Second) => Events.Push("take:" . First))
}





; ===========================
; ===========================
; ======= 2/ Pair ids =======
; ===========================
; ===========================

_KCT_PairIds() {
	AssertEqual("left_alt_then_caps_lock", KeyCombinationPairId("left_alt", "caps_lock"),
		"a pair id spells the key held first, then the key struck under it")
	Parsed := KeyCombinationParsePair("left_alt_then_caps_lock")
	Assert(Parsed is Map, "a pair of two catalogue keys parses")
	AssertEqual("left_alt", Parsed["first"])
	AssertEqual("caps_lock", Parsed["second"])
	Reversed := KeyCombinationParsePair("caps_lock_then_left_alt")
	AssertEqual("caps_lock", Reversed["first"], "the other order is another pair")
	for _, Bad in ["left_alt_then_left_alt", "left_alt_then_fn", "left_alt", "left_alt__caps_lock", "", 3]
		AssertFalse(KeyCombinationParsePair(Bad) is Map, "'" . String(Bad) . "' names no pair")
	Ids := KeyCombinationKeyIds()
	AssertEqual(14, Ids.Length, "the pairs are made of the Windows keys of the shared tap-hold catalogue")
	Joined := ""
	for _, Id in Ids
		Joined .= (Joined == "" ? "" : "|") . Id
	AssertEqual(Joined, TomlConfigKeyCombinationKeys(),
		"the configuration loader admits exactly the catalogue's keys, in its order")
	for _, Section in ["shortcuts.key_combination_taps", "shortcuts.key_combination_holds"] {
		AssertEqual("KeyCombinations", TomlConfigForeignOwner(Section, "escape_then_delete"),
			Section . ": a pair the manifest does not declare is an owned key, not an unknown one")
		AssertEqual("", TomlConfigForeignOwner(Section, "escape_then_fn"), Section . ": a key of another driver is unknown")
	}
	AssertTrue(TomlConfigActionParameterIsOwned("combination__left_alt_then_caps_lock__send_text"),
		"a pair's action stores its parameter under the binding grammar")
}
Test("key combinations: a pair id is two catalogue keys in order (key-combinations-2026-10-01)", _KCT_PairIds)

_KCT_ManifestPreset() {
	Expected := Map("alt_gr_then_left_alt", "ctrl_backspace", "alt_gr_then_caps_lock", "ctrl_delete",
		"left_alt_then_caps_lock", "caps_word")
	Declared := 0
	for _, Entry in ManifestFeaturesForSection("shortcuts.key_combination_taps") {
		Declared += 1
		Assert(KeyCombinationParsePair(Entry["id"]) is Map, Entry["id"] . " is a pair of catalogue keys")
		Assert(Expected.Has(Entry["id"]), Entry["id"] . " is one of the three chords the driver always had")
		AssertEqual("none", Entry["default"], Entry["id"] . ": an empty configuration binds no pair")
		AssertEqual(Expected[Entry["id"]], ManifestRecommendedFor(Entry["path"]),
			Entry["id"] . " keeps the action its family recommended")
		Assert(GESTURE_ACTIONS.Has(Expected[Entry["id"]]), "that action is in the catalogue")
	}
	AssertEqual(3, Declared, "the three former families are the declared pairs")
}
Test("key combinations: the three former chords are the recommended pairs (key-combinations-2026-10-01)",
	_KCT_ManifestPreset)





; ====================================
; ====================================
; ======= 3/ Reading the slots =======
; ====================================
; ====================================

_KCT_ReadConfig() {
	Body() {
		Cache := Map(
			"shortcuts.key_combination_taps", Map(
				"left_alt_then_caps_lock", "caps_word",
				"caps_lock_then_left_alt", "caps_lock",
				"alt_gr_then_left_alt", "none",
				"space_then_enter", "no_such_action",
				"left_alt_then_left_alt", "caps_word",
				"left_alt_then_fn", "caps_word"),
			"shortcuts.key_combination_holds", Map(
				"left_alt_then_caps_lock", "ctrl+shift",
				"tab_then_space", "nav",
				"escape_then_tab", "hyper",
				"enter_then_tab", "none"))
		KeyCombinationsReadConfig(Cache)
		AssertEqual("caps_word", KeyCombinationTapOf("left_alt_then_caps_lock"))
		AssertEqual("caps_lock", KeyCombinationTapOf("caps_lock_then_left_alt"), "each order has its own slot")
		AssertEqual("none", KeyCombinationTapOf("alt_gr_then_left_alt"))
		AssertEqual("none", KeyCombinationTapOf("space_then_enter"), "an unknown action leaves the slot empty")
		AssertEqual(2, KeyCombinationTaps.Count, "a pair of one key twice or of an unknown key is ignored")
		AssertEqual("ctrl+shift", KeyCombinationHoldOf("left_alt_then_caps_lock"))
		AssertEqual("nav", KeyCombinationHoldOf("tab_then_space"), "a hold may be a layer")
		AssertEqual("none", KeyCombinationHoldOf("escape_then_tab"), "a hold the picker does not offer is refused")
		AssertEqual(2, KeyCombinationHolds.Count)
		AssertEqual("left_alt", _KeyCombinationFirstKeys["caps_lock"][1], "the index lists the first keys of a second key")
		AssertEqual("caps_lock", _KeyCombinationFirstKeys["left_alt"][1])
		AssertEqual("tab", _KeyCombinationFirstKeys["space"][1], "a hold slot alone makes a pair")
		AssertFalse(_KeyCombinationFirstKeys.Has("enter"), "a key no pair ends on has no entry")
		KeyCombinationsReadConfig(Map())
		AssertEqual(0, KeyCombinationTaps.Count, "an empty configuration binds no pair")
		AssertEqual(0, KeyCombinationHolds.Count)
	}
	_KCT_With(Map(), Map(), Body)
}
Test("key combinations: both slots are read per ordered pair, bad values are refused (key-combinations-2026-10-01)",
	_KCT_ReadConfig)





; ========================================
; ========================================
; ======= 4/ The order of the keys =======
; ========================================
; ========================================

_KCT_FirstKeyHeldStartsThePair() {
	Body() {
		global _KeyCombinationTaken
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt"])),
			"LAlt held, then CapsLock pressed: the pair LAlt then CapsLock")
		AssertEqual("left_alt", _KeyCombinationTaken["caps_lock"], "the criterion records the pair it admits")
		AssertFalse(KeyCombinationOwns("left_alt", _KCT_Keys(["caps_lock"])),
			"CapsLock held, then LAlt pressed: the other order, which holds no slot")
		AssertFalse(KeyCombinationOwns("caps_lock", _KCT_Keys([])), "CapsLock alone is CapsLock")
		AssertFalse(KeyCombinationOwns("caps_lock", _KCT_Keys(["tab"])), "another key held is not this pair's first key")
		Calls := []
		AssertFalse(KeyCombinationOwns("enter", _KCT_Keys(["left_alt"], Calls)), "a key no pair ends on")
		AssertEqual(0, Calls.Length, "such a key costs no look at the keyboard: it is asked on every press")
	}
	_KCT_With(Map("left_alt_then_caps_lock", "caps_word"), Map(), Body)
}
Test("key combinations: the key already down is the first key (key-combinations-2026-10-01)",
	_KCT_FirstKeyHeldStartsThePair)

; A key held alone repeats; another key pressed during that hold makes the
; repeats arrive with both down. That is the other order, never this pair.
_KCT_RepeatNeverStartsAPair() {
	Body() {
		global _KeyCombinationTaken
		AssertFalse(KeyCombinationOwns("caps_lock", _KCT_Keys([])), "CapsLock pressed alone")
		AssertFalse(KeyCombinationOwns("caps_lock", _KCT_Keys(["caps_lock", "left_alt"])),
			"its repeat, LAlt pressed meanwhile: CapsLock was first, the pair LAlt then CapsLock must not fire")
		AssertFalse(_KeyCombinationTaken.Has("caps_lock"))
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt"])), "a real press under LAlt")
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt", "caps_lock"])),
			"the repeat of a press the pair took stays with the pair")
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["caps_lock"])),
			"even once LAlt is up: the repeat must not reach CapsLock's own tap-hold")
		AssertFalse(KeyCombinationOwns("caps_lock", _KCT_Keys([])), "the next press alone is CapsLock again")
		AssertFalse(_KeyCombinationTaken.Has("caps_lock"), "a new press ends the pair of the previous one")
	}
	_KCT_With(Map("left_alt_then_caps_lock", "caps_word"), Map(), Body)
}
Test("key combinations: a repeat never starts a pair, and follows the pair that took its press (key-combinations-2026-10-01)",
	_KCT_RepeatNeverStartsAPair)

_KCT_SwitchAndWizardStandDown() {
	Off() {
		AssertFalse(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt"])),
			"the switch of the combinations off leaves every pair to the keys")
	}
	_KCT_With(Map("left_alt_then_caps_lock", "caps_word"), Map(), Off, false)
	Wizard() {
		global _OB_ALTGR_PASSTHROUGH
		_OB_ALTGR_PASSTHROUGH := true
		AssertFalse(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt"])),
			"the first-run wizard leaves every key to the system")
	}
	_KCT_With(Map("left_alt_then_caps_lock", "caps_word"), Map(), Wizard)
}
Test("key combinations: the switch off and the wizard leave the keys alone (key-combinations-2026-10-01)",
	_KCT_SwitchAndWizardStandDown)

; On a standard AltGr layout every AltGr press begins with a fake LCtrl: LCtrl
; then AltGr cannot be told from AltGr alone there. A Kana-style AltGr has none.
_KCT_FakeLCtrlIsNotAFirstKey() {
	global _ALTGR_KANA_FIXUP, _ALTGR_LAYOUT_PROBE
	Saved := { Kana: _ALTGR_KANA_FIXUP, Probe: _ALTGR_LAYOUT_PROBE }
	Body() {
		global _ALTGR_KANA_FIXUP, _ALTGR_LAYOUT_PROBE
		_ALTGR_KANA_FIXUP := false
		_ALTGR_LAYOUT_PROBE := Map("hkl", 1, "rmenu_sc", 0xE038, "altgr_vk", 0xA5, "valid", true,
			"kana", false, "altgr_level", true, "source", "probe")
		AssertFalse(KeyCombinationOwns("alt_gr", _KCT_Keys(["left_ctrl"])),
			"standard AltGr layout: LCtrl read as held is AltGr's own")
		_ALTGR_KANA_FIXUP := true
		_ALTGR_LAYOUT_PROBE := Map("hkl", 1, "rmenu_sc", 0, "altgr_vk", 0xDF, "valid", true,
			"kana", true, "altgr_level", false, "source", "probe")
		AssertTrue(KeyCombinationOwns("alt_gr", _KCT_Keys(["left_ctrl"])),
			"Kana-style layout: LCtrl held, then AltGr, is the user's pair")
	}
	try _KCT_With(Map("left_ctrl_then_alt_gr", "caps_word"), Map(), Body)
	finally {
		_ALTGR_KANA_FIXUP := Saved.Kana
		_ALTGR_LAYOUT_PROBE := Saved.Probe
	}
}
Test("key combinations: AltGr's fake LCtrl is not a first key (key-combinations-2026-10-01)",
	_KCT_FakeLCtrlIsNotAFirstKey)





; ==============================
; ==============================
; ======= 5/ The handler =======
; ==============================
; ==============================

_KCT_TapSlotRunsAndRepeats() {
	Body() {
		Events := []
		Ports := _KCT_Ports(Events)
		AssertEqual("", KeyCombinationFire("caps_lock", Ports), "no press taken: nothing runs")
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt"])))
		AssertEqual("tap", KeyCombinationFire("caps_lock", Ports))
		AssertEqual(2, Events.Length)
		AssertEqual("take:left_alt", Events[1], "the first key's press becomes a hold before the action runs")
		AssertEqual("tap:left_alt>caps_lock:caps_word", Events[2])
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt", "caps_lock"])))
		AssertEqual("repeat", KeyCombinationFire("caps_lock", Ports), "a tap without a hold repeats with the key")
		AssertEqual(3, Events.Length, "the repeat runs the tap again and takes the first key only once")
		AssertEqual("tap:left_alt>caps_lock:caps_word", Events[3])
	}
	_KCT_With(Map("left_alt_then_caps_lock", "caps_word"), Map(), Body)
}
Test("key combinations: hold 1 + tap 2 runs the tap slot, and repeats it (key-combinations-2026-10-01)",
	_KCT_TapSlotRunsAndRepeats)

_KCT_HoldSlotHoldsItsModifier() {
	Body() {
		Events := []
		Ports := _KCT_Ports(Events)
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt"])))
		AssertEqual("hold", KeyCombinationFire("caps_lock", Ports))
		AssertEqual("take:left_alt", Events[1])
		AssertEqual("modifier:caps_lock:LCtrl", Events[2], "the hold slot's modifier is held while the second key is down")
		AssertEqual(2, Events.Length)
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt", "caps_lock"])))
		AssertEqual("swallowed", KeyCombinationFire("caps_lock", Ports), "the repeat of a held pair does nothing")
		AssertEqual(2, Events.Length)
	}
	_KCT_With(Map(), Map("left_alt_then_caps_lock", "ctrl"), Body)
	Combination() {
		Events := []
		AssertTrue(KeyCombinationOwns("space", _KCT_Keys(["tab"])))
		AssertEqual("hold", KeyCombinationFire("space", _KCT_Ports(Events)))
		AssertEqual("modifier:space:combination", Events[2], "a hold may be several modifiers")
	}
	_KCT_With(Map(), Map("tab_then_space", "ctrl+shift"), Combination)
	Layer() {
		Events := []
		AssertTrue(KeyCombinationOwns("space", _KCT_Keys(["tab"])))
		AssertEqual("hold", KeyCombinationFire("space", _KCT_Ports(Events)))
		AssertEqual("layer:space", Events[2], "a hold may be the navigation layer")
	}
	_KCT_With(Map(), Map("tab_then_space", "nav"), Layer)
}
Test("key combinations: hold 1 + hold 2 holds the hold slot (key-combinations-2026-10-01)",
	_KCT_HoldSlotHoldsItsModifier)

; Both slots set: the hold is taken at key-down, as every tap-hold of the
; driver takes it, and a release inside the threshold makes the press a tap.
_KCT_BothSlotsSplitOnTheRelease() {
	Tapped() {
		Events := []
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt"])))
		AssertEqual("tap", KeyCombinationFire("caps_lock", _KCT_Ports(Events, true)))
		AssertEqual("modifier:caps_lock:LShift", Events[2])
		AssertEqual("tap:left_alt>caps_lock:caps_word", Events[3], "a quick release runs the tap slot")
	}
	Held() {
		Events := []
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt"])))
		AssertEqual("hold", KeyCombinationFire("caps_lock", _KCT_Ports(Events, false)))
		AssertEqual(2, Events.Length, "a long hold runs no tap")
	}
	_KCT_With(Map("left_alt_then_caps_lock", "caps_word"), Map("left_alt_then_caps_lock", "shift"), Tapped)
	_KCT_With(Map("left_alt_then_caps_lock", "caps_word"), Map("left_alt_then_caps_lock", "shift"), Held)
}
Test("key combinations: a pair with both slots is a tap on a quick release, a hold otherwise (key-combinations-2026-10-01)",
	_KCT_BothSlotsSplitOnTheRelease)

; The pair's own tap takes the strict threshold (maintainer decision THD-2,
; 2026-11-21): a modifier owner that granted the lone tap window, because the
; key alone may tap up to it, still makes the pair a hold past the threshold.
_KCT_PairTapIsStrict() {
	global TapHold
	PastThreshold() {
		Events := []
		Late := Round(TapHoldDuration(TapHold, "caps_lock") * 1000) + 1
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt"])))
		AssertEqual("hold", KeyCombinationFire("caps_lock", _KCT_Ports(Events, true, Late)),
			"a release past the threshold is no pair tap, whatever the lone window")
		AssertEqual(2, Events.Length, "no tap runs")
	}
	AtThreshold() {
		Events := []
		Edge := Round(TapHoldDuration(TapHold, "caps_lock") * 1000)
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt"])))
		AssertEqual("tap", KeyCombinationFire("caps_lock", _KCT_Ports(Events, true, Edge)),
			"the threshold itself is still a tap")
	}
	LayerPast() {
		Events := []
		Late := Round(TapHoldDuration(TapHold, "space") * 1000) + 1
		AssertTrue(KeyCombinationOwns("space", _KCT_Keys(["tab"])))
		AssertEqual("hold", KeyCombinationFire("space", _KCT_Ports(Events, true, Late)),
			"a layer hold pair is strict too")
	}
	_KCT_With(Map("left_alt_then_caps_lock", "caps_word"), Map("left_alt_then_caps_lock", "shift"), PastThreshold)
	_KCT_With(Map("left_alt_then_caps_lock", "caps_word"), Map("left_alt_then_caps_lock", "shift"), AtThreshold)
	_KCT_With(Map("tab_then_space", "caps_word"), Map("tab_then_space", "nav"), LayerPast)
}
Test("key combinations: a pair's own tap takes the strict threshold, not the lone window (thd-2-strict-pair-tap)",
	_KCT_PairTapIsStrict)

; The actions run for real through the catalogue, as the three former
; dispatchers ran them: against the stubs of the suite.
_KCT_ActionsRunThroughTheCatalogue() {
	global _Stub_SentText, _Stub_OneShotShiftFixCalls, TapHold, LayerEnabled, _TH_OwnedModifiers
	SavedTapHold := TapHold
	SavedLayer := IsSet(LayerEnabled) ? LayerEnabled : false
	Kinds := Map("caps_lock", "toggle_capslock", "caps_word", "toggle_capsword", "one_shot_shift", "one_shot_shift")
	try {
		TapHold := Map("keys", Map())
		LayerEnabled := false
		Actions := ["caps_lock", "caps_word", "one_shot_shift"]
		Loop 250 {
			Action := Actions[Mod(A_Index - 1, Actions.Length) + 1]
			_Stub_SentText := []
			_KeyCombinationRunTap("alt_gr", "left_alt", Action)
			AssertEqual(1, _Stub_SentText.Length, "run " . A_Index . " (" . Action . ") runs exactly one action")
			AssertEqual(Kinds[Action], _Stub_SentText[1].kind, "run " . A_Index . " runs the slot's action")
		}
		for _, Action in ["enter", "escape", "tab", "ctrl_delete", "delete", "ctrl_backspace", "backspace"] {
			Assert(GESTURE_ACTIONS.Has(Action), Action . " is a catalogue action")
			_KeyCombinationRunTap("alt_gr", "caps_lock", Action)
		}
		; A first key that armed a one-shot Shift on its press was part of a
		; combination: the Shift is dropped, unless the pair's action is it.
		TapHold := Map("keys", Map("left_alt", Map("tap_action", "one_shot_shift")))
		Before := _Stub_OneShotShiftFixCalls
		_KeyCombinationRunTap("left_alt", "caps_lock", "caps_word")
		AssertEqual(Before + 1, _Stub_OneShotShiftFixCalls, "the first key's one-shot Shift is dropped")
		_KeyCombinationRunTap("left_alt", "caps_lock", "one_shot_shift")
		AssertEqual(Before + 1, _Stub_OneShotShiftFixCalls, "a pair that runs the one-shot Shift keeps it")
		; The navigation layer a first key holds is lifted for the action and
		; comes back after it (THD-1, pair-tap-layer-restored).
		LayerEnabled := true
		_Stub_SentText := []
		_KeyCombinationRunTap("left_alt", "caps_lock", "caps_word")
		AssertEqual("update_capslock_led|toggle_capsword|update_capslock_led", _KCT_Kinds(_Stub_SentText),
			"the layer is lifted before the action and given back after it")
		AssertTrue(LayerEnabled, "the layer the first key still holds is back after the action")
		LayerEnabled := false
		; A modifier the first key holds synthetically does not stop the action.
		_TH_OwnedModifiers["caps_lock"] := ["LCtrl", "LShift"]
		_Stub_SentText := []
		try _KeyCombinationRunTap("caps_lock", "left_alt", "caps_word")
		finally _TH_OwnedModifiers.Delete("caps_lock")
		AssertEqual("toggle_capsword", _Stub_SentText[_Stub_SentText.Length].kind)
	} finally {
		TapHold := SavedTapHold
		LayerEnabled := SavedLayer
		_Stub_SentText := []
	}
}
Test("key combinations: a pair's action runs through the catalogue (key-combinations-2026-10-01)",
	_KCT_ActionsRunThroughTheCatalogue)

; A pair set to « none » does nothing, CapsWord included: the keys keep their own
; roles (capsword-pair-none; the Mac turned CapsWord on whatever the pair said).
_KCT_PairOnNoneRunsNothing() {
	Presses(Tap) {
		Events := []
		Press() {
			KeyCombinationsReadConfig(Map("shortcuts.key_combination_taps", Map("left_alt_then_caps_lock", Tap)))
			Owned := KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt"]))
			AssertEqual(Tap != "none", Owned ? true : false, "a pair set to " . Tap . " owns the press or leaves it")
			if Owned
				KeyCombinationFire("caps_lock", _KCT_Ports(Events))
		}
		_KCT_With(Map(), Map(), Press)
		return Events.Length
	}
	AssertEqual(2, Presses("caps_word"), "control: the pair set to CapsWord runs it")
	AssertEqual(0, Presses("none"), "the pair set to none runs nothing")
}
Test("key combinations: a pair set to none runs nothing (capsword-pair-none)", _KCT_PairOnNoneRunsNothing)

; What a pair runs ends CapsWord or keeps it, as the action does
; (capsword-pair-actions).
_KCT_PairJudgesItsAction() {
	for Action, Keeps in Map("ctrl_backspace", true, "ctrl_delete", true, "enter", false, "escape", false) {
		try {
			_CWAO_ArmWith(["enter"])
			_KeyCombinationRunTap("left_alt", "caps_lock", Action)
			AssertEqual(Keeps, CapsWordEnabled ? true : false, "the pair that runs " . Action)
		} finally _CWAO_Reset()
	}
}
Test("key combinations: a pair ends CapsWord by its action (capsword-pair-actions)", _KCT_PairJudgesItsAction)

; A pair's tap under the navigation layer lifts the layer for the action and
; gives it back to the key that still holds it, as the Linux engine does
; (maintainer decision THD-1 of 2026-11-21). The old code turned the layer off
; until the layer key was pressed again.
_KCT_PairTapLiftsAndRestoresTheLayer() {
	global LayerEnabled, _TH_LayerOwner
	SavedLayer := LayerEnabled, SavedOwner := _TH_LayerOwner
	try {
		Owner := TapHoldNewOwner()
		AssertTrue(ActivateLayer(Owner), "the first key holds the layer")
		During := ""
		Result := _KeyCombinationRunOutOfLayer(() => (During := LayerEnabled, "ran"))
		AssertEqual("ran", Result, "the action's result is returned")
		AssertFalse(During, "the action runs out of the layer")
		AssertTrue(LayerEnabled, "the layer comes back after the action")
		AssertEqual(Owner, _TH_LayerOwner, "the same key still owns the layer")
		AssertTrue(DisableLayer(Owner), "the owner's release still proves itself after the action")
		; Released during the action: the layer stays off.
		Owner := TapHoldNewOwner()
		ActivateLayer(Owner)
		_KeyCombinationRunOutOfLayer(() => DisableLayer(Owner))
		AssertFalse(LayerEnabled, "a layer released during the action is not given back")
		AssertTrue(Owner.Closed && Owner.ReleaseOk, "the release during the action closed its owner")
		; No layer: nothing is lifted, nothing comes back.
		_KeyCombinationRunOutOfLayer(() => 0)
		AssertFalse(LayerEnabled, "an action outside the layer leaves it off")
	} finally {
		LayerEnabled := SavedLayer, _TH_LayerOwner := SavedOwner
	}
}
Test("key combinations: a pair's tap lifts the navigation layer and restores it (pair-tap-layer-restored)",
	_KCT_PairTapLiftsAndRestoresTheLayer)

; The first key of a pair is held, not tapped: its own tap must not follow on
; its release. The mark is read once, and only by the press it was made for.
_KCT_FirstKeyTapIsCancelled() {
	global _TH_PressesTakenByCombination, TAPHOLD_CANCEL_BY_COMBINATION
	Saved := _TH_PressesTakenByCombination
	try {
		_TH_PressesTakenByCombination := Map()
		TapHoldMarkPressTakenByCombination("left_alt")
		AssertEqual(TAPHOLD_CANCEL_BY_COMBINATION, TapHoldShouldCancelTap("left_alt", 250),
			"the first key's tap is canceled on its release")
		AssertFalse(_TH_PressesTakenByCombination.Has("left_alt"), "the mark is read once")
		AssertFalse(_TH_TakePressTakenByCombination("left_alt", 250), "the next press of the key is its own")
		TapHoldMarkPressTakenByCombination("left_alt", 1000)
		AssertFalse(_TH_TakePressTakenByCombination("left_alt", 250, 5000),
			"a mark older than the longest tap belongs to a press nobody asked about")
		AssertFalse(_TH_PressesTakenByCombination.Has("left_alt"), "and is dropped")
		TapHoldMarkPressTakenByCombination("left_alt", 1000)
		AssertTrue(_TH_TakePressTakenByCombination("left_alt", 250, 1200), "a mark inside the tap window counts")
		AssertFalse(_TH_TakePressTakenByCombination("caps_lock", 250), "another key was not taken")
	} finally _TH_PressesTakenByCombination := Saved
}
Test("key combinations: the first key's own tap is canceled, once (key-combinations-2026-10-01)",
	_KCT_FirstKeyTapIsCancelled)





; ====================================
; ====================================
; ======= 6/ Writing the slots =======
; ====================================
; ====================================

_KCT_SlotsAreWrittenToTheConfiguration() {
	global ConfigurationFile, KeyCombinationTaps, KeyCombinationHolds, _KeyCombinationFirstKeys
	global KeyCombinationChords, KeyCombinationChordConfig, _KeyCombinationChordPolicy, _KeyCombinationChordFirsts
	SavedConfigurationFile := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	SavedSlots := [KeyCombinationTaps, KeyCombinationHolds, _KeyCombinationFirstKeys,
		KeyCombinationChords, KeyCombinationChordConfig, _KeyCombinationChordPolicy, _KeyCombinationChordFirsts]
	Fixture := _ScopeOwnerFixture()
	; The real picker writes the selected configuration, not a generic data file.
	ConfigurationFile := Fixture.path
	; Each slot is applied live: the "reload" seam is the tray rebuild now.
	Reloads := []
	ReloadFn := () => (Reloads.Push("rebuild"), 1)
	DriverReloadsBefore := _MLA_ReloadCount()
	Section() {
		Parsed := TOML_ParseFreshFile(Fixture.path)
		return Parsed.Has("shortcuts.key_combination_holds") ? Parsed["shortcuts.key_combination_holds"] : Map()
	}
	try {
		AssertTrue(SetKeyCombinationHold("left_alt_then_caps_lock", "ctrl+shift", Fixture.path, ReloadFn))
		AssertEqual("ctrl+shift", Section().Get("left_alt_then_caps_lock", ""), "the hold slot is written")
		AssertEqual(1, Reloads.Length, "the tray is rebuilt once")
		AssertEqual("ctrl+shift", KeyCombinationHoldOf("left_alt_then_caps_lock"), "the pair hotkeys read the hold at once")
		AssertTrue(_KeyCombinationFirstKeys.Has("caps_lock"), "the second key is taken by the pair at once")
		AssertTrue(SetKeyCombinationHold("left_alt_then_caps_lock", "none", Fixture.path, ReloadFn))
		AssertFalse(Section().Has("left_alt_then_caps_lock"), "an empty hold slot leaves no key")
		AssertEqual("none", KeyCombinationHoldOf("left_alt_then_caps_lock"), "the emptied hold is live")
		AssertThrows(() => SetKeyCombinationHold("left_alt_then_caps_lock", "hyper", Fixture.path, ReloadFn),
			"a hold the picker does not offer is refused")
		; The hold slot's shared picker (2026-10-22): its pick is written while
		; the picker is open, and the tray rebuild waits for the picker to close.
		Opened := []
		Capture(Title, Current, OnConfirm, ShowNative, BindingId, Slot) {
			Opened.Push({ OnConfirm: OnConfirm, Slot: Slot })
			return true
		}
		KeyCombinationShowHoldPicker("left_alt_then_caps_lock", "LAlt + CapsLock", Capture, Fixture.path, ReloadFn)
		AssertFalse(Opened[1].OnConfirm.Call("hyper"), "a pick the hold does not offer keeps the picker open")
		AssertFalse(Section().Has("left_alt_then_caps_lock"), "and writes nothing")
		AssertEqual(1, Opened[1].OnConfirm.Call("nav"), "the navigation layer is a holdable pick")
		AssertEqual("nav", Section().Get("left_alt_then_caps_lock", ""), "the picked hold is written")
		AssertEqual(2, Reloads.Length, "the pick itself does not rebuild the tray")
		AssertEqual("nav", KeyCombinationHoldOf("left_alt_then_caps_lock"), "the picked hold is live at once")
		Opened[1].Slot["after_close"].Call("nav")
		AssertEqual(3, Reloads.Length, "the tray is rebuilt once the picker has closed")
		AssertEqual(1, Opened[1].OnConfirm.Call("none"), "the none row empties the slot")
		AssertFalse(Section().Has("left_alt_then_caps_lock"))
		AssertThrows(() => SetKeyCombinationHold("left_alt_then_left_alt", "ctrl", Fixture.path, ReloadFn),
			"a pair of one key twice is refused")
		Assert(FSWriteDurable(Fixture.path, _CMJFixtureCurrentSource('[shortcuts.key_combination_taps]`nspace_then_enter = "caps_word"`n'
			. 'left_alt_then_caps_lock = "caps_lock"`n[shortcuts.key_combination_holds]`nspace_then_enter = "ctrl"`n')))
		AssertTrue(ClearKeyCombination("space_then_enter", Fixture.path, ReloadFn))
		Parsed := TOML_ParseFreshFile(Fixture.path)
		Taps := Parsed.Has("shortcuts.key_combination_taps") ? Parsed["shortcuts.key_combination_taps"] : Map()
		AssertFalse(Taps.Has("space_then_enter"), "the clear row empties the tap slot")
		AssertEqual("caps_lock", Taps.Get("left_alt_then_caps_lock", ""), "and leaves the other pairs")
		AssertFalse(Section().Has("space_then_enter"), "the clear row empties the hold slot")
		AssertEqual("none", KeyCombinationHoldOf("space_then_enter"), "the cleared pair is live at once")
		AssertTrue(ClearKeyCombination("left_alt_then_caps_lock", Fixture.path, ReloadFn))
		Parsed := TOML_ParseFreshFile(Fixture.path)
		Taps := Parsed.Has("shortcuts.key_combination_taps") ? Parsed["shortcuts.key_combination_taps"] : Map()
		AssertFalse(Taps.Has("left_alt_then_caps_lock"), "a declared pair goes back to its empty default")
		AssertEqual("none", KeyCombinationTapOf("left_alt_then_caps_lock"), "and its tap is gone at once")
		AssertEqual(DriverReloadsBefore, _MLA_ReloadCount(), "no pair slot change reloads the driver")
	} finally {
		KeyCombinationTaps := SavedSlots[1], KeyCombinationHolds := SavedSlots[2], _KeyCombinationFirstKeys := SavedSlots[3]
		KeyCombinationChords := SavedSlots[4], KeyCombinationChordConfig := SavedSlots[5]
		_KeyCombinationChordPolicy := SavedSlots[6], _KeyCombinationChordFirsts := SavedSlots[7]
		ConfigurationFile := IsSet(SavedConfigurationFile) ? SavedConfigurationFile : unset
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("key combinations: the slots are written to config.toml and applied live (key-combinations-2026-10-01)",
	_KCT_SlotsAreWrittenToTheConfiguration)

_KCT_ScopeRemovesUndeclaredSlots() {
	Body() {
		Rows := KeyCombinationScopeRows()
		Seen := Map()
		for _, Row in Rows {
			AssertTrue(Row.Delete ? true : false, "a scope row removes a slot")
			Seen[Row.Section . "." . Row.Key] := true
		}
		AssertEqual(2, Rows.Length)
		Assert(Seen.Has("shortcuts.key_combination_taps.space_then_enter"), "a pair the manifest does not declare is removed")
		Assert(Seen.Has("shortcuts.key_combination_holds.left_alt_then_caps_lock"), "every hold slot is removed: none is recommended")
		AssertFalse(Seen.Has("shortcuts.key_combination_taps.left_alt_then_caps_lock"),
			"a declared pair is the scope owner's: it sets it from the manifest")
	}
	_KCT_With(Map("left_alt_then_caps_lock", "caps_lock", "space_then_enter", "caps_word"),
		Map("left_alt_then_caps_lock", "ctrl"), Body)
}
Test("key combinations: restoring or clearing Shortcuts removes the undeclared slots (key-combinations-2026-10-01)",
	_KCT_ScopeRemovesUndeclaredSlots)





; ===========================
; ===========================
; ======= 7/ The menu =======
; ===========================
; ===========================

_KCT_MenuListsEveryOrderedPair() {
	Body() {
		Left := KeyCombinationRows("left")
		Right := KeyCombinationRows("right")
		; The keys the catalogue keeps out of the pairs (Copilot, Menu) have no
		; group and are no second key (copilot-key-row).
		LeftDefs := KeyCombinationKeyDefs("left")
		RightDefs := KeyCombinationKeyDefs("right")
		All := KeyCombinationKeyDefs()
		AssertEqual(TapHoldKeyDefs().Length - 2, All.Length, "the Copilot and Menu keys make no pair")
		for _, KeyDef in All
			Assert(KeyDef["id"] != "copilot" && KeyDef["id"] != "context_menu", "no pair of '" . KeyDef["id"] . "'")
		AssertEqual(All.Length, LeftDefs.Length + RightDefs.Length, "every key belongs to a hand")
		AssertEqual(LeftDefs.Length, Left.Length, "one group per left-hand first key")
		AssertEqual(RightDefs.Length, Right.Length, "one group per right-hand first key")
		AssertThrows(() => KeyCombinationRows("both"), "a list is one hand's")
		Groups := Map()
		Pairs := 0
		for _, Side in [[Left, LeftDefs], [Right, RightDefs]] {
			for Index, Group in Side[1] {
				Assert(!Group.Has("separator"), "the provider builds no separator: the manifest declares it")
				AssertEqual(t(Side[2][Index]["i18n"]), Group["label"], "a group is named by its first key, in catalogue order")
				Groups[Side[2][Index]["id"]] := Group
				AssertEqual(All.Length - 1, Group["items"].Length, "a first key pairs with every other key")
				Pairs += Group["items"].Length
				for _, Pair in Group["items"] {
					Assert(!Pair.Has("separator"), "nor between the pairs of a group")
					Assert(InStr(Pair["label"], " : ") > 0, "every pair exposes its action without opening the picker")
					Assert(HasMethod(Pair["action"], "Call"), "a pair's row opens its menu")
					Assert(!Pair.Has("items"), "and carries no submenu of its own: 182 of them at every start")
				}
			}
		}
		AssertEqual(All.Length * (All.Length - 1), Pairs, "every ordered pair is listed")
		Assert(Groups.Has("space") and Left[Left.Length]["label"] == t("key_name.space"),
			"Space is a left-hand key, the last of its hand")
		Forward := "", Backward := ""
		for _, Pair in Groups["left_alt"]["items"] {
			if InStr(Pair["label"], t("key_name.left_alt") . " + " . t("key_name.caps_lock")) == 1
				Forward := Pair
		}
		for _, Pair in Groups["caps_lock"]["items"] {
			if InStr(Pair["label"], t("key_name.caps_lock") . " + " . t("key_name.left_alt")) == 1
				Backward := Pair
		}
		Assert(Forward is Map and Backward is Map, "LAlt + CapsLock and CapsLock + LAlt are two rows")
		AssertTrue(Forward["checked"], "a pair with a slot is ticked")
		Assert(InStr(Forward["label"], GestureActionDisplayLabel("caps_word")) > 0, "and names its tap")
		Assert(InStr(Forward["label"], _TH_HoldOptionLabel("ctrl")) > 0, "and its hold")
		AssertFalse(Backward["checked"], "the other order has its own, empty, slots")
		AssertEqual(LabelValue(t("key_name.caps_lock") . " + " . t("key_name.left_alt"),
			t("dialog.action_picker.disabled")), Backward["label"], "an empty pair explicitly names its disabled action")
		AssertTrue(Groups["left_alt"]["checked"], "a first key with a pair is ticked")
		AssertFalse(Groups["caps_lock"]["checked"])
		; The menu a pair opens is the manifest's: its clear row, a separator,
		; then the three slots this provider supplies.
		Slots := KeyCombinationSlotRows("left_alt_then_caps_lock", "LAlt + CapsLock")
		AssertEqual(3, Slots.Length, "a pair has a tap slot, a hold slot and a chord slot")
		Assert(HasMethod(Slots[3].Get("action", 0), "Call"), "the chord slot opens the action picker")
		Assert(HasMethod(Slots[1]["action"], "Call"), "the tap slot opens the action picker")
		Assert(InStr(Slots[1]["label"], GestureActionDisplayLabel("caps_word")) > 0, "and names its action")
		Assert(!Slots[2].Has("items") && HasMethod(Slots[2].Get("action", 0), "Call"),
			"the hold slot opens the shared action picker, not a submenu")
		Assert(InStr(Slots[2]["label"], _TH_HoldOptionLabel("ctrl")) > 0, "and names its hold")
		Shown := []
		KeyCombinationShowPairMenu("left_alt_then_caps_lock", "LAlt + CapsLock", (Built) => Shown.Push(Built))
		AssertEqual(1, Shown.Length, "the pair's menu is built from the manifest and handed over to be shown")
		AssertTrue(_KeyCombinationPairMenu == Shown[1],
			"the shown pair menu stays referenced after the call returns, so its click still finds its item")
		try AssertEqual(5, DllCall("GetMenuItemCount", "ptr", Shown[1].Handle, "int"),
			"the clear row, the separator, and the tap, hold and chord slots")
		finally Shown[1].Delete()
		Opened := []
		Capture(Title, Current, OnConfirm, ShowNative, BindingId, Slot) {
			Opened.Push({ Title: Title, Current: Current, OnConfirm: OnConfirm, Slot: Slot })
			return true
		}
		KeyCombinationShowHoldPicker("left_alt_then_caps_lock", "LAlt + CapsLock", Capture)
		AssertEqual(t("menu.shortcuts.key_combinations_hold_hold_title_prefix") . "LAlt + CapsLock", Opened[1].Title,
			"the hold picker is titled by its slot and the pair")
		AssertEqual("ctrl", Opened[1].Current, "the current hold is marked")
		AssertEqual(TapHoldHoldOptions().Length - 1, Opened[1].Slot["items"].Length,
			"the hold picker offers the shared hold options, its none row aside")
		KeyCombinationShowHoldPicker("caps_lock_then_left_alt", "CapsLock + LAlt", Capture)
		AssertEqual("none", Opened[2].Current, "an empty hold slot marks « none »")
		AssertFalse(Opened[2].OnConfirm.Call("caps_word"), "a tap action is not a hold: the picker stays open")
	}
	_KCT_With(Map("left_alt_then_caps_lock", "caps_word"), Map("left_alt_then_caps_lock", "ctrl"), Body)
	; The two hands and the separator between them are the manifest's, shared
	; with macOS (the maintainer's request of 2026-10-02).
	Def := _MR_GetMenuDef("key_combinations_group")
	LeftAt := 0
	for Position, Row in Def {
		Assert(_MR_Get(Row, "type") != "feature", "no fixed family row remains: the pairs are a list")
		if (_MR_Get(Row, "type") == "list" && _MR_Get(Row, "id") == "key_combination_rows_left")
			LeftAt := Position
	}
	Assert(LeftAt > 0 && LeftAt + 2 <= Def.Length, "the manifest lists the left-hand pairs, then two more rows")
	AssertEqual("---", _MR_Get(Def[LeftAt + 1], "type"), "a separator follows the left hand")
	AssertEqual("key_combination_rows_right", _MR_Get(Def[LeftAt + 2], "id"), "then the right hand")
	for Offset in [0, 1, 2]
		Assert(_MR_IsForAhk(Def[LeftAt + Offset]), "the three rows are drawn on Windows")
	PairMenu := _MR_GetMenuDef("key_combination_pair_menu")
	AssertEqual(3, PairMenu.Length, "a pair's menu is declared: its clear row, a separator, its slots")
	AssertEqual("key_combination_clear", _MR_Get(PairMenu[1], "id"))
	AssertEqual("---", _MR_Get(PairMenu[2], "type"))
	AssertEqual("key_combination_slots", _MR_Get(PairMenu[3], "id"))
}
Test("key combinations: the menu lists every ordered pair by hand, with its two slots (key-combinations-2026-10-01)",
	_KCT_MenuListsEveryOrderedPair)





; ==============================
; ==============================
; ======= 8/ The hotkeys =======
; ==============================
; ==============================

; Every catalogue key has its pair hotkeys, named by the key's own scan code,
; under the one criterion that reads the key from the hotkey's name, and they
; are created before every other hotkey of a tap-hold key: the earliest-created
; eligible variant of a hotkey fires.
_KCT_EveryKeyHasItsPairHotkeys() {
	Path := A_ScriptDir . "\..\keyboard\engine\keys\combination_keys.ahk"
	Src := _StripFullLineComments(_DriverHotkeysAsDeclared(FileRead(Path, "UTF-8")))
	Start := InStr(Src, "#HotIf IsSet(Features) && KeyCombinationOwnsHotkey()`n")
	Assert(Start > 0, "the pair hotkeys stand under the criterion that reads the key from the hotkey's name")
	Finish := InStr(Src, "`n#HotIf", , Start + 1)
	Assert(Finish > Start, "the criterion must be closed")
	Block := SubStr(Src, Start, Finish - Start)
	Assert(InStr(Block, "KeyCombinationFireHotkey()") > 0, "they run the pair of the key their name spells")
	StrReplace(Block, "::", , , &Labels)
	Typing := Map("escape", true, "tab", true, "space", true, "enter", true, "backspace", true, "delete", true)
	Chords := ["", "^", "!", "^!", "+", "^+", "!+", "^!+", "#", "^#", "!#", "^!#", "+#", "^+#", "!+#", "^!+#"]
	Expected := 0
	Body() {
		for _, KeyId in KeyCombinationKeyIds() {
			Sc := Format("SC{:03X}", _TapHoldScanCodeOf(KeyId))
			Assert(InStr(Block, "`n*" . Sc . "::") > 0, KeyId . " is declared under any modifier, by its scan code " . Sc)
			Assert(InStr(Block, "`n" . Sc . "::") > 0, KeyId . " is declared bare: an exact hotkey beats the wildcard")
			AssertEqual(KeyId, KeyCombinationKeyOfHotkey("*" . Sc), "the criterion reads " . KeyId . " from *" . Sc)
			AssertEqual(KeyId, KeyCombinationKeyOfHotkey("^!+#" . StrLower(Sc)), "whatever the chord and the case")
			Expected += 2
			if !Typing.Has(KeyId)
				continue
			for _, Chord in Chords
				Assert(InStr(Block, "`n" . Chord . Sc . "::") > 0,
					KeyId . " is declared under '" . Chord . "': the first key of a pair often holds a modifier")
			Expected += Chords.Length - 1
		}
		AssertEqual("", KeyCombinationKeyOfHotkey("*SC010"), "a key outside the catalogue is no pair's key")
		AssertEqual("", KeyCombinationKeyOfHotkey("Tab"), "a hotkey named by a key name spells no scan code")
		AssertFalse(KeyCombinationOwnsHotkey("*SC010"))
		AssertFalse(KeyCombinationOwnsHotkey("*SC03A"), "CapsLock alone: no first key is physically down in a test")
		AssertEqual("", KeyCombinationFireHotkey("*SC03A"), "and nothing runs for a press no pair took")
	}
	; The scan codes are read with the slots, as at boot.
	_KCT_With(Map(), Map(), () => (KeyCombinationsReadConfig(Map(
		"shortcuts.key_combination_taps", Map("left_alt_then_caps_lock", "caps_word"))), Body()))
	AssertEqual(Expected, Labels, "no pair hotkey beyond the catalogue's keys")
	Remap := FileRead(A_ScriptDir . "\..\keyboard\adapters\remap.ahk", "UTF-8")
	Mine := RegExMatch(Remap, "m)^#Include \S*/combination_keys\.ahk$")
	Assert(Mine > 0, "keyboard/adapters/remap.ahk must include the pair hotkeys")
	Later := 0, HomeRow := false
	Loop Parse, Remap, "`n", "`r" {
		if !RegExMatch(A_LoopField, "^#Include (?:\S*/)?(\w+)\.ahk$", &Found)
			continue
		Other := Found[1]
		; The tap-hold loader, roll and tap-dance logic come first: the pair hotkeys read them.
		if (Other == "constants" || Other == "combination_keys"
			|| RegExMatch(A_LoopField, "/tap_hold/engine/(loader|roll|tap_dance|home_row|home_row_settings|home_row_input)\.ahk$"))
			continue
		; A key struck while a home row letter waits waits behind it, a pair's key too.
		if (Other == "home_row_keys") {
			Assert(InStr(Remap, A_LoopField) < Mine, "the home row's hotkeys come before the pair hotkeys")
			HomeRow := true
			continue
		}
		Assert(InStr(Remap, A_LoopField) > Mine, Other . ".ahk declares hotkeys and must come after the pair hotkeys")
		Later += 1
	}
	Assert(HomeRow, "keyboard/adapters/remap.ahk must include the home row's hotkeys")
	Assert(Later >= 16, "every key file, the rolled keys and the layer follow the pair hotkeys")
}
Test("key combinations: every key has its pair hotkeys, created first (key-combinations-2026-10-01)",
	_KCT_EveryKeyHasItsPairHotkeys)

_KCT_PairClearAvailability(Assigned) {
	PairId := "left_alt_then_caps_lock"
	Taps := Assigned ? Map(PairId, "caps_word") : Map()
	_KCT_With(Taps, Map(), Inspect)
	Inspect() {
		Shown := []
		KeyCombinationShowPairMenu(PairId, "LAlt + CapsLock", (Built) => Shown.Push(Built))
		AssertEqual(1, Shown.Length)
		try {
			Flags := DllCall("GetMenuState", "ptr", Shown[1].Handle, "uint", 0, "uint", 0x400, "uint")
			Assert(Flags != 0xFFFFFFFF, "the declared clear command must exist")
			AssertEqual(!Assigned, (Flags & 3) != 0, "an empty pair has nothing to clear on either driver")
		} finally Shown[1].Delete()
	}
}
/** Registers vectors without publishing a global loop variable. */
_KCT_RegisterPairClearAvailability() {
	local Assigned
	for Assigned in [false, true]
		Test("key combinations: shared clear availability assigned=" . Assigned . " (key-combination-pair-menu)",
			_KCT_PairClearAvailability.Bind(Assigned))
}
_KCT_RegisterPairClearAvailability()

; The actual shared menu commands change only their native combination owner.
; Fresh disk slots deliberately differ from the runtime maps in the fixture.
_KCT_GroupScope(Mode) {
	global _MenuDispatchCallbacks
	Source := '[shortcuts.key_combination_taps]`nleft_alt_then_caps_lock = "open_url"`nspace_then_enter = "caps_word"`nfuture_pair = "keep"`n'
		. '[shortcuts.key_combination_holds]`nspace_then_enter = "ctrl"`nfuture_pair = "keep"`n'
		. '[shortcuts.keyboard]`nmeta_b = "copy"`n[category_enabled]`nkey_combinations = false`nshortcuts = false`n'
		. '[action_parameters]`ncombination__left_alt_then_caps_lock__open_url = "https://pair.test"`n'
		. 'combination__future_pair__open_url = "keep"`nkeyboard__meta_b__open_url = "keep"`n'
	global GestureActionParameters, ConfigurationFile
	Fixture := _ScopeOwnerFixture(Source)
	Source := Fixture.source
	Assert(FSWriteDurable(Fixture.path, Source))
	Fixture.options["rebuild"] := () => 1
	SavedLive := _KCT_SaveLiveState()
	SavedConfig := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	ConfigurationFile := Fixture.path
	GestureActionParameters := Map("combination__left_alt_then_caps_lock__open_url", "https://pair.test")
	ReloadsBefore := _MLA_ReloadCount()
	Rendered := Menu()
	try {
		Commands := _SC_KeyCombinationCommands(Fixture.options)
		Id := Mode == "recommended" ? "scope_restore" : "scope_clear"
		AssertEqual(1, MenuRenderer_AppendCommand(Rendered, "key_combinations_group", Id, Commands),
			"the shared combination submenu declares its own bulk command")
		ItemId := DllCall("GetMenuItemID", "ptr", Rendered.Handle, "int", 0, "uint")
		Receipt := (_MenuDispatchCallbacks[ItemId])()
		AssertEqual("committed", Receipt["status"], "the scope commits at once")
		AssertEqual(ReloadsBefore, _MLA_ReloadCount(), "the scope applies live, without a reload")
		AssertEqual(Source, FSReadUtf8Exact(Receipt["backup"]), "backup contains the exact previous bytes")
		for PairId, Action in Map("alt_gr_then_left_alt", "ctrl_backspace", "alt_gr_then_caps_lock", "ctrl_delete",
				"left_alt_then_caps_lock", "caps_word")
			AssertEqual(Mode == "recommended" ? Action : "none", KeyCombinationTapOf(PairId), PairId . " is live at once")
		AssertEqual("none", KeyCombinationHoldOf("space_then_enter"), "the custom hold is gone at once")
		AssertFalse(GestureActionParameters.Has("combination__left_alt_then_caps_lock__open_url"),
			"the pair's parameter leaves the live parameters")
		Parsed := TOML_ParseFreshFile(Fixture.path)
		Taps := Parsed.Get("shortcuts.key_combination_taps", Map())
		Holds := Parsed.Get("shortcuts.key_combination_holds", Map())
		Expected := Map("alt_gr_then_left_alt", "ctrl_backspace", "alt_gr_then_caps_lock", "ctrl_delete",
			"left_alt_then_caps_lock", "caps_word")
		for PairId, Action in Expected {
			AssertEqual(Mode == "recommended" ? Action : "none", Taps.Get(PairId, "none"), PairId)
		}
		Assert(!Taps.Has("space_then_enter"), "a valid pair absent from runtime is still owned")
		Assert(!Holds.Has("space_then_enter"), "the clear and preset remove custom holds")
		AssertEqual("keep", Taps["future_pair"], "an unknown slot remains outside this owner")
		AssertEqual("keep", Holds["future_pair"])
		Assert(!Parsed["action_parameters"].Has("combination__left_alt_then_caps_lock__open_url"))
		AssertEqual("keep", Parsed["action_parameters"]["combination__future_pair__open_url"])
		AssertEqual("keep", Parsed["action_parameters"]["keyboard__meta_b__open_url"])
		AssertEqual("copy", Parsed["shortcuts.keyboard"]["meta_b"])
		AssertEqual(false, Parsed["category_enabled"]["shortcuts"])
		AssertEqual(Mode == "recommended", Parsed["category_enabled"].Get("key_combinations",
			ManifestDefaultFor("category_enabled.key_combinations")), "clear preserves the disabled switch")
		AssertEqual(Mode == "recommended", KeyCombinationsAreOn(), "the group switch is live as written")
		; A refused commit (the lease held elsewhere) writes, backs up and publishes nothing.
		Fixture.options["stamp"] := "scope-test-refused"
		Before := FSReadUtf8Exact(Fixture.path), Tables := KeyCombinationTaps
		Owner := _ConfigWriteLeaseTryAcquire(Fixture.path, "key-combination-scope-refusal")
		try Refused := KeyCombinationsApplyScope(Mode == "clear" ? "recommended" : "clear", Fixture.options)
		finally _ConfigWriteLeaseRelease(Owner)
		AssertEqual("refused", Refused["status"])
		AssertEqual(Before, FSReadUtf8Exact(Fixture.path), "a refused scope leaves the file exact")
		AssertFalse(FileExist(Refused["backup"]), "a refused scope makes no backup")
		AssertTrue(KeyCombinationTaps == Tables, "a refused scope publishes nothing")
	} finally {
		Rendered.Delete()
		_KCT_RestoreLiveState(SavedLive)
		ConfigurationFile := IsSet(SavedConfig) ? SavedConfig : unset
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("key combinations: restore the three shared recommendations live and refuse cleanly", _KCT_GroupScope.Bind("recommended"))
Test("key combinations: clear only owned pairs and preserve the group switch", _KCT_GroupScope.Bind("clear"))

; A standard-family AltGr suffix must reach the same admitted pair
; owner before the later native AltGr custom combinations. These cases use
; the real criterion/dispatch and synthetic release ledger. OS delivery and
; the raw fake-LCtrl-as-second boundary require separate native hook cases.
_KCT_AltGrSuffixMode(Hold, Passthrough, Family := "standard", GateOn := true) {
	SavedFamily := _TestSetAltGrFamily(Family == "kana", Family == "standard")
	Pair := "left_alt_then_alt_gr"
	try _KCT_With(Map(Pair, "caps_word"), Hold == "none" ? Map() : Map(Pair, Hold), Inspect, GateOn)
	finally _TestRestoreAltGrFamily(SavedFamily)
	Inspect() {
		Expected := Family == "standard" && GateOn
		AssertEqual(Expected, KeyCombinationOwnsAltGrSuffix(Passthrough, _KCT_Keys(["left_alt"])),
			Family . ": " . Hold . " reaches exactly its selected custom variant")
		if Expected {
			AssertEqual("left_alt", _KeyCombinationTaken["alt_gr"])
			AssertFalse(KeyCombinationOwnsAltGrSuffix(!Passthrough, _KCT_Keys(["left_alt"])),
				"the opposite pass-through variant must stand down")
		}
	}
}

_KCT_AltGrSuffixAdmission() {
	for _, Hold in ["none", "shift", "ctrl+shift", "nav"]
		_KCT_AltGrSuffixMode(Hold, false)
	for _, Hold in ["alt_gr", "shift+alt_gr", "ctrl+alt_gr", "alt_gr+win"]
		_KCT_AltGrSuffixMode(Hold, true)
	_KCT_AltGrSuffixMode("none", false, "qwerty")
	_KCT_AltGrSuffixMode("none", false, "kana")
	_KCT_AltGrSuffixMode("none", false, "standard", false)
}
Test("key combinations: standard AltGr suffix chooses its actual pair hold owner (todo91-altgr-suffix)",
	_KCT_AltGrSuffixAdmission)

_KCT_AltGrSuffixRejectsFakeFirst() {
	SavedFamily := _TestSetAltGrFamily(false, true)
	try _KCT_With(Map("left_ctrl_then_alt_gr", "caps_word"), Map(), Inspect)
	finally _TestRestoreAltGrFamily(SavedFamily)
	Inspect() {
		AssertFalse(KeyCombinationOwnsAltGrSuffix(false, _KCT_Keys(["left_ctrl"])),
			"the fake LCtrl prefix cannot become the pair's first key")
		AssertFalse(KeyCombinationOwnsAltGrSuffix(true, _KCT_Keys(["left_ctrl"])))
		AssertFalse(_KeyCombinationTaken.Has("alt_gr"))
		AssertEqual("", KeyCombinationFireAltGrSuffix(false, _KCT_Ports([])),
			"an unclaimed AltGr suffix cannot retract or dispatch another press")
	}
}
Test("key combinations: native AltGr prefix does not supply an admitted first key (todo91-altgr-suffix)",
	_KCT_AltGrSuffixRejectsFakeFirst)

_KCT_AltGrSuffixReleaseDebt(Passthrough) {
	global _AHK_SendBatch, _TapHoldKeyIsDown, _TH_SyntheticHeldKeys
	global _TH_SyntheticReleasePendingKeys, _TH_SyntheticUserHeldKeys
	global _TH_OwnedModifiers, _TH_RetractedOwners, _TH_AltGrLCtrlOwners, _TH_AltGrPresses
	Saved := { Send: _AHK_SendBatch, Probe: _TapHoldKeyIsDown,
		Held: _TH_SyntheticHeldKeys, Pending: _TH_SyntheticReleasePendingKeys,
		User: _TH_SyntheticUserHeldKeys, Owned: _TH_OwnedModifiers,
		Retracted: _TH_RetractedOwners, Ctrl: _TH_AltGrLCtrlOwners, Presses: _TH_AltGrPresses,
		Family: _TestSetAltGrFamily(false, true) }
	Wire := []
	_AHK_SendBatch := (Keys) => Wire.Push(Keys)
	_TapHoldKeyIsDown := (Name, Mode) => Name == "SC01D" && Mode == "P"
	_TH_SyntheticHeldKeys := Map()
	_TH_SyntheticReleasePendingKeys := Map()
	_TH_SyntheticUserHeldKeys := Map()
	_TH_OwnedModifiers := Map()
	_TH_RetractedOwners := Map()
	_TH_AltGrLCtrlOwners := Map()
	_TH_AltGrPresses := Map()
	try _KCT_With(Map("left_alt_then_alt_gr", "caps_word"),
		Passthrough ? Map("left_alt_then_alt_gr", "alt_gr") : Map(), Run)
	finally {
		_AHK_SendBatch := Saved.Send
		_TapHoldKeyIsDown := Saved.Probe
		_TH_SyntheticHeldKeys := Saved.Held
		_TH_SyntheticReleasePendingKeys := Saved.Pending
		_TH_SyntheticUserHeldKeys := Saved.User
		_TH_OwnedModifiers := Saved.Owned
		_TH_RetractedOwners := Saved.Retracted
		_TH_AltGrLCtrlOwners := Saved.Ctrl
		_TH_AltGrPresses := Saved.Presses
		_TestRestoreAltGrFamily(Saved.Family)
	}
	Run() {
		Effects := []
		Wait(*) {
			AssertTrue(KeyCombinationOwnsAltGrSuffix(Passthrough, _KCT_Keys(["left_alt"])))
			KeyCombinationFireAltGrSuffix(Passthrough, _KCT_Ports(Effects))
			AssertFalse(_TH_SyntheticHeldKeys.Has("LShift"),
				"the fake LCtrl's remapped Shift must be released before the pair effect")
			AssertEqual(Passthrough, _TH_AltGrLCtrlOwners.Has("left_ctrl"),
				"only the native AltGr pair keeps an explicit Ctrl release debt")
			return true
		}
		Owner := TapHoldOwnImmediateModifier("left_ctrl", "SC01D", "LShift", 0.2,
			Wait, (*) => false, (*) => 1000, , , (*) => "")
		AssertFalse(Owner["tap"], "the fake LCtrl cannot dispatch its own configured tap")
		AssertTrue(Owner["released"], "the original LCtrl owner closes the retained release debt")
		Expected := ["{LShift Down}", "{LShift Up}"]
		if Passthrough {
			Expected.Push("{LCtrl Down}")
			Expected.Push("{LCtrl Up}")
		}
		AssertEqual(Expected.Length, Wire.Length, "one release per actual synthetic modifier")
		for Idx, Value in Expected
			AssertEqual(Value, Wire[Idx], "independent wire edge " . Idx)
		AssertEqual("take:left_alt", Effects[1])
		AssertEqual(Passthrough ? "modifier:alt_gr:RAlt" : "tap:left_alt>alt_gr:caps_word", Effects[2])
		AssertEqual(0, _TH_SyntheticHeldKeys.Count + _TH_SyntheticReleasePendingKeys.Count)
		AssertEqual(0, _TH_RetractedOwners.Count + _TH_AltGrLCtrlOwners.Count + _TH_OwnedModifiers.Count)
	}
}
Test("key combinations: suppressed AltGr pair returns the fake Ctrl owner before action (todo91-altgr-suffix)",
	() => _KCT_AltGrSuffixReleaseDebt(false))
Test("key combinations: native AltGr pair retains and closes its Ctrl release debt (todo91-altgr-suffix)",
	() => _KCT_AltGrSuffixReleaseDebt(true))

_KCT_AltGrSuffixStaticVariants() {
	Src := _DriverSourceNoComments()
	for _, Pass in ["false", "true"] {
		Label := Pass == "true" ? "~SC01D & ~SC138" : "~SC01D & SC138"
		Expected := "#HotIf not LayerEnabled and KeyCombinationOwnsAltGrSuffix(" . Pass . ")`n"
			. Label . ":: KeyCombinationFireAltGrSuffix(" . Pass . ")`n"
		Assert(InStr(Src, Expected) > 0, "the actual static custom variant wires " . Pass . " admission to the same owner")
	}
	global _KeyCombinationKeysByScanName
	SavedScanIndex := _KeyCombinationKeysByScanName
	_KeyCombinationKeysByScanName := Map("SC138", "alt_gr", "SC01D", "left_ctrl")
	try AssertEqual("alt_gr", KeyCombinationKeyOfHotkey("~SC01D & ~SC138"),
		"a custom suffix spells the second key rather than the fake prefix")
	finally _KeyCombinationKeysByScanName := SavedScanIndex
	Body := _DriverFuncBody("_KeyCombinationAltGrSuffixPorts")
	Assert(Body != "", "the native suffix modifier owner must exist")
	Assert(InStr(Body, "KS_AltGrKeyName()") > 0,
		"native pair modifier ownership must exempt the already passed physical AltGr member")
}
Test("key combinations: custom AltGr variants are registered before the standalone owner (todo91-altgr-suffix)",
	_KCT_AltGrSuffixStaticVariants)


_KCT_AltGrChildDone(Capture, Code, Stdout, Stderr) {
	Capture["count"] += 1
	Capture["exit"] := Code
	Capture["stdout"] := Stdout
	Capture["stderr"] := Stderr
}

; Keep failed child diagnostics inside the runner's uploaded receipt directory.
_KCT_AltGrEvidenceParent() {
	Requested := EnvGet("ERGOPTI_AHK_RESULTS_FILE")
	if Requested == ""
		return A_Temp
	SplitPath(Requested, , &Parent)
	if Parent == "" || !DirExist(Parent)
		throw ValueError("Native hook evidence requires an existing receipt directory.")
	return Parent
}

_KCT_AltGrWriteDiagnostics(Root, Mode, Capture, ChildPid, Cleaned) {
	FileAppend("exit=" . Capture["exit"] . " completions=" . Capture["count"]
		. " pid=" . ChildPid . " closed=" . Cleaned . "`n"
		. Capture["stdout"] . "`n" . Capture["stderr"] . "`n" . Capture["cleanup"],
		Root . "\" . Mode . "-diagnostics.txt", "UTF-8-RAW")
}

_KCT_AltGrNativePriority() {
	Root := _KCT_AltGrEvidenceParent() . "\ergopti-kct-hook-" . DllCall("GetCurrentProcessId", "uint")
		. "-" . A_TickCount . "-" . Random(100000, 999999)
	AssertTrue(DllCall("CreateDirectoryW", "str", Root, "ptr", 0, "int"),
		"the parent must exclusively own native hook evidence")
	Probe := A_ScriptDir . "\fixtures\core\key_combination_altgr_suffix_probe.ahk"
	Nonce := "suffix-" . Random(100000, 999999) . "-" . A_TickCount
	CleanupDebt := false
	Passed := false
	try {
		for _, Mode in ["candidate", "bypass"] {
			Receipt := Root . "\" . Mode . ".txt"
			Capture := Map("count", 0, "exit", -1, "stdout", "", "stderr", "", "cleanup", "")
			Handle := ShellRunner_SpawnTreeOwned(A_AhkPath, ["/ErrorStdOut", Probe, Receipt, Nonce, Mode],
				_KCT_AltGrChildDone.Bind(Capture))
			Cleaned := false
			ChildPid := 0
			try {
				AssertTrue(Handle.start(), "an owned interpreted hook child must start")
				ChildPid := Handle.processId()
				Assert(ChildPid > 0, "the actual adopted native child identity must be captured before finalization")
				Started := A_TickCount
				while Capture["count"] == 0 && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS {
					_SR_TreePoll()
					Sleep(10)
				}
			} finally {
				try Cleaned := Handle.terminate()
				catch Error as Err
					Capture["cleanup"] := Err.Message
				if !Cleaned
					CleanupDebt := true
				_KCT_AltGrWriteDiagnostics(Root, Mode, Capture, ChildPid, Cleaned)
			}
			AssertTrue(Cleaned, "native child cleanup debt retains evidence at " . Root)
			AssertEqual(1, Capture["count"], "one exact native child completion; evidence=" . Root)
			AssertEqual(0, Capture["exit"], Capture["stdout"] . "`n" . Capture["stderr"] . "`nevidence=" . Root)
			Lines := StrSplit(Trim(FileRead(Receipt, "UTF-8-RAW"), "`n"), "`n")
			AssertEqual(4, Lines.Length, "one fresh native identity and three controlled injected-hook observations")
			Identity := StrSplit(Lines[1], "|")
			AssertEqual(6, Identity.Length)
			AssertEqual(Nonce, Identity[1], "the child receipt must belong to this invocation")
			AssertEqual(ChildPid, Integer(Identity[2]), "the receipt must match the actual owned native process identity")
			Assert(Integer(Identity[3]) > 0 && Integer(Identity[4]) > 0, "the child records its admitted HWND/thread")
			AssertEqual("04090409", Identity[5], "this is controlled existing-US-layout registration priority")
			AssertEqual("injected-registration", Identity[6], "injected events cannot claim physical AltGr evidence")
			Expected := Mode == "candidate"
				? ["suppress|1|0|0|0|0", "native|0|1|0|0|0", "fallback|0|0|0|1|0"]
				: ["suppress|0|0|0|1|0", "native|0|0|0|1|0", "fallback|0|0|0|1|0"]
			for Idx, Value in Expected
				AssertEqual(Value, Lines[Idx + 1], Mode . ": independent native variant observation " . Idx)
		}
		Passed := true
	} finally {
		if Passed && !CleanupDebt
			DirDelete(Root, true)
	}
}
Test("key combinations: interpreted native hook selects the earlier custom AltGr owner with bypass control (todo91-altgr-suffix)",
	_KCT_AltGrNativePriority, true)


; The custom suffix is a new press owner, so another key's active layer must
; win before pair admission or fake-Ctrl handback. These are real criteria and
; configured pair maps under explicit layer state, with no OS injection.
_KCT_AltGrSuffixStandsDownOnLayer() {
	global LayerEnabled
	SavedLayer := LayerEnabled
	SavedFamily := _TestSetAltGrFamily(false, true)
	try {
		for _, Hold in ["none", "nav", "ctrl+shift", "alt_gr", "ctrl+alt_gr"]
			_KCT_With(Map("left_alt_then_alt_gr", "caps_word"),
				Hold == "none" ? Map() : Map("left_alt_then_alt_gr", Hold), Inspect.Bind(Hold))
	} finally {
		LayerEnabled := SavedLayer
		_TestRestoreAltGrFamily(SavedFamily)
	}
	Inspect(Hold) {
		global LayerEnabled, _KeyCombinationTaken
		Calls := []
		Effects := []
		LayerEnabled := true
		for _, Pass in [false, true] {
			AssertFalse(KeyCombinationOwnsAltGrSuffix(Pass, _KCT_Keys(["left_alt"], Calls)),
				Hold . ": another key's layer excludes both actual custom suffix owners")
			AssertFalse(_KeyCombinationTaken.Has("alt_gr"), "layer refusal cannot publish a pair claim")
			AssertEqual("", KeyCombinationFireAltGrSuffix(Pass, _KCT_Ports(Effects)),
				"an unclaimed layer suffix cannot retract Ctrl or dispatch an effect")
		}
		AssertEqual(0, Calls.Length, "the layer fence precedes physical-key pair admission")
		AssertEqual(0, Effects.Length, "another holder's layer receives no pair effect")
		LayerEnabled := false
		AssertTrue(KeyCombinationOwnsAltGrSuffix(InStr(Hold, "alt_gr") > 0, _KCT_Keys(["left_alt"], Calls)),
			"the same configured pair resumes its unchanged native/suppressing variant after the layer closes")
		AssertTrue(Calls.Length > 0, "the positive control reaches actual pair admission")
	}
}
Test("key combinations: another layer holder wins before AltGr suffix pair admission (altgr-suffix-layer-boot)",
	_KCT_AltGrSuffixStandsDownOnLayer)

; Deliberately unset actual module globals after installing a valid pair. Each
; independent case restores every owner in finally; no pre-pump seed list or
; source scanner exemption substitutes for executing the callable predicate.
_KCT_AltGrSuffixUnsetState(Missing) {
	global KEY_COMBINATION_PAIR_SEPARATOR, KEY_COMBINATION_NONE, _TH_HoldOptions, LayerEnabled
	Saved := { Separator: KEY_COMBINATION_PAIR_SEPARATOR, None: KEY_COMBINATION_NONE,
		Options: _TH_HoldOptions, Layer: LayerEnabled, Family: _TestSetAltGrFamily(false, true) }
	try _KCT_With(Map("left_alt_then_alt_gr", "caps_word"), Map(), Inspect)
	finally {
		KEY_COMBINATION_PAIR_SEPARATOR := Saved.Separator
		KEY_COMBINATION_NONE := Saved.None
		_TH_HoldOptions := Saved.Options
		LayerEnabled := Saved.Layer
		_TestRestoreAltGrFamily(Saved.Family)
	}
	Inspect() {
		global KEY_COMBINATION_PAIR_SEPARATOR, KEY_COMBINATION_NONE, _TH_HoldOptions, LayerEnabled
		global KeyCombinationHolds, _KeyCombinationTaken
		LayerEnabled := false
		switch Missing {
		case "separator":
			KEY_COMBINATION_PAIR_SEPARATOR := unset
			AssertEqual("", KeyCombinationPairId("left_alt", "alt_gr"), "unassigned pair grammar refuses")
		case "none":
			KEY_COMBINATION_NONE := unset
			AssertEqual("", KeyCombinationHoldOf("left_alt_then_alt_gr"), "an unassigned canonical empty value is never guessed")
		case "holds":
			KeyCombinationHolds := unset
			AssertEqual("", KeyCombinationHoldOf("left_alt_then_alt_gr"), "an unassigned hold owner refuses")
		case "catalogue":
			_TH_HoldOptions := unset
			AssertEqual(0, TapHoldHoldOptions().Length, "a hold catalogue is unavailable before its shared source is read")
		case "taken":
			_KeyCombinationTaken := unset
		case "layer":
			LayerEnabled := unset
		default:
			throw ValueError("Unknown independent boot control", -1, Missing)
		}
		Calls := []
		for _, Pass in [false, true]
			AssertFalse(KeyCombinationOwnsAltGrSuffix(Pass, _KCT_Keys(["left_alt"], Calls)),
				Missing . ": parse-time suffix admission refuses without initialized owners")
		AssertEqual(0, Calls.Length, "missing boot metadata cannot probe or publish a partial pair")
		if IsSet(_KeyCombinationTaken)
			AssertFalse(_KeyCombinationTaken.Has("alt_gr"), "boot refusal leaves no pair claim")
	}
}
/** Registers vectors without publishing a global loop variable. */
_KCT_RegisterAltGrUnsetCases() {
	local Missing
	for Missing in ["separator", "none", "holds", "catalogue", "taken", "layer"]
		Test("key combinations: unset " . Missing . " refuses parse-time AltGr suffix ownership (altgr-suffix-layer-boot)",
			_KCT_AltGrSuffixUnsetState.Bind(Missing))
}
_KCT_RegisterAltGrUnsetCases()

; Category publication can precede a refused reload. The retained press must
; still swallow repeats without authorizing another effect from its old slot.
_KCT_WithCategoryPublication(Body) {
	global CategoryEnabled
	OriginalCategories := CategoryEnabled
	HadOriginalGate := OriginalCategories.Has("KeyCombinations")
	OriginalGate := OriginalCategories.Get("KeyCombinations", true)
	OriginalDesired := MasterGateState()["features"]
	try Body.Call()
	finally {
		CategoryEnabled := OriginalCategories
		if HadOriginalGate
			CategoryEnabled["KeyCombinations"] := OriginalGate
		else if CategoryEnabled.Has("KeyCombinations")
			CategoryEnabled.Delete("KeyCombinations")
		MasterGateState()["features"] := OriginalDesired
	}
}

_KCT_PublishCombinationGate(Enabled) {
	global CategoryEnabled
	Candidate := CategoryEnabled.Clone()
	Candidate["KeyCombinations"] := Enabled
	_ConfigPublishDesiredState(MasterGateState()["features"], [], Candidate)
	AssertEqual(Enabled, KeyCombinationsAreOn(), "the original publisher changes the real category admission")
}

_KCT_RevokedRetainedRepeat() {
	Body() {
		global _KeyCombinationTaken, _KeyCombinationHandled
		Events := []
		Ports := _KCT_Ports(Events)
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt"])))
		AssertEqual("tap", KeyCombinationFire("caps_lock", Ports))
		Taken := _KeyCombinationTaken
		Handled := _KeyCombinationHandled
		_KCT_PublishCombinationGate(false)
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["caps_lock", "left_alt"])),
			"the acquired repeat stays suppressed instead of falling into the ordinary tap-hold")
		AssertEqual("swallowed", KeyCombinationFire("caps_lock", Ports))
		AssertEqual(2, Events.Length, "category revocation prevents another retained tap")
		AssertTrue(_KeyCombinationTaken == Taken && _KeyCombinationHandled == Handled,
			"revocation must not replace the original press records")
		AssertEqual("left_alt", Taken["caps_lock"])
		AssertTrue(Handled.Has("caps_lock"))
		_KCT_PublishCombinationGate(true)
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["caps_lock"])))
		AssertEqual("repeat", KeyCombinationFire("caps_lock", Ports))
		AssertEqual(3, Events.Length, "unchanged enabled repeats keep their original effect")
	}
	Run() => _KCT_With(Map("left_alt_then_caps_lock", "caps_word"), Map(), Body)
	_KCT_WithCategoryPublication(Run)
}
Test("key combinations: category publication stops retained repeat effects without surrendering the press (pair-category-revocation)",
	_KCT_RevokedRetainedRepeat)

_KCT_RevokedBeforeFire() {
	Body() {
		global _KeyCombinationTaken, _KeyCombinationHandled
		Events := []
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt"])))
		_KCT_PublishCombinationGate(false)
		AssertEqual("swallowed", KeyCombinationFire("caps_lock", _KCT_Ports(Events)))
		AssertEqual(0, Events.Length, "revocation between criterion and handler permits no first-key or action effect")
		AssertEqual("left_alt", _KeyCombinationTaken["caps_lock"])
		AssertFalse(_KeyCombinationHandled.Has("caps_lock"), "a refused handler has performed no first-key effect")
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["caps_lock"])))
		AssertEqual("swallowed", KeyCombinationFire("caps_lock", _KCT_Ports(Events)))
		AssertEqual(0, Events.Length)
	}
	Run() => _KCT_With(Map("left_alt_then_caps_lock", "caps_word"), Map(), Body)
	_KCT_WithCategoryPublication(Run)
}
Test("key combinations: published category revocation before Fire permits no new effect (pair-category-revocation)",
	_KCT_RevokedBeforeFire)

_KCT_RevokedAfterTakeFirst(Hold) {
	Body() {
		global _KeyCombinationTaken, _KeyCombinationHandled
		Events := []
		Ports := _KCT_Ports(Events)
		Take(First, Second) {
			Events.Push("take:" . First)
			_KCT_PublishCombinationGate(false)
		}
		Ports["take_first"] := Take
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt"])))
		AssertEqual("swallowed", KeyCombinationFire("caps_lock", Ports))
		AssertEqual(1, Events.Length, "the original first-key effect is accounted for, with no later action/native acquisition")
		AssertEqual("take:left_alt", Events[1])
		AssertEqual("left_alt", _KeyCombinationTaken["caps_lock"])
		AssertTrue(_KeyCombinationHandled.Has("caps_lock"), "the completed first-key effect stays recorded")
	}
	Run() => _KCT_With(Map("left_alt_then_caps_lock", "caps_word"),
		Hold == "none" ? Map() : Map("left_alt_then_caps_lock", Hold), Body)
	_KCT_WithCategoryPublication(Run)
}
Test("key combinations: first-key callback revocation prevents the following tap (pair-category-revocation)",
	_KCT_RevokedAfterTakeFirst.Bind("none"))
Test("key combinations: first-key callback revocation prevents a new modifier owner (pair-category-revocation)",
	_KCT_RevokedAfterTakeFirst.Bind("ctrl"))
Test("key combinations: first-key callback revocation prevents a new layer owner (pair-category-revocation)",
	_KCT_RevokedAfterTakeFirst.Bind("nav"))

_KCT_RevokedDuringPairLog() {
	global _LOGGER_TEST_SINK, _LOGGER_DEBUG_ENABLED, _LOGGER_MIN_SEVERITY
	global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_LEVEL, _LOGGER_DEDUP_COUNT, _LastErrTime, _LOGGER_REPEAT_ENABLED
	Saved := { Sink: _LOGGER_TEST_SINK, Debug: _LOGGER_DEBUG_ENABLED,
		Severity: _LOGGER_MIN_SEVERITY, Dedup: _LOGGER_DEDUP_KEY, DedupLevel: _LOGGER_DEDUP_LEVEL,
		DedupCount: _LOGGER_DEDUP_COUNT, LastTime: _LastErrTime, Repeat: _LOGGER_REPEAT_ENABLED }
	Body() {
		Events := []
		Calls := []
		Observe(Line) {
			if !InStr(Line, "[KeyCombinations] Pair '")
				return
			Calls.Push(Line)
			_KCT_PublishCombinationGate(false)
		}
		LoggerSetTestSink(Observe)
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt"])))
		AssertEqual("swallowed", KeyCombinationFire("caps_lock", _KCT_Ports(Events)))
		AssertEqual(1, Calls.Length, "the actual pair log reaches the controlled callback once")
		AssertEqual(1, Events.Length, "post-log admission prevents the tap after its first-key effect")
		AssertEqual("take:left_alt", Events[1])
	}
	Run() => _KCT_With(Map("left_alt_then_caps_lock", "caps_word"), Map(), Body)
	try {
		_LOGGER_DEBUG_ENABLED := true
		_LOGGER_MIN_SEVERITY := 10
		_LOGGER_DEDUP_KEY := ""
		_LOGGER_REPEAT_ENABLED := false
		_KCT_WithCategoryPublication(Run)
	} finally {
		_LOGGER_TEST_SINK := Saved.Sink
		_LOGGER_DEBUG_ENABLED := Saved.Debug
		_LOGGER_MIN_SEVERITY := Saved.Severity
		_LOGGER_DEDUP_KEY := Saved.Dedup
		_LOGGER_DEDUP_LEVEL := Saved.DedupLevel
		_LOGGER_DEDUP_COUNT := Saved.DedupCount
		_LastErrTime := Saved.LastTime
		_LOGGER_REPEAT_ENABLED := Saved.Repeat
	}
}
Test("key combinations: actual pair-log callback revocation prevents the following tap (pair-category-revocation)",
	_KCT_RevokedDuringPairLog)

_KCT_CategoryAtOwnerReturn(Hold, Revoke, OwnerTap := true) {
	Body() {
		global _KeyCombinationTaken, _KeyCombinationHandled
		Events := []
		Ports := _KCT_Ports(Events)
		Outcome := Map("tap", OwnerTap, "activated", true, "released", true, "elapsed_ms", 50)
		Modifier(Second, ModKey, Seconds) {
			Events.Push("modifier-return:" . Second)
			if Revoke
				_KCT_PublishCombinationGate(false)
			return Outcome
		}
		Layer(Second, Seconds) {
			Events.Push("layer-return:" . Second)
			if Revoke
				_KCT_PublishCombinationGate(false)
			return Outcome
		}
		Ports["own_modifier"] := Modifier
		Ports["own_layer"] := Layer
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt"])))
		AssertEqual(!OwnerTap ? "hold" : Revoke ? "swallowed" : "tap", KeyCombinationFire("caps_lock", Ports))
		AssertEqual((Revoke || !OwnerTap) ? 2 : 3, Events.Length, "only a still-admitted original owner return may emit its delayed tap")
		AssertEqual("take:left_alt", Events[1])
		AssertEqual((Hold == "nav" ? "layer-return:" : "modifier-return:") . "caps_lock", Events[2])
		AssertTrue(Outcome["tap"] == OwnerTap && Outcome["activated"] && Outcome["released"],
			"the acknowledged owner result is not rewritten into failed retirement")
		AssertEqual(4, Outcome.Count, "no ownership or debt fields are manufactured")
		AssertEqual("left_alt", _KeyCombinationTaken["caps_lock"])
		AssertTrue(_KeyCombinationHandled.Has("caps_lock"))
	}
	Run() => _KCT_With(Map("left_alt_then_caps_lock", "caps_word"),
		Map("left_alt_then_caps_lock", Hold), Body)
	_KCT_WithCategoryPublication(Run)
}
_KCT_RevokedAtOwnerReturn(Hold) {
	_KCT_CategoryAtOwnerReturn(Hold, true)
	_KCT_CategoryAtOwnerReturn(Hold, false)
}
Test("key combinations: modifier retirement rejoins category before its delayed tap (pair-category-revocation)",
	_KCT_RevokedAtOwnerReturn.Bind("ctrl"))
Test("key combinations: layer retirement rejoins category before its delayed tap (pair-category-revocation)",
	_KCT_RevokedAtOwnerReturn.Bind("nav"))

Test("key combinations: category revocation does not reclassify completed hold retirement (pair-category-revocation)",
	_KCT_CategoryAtOwnerReturn.Bind("ctrl", true, false))

; These controls execute the original resolver and duration fallback, not a
; replacement resolver or owner. Only their final owner ports record effects.
_KCT_CategoryAtNativeEnrollment(Hold, Revoke) {
	global TapHold, _LOGGER_TEST_SINK, _LOGGER_DEBUG_ENABLED, _LOGGER_WARN_ENABLED
	global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_LEVEL, _LOGGER_DEDUP_COUNT, _LastErrTime, _LOGGER_REPEAT_ENABLED
	Saved := { TapHold: TapHold, Sink: _LOGGER_TEST_SINK, Debug: _LOGGER_DEBUG_ENABLED,
		Warn: _LOGGER_WARN_ENABLED, Dedup: _LOGGER_DEDUP_KEY, DedupLevel: _LOGGER_DEDUP_LEVEL,
		DedupCount: _LOGGER_DEDUP_COUNT, LastTime: _LastErrTime, Repeat: _LOGGER_REPEAT_ENABLED }
	Body() {
		global _KeyCombinationTaken, _KeyCombinationHandled
		Events := []
		Calls := []
		Outcome := Map("tap", false, "activated", true, "released", true, "elapsed_ms", 50)
		Observe(Line) {
			Expected := Hold == "nav" ? "[TapHoldLoader] Invalid time_activation_seconds "
				: "[TapHoldLoader] Resolved hold_modifier "
			if !InStr(Line, Expected)
				return
			Calls.Push(Line)
			if Revoke
				_KCT_PublishCombinationGate(false)
		}
		Modifier(Second, ModKey, Seconds) {
			Events.Push("modifier:" . Second)
			if Hold == "ctrl" {
				AssertEqual("LCtrl", ModKey, "the original single-modifier resolver supplies its native key")
			} else {
				AssertTrue(ModKey is Array)
				AssertEqual(2, ModKey.Length)
				AssertEqual("LCtrl", ModKey[1])
				AssertEqual("LShift", ModKey[2])
			}
			return Outcome
		}
		Layer(Second, Seconds) {
			Events.Push("layer:" . Second)
			AssertEqual(TAPHOLD_DEFAULT_ACTIVATION_SECONDS, Seconds,
				"the original duration fallback supplies its unchanged threshold")
			return Outcome
		}
		Ports := _KCT_Ports(Events)
		Ports["own_modifier"] := Modifier
		Ports["own_layer"] := Layer
		LoggerSetTestSink(Observe)
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt"])))
		Taken := _KeyCombinationTaken
		Handled := _KeyCombinationHandled
		AssertEqual(Revoke ? "swallowed" : "hold", KeyCombinationFire("caps_lock", Ports))
		AssertEqual(1, Calls.Length, "the genuine resolver/duration callback is actually reached once")
		AssertEqual(!Revoke, KeyCombinationsAreOn(), "the callback's real category publication is retained")
		AssertEqual(Revoke ? 1 : 2, Events.Length,
			"a revoked callback permits the completed first-key effect but no native owner or tap")
		AssertEqual("take:left_alt", Events[1])
		if !Revoke
			AssertEqual((Hold == "nav" ? "layer:" : "modifier:") . "caps_lock", Events[2])
		AssertTrue(_KeyCombinationTaken == Taken && _KeyCombinationHandled == Handled)
		AssertEqual("left_alt", Taken["caps_lock"])
		AssertTrue(Handled.Has("caps_lock"), "the original first-key effect stays accounted for")
		AssertFalse(Outcome["tap"])
		AssertTrue(Outcome["activated"] && Outcome["released"])
		AssertEqual(4, Outcome.Count, "refusal does not manufacture or alter owner debt")
	}
	Run() => _KCT_With(Map("left_alt_then_caps_lock", "caps_word"),
		Map("left_alt_then_caps_lock", Hold), Body)
	try {
		_LOGGER_DEBUG_ENABLED := true
		_LOGGER_WARN_ENABLED := true
		_LOGGER_DEDUP_KEY := ""
		_LOGGER_REPEAT_ENABLED := false
		if Hold == "nav"
			TapHold := Map("keys", Map("caps_lock", Map("time_activation_seconds", 0)))
		_KCT_WithCategoryPublication(Run)
	} finally {
		TapHold := Saved.TapHold
		_LOGGER_TEST_SINK := Saved.Sink
		_LOGGER_DEBUG_ENABLED := Saved.Debug
		_LOGGER_WARN_ENABLED := Saved.Warn
		_LOGGER_DEDUP_KEY := Saved.Dedup
		_LOGGER_DEDUP_LEVEL := Saved.DedupLevel
		_LOGGER_DEDUP_COUNT := Saved.DedupCount
		_LastErrTime := Saved.LastTime
		_LOGGER_REPEAT_ENABLED := Saved.Repeat
	}
}
_KCT_RevokedAtNativeEnrollment(Hold) {
	_KCT_CategoryAtNativeEnrollment(Hold, true)
	_KCT_CategoryAtNativeEnrollment(Hold, false)
}
Test("key combinations: actual single-modifier resolver log rejoins category before owner acquisition (pair-category-revocation)",
	_KCT_RevokedAtNativeEnrollment.Bind("ctrl"))
Test("key combinations: actual multi-modifier resolver log rejoins category before owner acquisition (pair-category-revocation)",
	_KCT_RevokedAtNativeEnrollment.Bind("ctrl+shift"))
Test("key combinations: actual duration fallback log rejoins category before layer acquisition (pair-category-revocation)",
	_KCT_RevokedAtNativeEnrollment.Bind("nav"))

; This file-only control retains failed-child diagnostics without launching a child.
_KCT_AltGrFailedDiagnosticsRemainWithReceipt() {
	Base := A_Temp . "\ergopti-kct-evidence-" . DllCall("GetCurrentProcessId", "uint")
		. "-" . A_TickCount . "-" . Random(100000, 999999)
	AssertTrue(DllCall("CreateDirectoryW", "str", Base, "ptr", 0, "int"))
	Previous := EnvGet("ERGOPTI_AHK_RESULTS_FILE")
	try {
		Receipt := Base . "\cohort.txt"
		EnvSet("ERGOPTI_AHK_RESULTS_FILE", Receipt)
		AssertEqual(Base, _KCT_AltGrEvidenceParent(), "child evidence shares the actual cohort receipt directory")
		Root := _KCT_AltGrEvidenceParent() . "\failed-child"
		AssertTrue(DllCall("CreateDirectoryW", "str", Root, "ptr", 0, "int"))
		Capture := Map("exit", 124, "count", 0, "stdout", "owned child stdout",
			"stderr", "owned child stderr", "cleanup", "retirement refused")
		_KCT_AltGrWriteDiagnostics(Root, "candidate", Capture, 123, false)
		Expected := "exit=124 completions=0 pid=123 closed=0`nowned child stdout`nowned child stderr`nretirement refused"
		AssertEqual(Expected, FileRead(Root . "\candidate-diagnostics.txt", "UTF-8-RAW"),
			"failed child status and every retained diagnostic are actual file bytes")
		AssertTrue(InStr(FileExist(Root), "D"), "a failed observation retains its owned evidence directory")
		AssertFalse(FileExist(Receipt), "diagnostic capture cannot manufacture a completed cohort receipt")
		Source := FileRead(A_LineFile, "UTF-8")
		Body := _DriverExtractFunctionBody(&Source, "_KCT_AltGrNativePriority")
		Assert(Body != "", "the actual child owner must exist")
		AssertContains(Body, "_KCT_AltGrEvidenceParent()", "the real child uses the exercised evidence selector")
		AssertContains(Body, "_KCT_AltGrWriteDiagnostics(Root, Mode, Capture, ChildPid, Cleaned)",
			"the native finally uses the exercised diagnostic writer")
		AssertContains(Body, "if Passed && !CleanupDebt", "failed child evidence cannot enter successful cleanup")
		EnvSet("ERGOPTI_AHK_RESULTS_FILE", "cohort.txt")
		AssertThrows(_KCT_AltGrEvidenceParent, "a configured receipt without a directory refuses")
		EnvSet("ERGOPTI_AHK_RESULTS_FILE", Base . "\absent\cohort.txt")
		AssertThrows(_KCT_AltGrEvidenceParent, "a configured missing directory cannot fall back to ambient temp")
		EnvSet("ERGOPTI_AHK_RESULTS_FILE", "")
		AssertEqual(A_Temp, _KCT_AltGrEvidenceParent(), "ordinary manual execution keeps its temporary-directory fallback")
	} finally {
		try EnvSet("ERGOPTI_AHK_RESULTS_FILE", Previous)
		finally DirDelete(Base, true)
	}
}
Test("key combinations: failed child diagnostics remain with the cohort receipt (altgr-child-evidence)",
	_KCT_AltGrFailedDiagnosticsRemainWithReceipt)


_KCT_AltGrOrdinaryOwnerIsOnlyItsAssertedSuffix() {
	for _, HotkeyName in ["SC01D", "*SC01D", "SC001", "SC11D", "~SC01D & ~SC138"]
		AssertFalse(_KCT_ProbeOrdinaryOwner(HotkeyName, true),
			"focused " . HotkeyName . " cannot claim the unobserved ordinary owner")
	for _, HotkeyName in ["SC138", "*SC138", "sc138"] {
		AssertTrue(_KCT_ProbeOrdinaryOwner(HotkeyName, true), "the actual ordinary suffix remains independently eligible")
		AssertFalse(_KCT_ProbeOrdinaryOwner(HotkeyName, false), "an unfocused suffix cannot own input")
	}
	Source := FileRead(A_ScriptDir . "\fixtures\core\key_combination_altgr_suffix_probe.ahk", "UTF-8")
	Body := _DriverExtractFunctionBody(&Source, "KeyCombinationOwnsHotkey")
	Assert(Body != "", "the actual hook fixture criterion must exist")
	AssertContains(Body, "_KCT_ProbeOrdinaryOwner(A_ThisHotkey, ProbeHasFocus())",
		"the actual fixture uses the exercised suffix predicate and current focus fence")
}
Test("key combinations: the hook probe ordinary owner admits only its asserted suffix (altgr-probe-ordinary-owner)",
	_KCT_AltGrOrdinaryOwnerIsOnlyItsAssertedSuffix)

; The criterion selects a particular assignment, not a license to execute a
; different assignment subsequently published beneath the same physical press.
_KCT_AssignmentChangedBeforeHandler(Change) {
	Body() {
		global KeyCombinationTaps, KeyCombinationHolds, _KeyCombinationTaken, _KeyCombinationHandled
		Events := []
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt"])))
		if Change == "tap"
			KeyCombinationTaps["left_alt_then_caps_lock"] := "caps_lock"
		else if Change == "hold"
			KeyCombinationHolds["left_alt_then_caps_lock"] := "ctrl"
		else if Change == "tap_owner"
			KeyCombinationTaps := KeyCombinationTaps.Clone()
		else
			KeyCombinationHolds := KeyCombinationHolds.Clone()
		AssertEqual("swallowed", KeyCombinationFire("caps_lock", _KCT_Ports(Events)),
			"a changed slot or published replacement owner cannot substitute its assignment")
		AssertEqual(0, Events.Length, "refusal precedes first-key cancellation and native effects")
		AssertEqual("left_alt", _KeyCombinationTaken["caps_lock"], "the original press remains suppressed")
		AssertFalse(_KeyCombinationHandled.Has("caps_lock"), "no effect was performed")
	}
	_KCT_With(Map("left_alt_then_caps_lock", "caps_word"), Map(), Body)
}
Test("key combinations: a changed tap cannot replace the admitted press action (pair-assignment-revocation)",
	_KCT_AssignmentChangedBeforeHandler.Bind("tap"))
Test("key combinations: a changed hold cannot acquire a different native owner (pair-assignment-revocation)",
	_KCT_AssignmentChangedBeforeHandler.Bind("hold"))
Test("key combinations: an equal replacement tap owner does not inherit an admitted press (pair-assignment-revocation)",
	_KCT_AssignmentChangedBeforeHandler.Bind("tap_owner"))
Test("key combinations: an equal replacement hold owner does not inherit an admitted press (pair-assignment-revocation)",
	_KCT_AssignmentChangedBeforeHandler.Bind("hold_owner"))

_KCT_AssignmentRevokedOnRepeat() {
	Body() {
		global KeyCombinationTaps
		Events := []
		Ports := _KCT_Ports(Events)
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt"])))
		AssertEqual("tap", KeyCombinationFire("caps_lock", Ports))
		AssertEqual(2, Events.Length)
		KeyCombinationTaps["left_alt_then_caps_lock"] := "caps_lock"
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["caps_lock"])))
		AssertEqual("swallowed", KeyCombinationFire("caps_lock", Ports))
		KeyCombinationTaps["left_alt_then_caps_lock"] := "caps_word"
		AssertEqual("swallowed", KeyCombinationFire("caps_lock", Ports),
			"restoring a slot does not resurrect an observed revoked physical press")
		AssertEqual(2, Events.Length, "neither the replacement nor the restored repeat ran")
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt"])))
		AssertEqual("tap", KeyCombinationFire("caps_lock", Ports), "a new key-down admits its own current assignment")
		AssertEqual(4, Events.Length)
	}
	_KCT_With(Map("left_alt_then_caps_lock", "caps_word"), Map(), Body)
}
Test("key combinations: slot withdrawal stops repeats until a newly admitted press (pair-assignment-revocation)",
	_KCT_AssignmentRevokedOnRepeat)

_KCT_AssignmentChangesDuringFirstKey() {
	Body() {
		global KeyCombinationTaps, _KeyCombinationHandled
		Events := []
		Ports := _KCT_Ports(Events)
		Take(First, Second) {
			Events.Push("take:" . First)
			KeyCombinationTaps["left_alt_then_caps_lock"] := "caps_lock"
		}
		Ports["take_first"] := Take
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt"])))
		AssertEqual("swallowed", KeyCombinationFire("caps_lock", Ports))
		AssertEqual(1, Events.Length, "the original first-key effect is retained but its following action is refused")
		AssertEqual("take:left_alt", Events[1])
		AssertTrue(_KeyCombinationHandled.Has("caps_lock"), "completed first-key ownership is not undone")
	}
	_KCT_With(Map("left_alt_then_caps_lock", "caps_word"), Map(), Body)
}
Test("key combinations: first-key callback publication cannot change the following action (pair-assignment-revocation)",
	_KCT_AssignmentChangesDuringFirstKey)

_KCT_AssignmentChangesAtOwnerReturn(Hold, OwnerTap) {
	Body() {
		global KeyCombinationTaps
		Events := []
		Ports := _KCT_Ports(Events)
		Outcome := Map("tap", OwnerTap, "activated", true, "released", true, "elapsed_ms", 50)
		Modifier(Second, ModKey, Seconds) {
			Events.Push("modifier-return:" . Second)
			KeyCombinationTaps["left_alt_then_caps_lock"] := "caps_lock"
			return Outcome
		}
		Layer(Second, Seconds) {
			Events.Push("layer-return:" . Second)
			KeyCombinationTaps["left_alt_then_caps_lock"] := "caps_lock"
			return Outcome
		}
		Ports["own_modifier"] := Modifier
		Ports["own_layer"] := Layer
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt"])))
		AssertEqual(OwnerTap ? "swallowed" : "hold", KeyCombinationFire("caps_lock", Ports),
			"only a newly emitted tap is refused; the already completed hold result stays a hold")
		AssertEqual(2, Events.Length)
		AssertEqual("take:left_alt", Events[1])
		AssertEqual((Hold == "nav" ? "layer-return:" : "modifier-return:") . "caps_lock", Events[2])
		AssertTrue(Outcome["tap"] == OwnerTap && Outcome["activated"] && Outcome["released"],
			"the original acknowledged native result and retirement remain untouched")
		AssertEqual(4, Outcome.Count)
	}
	_KCT_With(Map("left_alt_then_caps_lock", "caps_word"), Map("left_alt_then_caps_lock", Hold), Body)
}
Test("key combinations: modifier return rejoins the admitted slot before its delayed tap (pair-assignment-revocation)",
	_KCT_AssignmentChangesAtOwnerReturn.Bind("ctrl", true))
Test("key combinations: layer return rejoins the admitted slot before its delayed tap (pair-assignment-revocation)",
	_KCT_AssignmentChangesAtOwnerReturn.Bind("nav", true))
Test("key combinations: a completed hold survives assignment publication at retirement (pair-assignment-revocation)",
	_KCT_AssignmentChangesAtOwnerReturn.Bind("ctrl", false))

; Exercise the original logging/resolver/duration callbacks before native owner
; acquisition. Source publication there must refuse without rewriting debt.
_KCT_AssignmentChangesAtAdmissionLog(Hold) {
	global TapHold, _LOGGER_TEST_SINK, _LOGGER_DEBUG_ENABLED, _LOGGER_WARN_ENABLED, _LOGGER_MIN_SEVERITY
	global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_LEVEL, _LOGGER_DEDUP_COUNT, _LastErrTime, _LOGGER_REPEAT_ENABLED
	Saved := { TapHold: TapHold, Sink: _LOGGER_TEST_SINK, Debug: _LOGGER_DEBUG_ENABLED,
		Warn: _LOGGER_WARN_ENABLED, Severity: _LOGGER_MIN_SEVERITY, Dedup: _LOGGER_DEDUP_KEY, DedupLevel: _LOGGER_DEDUP_LEVEL,
		DedupCount: _LOGGER_DEDUP_COUNT, LastTime: _LastErrTime, Repeat: _LOGGER_REPEAT_ENABLED }
	Body() {
		global KeyCombinationHolds
		Events := []
		Observed := []
		Observe(Line) {
			Expected := Hold == "none" ? "[KeyCombinations] Pair '"
				: Hold == "nav" ? "[TapHoldLoader] Invalid time_activation_seconds "
				: "[TapHoldLoader] Resolved hold_modifier "
			if !InStr(Line, Expected)
				return
			Observed.Push(Line)
			KeyCombinationHolds["left_alt_then_caps_lock"] := Hold == "nav" ? "shift" : "nav"
		}
		LoggerSetTestSink(Observe)
		AssertTrue(KeyCombinationOwns("caps_lock", _KCT_Keys(["left_alt"])))
		AssertEqual("swallowed", KeyCombinationFire("caps_lock", _KCT_Ports(Events)))
		AssertEqual(1, Observed.Length, "the actual selected production callback was reached")
		AssertEqual(1, Events.Length, "publication permits no later action or native owner")
		AssertEqual("take:left_alt", Events[1])
	}
	try {
		_LOGGER_MIN_SEVERITY := 10
		_LOGGER_DEBUG_ENABLED := true
		_LOGGER_WARN_ENABLED := true
		_LOGGER_DEDUP_KEY := ""
		_LOGGER_REPEAT_ENABLED := false
		if Hold == "nav"
			TapHold := Map("keys", Map("caps_lock", Map("time_activation_seconds", 0)))
		_KCT_With(Map("left_alt_then_caps_lock", "caps_word"),
			Hold == "none" ? Map() : Map("left_alt_then_caps_lock", Hold), Body)
	} finally {
		TapHold := Saved.TapHold
		_LOGGER_TEST_SINK := Saved.Sink
		_LOGGER_DEBUG_ENABLED := Saved.Debug
		_LOGGER_WARN_ENABLED := Saved.Warn
		_LOGGER_MIN_SEVERITY := Saved.Severity
		_LOGGER_DEDUP_KEY := Saved.Dedup
		_LOGGER_DEDUP_LEVEL := Saved.DedupLevel
		_LOGGER_DEDUP_COUNT := Saved.DedupCount
		_LastErrTime := Saved.LastTime
		_LOGGER_REPEAT_ENABLED := Saved.Repeat
	}
}
Test("key combinations: actual pair log rejoins its slot before tap admission (pair-assignment-revocation)",
	_KCT_AssignmentChangesAtAdmissionLog.Bind("none"))
Test("key combinations: actual modifier resolver rejoins its slot before ownership (pair-assignment-revocation)",
	_KCT_AssignmentChangesAtAdmissionLog.Bind("ctrl"))
Test("key combinations: actual layer duration rejoins its slot before ownership (pair-assignment-revocation)",
	_KCT_AssignmentChangesAtAdmissionLog.Bind("nav"))

; Pair assignment capture is reachable through parse-time #HotIf. Its tap
; accessor must refuse its own absent map/sentinel, like the hold accessor.
_KCT_TapSlotUnsetAtBoot(Missing) {
	global KeyCombinationTaps, KEY_COMBINATION_NONE
	Saved := { HadTaps: IsSet(KeyCombinationTaps),
		Taps: IsSet(KeyCombinationTaps) ? KeyCombinationTaps : 0,
		HadNone: IsSet(KEY_COMBINATION_NONE),
		None: IsSet(KEY_COMBINATION_NONE) ? KEY_COMBINATION_NONE : 0 }
	try {
		AssertTrue(IsSet(KeyCombinationTaps) && IsSet(KEY_COMBINATION_NONE),
			"the ordinary runner has both original owners before independently unsetting one")
		if Missing == "taps"
			KeyCombinationTaps := unset
		else if Missing == "none"
			KEY_COMBINATION_NONE := unset
		else
			throw ValueError("Unknown pair tap accessor boot control", -1, Missing)
		AssertEqual("", KeyCombinationTapOf("left_alt_then_caps_lock"),
			"an absent tap slot owner or canonical empty value refuses without an unset read")
	} finally {
		if Saved.HadTaps
			KeyCombinationTaps := Saved.Taps
		else
			KeyCombinationTaps := unset
		if Saved.HadNone
			KEY_COMBINATION_NONE := Saved.None
		else
			KEY_COMBINATION_NONE := unset
	}
}
Test("key combinations: unset tap assignments refuse the parse-time tap accessor (pair-tap-slot-boot)",
	_KCT_TapSlotUnsetAtBoot.Bind("taps"))
Test("key combinations: unset empty sentinel refuses the parse-time tap accessor (pair-tap-slot-boot)",
	_KCT_TapSlotUnsetAtBoot.Bind("none"))

; A real default-clock producer owns the mark. Only the consumer's existing
; optional clock argument is moved; no timestamp/map entry is forged. This is
; a native-domain protocol probe, not a claim of 49-day uptime or held input.
_KCT_TakenPressNative64(Eras) {
	global _TH_PressesTakenByCombination
	PreviousCritical := Critical("On")
	Saved := _TH_PressesTakenByCombination
	try {
		_TH_PressesTakenByCombination := Map()
		TapHoldMarkPressTakenByCombination("left_alt")
		Origin := _TH_PressesTakenByCombination["left_alt"]
		ObservedNow := Origin + Eras * 0x100000000 + 100
		Actual := _TH_TakePressTakenByCombination("left_alt", 250, ObservedNow)
		_TestPrint("# combination-native64 eras=" . Eras . " origin=" . Origin
			. " now=" . ObservedNow . " elapsed=" . (ObservedNow - Origin) . " taken=" . Actual)
		AssertFalse(_TH_PressesTakenByCombination.Has("left_alt"), "Every old marker must be retired exactly once.")
		AssertEqual(Eras == 0, Actual,
			"Only a mark within the genuine 250ms guard may cancel this tap; a full native era must not resurrect it.")
	} finally {
		_TH_PressesTakenByCombination := Saved
		Critical(PreviousCritical)
	}
}

for _KCT_Native64Eras in [0, 1, 2]
	Test("key combination native age: eras=" . _KCT_Native64Eras . " (combination-mark-native64)",
		_KCT_TakenPressNative64.Bind(_KCT_Native64Eras))
