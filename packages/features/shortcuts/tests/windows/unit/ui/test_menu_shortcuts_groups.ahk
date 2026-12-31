; tests/unit/shortcuts/ui/test_menu_shortcuts_groups.ahk

; ==============================================================================
; MODULE: Shortcuts Submenu Blocks (Windows)
; DESCRIPTION:
; The « Raccourcis » submenu as drawn: its blocks and counts, what each switch
; and command stores, and the CapsWord and key-combination submenus.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body(Fixture) with the state a boot builds, over an owned config.toml,
; with tray rebuilds recorded instead of built. Everything is restored.
_SMG_With(Body) {
	global ConfigurationFile, KeyboardShortcutAssignments, SCRIPT_SHORTCUT_SLOTS, SCRIPT_SHORTCUT_LABELS
	global ScriptShortcutAssignments, ScriptShortcutChordsOn, _PersonalShortcutsRegistry, CategoryEnabled
	global _ExtensionsDir, _TrayRootActive, _TrayRootRequestedGeneration, _TrayRootPublishedGeneration
	global SHORTCUT_SEQUENCES_RUNTIME, KeyCombinationChordConfig, KeyCombinationChords, GestureActionParameters
	OldConfig := IsSet(ConfigurationFile) ? ConfigurationFile : unset, OldKeyboard := IsSet(KeyboardShortcutAssignments) ? KeyboardShortcutAssignments : unset
	OldSlots := IsSet(SCRIPT_SHORTCUT_SLOTS) ? SCRIPT_SHORTCUT_SLOTS : unset, OldLabels := IsSet(SCRIPT_SHORTCUT_LABELS) ? SCRIPT_SHORTCUT_LABELS : unset
	OldScript := IsSet(ScriptShortcutAssignments) ? ScriptShortcutAssignments : unset, OldChords := IsSet(ScriptShortcutChordsOn) ? ScriptShortcutChordsOn : unset
	OldRegistry := IsSet(_PersonalShortcutsRegistry) ? _PersonalShortcutsRegistry : unset, OldCategories := CategoryEnabled
	OldExtensions := _ExtensionsDir, OldRuntime := SHORTCUT_SEQUENCES_RUNTIME
	OldComboConfig := IsSet(KeyCombinationChordConfig) ? KeyCombinationChordConfig : unset, OldCombos := IsSet(KeyCombinationChords) ? KeyCombinationChords : unset
	OldParameters := IsSet(GestureActionParameters) ? GestureActionParameters : unset
	OldTray := [_TrayRootActive, _TrayRootRequestedGeneration, _TrayRootPublishedGeneration]
	OldCaps := CapsWordAutoOff.Values, OldPolicy := CapsWordAutoOff.Configured
	Fixture := _ScopeOwnerFixture('[script]`nlog_level = "INFO"`n')
	try {
		ConfigurationFile := Fixture.path
		KeyboardShortcutAssignments := Map("meta_b", "copy")
		SCRIPT_SHORTCUT_SLOTS := ["script_altgr_enter"]
		SCRIPT_SHORTCUT_LABELS := Map("script_altgr_enter", "sg_labels.script_altgr_enter")
		ScriptShortcutAssignments := Map("script_altgr_enter", "none"), ScriptShortcutChordsOn := true
		_PersonalShortcutsRegistry := Map("__Order", [])
		CategoryEnabled := CategoryEnabled.Clone()
		CategoryEnabled["Shortcuts"] := true, CategoryEnabled["KeyCombinations"] := true
		_ExtensionsDir := Fixture.directory . "\extensions"
		SHORTCUT_SEQUENCES_RUNTIME := ""
		GestureActionParameters := Map()
		CapsWordAutoOffReadConfig(Map())
		_TrayRootActive := true
		Body.Call(Fixture)
	} finally {
		ConfigurationFile := IsSet(OldConfig) ? OldConfig : unset
		KeyboardShortcutAssignments := IsSet(OldKeyboard) ? OldKeyboard : unset
		SCRIPT_SHORTCUT_SLOTS := IsSet(OldSlots) ? OldSlots : unset
		SCRIPT_SHORTCUT_LABELS := IsSet(OldLabels) ? OldLabels : unset
		ScriptShortcutAssignments := IsSet(OldScript) ? OldScript : unset
		ScriptShortcutChordsOn := IsSet(OldChords) ? OldChords : unset
		_PersonalShortcutsRegistry := IsSet(OldRegistry) ? OldRegistry : unset
		CategoryEnabled := OldCategories
		_ExtensionsDir := OldExtensions, SHORTCUT_SEQUENCES_RUNTIME := OldRuntime
		KeyCombinationChordConfig := IsSet(OldComboConfig) ? OldComboConfig : unset
		KeyCombinationChords := IsSet(OldCombos) ? OldCombos : unset
		GestureActionParameters := IsSet(OldParameters) ? OldParameters : unset
		_TrayRootActive := OldTray[1], _TrayRootRequestedGeneration := OldTray[2]
		_TrayRootPublishedGeneration := OldTray[3]
		CapsWordAutoOff.Values := OldCaps, CapsWordAutoOff.Configured := OldPolicy
		_ScopeOwnerCleanup(Fixture)
	}
}

