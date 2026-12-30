; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_combination_effects.ahk

; ==============================================================================
; MODULE: Key Combination Effects
; DESCRIPTION:
; What a pair does around its action: the first key becomes a hold, the action
; runs without the modifiers and the layer that key holds, and each is given
; back only to an owner that still holds it. Then the AltGr pairs, whose key
; Windows announces with a LCtrl of its own: the pair must press only what the
; key does not hold already.
; ==============================================================================

#Requires AutoHotkey v2.0

_KCEF_FirstKeyBecomesAHold() {
	Answers := Map("TapHoldMarkPressTakenByCombination", 0, "TapHoldTrackActivityCancel", 0,
		"_TapHoldRollResolve", 0, "TapDanceInterrupt", 0)
	AssertEqual("'' | TapHoldMarkPressTakenByCombination('caps_lock') TapHoldTrackActivityCancel('tab', 'another key during hold')"
		. " _TapHoldRollResolve('hold', 'caps_lock') TapDanceInterrupt()",
		KCX_Play(Answers, _KeyCombinationTakeFirstKey.Bind("caps_lock", "tab")),
		"its tap is canceled, the other keys held too, a typing key is a hold and a tap dance ends")
}
Test("combination effects: the key held first types nothing on its release", _KCEF_FirstKeyBecomesAHold)

; The action of Caps Lock then Tab, with these taps on the two keys.
_KCEF_Run(ActionId, FirstTap, SecondTap, Dance := 0) {
	global TapHold, _TH_OwnedModifiers
	TapHold := Map("keys", Map("caps_lock", Map("tap_action", FirstTap), "tab", Map("tap_action", SecondTap)), "layers", Map())
	_TH_OwnedModifiers := Map("caps_lock", ["LCtrl", "LShift"], "tab", "LAlt")
	return KCX_Play(Map("OneShotShiftFix", 0, "TapDanceHeldKeys", Dance is Array ? Dance : [],
		"CapsWordAutoOffRunAction", (Id, RunFn) => RunFn.Call(), "GestureInvokeAction", "ran",
		"TapHoldSendWithOwnedKeyUp", (Name, SendFn) => SendFn.Call()), _KeyCombinationRunTap.Bind("caps_lock", "tab", ActionId))
}
_KCEF_ActionRunsAlone() {
	KCX_World(_KCEF_ActionRunsAloneBody)
}
_KCEF_ActionRunsAloneBody() {
	Lifted := " TapHoldSendWithOwnedKeyUp('LCtrl', <function>) TapHoldSendWithOwnedKeyUp('LShift', <function>)"
	Ran := (Id) => " GestureInvokeAction('" . Id . "', 'combination__caps_lock_then_tab')"
	Asked := " TapDanceHeldKeys('caps_lock') CapsWordAutoOffRunAction('"
	AssertEqual("'ran' |" . Asked . "copy', <function>)" . Lifted . Ran("copy"), _KCEF_Run("copy", "escape", "tab"),
		"the action runs under its pair's binding, with the first key's modifiers up")
	AssertEqual("'ran' |" . Asked . "copy', <function>)" . Lifted . " TapHoldSendWithOwnedKeyUp('LWin', <function>)" . Ran("copy"),
		_KCEF_Run("copy", "escape", "tab", ["LWin"]), "and with what its tap dance holds")
	for Row in [["one_shot_shift", "tab"], ["escape", "one_shot_shift"]]
		AssertEqual("'ran' | OneShotShiftFix()" . Asked . "copy', <function>)" . Lifted . Ran("copy"),
			_KCEF_Run("copy", Row[1], Row[2]), "a one-shot Shift armed by the press is dropped")
	AssertEqual("'ran' |" . Asked . "one_shot_shift', <function>)" . Lifted . Ran("one_shot_shift"),
		_KCEF_Run("one_shot_shift", "one_shot_shift", "tab"), "unless the pair is what arms it")
}
Test("combination effects: the action runs without what the first key holds", _KCEF_ActionRunsAlone)

