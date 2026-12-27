; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_combination_writers.ahk

; ==============================================================================
; MODULE: Key Combination Writers
; DESCRIPTION:
; Setting, clearing and copying the slots of a pair: which rows of config.toml
; each choice asks for, under which name a failure is told, and what is in force
; once the file is written. A refused write must leave the keyboard exactly as
; it was, and a pair or a value the driver does not know is never written.
; ==============================================================================

#Requires AutoHotkey v2.0

; The configuration door: writes nothing, publishes as the real one does.
_KCWR_Commit(Path, Updates, Context, WriterFn, NotifyFn, PublishFn) {
	PublishFn.Call()
	return true
}
_KCWR_Doors(Others := 0) {
	Answers := Map("ConfigCommitUpdates", _KCWR_Commit, "MenuFollowLiveChange", 1, "LoggerInfo", 0,
		"KeyCombinationSyncHotkeys", 0)
	for Name, Answer in (Others is Map ? Others : Map())
		Answers[Name] := Answer
	return Answers
}
; The three slot tables in force.
_KCWR_InForce() {
	global KeyCombinationTaps, KeyCombinationHolds, KeyCombinationChords
	return KCX_Told(KeyCombinationTaps) . " " . KCX_Told(KeyCombinationHolds) . " " . KCX_Told(KeyCombinationChords)
}

; The assignment owner of the shared picker, which stores the tap itself.
_KCWR_Assign(Target, Scope, Section, PairId, ActionName) {
	Slots := %Target%.Clone(), Slots[PairId] := ActionName
	%Target% := Slots
	return true
}
_KCWR_SetsATap() {
	KCX_World(_KCWR_SetsATapBody)
}
_KCWR_SetsATapBody() {
	global KEY_COMBINATION_TAP_SECTION
	Asked := "GestureAssignConfiguredAction(<VarRef>, 'combination', '" . KEY_COMBINATION_TAP_SECTION . "', 'caps_lock_then_tab', "
	Told := KCX_Play(_KCWR_Doors(Map("GestureAssignConfiguredAction", _KCWR_Assign)), SetKeyCombinationTap.Bind("caps_lock_then_tab", "copy"))
	AssertEqual("1 | " . Asked . "'copy') KeyCombinationSyncHotkeys() LoggerInfo('KeyCombinations', 'Pair `'{1}`' tap → `'{2}`', live.', 'caps_lock_then_tab', 'copy')"
		. " MenuFollowLiveChange('KeyCombinations', 0)", Told, "the picked action is stored, live, then shown by the tray")
	AssertEqual("{caps_lock_then_tab: 'copy'} {} {}", _KCWR_InForce())
	KCX_Play(_KCWR_Doors(Map("GestureAssignConfiguredAction", _KCWR_Assign)), SetKeyCombinationTap.Bind("caps_lock_then_tab", "none"))
	AssertEqual("{} {} {}", _KCWR_InForce(), "none leaves no slot, so the second key is its own again")
	AssertEqual("0 | " . Asked . "'copy')", KCX_Play(_KCWR_Doors(Map("GestureAssignConfiguredAction", false)),
		SetKeyCombinationTap.Bind("caps_lock_then_tab", "copy")), "a refused assignment changes and rebuilds nothing")
}
Test("combination writers: a pair's tap is stored and live at once", _KCWR_SetsATap)

_KCWR_UnknownNamesAreRefused() {
	global KEY_COMBINATION_NONE
	for Fn, Arguments in Map(SetKeyCombinationTap, ["tab_then_x", "copy"], SetKeyCombinationHold, ["tab_then_x", "ctrl"],
			ClearKeyCombination, ["tab_then_x"], KeyCombinationShowHoldPicker, ["tab_then_x", "Tab + X"])
		KCX_AssertCalls([], KCX_Watch(_KCWR_Doors(), _KCWR_Refuses.Bind(Fn, Arguments, "Unknown key combination. [tab_then_x]")), Fn.Name)
	_KCWR_Refuses(SetKeyCombinationHold, ["caps_lock_then_tab", "copy"], "Unknown key combination hold. [copy]")
	_KCWR_Refuses(SetKeyCombinationChord, ["caps_lock_then_alt_gr", "copy"], "This key combination cannot hold a chord. [caps_lock_then_alt_gr]")
	for Action in ["one_shot_shift", "no_such_action"]
		_KCWR_Refuses(SetKeyCombinationChord, ["caps_lock_then_tab", Action], "This action cannot be a chord. [" . Action . "]")
	_KCWR_Refuses(KeyCombinationOpenPicker, ["caps_lock_then_tab", "Caps + Tab", "Tap"], "A key pair has no such slot. [Tap]")
	_KCWR_Refuses(KeyCombinationRows, ["both"], "A key combination list is one hand's. [both]")
}
_KCWR_Refuses(Fn, Arguments, Message, *) {
	AssertEqual("ValueError of " . Fn.Name . ": " . Message, KCX_Raised(Fn, Arguments*))
}
Test("combination writers: an unknown pair, hold, action or slot is refused by name", _KCWR_UnknownNamesAreRefused)

