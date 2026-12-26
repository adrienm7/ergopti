; tests/unit/menu/builder/test_item_ref_tray_behaviour.ahk

; ==============================================================================
; MODULE: Menu Item Reference Tray Listing Tests
; DESCRIPTION:
; MenuItemRef_TrayChoices lists the rows of the live tray a reference can name:
; their submenu path, tick-free reference, greying and reason, leaving out a row
; drawn twice. Uses the real shipped manifest and a native fixture tray.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMTB_Body(Fixture) {
	global _MenuItemRefGreyedReasons, _MenuReloadReplayRoot
	Saved := _MenuItemRefGreyedReasons
	_MenuItemRefGreyedReasons := Map()
	try {
		Root := Menu(), Debug := Menu(), Inner := Menu()
		RegisterMenuItem(Debug, "Detailed log", NoAction, _MR_ReplayIdentity("debug_menu", "detailed_log"))
		RegisterMenuItem(Inner, "Open logs", NoAction, _MR_ReplayIdentity("debug_menu", "open_logs"))
		RegisterMenuItem(Debug, "Unrelated", NoAction)
		Debug.Add("Inner", Inner)
		Root.Add("Debug", Debug)
		Fixture.Menus.Push(Inner, Debug, Root)
		_MenuReloadReplayRoot := Root

		Choices := MenuItemRef_TrayChoices()
		AssertEqual(2, Choices.Length, "only rows a reference can name")
		AssertEqual("debug_menu/detailed_log", Choices[1]["value"])
		AssertEqual("Debug › Detailed log", Choices[1]["label"])
		AssertEqual("Detailed log", Choices[1]["leaf"])
		AssertFalse(Choices[1]["disabled"])
		AssertEqual("", Choices[1]["hint"])
		AssertEqual("Debug › Inner › Open logs", Choices[2]["label"])
		AssertEqual(2, Choices[2]["path"].Length)
		AssertEqual("Inner", Choices[2]["path"][2])

		Inner.Disable("Open logs")
		MenuItemRef_NoteGreyed(_MR_ReplayIdentity("debug_menu", "open_logs"), "menu.category_off_reason")
		Greyed := MenuItemRef_TrayChoices()[2]
		AssertTrue(Greyed["disabled"])
		AssertEqual(t("menu.category_off_reason"), Greyed["hint"])

		RegisterMenuItem(Debug, "Detailed log (copy)", NoAction, _MR_ReplayIdentity("debug_menu", "detailed_log"))
		Left := MenuItemRef_TrayChoices()
		AssertEqual(1, Left.Length, "a row drawn twice cannot be named")
		AssertEqual("debug_menu/open_logs", Left[1]["value"])
	} finally _MenuItemRefGreyedReasons := Saved
}
Test("menu item reference: the tray listing names each row once, with its path and reason",
	(*) => _MRR_Run(_TMTB_Body))

; A row only this driver declares is listed; one whose reference would be too
; long to store is left out rather than cut.
_TMTB_OwnRowsAndTooLongRefs(Fixture) {
	global _MenuItemRefGreyedReasons, _MenuReloadReplayRoot, _TimingsCache
	if (Type(_TimingsCache) != "Map")
		TimingsLoadShared()
	Saved := _MenuItemRefGreyedReasons
	_MenuItemRefGreyedReasons := Map()
	try {
		Root := Menu(), Debug := Menu()
		RegisterMenuItem(Debug, "Window Spy", NoAction, _MR_ReplayIdentity("debug_menu", "window_spy"))
		Long := ""
		loop TimingsGet("limits", "menu_item_ref_bytes")
			Long .= "a"
		Rows := [MenuRowEntry_Mark(Map("label", "Short entry", "action", NoAction), "short"),
			MenuRowEntry_Mark(Map("label", "Long entry", "action", NoAction), Long)]
		MenuRowEntry_NameList(Rows, "hotstring_category_menu/hotstring_category_sections")
		_MR_RenderRows(Debug, Rows, "hotstring_category_sections", 1, 0)
		Root.Add("Debug", Debug)
		Fixture.Menus.Push(Debug, Root)
		_MenuReloadReplayRoot := Root
		Values := ""
		for Choice in MenuItemRef_TrayChoices()
			Values .= Choice["value"] . "`n"
		AssertEqual("debug_menu/window_spy`nhotstring_category_menu/hotstring_category_sections@short`n", Values)
	} finally _MenuItemRefGreyedReasons := Saved
}
Test("menu item reference: a driver-only row is listed, an oversized reference is not (menu-item-ref)",
	(*) => _MRR_Run(_TMTB_OwnRowsAndTooLongRefs))

