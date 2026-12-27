; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_combination_slots.ahk

; ==============================================================================
; MODULE: Key Combination Slots
; DESCRIPTION:
; What config.toml may say of a key pair and what the driver makes of it: which
; ids name a pair, which values fill a slot, what a refused line logs, and
; which key hotkeys are switched on for the pairs left. A line read wrong is a
; combination the user set and never gets, or a key that waits for nothing.
; ==============================================================================

#Requires AutoHotkey v2.0

_KCSL_PairIds() {
	for Bad in [5, Map(), "", "caps_lock", "caps_lock_then_", "_then_tab", "caps_lock_then_caps_lock",
			"caps_lock_then_nowhere", "nowhere_then_tab", "caps_lock_then_copilot", "caps_lock then tab"]
		AssertEqual(0, KeyCombinationParsePair(Bad), KCX_Told(Bad) . " names no pair")
	Pair := KeyCombinationParsePair("caps_lock_then_tab")
	AssertEqual("caps_lock tab", Pair["first"] . " " . Pair["second"], "the key held first, then the other")
}
Test("combination slots: only two different keys of the catalogue make a pair", _KCSL_PairIds)

_KCSL_CatalogueKeys() {
	Defs := [Map("id", "a", "hand", "left"), Map("id", "b", "hand", "right", "combinations", false), Map("id", "c", "hand", "right", "combinations", true)]
	Ids := (Hand) => KCX_Play(Map("TapHoldKeyDefs", Defs), () => KeyCombinationKeyDefs(Hand).Length)
	AssertEqual("2 1 1", SubStr(Ids(""), 1, 1) . " " . SubStr(Ids("left"), 1, 1) . " " . SubStr(Ids("right"), 1, 1), "every key makes pairs but one the catalogue keeps out")
}
Test("combination slots: a key makes pairs unless the catalogue says otherwise", _KCSL_CatalogueKeys)

_KCSL_KnownHolds() {
	for Known in ["ctrl", "ctrl+shift", "alt_gr", "nav"]
		AssertEqual(1, KeyCombinationHoldIsKnown(Known), Known . " can be held")
	for Unknown in ["", "none", "Ctrl", "copy", "mutated", 5, Map()]
		AssertEqual(0, KeyCombinationHoldIsKnown(Unknown), KCX_Told(Unknown) . " cannot be held")
	; A picker entry is no promise: an unnamed one, or one whose name reads as a
	; number, must not let a value in that is no text or no value at all.
	Odd := [Map("id", "off", "kind", "none", "i18n", ""), Map("id", "", "kind", "modifier", "i18n", ""), Map("id", "5", "kind", "modifier", "i18n", "")]
	KCX_Watch(Map("TapHoldHoldOptions", Odd), _KCSL_OddHolds)
}
_KCSL_OddHolds(*) {
	AssertEqual(1, KeyCombinationHoldIsKnown("5"), "the text the picker offers is a hold")
	AssertEqual(0, KeyCombinationHoldIsKnown(5), "the number is not")
	AssertEqual(0, KeyCombinationHoldIsKnown(""), "no value is no hold")
	AssertEqual(0, KeyCombinationHoldIsKnown("off"), "nor is the picker's way to say none")
}
Test("combination slots: a hold is one the shared picker offers", _KCSL_KnownHolds)

_KCSL_Read(Cache, Section, Warn, Defaults := 0) {
	Read := 0
	Calls := KCX_Watch(KCX_Logs(Map("ManifestFeaturesForSection", Defaults is Array ? Defaults : [])),
		(*) => Read := _KeyCombinationReadSlots(Cache, Section, Warn))
	return { Slots: KCX_Told(Read), Calls: Calls }
}