_KCWR_SetsAHold() {
	KCX_World(_KCWR_SetsAHoldBody)
}
_KCWR_SetsAHoldBody() {
	global ConfigurationFile := "live.toml", KEY_COMBINATION_HOLD_SECTION
	Row := "[{Key: 'caps_lock_then_tab', Section: '" . KEY_COMBINATION_HOLD_SECTION . "', "
	Removed := "[{Delete: 1, " . SubStr(Row, 3, StrLen(Row) - 4) . "}], "
	Asked := "'the hold of key combination `'caps_lock_then_tab`'', 0, 0, <function>)"
	Live := " KeyCombinationSyncHotkeys() LoggerInfo('KeyCombinations', 'Pair `'{1}`' hold → `'{2}`', live.', 'caps_lock_then_tab', '"
	AssertEqual("1 | ConfigCommitUpdates('live.toml', " . Row . "Value: 'ctrl'}], " . Asked . Live . "ctrl') MenuFollowLiveChange('KeyCombinations', 0)",
		KCX_Play(_KCWR_Doors(), SetKeyCombinationHold.Bind("caps_lock_then_tab", "ctrl")), "a hold is written to the live file")
	AssertEqual("{} {caps_lock_then_tab: 'ctrl'} {}", _KCWR_InForce())
	AssertEqual("0 | ConfigCommitUpdates('live.toml', " . Row . "Value: 'nav'}], " . Asked,
		KCX_Play(_KCWR_Doors(Map("ConfigCommitUpdates", false)), SetKeyCombinationHold.Bind("caps_lock_then_tab", "nav")), "a refused write")
	AssertEqual("{} {caps_lock_then_tab: 'ctrl'} {}", _KCWR_InForce(), "leaves the hold in force")
	AssertEqual("1 | ConfigCommitUpdates('other.toml', " . Removed . Asked . Live . "none') MenuFollowLiveChange('KeyCombinations', 'mine')",
		KCX_Play(_KCWR_Doors(), SetKeyCombinationHold.Bind("caps_lock_then_tab", "none", "other.toml", "mine")),
		"none removes the row, from the file given and with the rebuild given")
	AssertEqual("{} {} {}", _KCWR_InForce())
}
Test("combination writers: a pair's hold is written, or removed for none", _KCWR_SetsAHold)

_KCWR_ClearsAPair() {
	KCX_World(_KCWR_ClearsAPairBody)
}
_KCWR_ClearsAPairBody() {
	global ConfigurationFile := "live.toml", KEY_COMBINATION_HOLD_SECTION, KEY_COMBINATION_TAP_SECTION
	global KeyCombinationChordConfig := KeyCombinationChordSettings(100, 1)
	global _KeyCombinationChordPolicy, _KeyCombinationChordFirsts
	Fill() {
		KCX_Assign(Map("caps_lock_then_tab", "copy", "tab_then_space", "paste"), Map("caps_lock_then_tab", "ctrl"))
		_KeyCombinationChordsSwap(_KeyCombinationChordsCandidate(Map("tab_then_caps_lock", "copy"), KeyCombinationChordConfig))
	}
	Fill()
	AssertEqual("caps_lock tab", (_KeyCombinationChordFirsts.Has("caps_lock") ? "caps_lock " : "") . (_KeyCombinationChordFirsts.Has("tab") ? "tab" : ""))
	Rows := "[{Delete: 1, Key: 'caps_lock_then_tab', Section: '" . KEY_COMBINATION_TAP_SECTION . "'}, {Delete: 1, Key: 'caps_lock_then_tab', Section: '"
		. KEY_COMBINATION_HOLD_SECTION . "'}, {Delete: 1, Key: 'combo', Section: 'mod_combos.config.tab_then_caps_lock'}]"
	Asked := ", " . Rows . ", 'key combination `'caps_lock_then_tab`'', 0, 0, <Publish>)"
	Doors := _KCWR_Doors(Map("ManifestFindEntryByPath", 0, "ConfigCommitUpdates", false))
	Before := _KCWR_InForce()
	AssertEqual("0 | ManifestFindEntryByPath('" . KEY_COMBINATION_TAP_SECTION . ".caps_lock_then_tab') ConfigCommitUpdates('live.toml'" . Asked,
		KCX_Play(Doors, ClearKeyCombination.Bind("caps_lock_then_tab")), "the three slots go in one write, the chord under the order that owns it")
	AssertEqual(Before, _KCWR_InForce(), "a refused write clears nothing")
	Doors["ConfigCommitUpdates"] := (Path, Updates, Context, WriterFn, NotifyFn, PublishFn) => PublishFn.Call() == 1
	Told := KCX_Play(Doors, ClearKeyCombination.Bind("caps_lock_then_tab", "other.toml", "mine"))
	AssertEqual("1 | ManifestFindEntryByPath('" . KEY_COMBINATION_TAP_SECTION . ".caps_lock_then_tab') ConfigCommitUpdates('other.toml'" . Asked
		. " KeyCombinationSyncHotkeys() KeyCombinationSyncHotkeys() LoggerInfo('KeyCombinations', 'Pair `'{1}`' cleared, live.', 'caps_lock_then_tab')"
		. " MenuFollowLiveChange('KeyCombinations', 'mine')", Told, "once written, the pair is cleared at once")
	AssertEqual("{tab_then_space: 'paste'} {} {}", _KCWR_InForce(), "the other pairs stay")
	AssertEqual("0 0", _KeyCombinationChordPolicy . " " . _KeyCombinationChordFirsts.Count, "no key waits for the chord any more")
}
Test("combination writers: clearing a pair empties its three slots in one write", _KCWR_ClearsAPair)