; A grayed choice says its own reason, not its parent's, and a reference run
; from the published tray completes its entry's deferred rows and is logged.
_TMTB_ReasonsAndRunLog(Fixture) {
	global _MenuItemRefGreyedReasons, _MenuPopulationPublished, _LOGGER_TEST_SINK
	Saved := _MenuItemRefGreyedReasons
	_MenuItemRefGreyedReasons := Map()
	Lines := []
	Snapshot := _TLOG_CaptureLoggerState()
	SavedSink := _LOGGER_TEST_SINK
	try {
		Tray := _TMIR_Tray(Fixture)
		Notify := _MRR_Notify.Bind(Fixture)
		Tray.Spacing.Disable("Wide")
		MenuItemRef_NoteGreyed(_MR_ReplayIdentity("configuration_menu", "reading_spacing", "choice", "wide"),
			"menu.category_off_reason")
		MenuItemRef_NoteGreyed(_MR_ReplayIdentity("configuration_menu", "reading_spacing"),
			"menu_command.refused.hidden")
		AssertFalse(MenuItemRef_Run("configuration_menu/reading_spacing=wide", Notify))
		AssertContains(Fixture.Notices[1].Message, t("menu.category_off_reason"), "the choice's own reason")

		_ResetLogger()
		_LOGGER_TEST_SINK := (Line) => Lines.Push(Line)
		AssertTrue(MenuItemRef_Run("debug_menu/open_logs", Notify))
		Ran := 0
		for Line in Lines
			Ran += InStr(Line, "Menu command 'debug_menu/open_logs': ran.") ? 1 : 0
		AssertEqual(1, Ran, "a run reference is logged once")
	} finally {
		_LOGGER_TEST_SINK := SavedSink
		_TLOG_RestoreLoggerState(Snapshot)
		_MenuItemRefGreyedReasons := Saved
	}
}
Test("menu item reference: a grayed choice names its own reason and a run is logged (menu-item-ref)",
	(*) => _MRR_Run(_TMTB_ReasonsAndRunLog))

_TMTB_PublishedListRun(Fixture) {
	global _MenuReloadReplayRoot, _MenuItemRefGreyedReasons, _MenuPopulationPublished
	Saved := _MenuItemRefGreyedReasons
	_MenuItemRefGreyedReasons := Map()
	try {
		List := "hotstring_category_menu/hotstring_category_sections"
		Rows := [MenuRowEntry_Mark(Map("label", "Use", "action", _MRR_Command.Bind(Fixture.Runs, "use")), "use")]
		Categories := [MenuRowEntry_Mark(Map("label", "Rolls", "items", Rows), "rolls")]
		MenuRowEntry_NameList(Categories, List)
		Root := Menu()
		_MR_RenderRows(Root, Categories, "hotstring_category_sections", 1, 0)
		Fixture.Menus.Push(Root)
		_MenuReloadReplayRoot := Root
		_MenuPopulationPublished := MenuPopulation()
		AssertTrue(MenuItemRef_Run(List . "@rolls/use", _MRR_Notify.Bind(Fixture)))
		AssertEqual("use", Fixture.Runs[1].Who)
		Resolved := MenuItemRef_Resolve(_MM_GetManifestRoot(), "ahk", "debug_menu/open_logs")
		AssertEqual("", Resolved["value"], "a command reference carries no value")
		AssertEqual("", Resolved["mode"], "and no mode")
	} finally _MenuItemRefGreyedReasons := Saved
}
Test("menu item reference: a list entry runs from a published tray (menu-row-entries)",
	(*) => _MRR_Run(_TMTB_PublishedListRun))