_SMG_Labels(Target) {
	Labels := []
	loop TrayMenuItemCount(Target)
		Labels.Push(_CTC_LabelAt(Target, A_Index - 1))
	return Labels
}

; The zero-based position of the first row holding Text, -1 when none does.
_SMG_Find(Labels, Text) {
	for Index, Label in Labels
		if InStr(Label, Text, true)
			return Index - 1
	return -1
}

_SMG_Click(Target, Position) {
	global _MenuDispatchCallbacks
	Id := DllCall("GetMenuItemID", "ptr", Target.Handle, "int", Position, "uint")
	return (_MenuDispatchCallbacks[Id])()
}

_SMG_Ticked(Target, Position) => (DllCall("GetMenuState", "ptr", Target.Handle, "uint", Position,
	"uint", 0x400, "uint") & 0x8) != 0

_SMG_Blocks() {
	Check(Fixture) {
		Drawn := Menu()
		AssertTrue(_BuildShortcutsSubmenu(Drawn) == Drawn, "the given menu is filled")
		Labels := _SMG_Labels(Drawn)
		Previous := -1
		for Text in [t("menu.shortcuts.enable"), t("menu.shortcuts.user_workflows"), t("menu.keep_awake.title") . " (",
			t("menu.caps_word.title") . " (", t("menu.shortcuts.wrap_symbols_title"), "Raccourcis Win (1)",
			t("menu.shortcuts.sequences.open"), t("menu.shortcuts.key_combinations") . " (",
			t("menu.shortcuts.script_shortcuts") . " (0)", t("menu.shortcuts.personal") . " (0)",
			t("menu.shortcuts.edit_personal_file")] {
			Position := _SMG_Find(Labels, Text)
			AssertTrue(Position > Previous, "block missing or out of order: " . Text)
			Previous := Position
		}
		AssertEqual(Previous + 1, Labels.Length, "no extension, no block after the file editor")
		for Row in TapKeyRows()
			AssertTrue(_SMG_Find(Labels, Row["label"]) >= 0, "tap key row: " . Row["label"])
		AssertTrue(_SMG_Ticked(Drawn, 0), "the switch is ticked while Shortcuts is on")
		Drawn.Delete()
		Own := _BuildShortcutsSubmenu()
		AssertTrue(Own is Menu, "without a target the submenu makes its own menu")
		AssertEqual(Labels.Length, TrayMenuItemCount(Own))
		Own.Delete()
	}
	_SMG_With(Check)
}
Test("shortcuts submenu: every block is drawn, in order, with its count", _SMG_Blocks)

