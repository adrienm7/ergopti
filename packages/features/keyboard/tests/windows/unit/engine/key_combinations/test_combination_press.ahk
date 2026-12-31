; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_combination_press.ahk

; ==============================================================================
; MODULE: Key Combination Press
; DESCRIPTION:
; What one press of a second key does: which key its hotkey stands for, which
; first key it completes, and what the pair asks of the tap-hold owners, of the
; first key and of the action, on the press, on its repeats and on a release.
; Before the driver has read anything, the same criteria must refuse quietly:
; AutoHotkey asks them from the first key struck while the driver starts.
; ==============================================================================

#Requires AutoHotkey v2.0

_KCPR_HotkeyNamesItsKey() {
	KCX_World(_KCPR_HotkeyNamesItsKeyBody)
}
_KCPR_HotkeyNamesItsKeyBody() {
	global _KeyCombinationKeysByScanName
	for Name, KeyId in Map("*SC03A", "caps_lock", "^+sc039", "space", "SC138", "alt_gr", "SC777", "", "SC03A up", "", "a", "", 5, "")
		AssertEqual(KeyId, KeyCombinationKeyOfHotkey(Name), KCX_Told(Name))
	AssertEqual("", KeyCombinationKeyOfHotkey(Map()), "no name, no key")
	_KeyCombinationKeysByScanName := unset
	AssertEqual("", KeyCombinationKeyOfHotkey("*SC03A"), "before the slots are read, no key")
}
Test("combination press: a pair hotkey stands for the key of its scan code", _KCPR_HotkeyNamesItsKey)

_KCPR_CriterionAsksTheChordsThenThePairs() {
	KCX_World(_KCPR_CriterionBody)
}
_KCPR_CriterionBody() {
	for Row in [
		["*SC03A", true, false, "1 | KeyCombinationChordOwns('caps_lock')"],
		["*SC03A", false, true, "1 | KeyCombinationChordOwns('caps_lock') KeyCombinationOwns('caps_lock')"],
		["*SC03A", false, false, "0 | KeyCombinationChordOwns('caps_lock') KeyCombinationOwns('caps_lock')"],
		["*SC777", true, true, "0 |"],
	]
		AssertEqual(Row[4], KCX_Play(Map("KeyCombinationChordOwns", Row[2], "KeyCombinationOwns", Row[3]),
			KeyCombinationOwnsHotkey.Bind(Row[1])), Row[1] . ", chord " . Row[2] . ", pair " . Row[3])
	for Row in [
		["*SC03A", "chord", "'chord' | KeyCombinationChordHandle('caps_lock')"],
		["*SC03A", "", "'tap' | KeyCombinationChordHandle('caps_lock') KeyCombinationFire('caps_lock')"],
		["*SC777", "chord", "'' |"],
	]
		AssertEqual(Row[3], KCX_Play(Map("KeyCombinationChordHandle", Row[2], "KeyCombinationFire", "tap"),
			KeyCombinationFireHotkey.Bind(Row[1])), Row[1] . " fired, chord « " . Row[2] . " »")
}
Test("combination press: the chord side of a key is asked before its pairs", _KCPR_CriterionAsksTheChordsThenThePairs)

_KCPR_KeyState() {
	KCX_World(_KCPR_KeyStateBody)
}
_KCPR_KeyStateBody() {
	global _KeyCombinationScanNames
	Answers := Map("TapHoldUserLCtrlHeld", 5, "KS_IsDown", 6, "KS_IsHeld", 7, "KS_PressSequence", 8)
	for Row in [
		["left_ctrl", "1 | TapHoldUserLCtrlHeld()", "1 | TapHoldUserLCtrlHeld(<KS_IsHeld>)", "8 | KS_PressSequence('SC01D')"],
		["caps_lock", "1 | KS_IsDown('SC03A')", "1 | KS_IsHeld('SC03A')", "8 | KS_PressSequence('SC03A')"],
		["copilot", "0 |", "0 |", "0 |"],
	] {
		AssertEqual(Row[2], KCX_Play(Answers, _KeyCombinationKeyIsDown.Bind(Row[1])), Row[1] . " physically down")
		AssertEqual(Row[3], KCX_Play(Answers, _KeyCombinationKeyIsHeld.Bind(Row[1])), Row[1] . " held for the user")
		AssertEqual(Row[4], KCX_Play(Answers, _KeyCombinationKeyPressSequence.Bind(Row[1])), Row[1] . "'s press number")
	}
	Up := Map("TapHoldUserLCtrlHeld", 0, "KS_IsDown", 0, "KS_IsHeld", 0)
	for KeyId in ["left_ctrl", "caps_lock"] {
		AssertEqual(0, _KCPR_AnswerOf(Up, _KeyCombinationKeyIsDown, KeyId), KeyId . " up")
		AssertEqual(0, _KCPR_AnswerOf(Up, _KeyCombinationKeyIsHeld, KeyId), KeyId . " not held")
	}
	_KeyCombinationScanNames := unset
	for Fn in [_KeyCombinationKeyIsDown, _KeyCombinationKeyIsHeld, _KeyCombinationKeyPressSequence]
		AssertEqual("0 |", KCX_Play(Answers, Fn.Bind("caps_lock")), Fn.Name . " before the slots are read")
}
_KCPR_AnswerOf(Answers, Fn, KeyId) {
	Answer := ""
	KCX_Watch(Answers, (*) => Answer := Fn.Call(KeyId))
	return Answer
}
Test("combination press: a key's state is asked by its scan code, LCtrl's by its owner", _KCPR_KeyState)