_KCSL_ReadsTapSlots() {
	global KEY_COMBINATION_TAP_SECTION
	Declared := [Map("id", "caps_lock_then_tab", "default", "copy"), Map("id", "tab_then_space", "default", "paste"),
		Map("id", "space_then_tab", "default", "undo"), Map("id", "win_then_tab", "default", "none")]
	Taps := Map(KEY_COMBINATION_TAP_SECTION, Map("caps_lock_then_tab", "none", "tab_then_space", "no_such_action",
		"left_alt_then_tab", "copy", "left_alt_then_space", 5, "win_then_space", "none", "tab_then_nothing", "copy"))
	Section := KEY_COMBINATION_TAP_SECTION
	Read := _KCSL_Read(Taps, Section, true, Declared)
	AssertEqual("{left_alt_then_tab: 'copy', space_then_tab: 'undo'}", Read.Slots,
		"a declared slot keeps its default until the file empties it or names an unknown action")
	KCX_AssertCalls(["ManifestFeaturesForSection('" . Section . "')",
		"LoggerWarn('KeyCombinations', '[{1}] `'{2}`' holds unknown value `'{3}`' — left empty.', '" . Section . "', 'left_alt_then_space', 5)",
		"LoggerWarn('KeyCombinations', '[{1}] `'{2}`' names no pair of tap-hold keys — ignored.', '" . Section . "', 'tab_then_nothing')",
		"LoggerWarn('KeyCombinations', '[{1}] `'{2}`' holds unknown value `'{3}`' — left empty.', '" . Section . "', 'tab_then_space', 'no_such_action')"],
		Read.Calls, "each refused line is reported")
	Quiet := _KCSL_Read(Taps, Section, false, Declared)
	AssertEqual(Read.Slots, Quiet.Slots, "a planner reads the same slots")
	AssertEqual(1, Quiet.Calls.Length, "and reports nothing again")
	for Absent in [0, Map()]
		AssertEqual("{caps_lock_then_tab: 'copy', space_then_tab: 'undo', tab_then_space: 'paste'}",
			_KCSL_Read(Absent, Section, true, Declared).Slots, "with no section, the declared defaults")
}
Test("combination slots: the tap slots are the file's over the declared defaults", _KCSL_ReadsTapSlots)

_KCSL_ReadsHoldSlots() {
	global KEY_COMBINATION_HOLD_SECTION
	Section := KEY_COMBINATION_HOLD_SECTION
	Holds := Map(Section, Map("caps_lock_then_tab", "ctrl", "tab_then_space", "copy", "win_then_tab", "none"))
	Read := _KCSL_Read(Holds, Section, true, [Map("id", "space_then_tab", "default", "copy")])
	AssertEqual("{caps_lock_then_tab: 'ctrl'}", Read.Slots, "a hold slot has no default and takes no action")
	KCX_AssertCalls(["LoggerWarn('KeyCombinations', '[{1}] `'{2}`' holds unknown value `'{3}`' — left empty.', '" . Section . "', 'tab_then_space', 'copy')"],
		Read.Calls, "the action in a hold slot is reported")
}
Test("combination slots: the hold slots are the file's alone", _KCSL_ReadsHoldSlots)

