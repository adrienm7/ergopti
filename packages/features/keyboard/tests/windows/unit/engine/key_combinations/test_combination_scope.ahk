; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_combination_scope.ahk

; ==============================================================================
; MODULE: Key Combination Scope
; DESCRIPTION:
; « Restore » and « Clear » of the key combinations: which rows of config.toml
; go, read from the file as it is now, and what is in force once the image is
; written. The user's other shortcuts and the lines nobody can read must stay.
; ==============================================================================

#Requires AutoHotkey v2.0

; The rows a scope asks for beyond the declared ones, of a file with this text.
_KCSC_Rows(Text, Mode := "clear") {
	Path := A_Temp . "\ergopti_kcsc_" . ProcessExist() . "_" . Random(100000, 999999) . ".toml"
	if (Text != "")
		FileAppend(Text, Path, "UTF-8-RAW")
	Rows := 0, Declared := 0
	try KCX_Watch(Map("ManifestScopePlan", (Scope, Mode, Parameters, Domains) => (Declared := Scope . " " . Mode . " " . KCX_Told(Parameters), { operations: ["declared"] })),
		(*) => Rows := KeyCombinationScopedOperations(Mode, Path))
	finally {
		if FileExist(Path)
			FileDelete(Path)
	}
	return Declared . " | " . KCX_Told(Rows)
}
_KCSC_RowsOfTheFile() {
	AssertEqual("key_combinations clear [] | ['declared']", _KCSC_Rows(""), "an absent file has only the declared rows")
	AssertEqual("key_combinations recommended [] | ['declared']", _KCSC_Rows("[tap_holds]`nx = 1`n", "recommended"), "so has one without pairs")
	Read := KCX_Watch(Map("ManifestScopePlan", { operations: [] }, "ConfigTomlDecodeSnapshot", ConfigTomlDecodeSnapshot("")),
		(*) => KeyCombinationScopedOperations("clear", A_Temp . "\ergopti_kcsc_absent.toml"))
	AssertEqual("ConfigTomlDecodeSnapshot('')", Read[1], "an absent file is an empty one")
	Row := (Section, Key) => KCX_Told(ManifestConfigRow(Section . "." . Key, , true))
	Taps := "shortcuts.key_combination_taps", Holds := "shortcuts.key_combination_holds"
	Undeclared := "enter_then_delete"
	AssertEqual(0, ManifestFindEntryByPath(Taps . "." . Undeclared), "prerequisite: the manifest does not declare this pair")
	AssertEqual("key_combinations clear [] | ['declared', " . Row(Taps, Undeclared) . ", " . Row(Holds, Undeclared) . ", "
		. "{Delete: 1, Key: 'combo', Section: 'mod_combos.config.tab_then_space'}]",
		_KCSC_Rows("[" . Taps . "]`n" . Undeclared . ' = "copy"`nmine = "copy"`n[' . Holds . "]`n" . Undeclared . ' = "ctrl"`nmine = "ctrl"`n'
		. '[mod_combos.config.tab_then_space]`ncombo = "copy"`n[mod_combos.config.mine]`ncombo = "copy"`n'), "each pair the manifest does not declare goes, a name that is no pair stays")
	AssertEqual("key_combinations clear ['action_parameters.combination__tab_then_space__open_url'] | ['declared']",
		_KCSC_Rows('[action_parameters]`ncombination__tab_then_space__open_url = "a"`ncombination__mine__open_url = "b"`ngesture__tap__open_url = "c"`n'),
		"with the parameters of its pairs, and no other")
}
Test("combination scope: every pair of the file goes, and nothing else", _KCSC_RowsOfTheFile)

_KCSC_StateInForce() {
	KCX_World(_KCSC_StateInForceBody)
}
_KCSC_StateInForceBody() {
	global KeyCombinationTaps, KeyCombinationHolds, KeyCombinationChords, KeyCombinationChordConfig, _KeyCombinationChordsEnabled, _KeyCombinationChordPolicy
	global CategoryEnabled, GestureActionParameters := Map("combination__tab_then_space__open_url", "a", "gesture__tap__open_url", "c")
	Image := (On, Enabled) => ConfigTomlDecodeSnapshot('[category_enabled]`nkey_combinations = ' . On
		. '`n[shortcuts.key_combination_taps]`nenter_then_delete = "copy"`nenter_then_mine = "copy"`n'
		. '[shortcuts.key_combination_holds]`nenter_then_space = "ctrl"`nenter_then_mine = "ctrl"`n'
		. '[mod_combos]`nsimultaneous_threshold_ms = 130`nsymmetric = false`nenabled = ' . Enabled
		. '`n[mod_combos.config.tab_then_space]`ncombo = "copy"`n')
	Tell := () => KCX_Told(KeyCombinationHolds) . " " . KCX_Told(KeyCombinationChords) . " " . KeyCombinationChordConfig["simultaneous_threshold_ms"] . " "
		. _KeyCombinationChordsEnabled . IsObject(_KeyCombinationChordPolicy) . CategoryEnabled["KeyCombinations"]
	Before := Tell(), Categories := CategoryEnabled
	Swap := 0
	Rows := [{ Section: "action_parameters", Key: "combination__tab_then_space__open_url", Delete: 1 }]
	Logged := KCX_Watch(KCX_Logs(), (*) => Swap := _KeyCombinationScopeState(Image("true", "true"), Rows))
	AssertEqual(0, Logged.Length, "a line refused at boot is not reported again")
	AssertEqual(Before, Tell(), "nothing changes before the image is written")
	AssertEqual(1, Swap.Call(), "then everything does at once")
	AssertEqual("{enter_then_space: 'ctrl'} {tab_then_space: 'copy'} 130 111", Tell())
	AssertEqual("copy", KeyCombinationTaps["enter_then_delete"])
	AssertEqual("{gesture__tap__open_url: 'c'}", KCX_Told(GestureActionParameters), "the parameters of the pairs that went are gone")
	AssertEqual(0, CategoryEnabled == Categories, "the switches in force are replaced, not edited")
	_KeyCombinationScopeState(Image("false", "false"), []).Call()
	AssertEqual("{enter_then_space: 'ctrl'} {tab_then_space: 'copy'} 130 000", Tell(), "both switches are read from the image")
}
Test("combination scope: the written image is in force at once", _KCSC_StateInForce)