; Runs an action while Owner holds the navigation layer; During happens meanwhile.
_KCEF_Layer(Owner, During := 0) {
	global LayerEnabled := true, _TH_LayerOwner := Owner
	Seen := 0
	Action() {
		global LayerEnabled
		Seen := LayerEnabled
		if HasMethod(During, "Call")
			During.Call()
		return "ran"
	}
	Told := KCX_Play(Map("UpdateCapsLockLED", 0), _KeyCombinationRunOutOfLayer.Bind(Action))
	return Told . " during " . Seen . " after " . LayerEnabled
}
_KCEF_LayerComesBackToItsOwner() {
	KCX_World(_KCEF_LayerBody)
}
_KCEF_LayerBody() {
	global LayerEnabled, _TH_LayerOwner
	Back := "'ran' | UpdateCapsLockLED() UpdateCapsLockLED() during 0 after 1"
	Gone := "'ran' | UpdateCapsLockLED() during 0 after 0"
	AssertEqual(Back, _KCEF_Layer(0), "a layer with no owner comes back")
	AssertEqual(Back, _KCEF_Layer(TapHoldNewOwner()), "so does the layer of a key still held")
	Closed := TapHoldNewOwner(), Closed.Closed := true
	AssertEqual(Gone, _KCEF_Layer(Closed), "its key came up: the layer stays off")
	Retired := TapHoldNewOwner(), Retired.Epoch -= 1
	AssertEqual(Gone, _KCEF_Layer(Retired), "a retired owner gets nothing back")
	AssertEqual(Gone, _KCEF_Layer(0, () => _TH_LayerOwner := TapHoldNewOwner()), "nor does one another key replaced")
	AssertEqual("'ran' | UpdateCapsLockLED() during 0 after 1", _KCEF_Layer(0, () => LayerEnabled := true),
		"a layer turned on by the action is left alone")
	try AssertEqual(Gone, _KCEF_Layer(0, () => Suspend(true)), "a paused driver opens no layer")
	finally Suspend(false)
	LayerEnabled := false
	AssertEqual("'ran' |", KCX_Play(Map("UpdateCapsLockLED", 0), _KeyCombinationRunOutOfLayer.Bind(() => "ran")),
		"with no layer there is nothing to lift")
}
Test("combination effects: a lifted layer comes back only to a key that still holds it", _KCEF_LayerComesBackToItsOwner)

; Whether an AltGr pair with this hold is owned as passed through, then as held.
_KCEF_AltGrPair(Hold, Fake := true) {
	Owned := []
	KCX_Assign(Hold == "" ? Map("caps_lock_then_alt_gr", "copy") : Map(), Hold == "" ? Map() : Map("caps_lock_then_alt_gr", Hold))
	Resolved := KCX_Watch(Map("KS_AltGrAddsFakeLCtrl", Fake, "ResolveHoldModifierKey", (Name, KeyId) => Name == "ctrl" ? "LCtrl" : ["LShift", KS_AltGrKeyName()]),
		(*) => (Owned.Push(KeyCombinationOwnsAltGrSuffix(true, (Id) => Id == "caps_lock")),
		Owned.Push(KeyCombinationOwnsAltGrSuffix(false, (Id) => Id == "caps_lock"))))
	for Call in Resolved
		AssertTrue(!InStr(Call, "ResolveHold") || InStr(Call, ", 'alt_gr')"), "the hold is AltGr's: " . Call)
	return Owned[1] . " " . Owned[2]
}
_KCEF_AltGrPairsHaveOneOwner() {
	KCX_World(_KCEF_AltGrPairsBody)
}
_KCEF_AltGrPairsBody() {
	global LayerEnabled
	AssertEqual("0 1", _KCEF_AltGrPair(""), "a tap alone: the pair holds the key")
	AssertEqual("0 1", _KCEF_AltGrPair("ctrl"), "so does a hold without AltGr")
	AssertEqual("0 1", _KCEF_AltGrPair("nav"), "and a layer")
	AssertEqual("1 0", _KCEF_AltGrPair("alt_gr+shift"), "a hold with AltGr passes the key through")
	AssertEqual("0 0", _KCEF_AltGrPair("ctrl", false), "a layout without the fake LCtrl has other hotkeys")
	LayerEnabled := true
	AssertEqual("0 0", _KCEF_AltGrPair("ctrl"), "under a layer, AltGr is the layer's")
}
Test("combination effects: an AltGr pair is owned as held or as passed through, never both", _KCEF_AltGrPairsHaveOneOwner)

