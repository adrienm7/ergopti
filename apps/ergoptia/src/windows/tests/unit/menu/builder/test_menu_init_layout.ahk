; tests/unit/menu/builder/test_menu_init_layout.ahk

; ==============================================================================
; MODULE: Tray Layout, Gestures and Agent Row Stages
; DESCRIPTION:
; Stages the top-level keyboard-layout, gestures and agent rows of
; menu/ui/builder/menu_init.ahk and clicks the layout rows that file wires: the
; emulated-row group, the switch, the layout manager and the pause re-arm.
;
; FEATURES & RATIONALE:
; 1. The emulated rows are clicked for real over a configuration fixture, the
;    tray rebuild they ask being only queued.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Harness ==========
; =============================
; =============================

; Stages the layout row over a configuration fixture and hands Body its records.
_TMIL_WithStage(Body) {
	global _ConfigDir, _MI_LayoutDeferred, _TrayRootActive, _TrayRootRequestedGeneration
	SavedDir := IsSet(_ConfigDir) ? _ConfigDir : unset
	SavedDeferred := _MI_LayoutDeferred
	SavedActive := _TrayRootActive, SavedGeneration := _TrayRootRequestedGeneration
	Run(Fixture, *) {
		_ConfigDir := Fixture.directory
		Records := _TMIS_Staged(_MI_StageLayout)
		try Body.Call(Records, Records[1]["target"], Fixture)
		finally _CTC_ReleaseMenu(Records[1]["target"])
	}
	try {
		_TrayRootActive := true
		_HSCS_WithLiveConfig("[category_enabled]`nlayout = true`n", Map("Layout", true), Run)
	} finally {
		_TrayRootActive := SavedActive, _TrayRootRequestedGeneration := SavedGeneration
		_MI_LayoutDeferred := SavedDeferred
		_ConfigDir := IsSet(SavedDir) ? SavedDir : unset
	}
}





; ====================================
; ====================================
; ======= 2/ The layout row ==========
; ====================================
; ====================================

_TMIL_Parent(Records, Child, Fixture) {
	global _MI_LayoutDeferred
	AssertContains(Records[1]["label"], t("menu.layout.title"))
	AssertEqual(2, Records.Length, "the row is ticked while the category is on")
	AssertEqual("check", Records[2]["kind"])
	for Key in ["menu.layout.enable", "menu.layout.emulated_rows",
			"menu.layout.shortcut_layout", "menu.layout.manage"]
		Assert(IsObject(_TMCR_Find(Child, Key)), "the layout submenu draws " . Key)
	AssertTrue(_TMCR_Command(Child, "menu.layout.manage") == LayoutManager_Open, "the manager row opens the manager")
	Assert(_MI_LayoutDeferred is Map && _MI_LayoutDeferred["menu"] == Child,
		"the live submenu is retained for the pause re-arm")
}
Test("layout stage: the parent is ticked and its submenu carries the layout rows",
	_TMIL_WithStage.Bind(_TMIL_Parent))

; Each emulated-row switch turns its own row off, and nothing else.
_TMIL_EmulatedRows(Records, Child, Fixture) {
	Paths := Map("menu.layout.emulate_number_row", ConfigKey.LAYOUT_EMULATE_NUMBER_ROW,
		"menu.layout.emulate_top_row", ConfigKey.LAYOUT_EMULATE_TOP_ROW,
		"menu.layout.emulate_home_row", ConfigKey.LAYOUT_EMULATE_HOME_ROW,
		"menu.layout.emulate_bottom_row", ConfigKey.LAYOUT_EMULATE_BOTTOM_ROW)
	for Key, Path in Paths {
		Row := _TMCR_Find(Child, Key)
		Assert(IsObject(Row), Key)
		Before := Map()
		for Other, OtherPath in Paths
			Before[Other] := MenuFeatureRowChecked(OtherPath)
		AssertEqual(Before[Key], _CTC_IsChecked(Row.menu, Row.position), Key . " shows its switch")
		_TMCR_Command(Child, Key).Call()
		for Other, OtherPath in Paths
			AssertEqual(Other == Key ? !Before[Other] : Before[Other], MenuFeatureRowChecked(OtherPath),
				"clicking " . Key . " and reading " . Other)
	}
}
Test("layout stage: each emulated-row switch toggles its own row", _TMIL_WithStage.Bind(_TMIL_EmulatedRows))

