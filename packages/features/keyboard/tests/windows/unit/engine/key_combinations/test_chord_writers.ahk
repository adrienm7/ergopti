; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_chord_writers.ahk

; ==============================================================================
; MODULE: Key Chord Writers
; DESCRIPTION:
; Setting a pair's chord, the delay and the symmetry of the chords, and copying
; every tap into its chord: the rows each one asks of config.toml, the state in
; force once they are written, and the prompt that asks for the delay. A delay
; the user typed wrong is told to them and changes nothing.
; ==============================================================================

#Requires AutoHotkey v2.0

_KCHW_Doors(Others := 0) {
	Answers := Map("ConfigCommitUpdates", (Path, Updates, Context, WriterFn, NotifyFn, PublishFn) => PublishFn.Call(),
		"MenuFollowLiveChange", 1, "LoggerInfo", 0, "LoggerWarn", 0, "KeyCombinationSyncHotkeys", 0,
		"ManifestSparseOperation", (Key, Value) => { Path: Key, Value: Value })
	for Name, Answer in (Others is Map ? Others : Map())
		Answers[Name] := Answer
	return Answers
}
_KCHW_Applied(Count, DelayMs, Symmetric, Rebuild := "0") {
	return " KeyCombinationSyncHotkeys() LoggerInfo('KeyCombinations', 'Key chords applied live: {1} chord(s), {2} ms, symmetric={3}.', "
		. Count . ", " . DelayMs . ", " . Symmetric . ") MenuFollowLiveChange('KeyCombinations', " . Rebuild . ")"
}
_KCHW_InForce() {
	global KeyCombinationChords, KeyCombinationChordConfig
	return KCX_Told(KeyCombinationChords) . " " . KCX_Told(KeyCombinationChordConfig)
}

_KCHW_SetsAChord() {
	KCX_World(_KCHW_SetsAChordBody)
}
_KCHW_SetsAChordBody() {
	global ConfigurationFile := "live.toml", KeyCombinationChordConfig := KeyCombinationChordSettings(100, 1)
	Say := (Action) => " | LoggerInfo('KeyCombinations', 'Pair `'{1}`' chord → `'{2}`'.', 'caps_lock_then_tab', '" . Action . "')"
	Row := "[{Key: 'combo', Section: 'mod_combos.config.tab_then_caps_lock', Value: 'copy'}], "
	Context := "'the chord of key combination `'caps_lock_then_tab`'', 0, 0, <function>)"
	Settings := " {combo_symmetric: 1, simultaneous_threshold_ms: 100}"
	AssertEqual("0" . Say("copy") . " ConfigCommitUpdates('live.toml', " . Row . Context,
		KCX_Play(_KCHW_Doors(Map("ConfigCommitUpdates", false)), SetKeyCombinationChord.Bind("caps_lock_then_tab", "copy")), "a refused write")
	AssertEqual("{}" . Settings, _KCHW_InForce(), "changes nothing")
	AssertEqual("1" . Say("copy") . " ConfigCommitUpdates('live.toml', " . Row . Context . _KCHW_Applied(1, 100, 1),
		KCX_Play(_KCHW_Doors(), SetKeyCombinationChord.Bind("caps_lock_then_tab", "copy")), "the order that owns the chord stores it")
	AssertEqual("{tab_then_caps_lock: 'copy'}" . Settings, _KCHW_InForce())
	AssertEqual("1" . Say("none") . " ConfigCommitUpdates('other.toml', [{Delete: 1, Key: 'combo', Section: 'mod_combos.config.tab_then_caps_lock'}], "
		. Context . _KCHW_Applied(0, 100, 1, "'mine'"),
		KCX_Play(_KCHW_Doors(), SetKeyCombinationChord.Bind("caps_lock_then_tab", "none", "other.toml", "mine")), "none removes it")
	AssertEqual("{}" . Settings, _KCHW_InForce())
}
Test("key chord writers: a chord is stored under the order that owns it", _KCHW_SetsAChord)

_KCHW_FlipsTheSymmetry() {
	KCX_World(_KCHW_FlipsTheSymmetryBody)
}
_KCHW_FlipsTheSymmetryBody() {
	global ConfigurationFile := "live.toml", KeyCombinationChords := Map("tab_then_caps_lock", "copy")
	for Symmetric in [1, 0]
		AssertEqual("1 | ManifestSparseOperation('mod_combos.symmetric', " . Symmetric . ") ConfigCommitUpdates('live.toml', [{Path: 'mod_combos.symmetric', Value: "
			. Symmetric . "}], 'the symmetry of the key chords', 0, 0, <function>)" . _KCHW_Applied(1, 100, Symmetric),
			KCX_Play(_KCHW_Doors(), KeyCombinationChordToggleSymmetric), "flipped to " . Symmetric)
	Told := KCX_Play(_KCHW_Doors(), KeyCombinationChordToggleSymmetric.Bind("other.toml", "mine"))
	AssertTrue(InStr(Told, "ConfigCommitUpdates('other.toml'") && InStr(Told, "'KeyCombinations', 'mine')"), "with the file and the rebuild given")
}
Test("key chord writers: the symmetry is flipped and keeps the delay", _KCHW_FlipsTheSymmetry)

