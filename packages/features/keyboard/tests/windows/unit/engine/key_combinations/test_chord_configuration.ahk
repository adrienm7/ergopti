; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_chord_configuration.ahk

; ==============================================================================
; MODULE: Key Chord Configuration
; DESCRIPTION:
; What config.toml may say of the chords of two keys struck together: their
; delay, their symmetry, the private switch and the action of each pair. A bad
; value falls back to the declared one and says so in the log; it never lets a
; key wait for a chord that cannot run.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/core/report_child.ahk

_KCCF_Settings() {
	AssertEqual("{combo_symmetric: 1, simultaneous_threshold_ms: 87}", KCX_Told(KeyCombinationChordSettings(87, 1)))
	for Bad in [2, "1", 1.0]
		AssertEqual("ValueError of KeyCombinationChordSettings: The chord symmetry must be an exact boolean. [" . Bad . "]",
			KCX_Raised(KeyCombinationChordSettings, 87, Bad), KCX_Told(Bad))
	AssertEqual("ValueError of KeyCombinationChordSettings: The chord symmetry must be an exact boolean. [Map]",
		KCX_Raised(KeyCombinationChordSettings, 87, Map()), "an object is named by its type")
}
Test("key chord configuration: the symmetry is exactly true or false", _KCCF_Settings)

_KCCF_Row(Id, First, Second) => Map("id", Id, "first", First, "second", Second)
_KCCF_PolicyRefusals() {
	Good := _KCCF_Row("a_b", "a", "b"), Settings := KeyCombinationChordSettings(100, 1)
	New := "of KeyCombinationChordPolicy.Prototype.__New: "
	for Arguments in [[0, Map(), Settings], [[Good], 0, Settings], [[Good], Map(), 0]]
		AssertEqual("TypeError " . New . "A chord policy requires its declared catalogue, slots and settings.",
			KCX_Raised(KeyCombinationChordPolicy, Arguments*), KCX_Told(Arguments))
	for Bad in [0, Map(), _KCCF_Row(1, "a", "b"), _KCCF_Row("a_b", "", "b"), _KCCF_Row("a_b", "a", "B"),
			_KCCF_Row("a_a", "a", "a"), _KCCF_Row("a`tb", "a", "b"), _KCCF_Row("a_b", "a", "b`n"), _KCCF_Row("a_b", "1a", "b")]
		AssertEqual("ValueError " . New . "A chord catalogue requires distinct pairs.",
			KCX_Raised(KeyCombinationChordPolicy, [Bad], Map(), Settings), KCX_Told(Bad))
	AssertEqual("ValueError " . New . "A chord catalogue requires distinct pairs.",
		KCX_Raised(KeyCombinationChordPolicy, [Good, _KCCF_Row("a_b", "a", "c")], Map(), Settings), "an id given twice")
	AssertEqual("ValueError " . New . "A chord catalogue holds a duplicate direction. [again]",
		KCX_Raised(KeyCombinationChordPolicy, [Good, _KCCF_Row("again", "a", "b")], Map(), Settings), "a direction given twice")
	for Bad in ["Copy", "", 5]
		AssertEqual("ValueError " . New . "A chord action must already be validated. [a_b]",
			KCX_Raised(KeyCombinationChordPolicy, [Good], Map("a_b", Bad), Settings), KCX_Told(Bad))
}
Test("key chord configuration: a broken catalogue is refused by name", _KCCF_PolicyRefusals)

_KCCF_PolicyChooses() {
	Pairs := [_KCCF_Row("a_b", "a", "b"), _KCCF_Row("b_a", "b", "a"), _KCCF_Row("a_c", "a", "c")]
	Chords := Map("a_b", "copy", "b_a", "paste", "a_c", "none")
	Each := KeyCombinationChordPolicy(Pairs, Chords, KeyCombinationChordSettings(100, 0))
	Shared := KeyCombinationChordPolicy(Pairs, Chords, KeyCombinationChordSettings(100, 1))
	AssertEqual("{action: 'paste', binding: 'combination__b_a', first: 'b', pair_id: 'b_a', second: 'a'}",
		KCX_Told(Each.Choose("b", "a", 0)), "each order has its own chord")
	AssertEqual("{action: 'copy', binding: 'combination__a_b', first: 'b', pair_id: 'a_b', second: 'a'}",
		KCX_Told(Shared.Choose("b", "a", 100)), "under symmetry the earlier order answers for both, up to the delay")
	AssertEqual("a_b a_b a_c", Shared.CanonicalPair("a_b") . " " . Shared.CanonicalPair("b_a") . " " . Shared.CanonicalPair("a_c"))
	AssertEqual("", Shared.CanonicalPair("c_a"), "an unknown pair has no owner")
	AssertEqual("{action: 'copy', first: 'a', id: 'a_b', second: 'b'}", KCX_Told(Shared.Canonical["b_a"]), "the owner's row names its own keys")
	for Row in [["a", "b", 101], ["a", "b", -1], ["a", "b", "5"], ["a", "b", Map()], ["a", "c", 5], ["c", "a", 5], ["a", 5, 5], [5, "b", 5], [Map(), "b", 5], ["a", Map(), 5]]
		AssertEqual(0, Shared.Choose(Row*), KCX_Told(Row) . " selects no chord")
}
Test("key chord configuration: a chord is chosen by its order, its delay and the symmetry", _KCCF_PolicyChooses)