_SMG_NoticeAndExtension() {
	Check(Fixture) {
		global _ExtensionsDir, SHORTCUT_SEQUENCES_RUNTIME
		Rows := MenuRenderer_TemplateRows("shortcut_sequences_layout_switch_rows", Map(), Map(), Map())
		AssertTrue(Rows.Length > 0)
		Notice := Rows[Rows.Length]["label"]
		Drawn := _BuildShortcutsSubmenu()
		AssertEqual(-1, _SMG_Find(_SMG_Labels(Drawn), Notice), "no release shortcut, no notice")
		Before := TrayMenuItemCount(Drawn)
		Drawn.Delete()
		SHORTCUT_SEQUENCES_RUNTIME := Map("layout_switch", "ctrl_shift",
			"engine", {ReleasePairs: (*) => [["left_ctrl", "left_shift"]]})
		DirCreate(_ExtensionsDir . "\smg-ext\shortcuts")
		FileAppend("; no builder`n", _ExtensionsDir . "\smg-ext\shortcuts\menu.ahk")
		Drawn := _BuildShortcutsSubmenu()
		Labels := _SMG_Labels(Drawn)
		AssertTrue(_SMG_Find(Labels, Notice) > _SMG_Find(Labels, t("menu.shortcuts.sequences.open")),
			"a release shortcut on the layout-switch keys is told under the editor row")
		AssertEqual("smg-ext", Labels[Labels.Length], "an extension's submenu closes the list")
		AssertTrue(Labels.Length > Before)
		Drawn.Delete()
	}
	_SMG_With(Check)
}
Test("shortcuts submenu: the layout-switch notice and the extensions appear when they apply", _SMG_NoticeAndExtension)

_SMG_MainCommands() {
	Check(Fixture) {
		global CategoryEnabled
		Seen := []
		Original := WebViewHost.GetOwnPropDesc("TryOpen")
		TryOpen(Cls, AppId, Opts) {
			Seen.Push(AppId)
			return ""
		}
		Drawn := _BuildShortcutsSubmenu()
		Labels := _SMG_Labels(Drawn)
		try {
			WebViewHost.DefineProp("TryOpen", { Call: TryOpen })
			_SMG_Click(Drawn, _SMG_Find(Labels, t("menu.shortcuts.sequences.open")))
			_SMG_Click(Drawn, _SMG_Find(Labels, t("menu.shortcuts.user_workflows")))
		} finally WebViewHost.DefineProp("TryOpen", Original)
		AssertEqual("shortcut_sequences_editor", Seen[1])
		AssertEqual("user_workflows", Seen[2])
		_SMG_Click(Drawn, 0)
		AssertFalse(IsCategoryGated("Shortcuts"), "the switch row turns Shortcuts off")
		Drawn.Delete()
		Commands := _SC_ScopeCommands()
		AssertTrue(Commands[MenuCommand.EDIT_SHORTCUTS] == OpenPersonalShortcuts, "the edit row opens the personal file")
		AssertEqual(6, Commands.Count)
	}
	_SMG_With(Check)
}
Test("shortcuts submenu: the switch and the editor rows do what they name", _SMG_MainCommands)

_SMG_Getters() {
	Check(Fixture) {
		global CategoryEnabled, ScriptShortcutChordsOn
		Getters := _SC_Getters()
		AssertEqual(9, Getters.Count)
		for On in [true, false] {
			CategoryEnabled["Shortcuts"] := On, CategoryEnabled["KeyCombinations"] := !On
			ScriptShortcutChordsOn := On
			AssertEqual(On, !!Getters["shortcuts_enabled"].Call())
			AssertEqual(!On, !!Getters["key_combinations_enabled"].Call())
			AssertEqual(On, !!Getters["script_control_enabled"].Call())
		}
		AssertTrue(!!Getters["shortcut_count_present"].Call())
		AssertEqual(KeyCombinationAssignedCount(), Getters["key_combinations_total"].Call())
		AssertEqual(ScriptShortcutAssignedCount(), Getters["script_control_total"].Call())
		AssertEqual(PersonalShortcutEnabledCount(), Getters["personal_shortcuts_total"].Call())
		AssertEqual(AutoClickPresetRows().Length, Getters["keep_awake_total"].Call())
		AssertEqual(_SC_CapsWordAutoOffCount(), Getters["caps_word_auto_off_total"].Call())
	}
	_SMG_With(Check)
}
Test("shortcuts submenu: each switch tick and count reads its own setting", _SMG_Getters)