_KCSL_BootRead() {
	KCX_World(_KCSL_BootReadBody)
}
_KCSL_BootReadBody() {
	global _KeyCombinationScanNames := 0, _KeyCombinationKeysByScanName := 0, KeyCombinationTaps, KeyCombinationHolds
	global KEY_COMBINATION_TAP_SECTION, KEY_COMBINATION_HOLD_SECTION, _KeyCombinationFirstKeys
	Cache := Map(KEY_COMBINATION_TAP_SECTION, Map("caps_lock_then_tab", "copy", "caps_lock_then_x", "copy"),
		KEY_COMBINATION_HOLD_SECTION, Map("tab_then_space", "ctrl", "win_then_space", "nav", "win_then_x", "nav"))
	Calls := KCX_Watch(KCX_Logs(Map("ManifestFeaturesForSection", [], "KeyCombinationChordsReadConfig", 0)),
		(*) => KeyCombinationsReadConfig(Cache))
	AssertEqual("{caps_lock_then_tab: 'copy'}", KCX_Told(KeyCombinationTaps), "the tap slots are in force")
	AssertEqual("{tab_then_space: 'ctrl', win_then_space: 'nav'}", KCX_Told(KeyCombinationHolds), "so are the hold slots")
	AssertEqual("{space: ['tab', 'win'], tab: ['caps_lock']}", KCX_Told(_KeyCombinationFirstKeys),
		"each second key knows its first keys, in catalogue order")
	AssertEqual("SC03A SC138 SC153", _KeyCombinationScanNames["caps_lock"] . " " . _KeyCombinationScanNames["alt_gr"]
		. " " . _KeyCombinationScanNames["delete"], "each key has the name of its scan code")
	AssertEqual("caps_lock alt_gr", _KeyCombinationKeysByScanName["SC03A"] . " " . _KeyCombinationKeysByScanName["SC138"],
		"and is found by it")
	Reports := 0
	for Call in Calls
		Reports += InStr(Call, "names no pair") > 0
	AssertEqual(2, Reports, "the boot reports the refused line of both sections")
	AssertEqual("LoggerInfo('KeyCombinations', 'Key combinations read: {1} tap slot(s), {2} hold slot(s).', 1, 2)",
		Calls[Calls.Length - 1], "the log says how many slots are filled")
	AssertEqual("KeyCombinationChordsReadConfig(" . KCX_Told(Cache) . ")", Calls[Calls.Length], "the chords are read last")
}
Test("combination slots: the boot puts the file's slots in force", _KCSL_BootRead)

_KCSL_SlotTables() {
	Slots := Map("caps_lock_then_tab", "copy")
	AssertEqual("{caps_lock_then_tab: 'copy', tab_then_space: 'paste'}",
		KCX_Told(_KeyCombinationSlotsWith(Slots, "tab_then_space", "paste")), "a slot is filled")
	AssertEqual("{}", KCX_Told(_KeyCombinationSlotsWith(Slots, "caps_lock_then_tab", "none")), "none empties it")
	AssertEqual("{caps_lock_then_tab: 'copy'}", KCX_Told(_KeyCombinationSlotsWith(Slots, "tab_then_space", "none")),
		"emptying an empty slot changes nothing")
	AssertEqual("{caps_lock_then_tab: 'copy'}", KCX_Told(Slots), "the table in force is left alone")
	AssertEqual("{}", KCX_Told(_KeyCombinationIndexFirstKeys(Map("tab_then_tab", "copy"), Map())),
		"a key is never its own first key")
}
Test("combination slots: a slot is set or emptied in a new table", _KCSL_SlotTables)

_KCSL_PublishingSwitchesTheHotkeys() {
	KCX_World(_KCSL_PublishingBody)
}
_KCSL_PublishingBody() {
	global KeyCombinationTaps, _KeyCombinationFirstKeys
	Answer := 0
	Calls := KCX_Watch(Map("KeyCombinationSyncHotkeys", 0),
		(*) => Answer := _KeyCombinationPublishSlots(Map("caps_lock_then_tab", "copy"), Map()))
	AssertEqual(1, Answer, "publishing succeeds")
	KCX_AssertCalls(["KeyCombinationSyncHotkeys()"], Calls, "the pair hotkeys follow at once")
	AssertEqual("copy", KeyCombinationTaps["caps_lock_then_tab"])
	AssertTrue(_KeyCombinationFirstKeys.Has("tab"), "the second key is claimed")
}
Test("combination slots: publishing slots switches the pair hotkeys", _KCSL_PublishingSwitchesTheHotkeys)

; What the registrar is asked for one synchronization.
_KCSL_Sync() {
	Switched := 0, HotIfs := []
	Asked := Map("On", [], "Off", [])
	Calls := KCX_Watch(KCX_Logs(Map("LoggerIsDebugEnabled", true)), (*) => Switched := KeyCombinationSyncHotkeys(
		(Name, State) => Asked[State].Push(Name), (Criterion := "") => HotIfs.Push(Criterion)))
	return { Switched: Switched, On: Asked["On"], Off: Asked["Off"], HotIfs: HotIfs, Calls: Calls }
}

