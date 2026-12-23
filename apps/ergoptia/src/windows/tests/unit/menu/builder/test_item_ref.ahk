; tests/unit/menu/builder/test_item_ref.ahk

; ==============================================================================
; MODULE: Menu Item References (Windows port)
; DESCRIPTION:
; Replays _shared/tests/corpus/menu/menu_item_ref_vectors.json, which both Lua
; suites replay too, through menu/engine/item_ref.ahk, then runs
; references on a native tray the actual dispatcher registered: a check row
; turned on, off and toggled from its tick, a choice value, a command, a greyed
; row refused with its reason, a row drawn twice refused, a stale reference
; refused with its localized error. The action picker lists the same tray as
; presets: its submenus as headings, a switch row's three modes, a choice's
; values, a greyed row greyed with its reason.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMIR_VectorsBody(*) {
	global _SharedDir
	global _TimingsCache
	; The length bound is [limits] menu_item_ref_bytes of the shared registry.
	if (Type(_TimingsCache) != "Map")
		TimingsLoadShared()
	Doc := JsonParse(FileRead(_SharedDir . "\tests\corpus\menu\menu_item_ref_vectors.json", "UTF-8"))
	AssertTrue(Doc["cases"].Length > 0, "the corpus holds cases")
	for TestCase in Doc["cases"] {
		Name := TestCase["ref"] . " on " . TestCase["platform"]
		Code := ""
		Got := MenuItemRef_Resolve(Doc["manifest"], TestCase["platform"], TestCase["ref"], &Code)
		if TestCase.Has("code") {
			AssertFalse(Got, Name . " is refused")
			AssertEqual(TestCase["code"], Code, Name . " names its refusal")
		} else {
			AssertTrue(Got is Map, Name . " resolves (" . Code . ")")
			AssertEqual(TestCase["key"], Got["key"], Name . " key")
			AssertEqual(TestCase["type"], Got["type"], Name . " type")
			AssertEqual(TestCase["available"] ? true : false, Got["available"], Name . " availability")
			AssertEqual(TestCase.Get("reason_key", ""), Got["reason_key"], Name . " reason")
			AssertEqual(TestCase.Get("entry", ""), Got["entry"], Name . " entry")
		}
	}
}
Test("menu item reference: the shared vectors resolve to their key or closed refusal (menu-item-ref)",
	_TMIR_VectorsBody)

; Draws « Debug > Detailed log, Open logs » and « Spacing > Default, Wide » with
; the identities the shared renderer registers for those manifest rows.
_TMIR_Tray(Fixture) {
	global _MenuReloadReplayRoot
	Root := Menu(), Debug := Menu(), Spacing := Menu()
	AssertEqual(1, RegisterMenuItem(Debug, "Detailed log", _MRR_Command.Bind(Fixture.Runs, "detailed"),
		_MR_ReplayIdentity("debug_menu", "detailed_log")))
	AssertEqual(1, RegisterMenuItem(Debug, "Open logs", _MRR_Command.Bind(Fixture.Runs, "logs"),
		_MR_ReplayIdentity("debug_menu", "open_logs")))
	AssertEqual(1, RegisterMenuItem(Spacing, "Default", _MRR_Command.Bind(Fixture.Runs, "default"),
		_MR_ReplayIdentity("configuration_menu", "reading_spacing", "choice", "default")))
	AssertEqual(1, RegisterMenuItem(Spacing, "Wide", _MRR_Command.Bind(Fixture.Runs, "wide"),
		_MR_ReplayIdentity("configuration_menu", "reading_spacing", "choice", "wide")))
	Root.Add("Debug", Debug)
	Root.Add("Spacing", Spacing)
	Fixture.Menus.Push(Debug, Spacing, Root)
	_MenuReloadReplayRoot := Root
	return {Root: Root, Debug: Debug, Spacing: Spacing}
}