_KCPR_FirstKeyOf(Held, Sequences := 0) {
	Asked := []
	First := KeyCombinationHeldFirstKey("tab", (Id) => InStr(Held, Id) > 0,
		Sequences is Map ? (Id) => (Asked.Push(Id), Sequences[Id]) : 0)
	return First . " " . Asked.Length
}
_KCPR_EarliestFirstKey() {
	KCX_World(_KCPR_EarliestFirstKeyBody)
}
_KCPR_EarliestFirstKeyBody() {
	global _KeyCombinationFirstKeys
	KCX_Assign(Map("escape_then_tab", "copy", "caps_lock_then_tab", "copy", "win_then_tab", "copy"), Map())
	AssertEqual(" 0", _KCPR_FirstKeyOf("space", Map()), "no first key is held")
	AssertEqual("win 0", _KCPR_FirstKeyOf("win", Map()), "a key held alone needs no order")
	for Row in [
		[Map("escape", 5, "caps_lock", 2, "win", 3), "caps_lock", "the key pressed first is the first key"],
		[Map("escape", 5, "caps_lock", 3, "win", 2), "win", "whatever the catalogue order"],
		[Map("escape", 1, "caps_lock", 3, "win", 2), "escape", "even when it comes first there"],
		[Map("escape", 4, "caps_lock", 4, "win", 4), "escape", "a tie goes to the catalogue order"],
		[Map("escape", 0, "caps_lock", 3, "win", 2), "escape", "an unknown press leaves the catalogue order"],
		[Map("escape", 5, "caps_lock", 3, "win", 0), "escape", "whichever press it is"],
	]
		AssertEqual(Row[2], StrSplit(_KCPR_FirstKeyOf("escape caps_lock win", Row[1]), " ")[1], Row[3])
	; The held keys and their order come from the native ledger by default.
	Ledger := Map("SC001", 9, "SC03A", 4)
	AssertEqual("'caps_lock' | KS_IsHeld('SC001') KS_IsHeld('SC03A') KS_IsHeld('SC15B') KS_PressSequence('SC001')"
		. " KS_PressSequence('SC001') KS_PressSequence('SC03A')", KCX_Play(Map("KS_IsHeld", (Scan) => Ledger.Has(Scan),
		"KS_PressSequence", (Scan) => Ledger[Scan]), KeyCombinationHeldFirstKey.Bind("tab")), "the ledger is asked")
	AssertEqual("", KeyCombinationHeldFirstKey("space", (*) => true), "no pair ends on this key")
	_KeyCombinationFirstKeys := unset
	AssertEqual("", KeyCombinationHeldFirstKey("tab", (*) => true), "nor on any before the slots are read")
}
Test("combination press: of several held keys, the one pressed first starts the pair", _KCPR_EarliestFirstKey)