_KCSL_OnlyUsedKeysAreOn() {
	KCX_World(_KCSL_OnlyUsedKeysBody)
}
_KCSL_OnlyUsedKeysBody() {
	global _KeyCombinationHotkeysOn := 0, _KeyCombinationTaken, KeyCombinationChords
	AssertEqual(0, KeyCombinationSyncHotkeys(), "without the hotkey file there is nothing to switch")
	AssertEqual(0, _KeyCombinationHotkeysOn, "and nothing is remembered")
	KCX_Assign(Map("tab_then_caps_lock", "copy"), Map("tab_then_space", "ctrl"))
	Sync := _KCSL_Sync()
	AssertEqual(14, Sync.Switched, "every key of the catalogue is decided once")
	; Caps Lock has 2 variants; Space, a typing key, 17.
	AssertEqual(19, Sync.On.Length, "the two second keys are on")
	AssertEqual("'*SC03A', 'SC03A'", _KCX_Items([Sync.On[18], Sync.On[19]]), "under any modifier and bare")
	AssertEqual(7 * 2 + 5 * 17, Sync.Off.Length, "every other key is off")
	AssertEqual("['IsSet(Features) && KeyCombinationOwnsHotkey()', '']", KCX_Told(Sync.HotIfs),
		"the pair criterion is selected, then left")
	KCX_AssertCalls(["LoggerIsDebugEnabled()",
		"LoggerDebug('KeyCombinations', 'Pair hotkeys switched on {1} key(s): {2} on, {3} off.', 14, 2, 12)"],
		Sync.Calls, "the log counts them")
	Again := _KCSL_Sync()
	AssertEqual("0 0 0 0", Again.Switched . " " . Again.On.Length . " " . Again.Off.Length . " " . Again.Calls.Length,
		"what is already right is not touched, nor logged")
	_KeyCombinationTaken["enter"] := "tab"
	Taken := _KCSL_Sync()
	AssertEqual("1 17 0", Taken.Switched . " " . Taken.On.Length . " " . Taken.Off.Length, "a press a pair took keeps its key on")
	KeyCombinationChords := Map("tab_then_space", "copy")
	AssertEqual(11, _KCSL_Sync().Switched, "a chord may begin or end on any key")
	KeyCombinationChords := unset
	_KeyCombinationTaken.Delete("enter")
	AssertEqual(12, _KCSL_Sync().Off.Length ? _KeyCombinationHotkeysOn.Count - _KCSL_OnCount() : 0, "without it, two keys stay on")
	Quiet := KCX_Watch(KCX_Logs(Map("LoggerIsDebugEnabled", false)), _KCSL_SyncQuietly)
	KCX_AssertCalls(["LoggerIsDebugEnabled()"], Quiet, "without detailed logs nothing is counted")
}
_KCSL_SyncQuietly(*) {
	KCX_Assign(Map(), Map())
	AssertEqual(2, KeyCombinationSyncHotkeys((*) => 0, (*) => 0), "the two keys go off")
}
_KCSL_OnCount() {
	global _KeyCombinationHotkeysOn
	Count := 0
	for , IsOn in _KeyCombinationHotkeysOn
		Count += IsOn
	return Count
}
Test("combination slots: only the keys a pair or a chord can use make the keyboard wait", _KCSL_OnlyUsedKeysAreOn)

_KCSL_HotkeyNames() {
	AssertEqual("['*SC03A', 'SC03A']", KCX_Told(KeyCombinationHotkeyNames("SC03A")), "a key that types nothing")
	for Scan in ["SC001", "SC00F", "SC039", "SC01C", "SC00E", "SC153"]
		AssertEqual(17, KeyCombinationHotkeyNames(Scan).Length, Scan . " types: each chord of modifiers has its hotkey")
}
Test("combination slots: a typing key also has a hotkey per chord of modifiers", _KCSL_HotkeyNames)
