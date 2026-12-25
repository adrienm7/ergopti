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