_KCCF_PrivateSwitch() {
	for Text, On in Map("enabled = false", 0, "enabled = true", 1, "enabled = 0", 0, "enabled = 1", 1, "enabled = 0 # off", 0, "enabled = 1 # on", 1,
			"enabled = 2", 1, "enabled = 0x0", 1, "enabled = 0.0", 1, 'enabled = "false"', 1, "symmetric = false", 1, "", 1)
		AssertEqual(On, _KeyCombinationChordBootEnabled(ConfigTomlDecodeSnapshot("[other]`nenabled = false`n[mod_combos]`n" . Text . "`n")),
			"« " . Text . " »")
	AssertEqual(0, _KeyCombinationChordBootEnabled(ConfigTomlDecodeSnapshot("[mod_combos]`nsymmetric = true`nenabled = false`n")),
		"wherever the line stands")
}
Test("key chord configuration: only false and 0 switch the chords off", _KCCF_PrivateSwitch)

; What the driver reads of a parsed configuration, and the lines it logs.
_KCCF_Read(Cache, Snapshot := 0) {
	Read := 0
	Calls := KCX_Watch(KCX_Logs(Map("ManifestDefaultFor", (Key) => Key == ConfigKey.MOD_COMBOS_SYMMETRIC ? true : 80)),
		(*) => Read := _KeyCombinationChordsRead(Cache, Snapshot))
	Text := KCX_Told(Read)
	for Call in Calls
		if !InStr(Call, "ManifestDefaultFor(")
			Text .= " " . Call
	return Text
}
_KCCF_ReadsTheSettings() {
	Usual := "{chords: {}, config: {combo_symmetric: 1, simultaneous_threshold_ms: 80}, enabled: 1}"
	for Cache in [0, Map(), Map("mod_combos", Map())]
		AssertEqual(Usual, _KCCF_Read(Cache), "with nothing set, the declared values")
	AssertEqual("{chords: {}, config: {combo_symmetric: 0, simultaneous_threshold_ms: 120}, enabled: 0}",
		_KCCF_Read(Map("mod_combos", Map("simultaneous_threshold_ms", "120", "symmetric", 0, "enabled", 0))), "the file's values")
	AssertEqual("{chords: {}, config: {combo_symmetric: 0, simultaneous_threshold_ms: 130}, enabled: 0}",
		_KCCF_Read(Map("mod_combos", Map("simultaneous_threshold_ms", 5, "symmetric", 1, "enabled", 1)),
		ConfigTomlDecodeSnapshot("[mod_combos]`nsimultaneous_threshold_ms = 130`nsymmetric = false`nenabled = false`n")),
		"the typed text of the file wins over the cache")
	Refused := _KCCF_Read(Map("mod_combos", Map("simultaneous_threshold_ms", "soon", "symmetric", 0)))
	AssertEqual(Usual . " LoggerWarn('KeyCombinations', '[mod_combos] is refused ({1}): the declared delay and symmetry apply.', ",
		SubStr(Refused, 1, InStr(Refused, "apply.', ") + 8), "a refused delay brings both declared values back")
	AssertTrue(StrLen(Refused) > InStr(Refused, "apply.', ") + 12, "with the reason of the refusal")
}
Test("key chord configuration: a refused delay or symmetry falls back to the declared ones", _KCCF_ReadsTheSettings)