_SMG_GroupBuilders() {
	Check(Fixture) {
		Builders := _SC_GroupBuilders()
		AssertEqual(6, Builders.Count)
		AssertTrue(Builders["keep_awake"] == _MI_BuildKeepAwakeMenu)
		for Id, First in Map("key_combinations", t("menu.shortcuts.key_combinations_enable"),
			"script_control", t("menu.shortcuts.script_shortcuts_enable"),
			"personal_shortcuts", t("menu.shortcuts.personal_empty"),
			"clipboard_history", t("menu.clipboard_history.enable")) {
			Built := Builders[Id].Call()
			AssertEqual(First, _CTC_LabelAt(Built, 0), Id)
			Built.Delete()
		}
		Built := Builders["caps_word_auto_off"].Call()
		AssertContains(_CTC_LabelAt(Built, 0), t("menu.caps_word.idle_timeout"))
		Built.Delete()
	}
	_SMG_With(Check)
}
Test("shortcuts submenu: each group opens its own submenu", _SMG_GroupBuilders)

_SMG_KeyCombinations() {
	Check(Fixture) {
		global CategoryEnabled
		Target := Menu()
		AssertTrue(_SC_KeyCombinationsSubmenu(, Target) == Target, "the given menu is filled")
		Labels := _SMG_Labels(Target)
		Symmetric := _SMG_Find(Labels, t("menu.tapholds.symmetric"))
		AssertEqual(!!KeyCombinationChordCurrentSettings()[MenuCommand.COMBO_SYMMETRIC], _SMG_Ticked(Target, Symmetric))
		for Hand in ["left", "right"]
			for Row in KeyCombinationRows(Hand)
				AssertTrue(_SMG_Find(Labels, Row["label"]) > Symmetric, "pair list: " . Row["label"])
		AssertContains(Labels[_SMG_Find(Labels, KeyCombinationChordTimingRows()[1]["label"]) + 1],
			KeyCombinationChordTimingRows()[1]["label"])
		Was := !!KeyCombinationChordCurrentSettings()[MenuCommand.COMBO_SYMMETRIC]
		_SMG_Click(Target, Symmetric)
		AssertEqual(!Was, !!KeyCombinationChordCurrentSettings()[MenuCommand.COMBO_SYMMETRIC], "the check row flips it")
		AssertContains(FSReadStrict(Fixture.path), "symmetric")
		AssertTrue(_SMG_Click(Target, _SMG_Find(Labels, t("menu.tapholds.copy_tap_to_combo"))), "the copy row runs")
		AssertTrue(_SMG_Ticked(Target, 0))
		_SMG_Click(Target, 0)
		AssertFalse(IsCategoryGated("KeyCombinations"), "the switch row turns the combinations off")
		AssertTrue(IsCategoryGated("Shortcuts"), "not the whole Shortcuts category")
		Target.Delete()
	}
	_SMG_With(Check)
}
Test("key combinations submenu: its switch, symmetry, copy and pair lists", _SMG_KeyCombinations)

; The restore and clear rows act on the store the caller names.
_SMG_ScopeRows() {
	Check(Fixture) {
		for Command in [MenuCommand.SCOPE_RESTORE, MenuCommand.SCOPE_CLEAR] {
			Fixture.options["stamp"] := "smg-" . A_Index
			Fixture.options["rebuild"] := () => 1
			Receipt := _SC_KeyCombinationCommands(Fixture.options)[Command].Call()
			AssertEqual("committed", Receipt["status"], Command)
			AssertTrue(FileExist(ConfigUnusedKeysBackupPath(Fixture.path, "smg-" . A_Index)) != "",
				"the caller's stamp and file are the ones used")
		}
	}
	_SMG_With(Check)
}
Test("key combinations submenu: restore and clear use the caller's store", _SMG_ScopeRows)

_SMG_CapsRows(Provider) {
	Rows := Map()
	for Row in Provider.Call()
		if Row is Map && Row.Has("action")
			Rows[Row["label"]] := Row
	return Rows
}