_TMIR_RunBody(Fixture) {
	global _MenuItemRefGreyedReasons
	Saved := _MenuItemRefGreyedReasons
	_MenuItemRefGreyedReasons := Map()
	try {
		Tray := _TMIR_Tray(Fixture)
		Notify := _MRR_Notify.Bind(Fixture)
		AssertTrue(MenuItemRef_Run("debug_menu/detailed_log:off", Notify), "off on an unchecked row is applied")
		AssertEqual(0, Fixture.Runs.Length, "so it runs nothing")
		AssertTrue(MenuItemRef_Run("debug_menu/detailed_log:on", Notify))
		AssertEqual(1, Fixture.Runs.Length, "on runs the row's own command")
		AssertEqual("detailed", Fixture.Runs[1].Who)
		AssertEqual("Detailed log", Fixture.Runs[1].Name, "with the native arguments of its row")
		Tray.Debug.Check("Detailed log")
		AssertTrue(MenuItemRef_Run("debug_menu/detailed_log:on", Notify))
		AssertEqual(1, Fixture.Runs.Length, "on on a checked row runs nothing")
		AssertTrue(MenuItemRef_Run("debug_menu/detailed_log:toggle", Notify))
		AssertEqual(2, Fixture.Runs.Length, "toggle always runs")
		AssertTrue(MenuItemRef_Run("debug_menu/detailed_log:off", Notify))
		AssertEqual(3, Fixture.Runs.Length, "off on a checked row runs it")
		Tray.Spacing.Check("Default")
		AssertTrue(MenuItemRef_Run("configuration_menu/reading_spacing=default", Notify))
		AssertEqual(3, Fixture.Runs.Length, "the current value runs nothing")
		AssertTrue(MenuItemRef_Run("configuration_menu/reading_spacing=wide", Notify))
		AssertEqual("wide", Fixture.Runs[4].Who, "another value runs its own row")
		AssertTrue(MenuItemRef_Run("debug_menu/open_logs", Notify))
		AssertEqual("logs", Fixture.Runs[5].Who, "a command runs")
		AssertEqual(0, Fixture.Notices.Length)

		Tray.Debug.Disable("Open logs")
		MenuItemRef_NoteGreyed(_MR_ReplayIdentity("debug_menu", "open_logs"), "menu.category_off_reason")
		AssertFalse(MenuItemRef_Run("debug_menu/open_logs", Notify), "a greyed row is refused")
		AssertEqual(5, Fixture.Runs.Length, "and does not run")
		AssertTrue(InStr(Fixture.Notices[1].Message, t("menu.category_off_reason")) > 0,
			"with the reason its tray shows")
		AssertFalse(MenuItemRef_Run("debug_menu/no_such_row", Notify), "a stale reference is refused")
		AssertTrue(InStr(Fixture.Notices[2].Message, "debug_menu/no_such_row") > 0, "naming the reference")
		; The benchmark row is declared in the Tests submenu, debug_tests_menu.
		AssertFalse(MenuItemRef_Run("debug_tests_menu/ai_runtime_benchmark", Notify),
			"a row another platform draws is refused")
		AssertTrue(InStr(Fixture.Notices[3].Message, t("platform_reason.ai_benchmark_runs_on_macos")) > 0,
			"with the reason its greyed stand-in shows")

		AssertEqual(1, RegisterMenuItem(Tray.Debug, "Detailed log (copy)", _MRR_Command.Bind(Fixture.Runs, "copy"),
			_MR_ReplayIdentity("debug_menu", "detailed_log")))
		AssertFalse(MenuItemRef_Run("debug_menu/detailed_log:toggle", Notify), "a row drawn twice is refused")
		AssertEqual(5, Fixture.Runs.Length, "neither copy runs")
		AssertTrue(InStr(Fixture.Notices[4].Message, t("menu_command.refused.per_entry")) > 0)
	} finally _MenuItemRefGreyedReasons := Saved
}
Test("menu item reference: a reference runs its tray row, reading the tick for on and off (menu-item-ref)",
	(*) => _MRR_Run(_TMIR_RunBody))

_TMIR_SectionsBody(Fixture) {
	global _MenuItemRefGreyedReasons
	Saved := _MenuItemRefGreyedReasons
	_MenuItemRefGreyedReasons := Map()
	try {
		Tray := _TMIR_Tray(Fixture)
		Tray.Debug.Disable("Open logs")
		MenuItemRef_NoteGreyed(_MR_ReplayIdentity("debug_menu", "open_logs"), "menu.category_off_reason")
		Items := _ActPickWeb_AppendSections([{Type: "action", Id: "menu_command", Label: "Run a menu command"}])
		Seen := []
		for It in Items
			Seen.Push(It.Type == "heading" ? It.Level . ":" . It.Text
				: It.Type == "preset" ? It.Value . (It.Disabled ? "!" : "") : It.Type . ":" . It.Id)
		Expected := ["action:menu_command", "1:" . t("dialog.action_picker.menu_section"), "2:Debug",
			"debug_menu/detailed_log:on", "debug_menu/detailed_log:off", "debug_menu/detailed_log:toggle",
			"debug_menu/open_logs!", "2:Spacing", "configuration_menu/reading_spacing=default",
			"configuration_menu/reading_spacing=wide"]
		AssertEqual(Expected.Length, Seen.Length, "the tray's rows, in its order, under its submenus")
		for Index, Want in Expected
			AssertEqual(Want, Seen[Index], "item " . Index)
		AssertEqual(LabelValue("Detailed log", t("menu_command.mode.off")), Items[5].Label,
			"a mode reads « label : mode »")
		AssertEqual(t("menu.category_off_reason"), Items[7].Hint, "a greyed row names the reason its tray shows")
		Bare := _ActPickWeb_AppendSections([{Type: "action", Id: "enter", Label: "Enter"}])
		AssertEqual(1, Bare.Length, "a picker that does not offer menu_command lists no tray section")
	} finally _MenuItemRefGreyedReasons := Saved
}
Test("menu item reference: the action picker lists the tray as presets (picker-sections)",
	(*) => _MRR_Run(_TMIR_SectionsBody))