_KCWR_TapRowFollowsTheManifest() {
	global KEY_COMBINATION_TAP_SECTION
	Path := KEY_COMBINATION_TAP_SECTION . ".caps_lock_then_tab"
	Clear := KeyCombinationTapClearRow.Bind("caps_lock_then_tab")
	AssertEqual("'sparse' | ManifestFindEntryByPath('" . Path . "') ManifestSparseOperation('" . Path . "', 'none')",
		KCX_Play(Map("ManifestFindEntryByPath", Map("id", 1), "ManifestSparseOperation", "sparse"), Clear), "a declared slot is set to none")
	AssertEqual("{Delete: 1, Key: 'caps_lock_then_tab', Section: '" . KEY_COMBINATION_TAP_SECTION . "'} | ManifestFindEntryByPath('" . Path . "')",
		KCX_Play(Map("ManifestFindEntryByPath", 0, "ManifestSparseOperation", "sparse"), Clear), "any other is removed")
}
Test("combination writers: an emptied tap goes back to what the manifest declares", _KCWR_TapRowFollowsTheManifest)

_KCWR_ScopeIsAppliedLive() {
	KCX_World(_KCWR_ScopeIsAppliedBody)
}
_KCWR_ScopeIsAppliedBody() {
	global ConfigurationFile := "live.toml"
	Committed := Map("status", "committed"), Refused := Map("status", "refused")
	Asked := "ConfigScopeCommitLive('key_combinations', 'clear', <function>, <_KeyCombinationScopeState>, "
	Shown := " LoggerInfo('KeyCombinations', 'Key combinations scope `'{1}`' applied live, without a reload.', 'clear') MenuFollowLiveChange('KeyCombinations', "
	AssertEqual("{status: 'committed'} | " . Asked . "{})" . Shown . "0)",
		KCX_Play(_KCWR_Doors(Map("ConfigScopeCommitLive", Committed)), KeyCombinationsApplyScope.Bind("clear")), "a committed scope is shown by the tray")
	AssertEqual("{status: 'committed'} | " . Asked . "{path: 'other.toml', rebuild: 'mine'})" . Shown . "'mine')",
		KCX_Play(_KCWR_Doors(Map("ConfigScopeCommitLive", Committed)),
			KeyCombinationsApplyScope.Bind("clear", Map("path", "other.toml", "rebuild", "mine"))), "with the rebuild given")
	AssertEqual("{status: 'refused'} | " . Asked . "{})",
		KCX_Play(_KCWR_Doors(Map("ConfigScopeCommitLive", Refused)), KeyCombinationsApplyScope.Bind("clear")), "a refused one is not")
	; The rows are read from the file the scope names.
	for Options, Path in Map(Map("path", "other.toml"), "other.toml", Map(), "live.toml") {
		Run := KeyCombinationsApplyScope.Bind("clear", Options)
		AssertTrue(InStr(KCX_Play(_KCWR_Doors(Map("ConfigScopeCommitLive", (Scope, Mode, Operations, Args*) => (Operations.Call(), Refused),
			"KeyCombinationScopedOperations", 0)), Run), " KeyCombinationScopedOperations('clear', '" . Path . "')") > 0, "read from " . Path)
	}
}
Test("combination writers: a scope is applied live and only when it was written", _KCWR_ScopeIsAppliedLive)