_KCHW_CommitsADelay() {
	KCX_World(_KCHW_CommitsADelayBody)
}
_KCHW_CommitsADelayBody() {
	global ConfigurationFile := "live.toml", KeyCombinationChords := Map("tab_then_caps_lock", "copy")
	Key := ConfigKey.MOD_COMBOS_SIMULTANEOUS_THRESHOLD_MS
	Default := ManifestDefaultFor(Key)
	for Typed, Delay in Map("150", 150, " 90 ", 90, "", Default)
		AssertEqual("1 | ManifestSparseOperation('" . Key . "', " . Delay . ") ConfigCommitUpdates('live.toml', [{Path: '" . Key . "', Value: "
			. Delay . "}], 'the delay of the key chords', 0, 0, <function>)" . _KCHW_Applied(1, Delay, 0),
			KCX_Play(_KCHW_Doors(), KeyCombinationChordCommitDelay.Bind(Typed)), "« " . Typed . " »")
	Told := KCX_Play(_KCHW_Doors(), KeyCombinationChordCommitDelay.Bind("70", "other.toml", "mine"))
	AssertTrue(InStr(Told, "ConfigCommitUpdates('other.toml'") && InStr(Told, "'KeyCombinations', 'mine')"), "with the file and the rebuild given")
	Before := _KCHW_InForce()
	for Typed in ["soon", "0", "-5", "1.5"] {
		Told := KCX_Play(_KCHW_Doors(Map("ValueCheckShowRefusal", 0)), KeyCombinationChordCommitDelay.Bind(Typed))
		AssertEqual(1, InStr(Told, "0 | ValueCheckShowRefusal('" . Key . "', {"), "« " . Typed . " » is refused to the user: " . Told)
		AssertTrue(InStr(Told, "}, '" . Typed . "')") > 0, "with what was typed: " . Told)
		AssertEqual(Before, _KCHW_InForce(), "and changes nothing")
	}
}
Test("key chord writers: a delay is stored when it is a whole number of milliseconds", _KCHW_CommitsADelay)

_KCHW_AsksForTheDelay() {
	KCX_World(_KCHW_AsksForTheDelayBody)
}
_KCHW_AsksForTheDelayBody() {
	global KeyCombinationChordConfig := KeyCombinationChordSettings(120, 0)
	Asked := "Ui_InputBox('" . StrReplace(t("menu.tapholds.simultaneous_dialog_prompt"), "%d", ManifestDefaultFor(ConfigKey.MOD_COMBOS_SIMULTANEOUS_THRESHOLD_MS))
		. "', '" . t("menu.tapholds.simultaneous_dialog_title") . "', 'w420 h220', 120)"
	Doors := (Result) => Map("Ui_InputBox", { Result: Result, Value: " 150 " }, "KeyCombinationChordCommitDelay", "stored")
	AssertEqual("'stored' | " . Asked . " KeyCombinationChordCommitDelay('150')",
		KCX_Play(Doors("OK"), KeyCombinationChordPromptDelay), "the prompt opens on the delay in force and names the default")
	AssertEqual("0 | " . Asked, KCX_Play(Doors("Cancel"), KeyCombinationChordPromptDelay), "a canceled prompt stores nothing")
	Rows := KeyCombinationChordTimingRows()
	AssertEqual(1, Rows.Length, "one row")
	AssertEqual(StrReplace(t("menu.tapholds.simultaneous_title"), "%s", "120 ms"), Rows[1]["label"], "it shows the delay in force")
	AssertEqual("'' | KeyCombinationChordPromptDelay()", KCX_Play(Map("KeyCombinationChordPromptDelay", ""), () => Rows[1]["action"].Call("item", 1)),
		"and opens the prompt")
}
Test("key chord writers: the menu shows the delay and asks for another", _KCHW_AsksForTheDelay)

