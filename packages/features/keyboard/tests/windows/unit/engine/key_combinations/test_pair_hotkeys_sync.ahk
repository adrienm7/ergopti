; tests/unit/keyboard/engine/key_combinations/test_pair_hotkeys_sync.ahk

; ==============================================================================
; MODULE: Key-combination pair hotkeys are On only where a pair needs them
; DESCRIPTION:
; Every enabled #HotIf variant makes AutoHotkey's hook wait for the script
; thread on each press of its key. The pair hotkeys of combination_keys.ahk sat
; on Space, Tab, Enter, Backspace, Escape and Delete with their criterion
; always enabled, so with the Shortcuts feature on every keystroke of those keys
; waited, and typing lagged while the thread was busy (1.1.5). They are now
; switched On only for the second key of a configured pair, for every key while
; a chord is configured, and for a press already taken.
; ==============================================================================

#Requires AutoHotkey v2.0

; Run the sync against recording ports. Returns Map(name -> last state) and
; whether HotIf was reset after selecting the criterion.
_PHS_Sync(FirstKeys, Chords := 0, Taken := 0) {
	global _KeyCombinationHotkeysOn, _KeyCombinationKeysByScanName, _KeyCombinationFirstKeys
	global _KeyCombinationTaken, KeyCombinationChords
	Saved := { On: _KeyCombinationHotkeysOn, Keys: _KeyCombinationKeysByScanName, Firsts: _KeyCombinationFirstKeys,
		Taken: _KeyCombinationTaken, Chords: KeyCombinationChords }
	State := Map(), Criteria := []
	_KeyCombinationHotkeysOn := Map()
	_KeyCombinationKeysByScanName := Map("SC039", "space", "SC00F", "tab", "SC038", "left_alt", "SC03A", "caps_lock")
	_KeyCombinationFirstKeys := FirstKeys
	_KeyCombinationTaken := IsObject(Taken) ? Taken : Map()
	KeyCombinationChords := IsObject(Chords) ? Chords : Map()
	try {
		KeyCombinationSyncHotkeys((Name, Value) => State[Name] := Value, (Criterion := "") => Criteria.Push(Criterion))
		return { State: State, Criteria: Criteria }
	} finally {
		_KeyCombinationHotkeysOn := Saved.On
		_KeyCombinationKeysByScanName := Saved.Keys
		_KeyCombinationFirstKeys := Saved.Firsts
		_KeyCombinationTaken := Saved.Taken
		KeyCombinationChords := Saved.Chords
	}
}

_PHS_OnlyPairSecondKeysStayOn() {
	; The recommended pairs end on LAlt and CapsLock.
	R := _PHS_Sync(Map("left_alt", ["alt_gr"], "caps_lock", ["alt_gr", "left_alt"]))
	AssertEqual("Off", R.State["SC039"], "Space carries no pair: its criterion must not run on every keystroke")
	AssertEqual("Off", R.State["^+SC039"], "nor under any chord")
	AssertEqual("Off", R.State["*SC00F"], "Tab carries no pair either")
	AssertEqual("On", R.State["SC038"], "LAlt ends a pair")
	AssertEqual("On", R.State["*SC03A"], "CapsLock ends a pair")
	AssertEqual(KEY_COMBINATION_HOTKEY_CRITERION, R.Criteria[1], "the static variants are selected by their criterion")
	AssertEqual("", R.Criteria[-1], "HotIf is reset afterwards")
	AssertEqual("On", _PHS_Sync(Map(), Map("space_then_tab", "x")).State["SC039"], "a configured chord can claim every key")
	AssertEqual("On", _PHS_Sync(Map(), 0, Map("space", "left_alt")).State["SC039"], "a press already taken keeps its hotkeys")
}
Test("key combinations: pair hotkeys are On only where a pair, a chord or a taken press needs them (combination-hotkeys-off)",
	_PHS_OnlyPairSecondKeysStayOn)

; The names the sync switches must be exactly the static declarations under
; the criterion, or a key would keep an enabled variant it cannot switch off.
_PHS_NamesMatchTheDeclarations() {
	; The whole driver, so a move of combination_keys.ahk does not break the read.
	Src := _DriverSourceConcat()
	Start := InStr(Src, "#HotIf " . _DriverHotkeyCriterion(KEY_COMBINATION_HOTKEY_CRITERION.Name))
	AssertTrue(Start > 0, "the driver declares its pair hotkeys under KEY_COMBINATION_HOTKEY_CRITERION")
	Block := SubStr(Src, Start, InStr(Src, "{", , Start) - Start)
	Declared := Map()
	Pos := 1
	while RegExMatch(Block, "m)^([*^!+#]*SC[0-9A-F]{3})::", &M, Pos) {
		Declared[M[1]] := true
		Pos := M.Pos + M.Len
	}
	Expected := Map()
	for ScanName in ["SC001", "SC00F", "SC039", "SC01C", "SC00E", "SC153", "SC03A", "SC02A", "SC01D", "SC15B",
			"SC038", "SC138", "SC11D", "SC036"]
		for _, Name in KeyCombinationHotkeyNames(ScanName)
			Expected[Name] := true
	AssertEqual(Declared.Count, Expected.Count, "as many switched names as declarations")
	for Name in Declared
		AssertTrue(Expected.Has(Name), Name . " is declared but never switched")
}
Test("key combinations: the switched names are exactly the static pair hotkeys (combination-hotkeys-off)",
	_PHS_NamesMatchTheDeclarations)