_KCCF_ReadsTheChords() {
	Section := "mod_combos.config."
	Read := _KCCF_Read(Map(Section . "caps_lock_then_tab", Map("combo", "copy"), Section . "tab_then_space", Map("combo", "none"),
		Section . "win_then_tab", Map("other", "copy"), Section . "win_then_space", 5, "x" . Section . "win_then_enter", Map("combo", "copy"),
		Section . "tab_then_x", Map("combo", "copy"), Section . "tab_then_enter", Map("combo", "one_shot_shift"),
		Section . "tab_then_delete", Map("combo", "no_such_action"), Section . "tab_then_win", Map("combo", 5)))
	Unusable := " LoggerWarn('KeyCombinations', '[{1}] holds unusable chord action `'{2}`' — left empty.', '" . Section
	AssertEqual("{chords: {caps_lock_then_tab: 'copy'}, config: {combo_symmetric: 1, simultaneous_threshold_ms: 80}, enabled: 1}"
		. Unusable . "tab_then_delete', 'no_such_action')" . Unusable . "tab_then_enter', 'one_shot_shift')" . Unusable . "tab_then_win', 5)"
		. " LoggerWarn('KeyCombinations', '[{1}] names no pair of tap-hold keys — ignored.', '" . Section . "tab_then_x')",
		Read, "each chord that cannot run is reported and left empty")
}
Test("key chord configuration: a pair keeps only a chord that can run", _KCCF_ReadsTheChords)

_KCCF_BootPutsThemInForce() {
	KCX_World(_KCCF_BootBody)
}
_KCCF_BootBody() {
	global KeyCombinationChords, KeyCombinationChordConfig, _KeyCombinationChordsEnabled, _KeyCombinationChordPolicy
	Read := (Chords, Enabled) => KCX_Play(KCX_Logs(Map("ConfigTomlBootSnapshot", "snapshot", "KeyCombinationSyncHotkeys", 0,
		"_KeyCombinationChordsRead", Map("chords", Chords, "config", KeyCombinationChordSettings(120, 0), "enabled", Enabled))),
		KeyCombinationChordsReadConfig.Bind("cache"))
	Asked := "'' | ConfigTomlBootSnapshot('cache') _KeyCombinationChordsRead('cache', 'snapshot') KeyCombinationSyncHotkeys()"
	AssertEqual(Asked . " LoggerInfo('KeyCombinations', 'Key chords read: {1} chord(s), {2} ms, symmetric={3}.', 1, 120, 0)",
		Read(Map("caps_lock_then_tab", "copy"), true), "the log says what is in force")
	AssertEqual("{caps_lock_then_tab: 'copy'} 120 1 1", KCX_Told(KeyCombinationChords) . " " . KeyCombinationChordConfig["simultaneous_threshold_ms"]
		. " " . _KeyCombinationChordsEnabled . " " . IsObject(_KeyCombinationChordPolicy))
	AssertEqual("{caps_lock: 1}", KCX_Told(_KeyCombinationChordFirsts), "only the key a chord begins with ever waits")
	AssertEqual(Asked, Read(Map(), true), "with no chord there is nothing to say")
	AssertEqual(Asked, Read(Map("caps_lock_then_tab", "copy"), false), "nor with the chords switched off")
	AssertEqual("0 0 {}", _KeyCombinationChordsEnabled . " " . _KeyCombinationChordPolicy . " " . KCX_Told(_KeyCombinationChordFirsts),
		"and no key waits")
}
Test("key chord configuration: the boot puts the chords in force and tells how many", _KCCF_BootPutsThemInForce)

_KCCF_Candidates() {
	KCX_World(_KCCF_CandidatesBody)
}
_KCCF_CandidatesBody() {
	global _KeyCombinationChordsEnabled := false
	Chords := Map("caps_lock_then_tab", "copy", "enter_then_space", "none")
	Firsts := (Symmetric, On?) => KCX_Told(_KeyCombinationChordsCandidate(Chords, KeyCombinationChordSettings(100, Symmetric), On?)["firsts"])
	AssertEqual("{}", Firsts(1), "the switch in force applies by default")
	AssertEqual("{caps_lock: 1}", Firsts(0, true), "the given switch applies otherwise")
	AssertEqual("{}", Firsts(1, true), "under symmetry Tab comes first and has no chord of its own")
	Chords["tab_then_caps_lock"] := "paste"
	AssertEqual("{caps_lock: 1, tab: 1}", Firsts(1, true), "its chord then answers for both keys")
}
Test("key chord configuration: a key waits only when a chord can begin with it", _KCCF_Candidates)