_KCHW_PlansTheCopy() {
	KCX_World(_KCHW_PlansTheCopyBody)
}
_KCHW_PlansTheCopyBody() {
	Source := '[shortcuts.key_combination_taps]`ncaps_lock_then_tab = "copy"`nwin_then_enter = "no_such_action"`ntab_then_space = "one_shot_shift"`nalt_gr_then_tab = "copy"`n'
		. '[mod_combos.config.win_then_tab]`ncombo = "copy"`n[mod_combos.config.win_then_space]`nother = 1`n[mod_combos.config.tab_then_tab]`ncombo = "copy"`n'
	Told := KCX_Play(_KCHW_Doors(Map("ManifestFeaturesForSection", [])), KeyCombinationChordCopyRows.Bind(ConfigTomlDecodeSnapshot(Source)))
	AssertEqual("[{Key: 'combo', Section: 'mod_combos.config.caps_lock_then_tab', Value: 'copy'}, {Delete: 1, Key: 'combo', Section: 'mod_combos.config.win_then_tab'}]"
		. " | ManifestFeaturesForSection('shortcuts.key_combination_taps') LoggerWarn('KeyCombinations', 'Pair `'{1}`' tap `'{2}`' cannot run as a chord — its chord is left as it is.', 'tab_then_space', 'one_shot_shift')",
		Told, "each chord takes its tap, but AltGr's pairs and a tap no chord can run")
	Every := KCX_Play(_KCHW_Doors(Map("ManifestFeaturesForSection", [])), KeyCombinationChordCopyRows.Bind(ConfigTomlDecodeSnapshot(Source), (*) => true))
	AssertTrue(InStr(Every, "alt_gr_then_tab") && !InStr(Every, "tab_then_tab"), "a given rule may allow AltGr's, never a key with itself: " . Every)
}
Test("key chord writers: a copy plans one row per chord that changes", _KCHW_PlansTheCopy)

_KCHW_CopiesTheTaps() {
	KCX_World(_KCHW_CopiesTheTapsBody)
}
_KCHW_CopiesTheTapsBody() {
	global ConfigurationFile := A_Temp . "\ergopti_kchw_absent_" . ProcessExist() . ".toml", KeyCombinationChords
	KeyCombinationChords := Map("win_then_tab", "paste", "tab_then_enter", "undo")
	Rows := [{ Section: "mod_combos.config.caps_lock_then_tab", Key: "combo", Value: "copy" },
		{ Section: "mod_combos.config.win_then_tab", Key: "combo", Delete: 1 }, { Section: "mod_combos.config.win_then_space", Key: "combo", Delete: 1 }]
	Commit(Path, Context, BuildFn) {
		Plan := BuildFn.Call()
		if Plan.HasOwnProp("noop")
			return Plan.noop
		AssertEqual(KCX_Told(Rows), KCX_Told(Plan.updates), "the rows are the plan's")
		return Plan.publish.Call()
	}
	Doors := _KCHW_Doors(Map("ConfigCommitBuilt", Commit, "KeyCombinationChordCopyRows", (*) => Rows))
	Asked := "ConfigCommitBuilt('" . ConfigurationFile . "', 'the copy of the key combination taps into their chords', <function>) KeyCombinationChordCopyRows("
	Told := KCX_Play(Doors, KeyCombinationCopyTapsToChords)
	AssertEqual(1, InStr(Told, "1 | " . Asked . KCX_Told(ConfigTomlDecodeSnapshot("")) . ", 0)"), "an absent file is read as an empty one: " . Told)
	AssertEqual(" KeyCombinationSyncHotkeys() LoggerInfo('KeyCombinations', '{1} chord slot(s) copied from their tap, live.', 3) MenuFollowLiveChange('KeyCombinations', 0)",
		SubStr(Told, InStr(Told, " KeyCombinationSyncHotkeys()")), "the copy is live, then shown")
	AssertEqual("{caps_lock_then_tab: 'copy', tab_then_enter: 'undo'}", KCX_Told(KeyCombinationChords), "the other chords stay")
	Rows := []
	Told := KCX_Play(Doors, KeyCombinationCopyTapsToChords.Bind("", "mine", "allowed"))
	AssertEqual(", 'allowed') LoggerInfo('KeyCombinations', 'Every chord already runs its pair`'s tap: nothing to copy.')",
		SubStr(Told, InStr(Told, ", 'allowed')")), "a copy with nothing to change says so and rebuilds nothing")
	AssertEqual("1", SubStr(Told, 1, 1), "and is no failure")
	Doors["ConfigCommitBuilt"] := false
	AssertEqual("0 | ConfigCommitBuilt('other.toml', 'the copy of the key combination taps into their chords', <function>)",
		KCX_Play(Doors, KeyCombinationCopyTapsToChords.Bind("other.toml")), "a refused write is told")
}
Test("key chord writers: the copy of the taps is one write, live once written", _KCHW_CopiesTheTaps)