; Draws a declared list whose two entries hold the same rows, as the shared
; renderer draws a provider's: one switch per section, one command per file.
_TMIR_EntriesBody(Fixture) {
	global _MenuReloadReplayRoot, _MenuItemRefGreyedReasons
	Saved := _MenuItemRefGreyedReasons
	_MenuItemRefGreyedReasons := Map()
	try {
		Categories := []
		for Category in ["rolls", "autocorrection"] {
			Items := []
			for Section in ["one", "café"]
				Items.Push(MenuRowEntry_Switch(Map("label", Section, "checked", Section == "one",
					"action", _MRR_Command.Bind(Fixture.Runs, Category . " " . Section)), Section))
			Items.Push(Map("label", "Open the file", "action", _MRR_Command.Bind(Fixture.Runs, Category . " file"),
				"replay_id", _MR_ReplayIdentity("hotstring_file_commands", "hotstring_file_open")))
			Items.Push(MenuRowEntry_Mark(Map("label", "Use", "action", _MRR_Command.Bind(Fixture.Runs, Category . " use")), "use"))
			Categories.Push(MenuRowEntry_Mark(Map("label", Category, "items", Items), Category))
		}
		List := "hotstring_category_menu/hotstring_category_sections"
		MenuRowEntry_NameList(Categories, List)
		AssertTrue(_MR_AppendTemplateRowsAdmitted(Categories, 1, Map()), "an entry is a field a provider row may hold")
		Root := Menu()
		_MR_RenderRows(Root, Categories, "hotstring_category_sections", 1, 0)
		Fixture.Menus.Push(Root)
		_MenuReloadReplayRoot := Root

		Offered := ""
		for Choice in MenuItemRef_TrayChoices()
			Offered .= Choice["value"] . " " . Choice["type"] . "`n"
		Expected := ""
		for Category in ["rolls", "autocorrection"]
			Expected .= List . "@" . Category . "/one check`n" . List . "@" . Category . "/caf%C3%A9 check`n"
				. "hotstring_file_commands/hotstring_file_open@" . Category . " command`n"
				. List . "@" . Category . "/use command`n"
		AssertEqual(Expected, Offered, "each row is named with the entries above it, then its own")

		Notify := _MRR_Notify.Bind(Fixture)
		AssertTrue(MenuItemRef_Run(List . "@rolls/one:on", Notify))
		AssertEqual(0, Fixture.Runs.Length, "a section already on runs nothing")
		AssertTrue(MenuItemRef_Run(List . "@autocorrection/caf%C3%A9:on", Notify))
		AssertEqual("autocorrection café", Fixture.Runs[1].Who)
		AssertTrue(MenuItemRef_Run("hotstring_file_commands/hotstring_file_open@rolls", Notify))
		AssertEqual("rolls file", Fixture.Runs[2].Who)
		AssertEqual(0, Fixture.Notices.Length)
		for Reference, Reason in Map(
				"hotstring_file_commands/hotstring_file_open", "menu_command.refused.per_entry",
				List . "@rolls/gone:on", "menu_command.refused.entry_gone",
				List . "@rolls/one", "menu_command.error.mode_required",
				List . "@rolls/use:on", "menu_command.error.mode_forbidden") {
			AssertFalse(MenuItemRef_Run(Reference, Notify), Reference)
			AssertTrue(InStr(Fixture.Notices[Fixture.Notices.Length].Message, t(Reason)) > 0, Reference . " names " . Reason)
		}
		AssertEqual(2, Fixture.Runs.Length, "a refused reference runs nothing")
	} finally _MenuItemRefGreyedReasons := Saved
}
Test("menu item reference: a row drawn once per entry is named by its entry (menu-row-entries)",
	(*) => _MRR_Run(_TMIR_EntriesBody))