_KCEF_AltGrStandsDownBeforeBoot() {
	for Missing in ["layer", "taken", "holds", "none", "separator", "options"]
		KCX_World(_KCEF_AltGrStandsDownBody.Bind(Missing))
}
_KCEF_AltGrStandsDownBody(Missing) {
	global LayerEnabled, _KeyCombinationTaken, KeyCombinationHolds, KEY_COMBINATION_NONE, KEY_COMBINATION_PAIR_SEPARATOR
	KCX_Assign(Map("caps_lock_then_alt_gr", "copy"), Map())
	switch Missing {
		case "layer": LayerEnabled := unset
		case "taken": _KeyCombinationTaken := unset
		case "holds": KeyCombinationHolds := unset
		case "none": KEY_COMBINATION_NONE := unset
		case "separator": KEY_COMBINATION_PAIR_SEPARATOR := unset
	}
	Answers := Map("KS_AltGrAddsFakeLCtrl", true, "KeyCombinationOwns", true)
	if (Missing == "options")
		Answers["TapHoldHoldOptions"] := []
	Told := KCX_Play(Answers, KeyCombinationOwnsAltGrSuffix.Bind(false, (Id) => Id == "caps_lock"))
	AssertEqual("0 |" . (Missing == "options" ? " TapHoldHoldOptions()" : ""), Told, "without its " . Missing . ", no pair is asked")
}
Test("combination effects: an AltGr pair refuses quietly until everything is read", _KCEF_AltGrStandsDownBeforeBoot)

_KCEF_AltGrPairPressesTheOthers() {
	KCX_World(_KCEF_AltGrPairPressesBody)
}
_KCEF_AltGrPairPressesBody() {
	global _KeyCombinationTaken
	_KeyCombinationTaken["alt_gr"] := "caps_lock"
	Owner := Map("TapHoldOwnImmediateModifier", "held")
	Press := (Ports) => KCX_Play(Owner, () => Ports["own_modifier"].Call("alt_gr", "LShift", 0.25))
	Whole := "'held' | TapHoldOwnImmediateModifier('alt_gr', 'SC138', 'LShift', 0.25, <function>, 0, 0, 0, 0, <function>"
	AssertEqual(Whole . ", '" . KS_AltGrKeyName() . "')", Press(_KeyCombinationAltGrSuffixPorts(true)),
		"passed through, the owner is told the key holds AltGr itself")
	AssertEqual(Whole . ", 0)", Press(_KeyCombinationAltGrSuffixPorts(false)), "held, it presses the whole hold")
	AssertEqual(Whole . ", 0)", Press(_KeyCombinationPorts()), "and the other pairs keep their own way")
}
Test("combination effects: an AltGr passed through presses only the other modifiers", _KCEF_AltGrPairPressesTheOthers)

_KCEF_AltGrPairFires() {
	KCX_World(_KCEF_AltGrPairFiresBody)
}
_KCEF_AltGrPairFiresBody() {
	global _KeyCombinationTaken
	Answers := Map("TapHoldAltGrTakesItsLCtrl", true, "KeyCombinationFire", "tap",
		"_KeyCombinationAltGrSuffixPorts", Map("native", 1))
	AssertEqual("'' |", KCX_Play(Answers, KeyCombinationFireAltGrSuffix.Bind(true)), "with no pair taken nothing happens")
	_KeyCombinationTaken["alt_gr"] := "caps_lock"
	for Passthrough in [true, false]
		AssertEqual("'tap' | TapHoldAltGrTakesItsLCtrl(" . Passthrough . ") _KeyCombinationAltGrSuffixPorts(" . Passthrough
			. ") KeyCombinationFire('alt_gr', {native: 1})", KCX_Play(Answers, KeyCombinationFireAltGrSuffix.Bind(Passthrough)),
			"AltGr takes its LCtrl back before the pair fires")
	AssertEqual("'tap' | TapHoldAltGrTakesItsLCtrl(1) KeyCombinationFire('alt_gr', {mine: 2})",
		KCX_Play(Answers, KeyCombinationFireAltGrSuffix.Bind(true, Map("mine", 2))), "given effects are used as they are")
}
Test("combination effects: an AltGr pair gives AltGr its LCtrl, then fires", _KCEF_AltGrPairFires)