_KCPR_StandsDownBeforeBoot() {
	for Missing in ["index", "taken", "handled", "assignments", "taps", "holds"]
		KCX_World(_KCPR_StandsDownBody.Bind(Missing))
}
_KCPR_StandsDownBody(Missing) {
	global _KeyCombinationFirstKeys, _KeyCombinationTaken, _KeyCombinationHandled, _KeyCombinationPressAssignments
	global KeyCombinationTaps, KeyCombinationHolds
	KCX_Assign(Map("caps_lock_then_tab", "copy"), Map())
	AssertEqual(1, KeyCombinationOwns("tab", (Id) => Id == "caps_lock"), "with everything read, the pair is owned")
	switch Missing {
		case "index": _KeyCombinationFirstKeys := unset
		case "taken": _KeyCombinationTaken := unset
		case "handled": _KeyCombinationHandled := unset
		case "assignments": _KeyCombinationPressAssignments := unset
		case "taps": KeyCombinationTaps := unset
		case "holds": KeyCombinationHolds := unset
	}
	AssertEqual(0, KeyCombinationOwns("tab", (Id) => Id == "caps_lock"), "without its " . Missing . ", no pair is owned")
	if (Missing == "assignments")
		AssertEqual(0, _KeyCombinationPressAssignmentCurrent("tab"), "and no press is current")
}
Test("combination press: the criterion refuses quietly until everything is read", _KCPR_StandsDownBeforeBoot)

_KCPR_NewPressForgetsTheLast() {
	KCX_World(_KCPR_NewPressBody)
}
_KCPR_NewPressBody() {
	global CategoryEnabled, _KeyCombinationTaken, _KeyCombinationHandled, _KeyCombinationPressAssignments
	KCX_Assign(Map("caps_lock_then_tab", "copy"), Map())
	AssertEqual(0, _KeyCombinationPressAssignmentCurrent("tab"), "a press no pair took is not current")
	KeyCombinationOwns("tab", (Id) => Id == "caps_lock")
	AssertEqual(1, _KeyCombinationPressAssignmentCurrent("tab"), "a press a pair took is")
	_KeyCombinationHandled["tab"] := true
	CategoryEnabled["KeyCombinations"] := false
	AssertEqual(0, KeyCombinationOwns("tab", (Id) => Id == "caps_lock"), "the next press, combinations off, is the key's own")
	AssertEqual("0 0 0", _KeyCombinationTaken.Count . " " . _KeyCombinationHandled.Count . " "
		. _KeyCombinationPressAssignments.Count, "and nothing is left of the last one")
	CategoryEnabled.Delete("KeyCombinations")
	AssertEqual(1, KeyCombinationsAreOn(), "a switch the configuration does not name is on")
	for Value in [0, unset] {
		CategoryEnabled := Value ?? unset
		AssertEqual(0, KeyCombinationsAreOn(), "without its switches read, the combinations are off")
	}
}
Test("combination press: a new press forgets the pair that took the last one", _KCPR_NewPressForgetsTheLast)

; One press of Tab under Caps Lock, or its repeat, with the real effects
; answered by the watch: what it gives, then what it asked.
_KCPR_Fire(Tap, Hold, Answers := 0, Work := 0) {
	Out := ""
	KCX_World(() => (KCX_Assign(Tap == "" ? Map() : Map("caps_lock_then_tab", Tap),
		Hold == "" ? Map() : Map("caps_lock_then_tab", Hold)),
		KeyCombinationOwns("tab", (Id) => Id == "caps_lock"),
		Out := KCX_Play(_KCPR_Effects(Answers), HasMethod(Work, "Call") ? Work : () => KeyCombinationFire("tab"))))
	return Out
}
_KCPR_Effects(Answers) {
	Usual := Map("TapHoldOwnImmediateModifier", Map("tap", false, "elapsed_ms", 900),
		"TapHoldOwnImmediateLayer", Map("tap", false, "elapsed_ms", 900), "TapHoldDuration", 0.25,
		"_KeyCombinationRunTap", 1, "_KeyCombinationTakeFirstKey", 1, "LoggerDebug", 0, "LoggerError", 0,
		"ResolveHoldModifierKey", (Hold, KeyId) => Hold == "ctrl" ? "LCtrl" : Hold == "alt" ? "" : ["LCtrl", "LShift"])
	for Name, Answer in (Answers is Map ? Answers : Map())
		Usual[Name] := Answer
	return Usual
}