_SMG_CapsSwitches() {
	Check(Fixture) {
		for Sample in [["shortcuts.caps_word.keys", "key_kinds"], ["shortcuts.caps_word.pointer", "pointer"]] {
			Entry := ManifestFeaturesForSection(Sample[1])[1]
			Provider := _SC_CapsWordSwitchRows.Bind(Sample*)
			AssertEqual(ManifestFeaturesForSection(Sample[1]).Length, Provider.Call().Length)
			Was := CapsWordAutoOffValues()[Sample[2]][Entry["id"]] == 1
			Row := _SMG_CapsRows(Provider)[t(Entry["description_key"])]
			AssertEqual(Was, !!Row["checked"])
			AssertTrue(Row["action"].Call("menu item", 1, "menu"), "the click is stored")
			AssertEqual(!Was, CapsWordAutoOffValues()[Sample[2]][Entry["id"]] == 1, Sample[2])
			AssertEqual(!Was, !!_SMG_CapsRows(Provider)[t(Entry["description_key"])]["checked"])
			AssertTrue(Row["action"].Call())
			AssertEqual(Was, CapsWordAutoOffValues()[Sample[2]][Entry["id"]] == 1, "a second click gives it back")
		}
	}
	_SMG_With(Check)
}
Test("CapsWord submenu: each kind of key and pointer flips on a click", _SMG_CapsSwitches)

_SMG_Has(List, Value) {
	for Item in List
		if Item == Value
			return true
	return false
}

_SMG_CapsDelimiters() {
	Check(Fixture) {
		Before := CapsWordAutoOffValues()["terminators"].Length
		Keys := []
		Separators := 0
		for Row in CapsWordAutoOffTerminatorRows()
			Row.Has("separator") ? Separators += 1 : Keys.Push(Row)
		Rows := _SC_CapsWordTerminatorRows()
		AssertEqual(Keys.Length + Separators * MenuRenderer_TemplateRows("hotstrings_parameter_boundary",
			Map(), Map(), Map()).Length, Rows.Length, "each family boundary is kept")
		First := _SMG_CapsRows(_SC_CapsWordTerminatorRows)[t(Keys[1]["label_key"])]
		Was := !!First["checked"]
		AssertEqual(_SMG_Has(CapsWordAutoOffValues()["terminators"], Keys[1]["key"]), Was)
		AssertTrue(First["action"].Call("menu item", 1, "menu"))
		AssertEqual(!Was, _SMG_Has(CapsWordAutoOffValues()["terminators"], Keys[1]["key"]))
		AssertEqual(Before + (Was ? -1 : 1), CapsWordAutoOffValues()["terminators"].Length, "only that one moves")
		AssertTrue(First["action"].Call())
		AssertEqual(Was, _SMG_Has(CapsWordAutoOffValues()["terminators"], Keys[1]["key"]))
		Message := ""
		try _SC_CapsWordTerminatorToggle("no_such_delimiter")
		catch ValueError as Err
			Message := Err.Message
		AssertContains(Message, "CapsWord delimiter 'no_such_delimiter' refused: ")
	}
	_SMG_With(Check)
}
Test("CapsWord submenu: a delimiter is added or removed on a click", _SMG_CapsDelimiters)

_SMG_DelimiterBoundaryWithdrawn() {
	Root := _MR_GetManifestRoot()
	Original := Root["hotstrings_parameter_boundary"]
	try {
		Root.Delete("hotstrings_parameter_boundary")
		AssertEqual(0, _SC_CapsWordTerminatorRows().Length, "no partial list without its declared boundary")
	} finally Root["hotstrings_parameter_boundary"] := Original
}
Test("CapsWord submenu: no delimiter list without its declared boundary", _SMG_DelimiterBoundaryWithdrawn)

_SMG_IdleDelay() {
	Check(Fixture) {
		global _MenuDispatchCallbacks
		Target := _SC_CapsWordAutoOffSubmenu()
		AssertContains(_CTC_LabelAt(Target, 0), "10")
		Choices := DllCall("GetSubMenu", "ptr", Target.Handle, "int", 0, "ptr")
		AssertTrue(Choices != 0, "the delay offers its choices")
		Id := DllCall("GetMenuItemID", "ptr", Choices, "int", 0, "uint")
		(_MenuDispatchCallbacks[Id])()
		AssertEqual(0, CapsWordAutoOffValues()["idle_timeout_seconds"], "the first choice is « never »")
		Target.Delete()
	}
	_SMG_With(Check)
}
Test("CapsWord submenu: a chosen delay is stored", _SMG_IdleDelay)