_TMIL_Switch(Records, Child, Fixture) {
	Row := _TMCR_Find(Child, "menu.layout.enable")
	AssertTrue(_CTC_IsChecked(Row.menu, Row.position))
	_TMCR_Command(Child, "menu.layout.enable").Call()
	AssertFalse(IsCategoryGated("Layout"), "one click turns the Layout category off")
}
Test("layout stage: the switch turns the Layout category off", _TMIL_WithStage.Bind(_TMIL_Switch))

_TMIL_Rearm(Records, Child, Fixture) {
	global _MI_LayoutDeferred
	AssertTrue(_MI_LayoutRearmForPause(), "the live submenu is armed to build again")
	AssertEqual(1, TrayMenuItemCount(Child), "its rows are replaced by the placeholder until it opens")
	_MI_LayoutDeferred := 0
	AssertFalse(_MI_LayoutRearmForPause(), "nothing to re-arm before the row was staged")
}
Test("layout stage: a pause re-arms the live layout submenu", _TMIL_WithStage.Bind(_TMIL_Rearm))

_TMIL_Commands() {
	Commands := _LAY_ScopeCommands()
	AssertTrue(Commands[MenuCommand.LAYOUT_MANAGER] == LayoutManager_Open)
	Assert(Commands.Has(MenuCommand.SCOPE_RESTORE) && Commands.Has(MenuCommand.SCOPE_CLEAR)
		&& Commands.Has(MenuCommand.LAYOUT_TOGGLE))
	AssertThrows(() => _LAY_BuildLayoutMenu(Menu(), Map(), Map("layout_game_keys", (*) => [])),
		"the game keys rows have one provider")
}
Test("layout stage: the command table and the reserved provider", _TMIL_Commands)





; =============================================
; =============================================
; ======= 3/ Gestures and agent rows ==========
; =============================================
; =============================================

_TMIL_Gestures() {
	global Features
	Saved := Features
	try {
		for Enabled in [false, true] {
			Features := ManifestBuildFeaturesMap()
			Features["gestures"]["enabled"] := Enabled
			Records := _TMIS_Staged(_MI_StageGestures)
			AssertContains(Records[1]["label"], t("menu.gestures.title"))
			Assert(TrayMenuItemCount(Records[1]["target"]) > 1, "the row hangs the gestures menu")
			AssertEqual(Enabled ? 2 : 1, Records.Length, "ticked exactly while gestures are on")
			_CTC_ReleaseMenu(Records[1]["target"])
		}
	} finally Features := Saved
}
Test("gestures stage: the row is ticked while gestures are on", _TMIL_Gestures)

_TMIL_Agent() {
	global _LLM_Menu
	Saved := IsSet(_LLM_Menu) ? _LLM_Menu : unset
	try {
		for Mode in ["off", "manual"] {
			_LLM_Menu := IsSet(Saved) && Saved is Map ? Saved.Clone() : Map()
			_LLM_Menu[ConfigLeaf.AGENT_MODE] := Mode
			Records := _TMIS_Staged(_MI_StageAgent)
			try {
				AssertEqual(t("menu.agent.title"), Records[1]["label"])
				Assert(TrayMenuItemCount(Records[1]["target"]) > 1, "the row hangs the agent menu")
				AssertEqual(Mode == "off" ? 1 : 2, Records.Length, "ticked while the agent is not off: " . Mode)
			} finally _CTC_ReleaseMenu(Records[1]["target"])
		}
	} finally _LLM_Menu := IsSet(Saved) ? Saved : unset
}
Test("agent stage: the row is ticked while the agent is on", _TMIL_Agent)