_KCPR_PressRunsItsPair() {
	Taken := " | _KeyCombinationTakeFirstKey('caps_lock', 'tab') LoggerDebug('KeyCombinations', 'Pair `'{1}`' fired (tap=`'{2}`', hold=`'{3}`').', 'caps_lock_then_tab', "
	Ran := " _KeyCombinationRunTap('caps_lock', 'tab', 'copy')"
	Under := " TapHoldDuration({keys: {}, layers: {}}, 'tab')"
	Held := Under . " ResolveHoldModifierKey('ctrl', 'tab') TapHoldOwnImmediateModifier('tab', 'SC00F', 'LCtrl', 0.25, <function>, 0, 0, 0, 0, <function>, 0)"
	AssertEqual("'tap'" . Taken . "'copy', 'none')" . Ran, _KCPR_Fire("copy", ""), "a pair with a tap alone")
	AssertEqual("'hold'" . Taken . "'copy', 'ctrl')" . Held, _KCPR_Fire("copy", "ctrl"), "a hold kept down")
	AssertEqual("'hold'" . Taken . "'copy', 'ctrl+shift')" . StrReplace(StrReplace(Held, "'ctrl'", "'ctrl+shift'"), "'LCtrl'", "['LCtrl', 'LShift']"),
		_KCPR_Fire("copy", "ctrl+shift"), "a hold of two modifiers")
	AssertEqual("'hold'" . Taken . "'copy', 'nav')" . Under
		. " TapHoldOwnImmediateLayer('tab', 'SC00F', 0.25, <function>, 0, 0, 0, 0, 0, 0, <function>)",
		_KCPR_Fire("copy", "nav"), "a layer held down")
	AssertEqual("''" . Taken . "'copy', 'alt')" . Under . " ResolveHoldModifierKey('alt', 'tab')"
		. " LoggerError('KeyCombinations', 'Pair `'{1}`' names a hold that resolves to no key: `'{2}`'.', 'caps_lock_then_tab', 'alt')",
		_KCPR_Fire("copy", "alt"), "a hold no key gives is reported and held by nobody")
}
Test("combination press: a press takes the first key, then runs its tap or its hold", _KCPR_PressRunsItsPair)

_KCPR_TapThreshold() {
	; A threshold of two seconds: one millisecond past it is a hold.
	for Row in [[true, 2000, "tap"], [true, 2001, "hold"], [false, 100, "hold"]]
		for Hold, Owner in Map("ctrl", "TapHoldOwnImmediateModifier", "nav", "TapHoldOwnImmediateLayer")
			AssertEqual("'" . Row[3] . "'", StrSplit(_KCPR_Fire("copy", Hold, Map("TapHoldDuration", 2,
				Owner, Map("tap", Row[1], "elapsed_ms", Row[2]))), " |")[1], Hold . " released after " . Row[2] . " ms, tap " . Row[1])
	AssertEqual("'hold'", StrSplit(_KCPR_Fire("", "ctrl", Map("TapHoldOwnImmediateModifier", Map("tap", true, "elapsed_ms", 10))), " |")[1],
		"a pair with no tap has nothing to run")
}
Test("combination press: a release within the threshold is the pair's tap", _KCPR_TapThreshold)

; The first key let go under the hold, looked for as long as a tap is possible.
; Steps is what each look at the second key's release answers, HeldFirst whether
; the first key reads held after a look.
_KCPR_Watch(Steps, HeldFirst, LookMs := 10) {
	Now := 1000, Told := ""
	KCX_Watch(Map("_TapHoldModifierTickNow", (*) => Now, "_KeyCombinationKeyIsHeld", (*) => HeldFirst.RemoveAt(1),
		"KS_WaitReleased", (Name, Seconds) => (Now += LookMs, Told .= Name . " " . Round(Seconds, 2) . ", ", Steps.RemoveAt(1)),
		"TapHoldShouldCancelHeldTap", "the usual guards"), _KCPR_WatchPlay)
	return Told
	_KCPR_WatchPlay(*) {
		Watch := _KeyCombinationHoldWatch("caps_lock", 0.02, "LCtrl")
		Told .= Watch.WaitRelease("SC00F", 5) . ": " . Watch.CancelTap("tab", 250)
	}
}
_KCPR_FirstKeyLetGo() {
	global KEY_COMBINATION_CANCEL_BY_FIRST_KEY
	AssertEqual("SC00F 0.01, SC00F 0.01, 1: the usual guards", _KCPR_Watch([false, true], [true]), "let go together, the second key first seen: a tap")
	AssertEqual("SC00F 0.01, SC00F 5.0, 1: " . KEY_COMBINATION_CANCEL_BY_FIRST_KEY, StrReplace(_KCPR_Watch([false, true], [false]), "5.00", "5.0"),
		"the first key seen up while the second is down: a hold, and nothing more to look for")
	AssertEqual("SC00F 0.01, SC00F 0.01, SC00F 0.01, SC00F 5.0, 0: the usual guards",
		StrReplace(_KCPR_Watch([false, false, false, false], [true, true, true]), "5.00", "5.0"), "past the longest tap, one plain wait")
	Asked := KCX_Watch(Map("TapHoldShouldCancelHeldTap", ""), (*) => _KeyCombinationHoldWatch("caps_lock", 0.2, "LCtrl").CancelTap("tab", 250))
	AssertEqual("TapHoldShouldCancelHeldTap('tab', 250, 'LCtrl')", Asked[1], "the guards know what the pair holds")
}
Test("combination press: a first key let go under the hold makes the press a hold", _KCPR_FirstKeyLetGo)