_KCCF_OwnerPairs() {
	KCX_World(_KCCF_OwnerPairsBody)
}
_KCCF_OwnerPairsBody() {
	global KeyCombinationChordConfig, KeyCombinationChords, KEY_COMBINATION_NONE
	for Row in [["caps_lock_then_tab", "tab_then_caps_lock"], ["tab_then_caps_lock", "tab_then_caps_lock"], ["tab_then_x", "tab_then_x"]] {
		KeyCombinationChordConfig := KeyCombinationChordSettings(100, 1)
		AssertEqual(Row[2], KeyCombinationChordOwnerPair(Row[1]), "under symmetry the earlier key of the catalogue owns the chord")
		KeyCombinationChordConfig := KeyCombinationChordSettings(100, 0)
		AssertEqual(Row[1], KeyCombinationChordOwnerPair(Row[1]), "each order owns its chord without it")
		KeyCombinationChordConfig := 0
		AssertEqual(Row[1], KeyCombinationChordOwnerPair(Row[1]), "and before the configuration is read")
	}
	AssertEqual("{combo_symmetric: 1, simultaneous_threshold_ms: 80} | ManifestDefaultFor('" . ConfigKey.MOD_COMBOS_SIMULTANEOUS_THRESHOLD_MS
		. "') ManifestDefaultFor('" . ConfigKey.MOD_COMBOS_SYMMETRIC . "')", KCX_Play(Map("ManifestDefaultFor",
		(Key) => Key == ConfigKey.MOD_COMBOS_SYMMETRIC ? 5 : 80), KeyCombinationChordCurrentSettings), "the menu then shows the declared settings")
	AssertEqual("0", SubStr(KCX_Play(Map("ManifestDefaultFor", (Key) => Key == ConfigKey.MOD_COMBOS_SYMMETRIC ? false : 80),
		() => KeyCombinationChordCurrentSettings()["combo_symmetric"]), 1, 1), "a declared symmetry may be off")
	KeyCombinationChords := Map("tab_then_caps_lock", "copy")
	AssertEqual("copy none", KeyCombinationChordOf("tab_then_caps_lock") . " " . KeyCombinationChordOf("caps_lock_then_tab"))
	Kept := KEY_COMBINATION_NONE, KEY_COMBINATION_NONE := unset
	AssertEqual("", KeyCombinationChordOf("tab_then_caps_lock"), "before the constants are read there is no chord")
	KEY_COMBINATION_NONE := Kept, KeyCombinationChords := unset
	AssertEqual("", KeyCombinationChordOf("tab_then_caps_lock"), "nor before the chords are")
}
Test("key chord configuration: under symmetry one order owns the chord of both", _KCCF_OwnerPairs)

_KCCF_AllowedPairs() {
	for Row in [["alt_gr_then_tab", 0, 0], ["tab_then_alt_gr", 0, 0], ["left_ctrl_then_tab", 0, 1], ["tab_then_left_ctrl", 0, 1],
			["caps_lock_then_tab", 1, 1], ["tab_then_x", 0, 0]]
		for Fake in [true, false]
			KCX_Watch(Map("KS_AltGrAddsFakeLCtrl", Fake), _KCCF_Allows.Bind(Row[1], Row[Fake ? 2 : 3], Fake))
}
_KCCF_Allows(PairId, Expected, Fake, *) {
	AssertEqual(Expected, KeyCombinationChordPairIsAllowed(PairId), PairId . (Fake ? " where AltGr adds a LCtrl" : " elsewhere"))
}
Test("key chord configuration: AltGr is never part of a chord, nor LCtrl where AltGr adds one", _KCCF_AllowedPairs)

; A child process reads the file alone: what it holds before config.toml is
; read, and the timers of the wait over a stand-in of SetTimer.
_KCCF_Alone() {
	AssertChildReport(["slots", "[] [] [] 0", "chords", "[] 0 0 [] 1", "wait", "'' 0 [] [] 0 '' 0 0", "pace", "5 1", "refused", "[one_shot_shift=1]",
		"typing keys", "[SC001=1,SC00E=1,SC00F=1,SC01C=1,SC039=1,SC153=1]", "typing chords", "[^,!,^!,+,^+,!+,^!+,#,^#,!#,^!#,+#,^+#,!+#,^!+#]",
		"timers", "KeyCombinationChordTick 5,KeyCombinationChordTick 5,KeyCombinationChordTick 0,KeyCombinationChordDrain -1",
		"doors", "arm_drain arm_poll is_held run_action send tick", "first key", "", "action", "LAlt up, copy for combination__tab_then_space"],
		TestReportOfChild("fixtures\keyboard\combinations_alone_body.ahk"))
}
Test("key chord configuration: before config.toml is read no pair, chord or wait exists", _KCCF_Alone)