_KCPR_TapMinimum() {
	global TAP_MIN_DURATION_MS
	Saved := TAP_MIN_DURATION_MS
	try {
		TAP_MIN_DURATION_MS := 30
		for Row in [[29, "hold"], [30, "tap"]]
			for Hold, Owner in Map("ctrl", "TapHoldOwnImmediateModifier", "nav", "TapHoldOwnImmediateLayer")
				AssertEqual("'" . Row[2] . "'", StrSplit(_KCPR_Fire("copy", Hold, Map(Owner, Map("tap", true, "elapsed_ms", Row[1]))), " |")[1],
					Hold . " released after " . Row[1] . " ms")
	} finally TAP_MIN_DURATION_MS := Saved
}
Test("combination press: a brush shorter than the tap minimum is no tap", _KCPR_TapMinimum)

; A press, then the same press repeating.
_KCPR_Repeat() {
	KeyCombinationFire("tab")
	return KeyCombinationFire("tab")
}
_KCPR_RepeatsOfAPress() {
	for Row in [["copy", "", "'repeat'", 2], ["copy", "ctrl", "'swallowed'", 0], ["", "ctrl", "'swallowed'", 0]] {
		Told := _KCPR_Fire(Row[1], Row[2], , _KCPR_Repeat)
		AssertEqual(Row[3], StrSplit(Told, " |")[1], "tap « " . Row[1] . " », hold « " . Row[2] . " »")
		StrReplace(Told, "_KeyCombinationRunTap(", , , &Runs)
		AssertEqual(Row[4], Runs, "the tap runs again only for a pair without a hold")
		StrReplace(Told, "_KeyCombinationTakeFirstKey(", , , &Takes)
		AssertEqual(1, Takes, "the first key is taken once")
	}
}
Test("combination press: a held second key repeats a tap and never a hold", _KCPR_RepeatsOfAPress)

_KCPR_BlockedActionRunsNothing() {
	; The AI is switched off after the press was taken.
	Told := _KCPR_Fire("copy", "", Map("AiActionBlocked", (Action) => Action == "copy"))
	AssertEqual("''", StrSplit(Told, " |")[1], "the pair has nothing left to run")
	AssertEqual(0, InStr(Told, "_KeyCombinationRunTap("), "and runs nothing")
	AssertEqual("'swallowed'", StrSplit(_KCPR_Fire("copy", "", Map("AiActionBlocked", (Action) => Action == "copy"), _KCPR_Repeat), " |")[1],
		"nor do its repeats")
	AssertEqual("'' |", _KCPR_Fire("copy", "", , () => KeyCombinationFire("space")), "a key no pair took fires nothing")
}
; A pair whose only slot is an AI action, while the AI is off.
_KCPR_UnarmedPair() {
	KCX_World(_KCPR_UnarmedPairBody)
}
_KCPR_UnarmedPairBody() {
	Owns := (Hold, Off) => (KCX_Assign(Map("caps_lock_then_tab", "copy"), Hold == "" ? Map() : Map("caps_lock_then_tab", Hold)),
		SubStr(KCX_Play(Map("AiActionBlocked", Off), KeyCombinationOwns.Bind("tab", (Id) => Id == "caps_lock")), 1, 1))
	AssertEqual("1 0 1", Owns("", false) . " " . Owns("", true) . " " . Owns("ctrl", true), "the key stays its own, unless the pair also holds something")
}
Test("combination press: a pair with nothing to run leaves its key alone", _KCPR_UnarmedPair)

Test("combination press: an action switched off since the press runs nothing", _KCPR_BlockedActionRunsNothing)
