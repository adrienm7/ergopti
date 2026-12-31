; apps/ergoptia/src/windows/tests/unit/settings/test_menu_languages_and_global_separator.ahk

; ============================================================================
; MODULE: Hotstring Language Header And Global Actions Separator Tests
; DESCRIPTION:
; Two layout fixes to menus the three drivers render from the shared manifest.
; The language packs were one bare « Français (n) » row among the neutral
; categories, which users read as one more category and overlooked: they now
; sit under their own header, behind a separator, and carry their locale's flag
; (an icon here, since Win32 menus cannot render flag emoji). The Configuration
; submenu opens with the global restore and clear (the first group of every
; settings menu), a separator, the cleanup, a separator, then the rows that
; open a window, and ends there: startup precedes Uninstall in the
; Version / Updates submenu, after a separator, since 2026-09. The Debug
; submenu opens with its user-facing rows and closes with one Tests submenu.
; ============================================================================

; Index of the first manifest entry of ``Key`` whose ``Field`` equals ``Value``.
_MLG_IndexOf(Entries, Field, Value) {
	for Index, Entry in Entries {
		if (Entry.Get(Field, "") == Value)
			return Index
	}
	return 0
}

_MLG_LanguagesHaveTheirHeader() {
	Entries := _MM_GetManifestRoot()["hotstrings_menu"]
	At := _MLG_IndexOf(Entries, "id", "hotstring_languages")
	AssertTrue(At > 2, "hotstrings_menu must declare the language rows after other rows")
	AssertEqual("section_header", Entries[At - 1]["type"], "a header must precede the language rows")
	AssertEqual("menu.hotstrings.header_languages", Entries[At - 1]["i18n"])
	AssertEqual("---", Entries[At - 2]["type"], "and a separator must precede that header")
	AssertTrue(t("menu.hotstrings.header_languages") != "menu.hotstrings.header_languages",
		"the header must be translated")
}
Test("menu layout: the hotstring language rows sit under their own header (menu-languages-header)",
	_MLG_LanguagesHaveTheirHeader)

_MLG_LanguageRowCarriesItsFlag() {
	global SubMenus, _FmtCountCache, _I18nFlagExistsCache
	SavedMenus := IsSet(SubMenus) ? SubMenus : unset
	SavedCounts := IsSet(_FmtCountCache) ? _FmtCountCache : unset
	SavedFlags := IsSet(_I18nFlagExistsCache) ? _I18nFlagExistsCache : unset
	try {
		SubMenus := Map(), _FmtCountCache := Map(), _I18nFlagExistsCache := Map()
		Path := I18nFlagIconPath("fr")
		AssertTrue(SubStr(Path, -StrLen("\img\flags\fr.bmp")) == "\img\flags\fr.bmp",
			"the French flag icon must be the one the language selector draws, got " . Path)
		AssertTrue(FileExist(Path) != "", "the French flag icon must ship at " . Path)
		AssertEqual("", I18nFlagIconPath("xx"), "a locale without a flag icon draws none")
		; Empty category menus avoid borrowing native category/count ownership;
		; the real language switch and declared parent still render for every pack.
		Packs := HotstringsLanguageCategories()
		AssertTrue(Packs is Array && Packs.Length > 0, "the declared language packs must be present")
		Rows := _HS_LanguageRows()
		AssertTrue(Rows is Array, "the real language provider must return rows")
		AssertEqual(Packs.Length, Rows.Length, "every declared language pack must render one parent")
		for Index, Pack in Packs {
			Row := Rows[Index]
			AssertTrue(Row is Map, "each declared language parent must be a row")
			AssertEqual(HotstringsLanguageName(Pack["locale"]) . " (" . FmtCount(0) . ")",
				Row.Get("label", ""), "the parent must belong to the corresponding locale")
			FlagPath := I18nFlagIconPath(Pack["locale"])
			AssertTrue(FlagPath != "" && FileExist(FlagPath) != "",
				"each declared language pack must ship its locale's flag icon")
			AssertTrue(Row.Has("icon") && Type(Row["icon"]) == "String",
				"each language pack row must carry its locale's flag icon")
			AssertEqual(I18nFlagMenuIcon(Pack["locale"]), Row["icon"],
				"the real language row must carry its own locale's loaded flag")
		}
	} finally {
		SubMenus := IsSet(SavedMenus) ? SavedMenus : unset
		_FmtCountCache := IsSet(SavedCounts) ? SavedCounts : unset
		_I18nFlagExistsCache := IsSet(SavedFlags) ? SavedFlags : unset
	}
}
Test("menu layout: each hotstring language row carries its locale's flag (menu-languages-flag)",
	_MLG_LanguageRowCarriesItsFlag)

; A language's category is checked by the family rule of the neutral ones: its
; gate open with every section off reads « (0) » unchecked, never checked by its
; gate alone, as the English pack did after a restore (hotstrings-restore-ticks).
_MLG_LanguageCategoryFollowsTheFamilyRule() {
	global SubMenus, _FmtCountCache, _I18nFlagExistsCache, _V1CatToV2CatMap, Features, CategoryEnabled
	SavedMenus := IsSet(SubMenus) ? SubMenus : unset
	SavedCounts := IsSet(_FmtCountCache) ? _FmtCountCache : unset
	SavedFlags := IsSet(_I18nFlagExistsCache) ? _I18nFlagExistsCache : unset
	SavedMap := IsSet(_V1CatToV2CatMap) ? _V1CatToV2CatMap : unset
	SavedRoot := Features.Has("hotstrings") ? Features["hotstrings"] : unset
	SavedGates := CategoryEnabled.Clone()
	Category := HotstringsLanguageCategories()[1]["categories"][1]
	try {
		SubMenus := Map(Category["v1"], Menu()), _FmtCountCache := Map(), _I18nFlagExistsCache := Map()
		_V1CatToV2CatMap := Map(Category["v1"], Category["v2"])
		Features["hotstrings"] := Map(Category["v2"], Map("first", Map("enabled", false)))
		CategoryEnabled["Hotstrings"] := true, CategoryEnabled[Category["v1"]] := true
		Wanted := GetCategoryTitle(Category["v1"]) . " (" . FmtCount(0) . ")"
		Found := _MLG_FindRow(_HS_LanguageRows(), Wanted)
		AssertTrue(Found is Map, "the language draws its category row " . Wanted)
		AssertEqual(false, Found["checked"], "an open category with no active hotstring is unchecked")
	} finally {
		SubMenus := IsSet(SavedMenus) ? SavedMenus : unset
		_FmtCountCache := IsSet(SavedCounts) ? SavedCounts : unset
		_I18nFlagExistsCache := IsSet(SavedFlags) ? SavedFlags : unset
		_V1CatToV2CatMap := IsSet(SavedMap) ? SavedMap : unset
		if IsSet(SavedRoot)
			Features["hotstrings"] := SavedRoot
		else
			Features.Delete("hotstrings")
		CategoryEnabled := SavedGates
	}
}
Test("menu layout: a language category is checked by the family rule (hotstrings-restore-ticks)",
	_MLG_LanguageCategoryFollowsTheFamilyRule)

; The first row labelled ``Label`` in a provider's nested row data, or 0.
_MLG_FindRow(Rows, Label) {
	for Row in Rows {
		if !(Row is Map)
			continue
		if Row.Get("label", "") == Label
			return Row
		for _, Value in Row {
			if Value is Array {
				Found := _MLG_FindRow(Value, Label)
				if Found is Map
					return Found
			}
		}
	}
	return 0
}

; (menu-flag-loaded-once) A flag row carried the bitmap's path, so every row of
; every build had the file opened, decoded and scaled again: the twenty rows of
; the language selector made a slow leaf (« Slow Menu.populate_leaf … list=
; locales; rows=20 », maintainer's log 2026-12-21). The flag is loaded once per
; session and every row reuses the handle.
; The sink keeps the flag's own line only: the first line a test logs also
; closes the logger's open streak, so an ERROR an earlier test repeated writes
; its « identical lines suppressed » summary, at ERROR, during this one.
; The logger would drop a second identical line, so the loads are what prove
; that a flag which could not be read is not read again.
_MLG_FlagIsLoadedOnce() {
	Cache := I18nFlagMenuIconCache()
	Saved := Cache.Clone()
	Lines := []
	LoggerSetTestSink((Line) => InStr(Line, "[ERROR] [i18n] The flag of locale") ? Lines.Push(Line) : 0)
	try {
		Cache.Clear()
		Loads := []
		CountingLoad(Path, Options) {
			Loads.Push(Path)
			return _I18nLoadFlagBitmap(Path, Options)
		}
		Icon := I18nFlagMenuIcon("fr", CountingLoad)
		; A handle is a signed integer here, and AutoHotkey reads it back signed.
		AssertTrue(RegExMatch(Icon, "^HBITMAP:\*-?[1-9]\d*$"), "the French flag is a loaded bitmap handle, got " . Icon)
		AssertEqual(Icon, I18nFlagMenuIcon("fr", CountingLoad), "a second build reuses the loaded flag")
		AssertEqual(1, Loads.Length, "the flag file is read once")
		AssertEqual(I18nFlagIconPath("fr"), Loads[1], "from the flag the selector ships")
		Probe := Menu()
		Probe.Add("probe", (*) => 0)
		Probe.SetIcon("probe", Icon)
		Probe.SetIcon("probe", Icon)
		AssertTrue(DllCall("gdi32\GetObjectType", "Ptr", Integer(SubStr(Icon, 10)), "UInt") != 0,
			"the menu draws a copy: the cached handle stays valid")
		for Row in I18n_LocaleRows() {
			AssertTrue(Row.Has("icon") && (Row["icon"] == "" || InStr(Row["icon"], "HBITMAP:*") == 1),
				"a locale row carries a loaded flag or none: " . Row["label"])
		}
		; The locale rows above loaded and cached every shipped flag, German
		; included: start from an empty cache so the failing loader is called.
		Cache.Clear()
		AssertEqual("", I18nFlagMenuIcon("xx", CountingLoad), "a locale without a flag draws none")
		AssertEqual("HBITMAP:*-553318049", I18nFlagMenuIcon("de", (*) => -553318049), "a handle with its sign bit set is kept")
		Cache.Clear()
		Refusals := []
		RefusingLoad(Path, Options) {
			Refusals.Push(Path)
			return 0
		}
		AssertEqual("", I18nFlagMenuIcon("de", RefusingLoad), "an unreadable flag draws none")
		AssertEqual("", I18nFlagMenuIcon("de", RefusingLoad), "nor on the next build")
		AssertEqual(1, Refusals.Length, "the unreadable flag is not read again")
		AssertEqual(1, Lines.Length, "the unreadable flag is logged once")
	} finally {
		LoggerClearTestSink()
		Cache.Clear()
		for Key, Value in Saved
			Cache[Key] := Value
	}
}
Test("menu layout: a flag is loaded once and reused by every row (menu-flag-loaded-once)",
	_MLG_FlagIsLoadedOnce)

; The rows one manifest menu draws on Windows, ids, separators and section
; headers (which carry no id), joined in order; a feature row has no id and is
; named by its config path, as menu item references name it. A row split per
; driver (the reading font names the menus on Windows and macOS only) declares
; one entry per platform list, so the entries for other drivers are skipped.
_MLG_Order(MenuName) {
	Order := ""
	for _, Entry in _MM_GetManifestRoot()[MenuName] {
		if !_MR_IsForPlatform(Entry, "ahk")
			continue
		Kind := Entry.Get("type", "")
		Order .= (Order == "" ? "" : ", ") . (Kind == "---" ? "---"
			: Kind == "section_header" && !Entry.Has("id") ? "header " . Entry["i18n"]
			: Kind == "feature" ? Entry["path"] : Entry["id"])
	}
	return Order
}

; The Configuration submenu: the global restore and clear, a separator, the
; cleanup, a separator, then configuration windows, then a separator and the
; download proxy (moved from Debug on 2026-11-03), with no separator left
; dangling at its end, then the windows' reading font and spacing
; (2026-11-20). The « Anti-veille » submenu, here from 2026-11-26, moved to
; the Shortcuts menu on 2026-12-20. The Windows-only touchpad restore was merged into the
; Gestures clear (2026-11-03). The macOS-only Karabiner rows left with the owned
; runtime default (ADR 011).
_MLG_ConfigurationRowsInOrder() {
	; Each group under its « — Title — » header (maintainer, 2026-11-24)
	AssertEqual("header menu.configuration.header_reset, scope_restore, scope_clear, ---, "
		. "header menu.configuration.header_files, clean_unused_keys, config_folder, setup_wizard, ---, "
		. "header menu.configuration.header_backup, backup_save, backup_restore, backup_copy, ---, "
		. "header menu.configuration.header_network, proxy_override, network_connections, ---, "
		. "header menu.configuration.header_accessibility, reading_font, reading_spacing, ---, "
		. "header menu.configuration.header_quit, confirm_quit",
		_MLG_Order("configuration_menu"), "configuration_menu must declare its rows in this order")
	; The download proxy is configuration, not debugging (maintainer, 2026-11-03).
	AssertFalse(InStr(_MLG_Order("debug_menu"), "proxy_override"), "Debug no longer declares the proxy row")
	AssertEqual(0, InStr(_DriverFuncBody("_MI_BuildDebuggingMenu"), "ProxyOverride_Command"),
		"Debug no longer dispatches the proxy row")
	Body := _DriverFuncBody("_MI_BuildConfigurationMenu")
	Assert(Body != "", "the Configuration builder must exist before checking its commands")
	; Global Restore now composes every persistence owner at its terminal boundary.
	AssertContains(Body, "Commands := _MI_GlobalScopeCommands()",
		"the real Configuration menu must retain the global command factory")
	Commands := _MI_GlobalScopeCommands()
	for _, Id in ["scope_restore", "scope_clear"]
		AssertTrue(Commands.Has(Id) && Commands[Id] is Func,
			"the global owner must expose the " . Id . " command")
	for _, Pair in [["clean_unused_keys", "ShowUnusedConfigKeysCleanup"],
			["config_folder", "FilePathsEditor"],
			["setup_wizard", "Onboarding_ShowFromMenu"],
			["proxy_override", "ProxyOverride_Command"],
			["network_connections", "Updater_OpenNetworkDocument"],
			["reading_font", "\(Value, \*\) => ReadingPrefs_Set"],
			["reading_spacing", "\(Value, \*\) => ReadingPrefs_Set"],
			["confirm_quit", "\(\*\) => QuitConfirmation_SetEnabled"]]
		AssertTrue(RegExMatch(Body, '"' . Pair[1] . '",\s+' . Pair[2]) > 0,
			"the Configuration menu must dispatch " . Pair[1] . " to " . Pair[2])
	AssertEqual(0, InStr(Body, "ShowUninstallErgopti"), "Configuration no longer offers Uninstall")
	AssertEqual(0, InStr(Body, "start_at_login"), "Configuration no longer offers login startup")
	AssertEqual(0, InStr(Body, "_MI_BuildKeepAwakeMenu"), "Configuration no longer builds « Anti-veille »")
}
Test("menu layout: the Configuration rows rewrite first, then open windows (menu-configuration)",
	_MLG_ConfigurationRowsInOrder)

; The Shortcuts submenu opens with its switch, restore and clear, then the
; « — Actions et automatisations — » section (maintainer, 2026-12-20): the
; workflows editor, « Anti-veille » (moved from Configuration) and « Caps Word »,
; before a separator. The keep_awake group is built by the same keep-awake builder.
_MLG_ShortcutsActionsSection() {
	Expected := "shortcuts_toggle, scope_restore, scope_clear, ---, "
		. "header menu.shortcuts.header_actions, user_workflows_editor, keep_awake, clipboard_history, caps_word_auto_off, ---, "
	Order := _MLG_Order("shortcuts_menu")
	AssertEqual(Expected, SubStr(Order, 1, StrLen(Expected)),
		"shortcuts_menu must open with its first group, then the actions section")
	AssertEqual(0, InStr(Order, "user_workflows_editor", , , 2), "the workflows editor is declared once")
	AssertEqual(0, InStr(Order, "keep_awake", , , 2), "« Anti-veille » is declared once")
	AssertEqual(0, InStr(Order, "caps_word_auto_off", , , 2), "« Caps Word » is declared once")
	AssertTrue(t("menu.shortcuts.header_actions") != "menu.shortcuts.header_actions",
		"the section title must be translated")
	Builders := _SC_GroupBuilders()
	Assert(Builders.Has("keep_awake"), "the Shortcuts menu must declare a builder for « Anti-veille »")
	AssertTrue(Builders["keep_awake"] == _MI_BuildKeepAwakeMenu,
		"the Shortcuts menu must build « Anti-veille » with the keep-awake builder")
}
Test("menu layout: Shortcuts opens with the actions section (menu-actions-section)",
	_MLG_ShortcutsActionsSection)

; « Anti-veille » does not depend on the Shortcuts switch (maintainer,
; 2026-12-20): its manifest row declares independent_of_category, so the
; category-off rule leaves it live while every other row of the menu greys.
_MLG_KeepAwakeIgnoresShortcutsSwitch() {
	Row := ""
	for _, Entry in _MM_GetManifestRoot()["shortcuts_menu"] {
		if Entry.Get("id", "") == "keep_awake"
			Row := Entry
	}
	Assert(Row is Map, "shortcuts_menu must declare the keep_awake group")
	AssertTrue(Row.Get("independent_of_category", false) == true,
		"the keep_awake group must declare independent_of_category")
	AssertEqual("live", _MR_OffRuleRole(Row), "the category-off rule must leave « Anti-veille » live")
	AssertEqual("plain", _MR_OffRuleRole(Map("type", "group", "id", "probe", "i18n", "x")),
		"an undeclared group still follows its category's switch")
}
Test("menu layout: « Anti-veille » stays live while Shortcuts is off (menu-category-independent)",
	_MLG_KeepAwakeIgnoresShortcutsSwitch)

; Runs Body under one shipped locale, then restores the translation cache.
_MLG_WithLocale(Code, Body) {
	global _SharedDir, _I18nCache, _I18nCacheLoaded
	HadCache := IsSet(_I18nCache), OldCache := HadCache ? _I18nCache : false
	HadLoaded := IsSet(_I18nCacheLoaded), OldLoaded := HadLoaded ? _I18nCacheLoaded : false
	try {
		_I18nCache := JsonParse(I18nFillProductNames(FileRead(_SharedDir . "\core\i18n\data\locales\" . Code . ".json", "UTF-8")))
		_I18nCacheLoaded := true
		Body.Call()
	} finally {
		if HadCache
			_I18nCache := OldCache
		else
			_I18nCache := unset
		if HadLoaded
			_I18nCacheLoaded := OldLoaded
		else
			_I18nCacheLoaded := unset
	}
}

; The shared corpus captions the Configuration parent and its rows in English
; and French ("-" is a separator); the real Windows builder draws them.
_MLG_ConfigurationCorpus() {
	global _SharedDir
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\menus\configuration_parent.json", "UTF-8"))
	for _, Code in ["en", "fr"] {
		AssertTrue(Corpus.Has(Code), "the corpus captions the " . Code . " Configuration parent")
		_MLG_WithLocale(Code, _MLG_CheckConfigurationCorpus.Bind(Code, Corpus[Code]))
	}
}

_MLG_CheckConfigurationCorpus(Code, Expected) {
	AssertEqual(Expected["parent"], t("menu.configuration.title"), Code . ": the parent caption _MI_StageConfiguration adds")
	; A macOS-only row (the permissions assistant) is hidden on Windows
	; (corpus macos_only, hidden_row_reasons.json).
	MacOnly := Map()
	if Expected.Has("macos_only")
		for _, Caption in Expected["macos_only"]
			MacOnly[Caption] := true
	Children := []
	for _, Caption in Expected["children"]
		if !MacOnly.Has(Caption)
			Children.Push(Caption)
	Built := _MI_BuildConfigurationMenu()
	try {
		Labels := _MLG_NativeLabels(Built)
		AssertEqual(Children.Length, Labels.Length, Code . ": one native row per corpus row")
		; The corpus holds the visible caption; a native menu stores each literal
		; "&" doubled (manifest_menu.ahk), the renderer's own encoding.
		for Position, Caption in Children
			AssertEqual(Caption == "-" ? "" : StrReplace(Caption, "&", "&&"), Labels[Position],
				Code . ": Configuration row " . Position)
	} finally _CTC_ReleaseMenu(Built)
}
Test("menu layout: the Configuration parent and rows keep their corpus captions (configuration-parent)",
	_MLG_ConfigurationCorpus)

; Versions, Configuration, then Language at the top level (the maintainer's
; requests of 2026-10-02), and « Journal détaillé » then « Afficher une fenêtre
; à chaque erreur » opening the Logs section of Debug, before a separator
; (maintainer, 2026-11-24).
_MLG_RowsFollowTheRequestedOrder() {
	TopLevel := ", " . _MLG_Order("top_level") . ", "
	Assert(InStr(TopLevel, ", about, configuration, language, ") > 0,
		"the top level must list Versions, Configuration, then Language: " . TopLevel)
	Debug := ", " . _MLG_Order("debug_menu") . ", "
	Assert(InStr(Debug, ", header menu.debug.header_logs, detailed_log, show_error_dialog, ---, ") > 0,
		"the two Logs switches must open the Logs section, before a separator: " . Debug)
	; « Bugs et suggestions » first, « Diagnostic » closing the menu (maintainer, 2026-12-03)
	Assert(InStr(Debug, ", header menu.debug.header_feedback, report_bug, suggest_feature, ---, ") > 0,
		"the Bugs and suggestions title heads reporting a bug and suggesting a feature: " . Debug)
	Assert(InStr(Debug, ", ---, header menu.debug.header_diagnostics, healthcheck, field_report, debug_tests, ") > 0,
		"the Diagnostic group holds the diagnostics, the field report and Tests: " . Debug)
	; « Outils développeur » closes the menu (maintainer, 2026-12-19)
	Assert(InStr(Debug, ", debug_tests, ---, header menu.debug.header_developer_tools, window_spy, list_vars, key_history, ") > 0,
		"the developer tools follow Tests under their own title: " . Debug)
}
Test("menu layout: Versions, Configuration, Language; the error window opens the Logs (menu-order-2026-11-24)",
	_MLG_RowsFollowTheRequestedOrder)

; The zero-based position of the first native row whose text starts with a
; translated caption, or -1.
_MLG_RowStarting(TargetMenu, Key) {
	Caption := t(Key)
	loop TrayMenuItemCount(TargetMenu) {
		if InStr(_CTC_LabelAt(TargetMenu, A_Index - 1), Caption, true) == 1
			return A_Index - 1
	}
	return -1
}

; The texts of every native row, a separator reading as an empty text.
_MLG_NativeLabels(TargetMenu) {
	Labels := []
	loop TrayMenuItemCount(TargetMenu)
		Labels.Push(_CTC_LabelAt(TargetMenu, A_Index - 1))
	return Labels
}

; Refuses a separator that leads, trails or follows another one.
_MLG_AssertCleanSeparators(Labels, State) {
	AssertTrue(Labels.Length > 0, State . ": rows are drawn")
	AssertTrue(Labels[1] != "", State . ": no leading separator")
	AssertTrue(Labels[Labels.Length] != "", State . ": no trailing separator")
	for Position, Label in Labels
		AssertFalse(Position > 1 && Label == "" && Labels[Position - 1] == "",
			State . ": two separators in a row at " . Position)
}

; debug-tests-submenu (maintainer, 2026-11-03, 2026-11-24 and 2026-12-03): the
; built Debug menu shows reporting a bug and suggesting a feature first, then
; the logs, then after a separator the Diagnostic group closing it: its title,
; the diagnostics window, the field report row and one « Tests » submenu with
; every Windows check and probe in its titled topic groups; none of them stays
; among the rows.
_MLG_DebugTestsCloseTheMenu() {
	Built := _MI_BuildDebuggingMenu()
	try {
		Labels := _MLG_NativeLabels(Built)
		_MLG_AssertCleanSeparators(Labels, "Debug")
		Diagnostics := _MLG_RowStarting(Built, "menu.debug.healthcheck")
		Report := _MLG_RowStarting(Built, "menu.debug.report_bug")
		Suggest := _MLG_RowStarting(Built, "menu.debug.suggest_feature")
		Logs := _MLG_RowStarting(Built, "menu.debug.detailed_log")
		AssertTrue(Report >= 0 && Report < Suggest && Suggest < Logs && Logs < Diagnostics,
			"report and suggest come first, then the logs, then the diagnostics: " . Report . " " . Suggest
			. " " . Logs . " " . Diagnostics)
		; « Outils développeur » follows Tests (maintainer, 2026-12-19): a
		; separator, its title, then Window Spy, the variables and key history.
		Developer := ["", MenuSectionTitle(t("menu.debug.header_developer_tools")), t("menu.debug.window_spy"),
			t("menu.debug.list_vars"), t("menu.debug.key_history")]
		Last := TrayMenuItemCount(Built) - 1 - Developer.Length
		for Position, Label in Developer
			AssertEqual(Label, Labels[Last + 1 + Position], "the developer tools close Debug at " . Position)
		AssertEqual(t("menu.debug.tests"), Labels[Last + 1], "the Tests submenu closes the Diagnostic group")
		AssertEqual(t("menu.debug.field_report"), Labels[Last], "the field report row stands just before Tests")
		AssertEqual(Last - 2, Diagnostics, "the diagnostics window opens the Diagnostic group")
		AssertEqual(MenuSectionTitle(t("menu.debug.header_diagnostics")), Labels[Last - 2],
			"the Diagnostic title heads its group")
		AssertEqual("", Labels[Last - 3], "one separator sets the Diagnostic group apart")
		AssertEqual(MenuSectionTitle(t("menu.debug.header_feedback")), Labels[Report],
			"the Bugs and suggestions title heads reporting a bug")
		Child := DllCall("GetSubMenu", "ptr", Built.Handle, "int", Last, "ptr")
		AssertTrue(Child != 0, "Tests opens a submenu")
		Tests := _MLG_NativeLabels(MenuFromHandle(Child))
		_MLG_AssertCleanSeparators(Tests, "Tests")
		; A group title is drawn through the one section header format; "" is a separator.
		Expected := [MenuSectionTitle(t("menu.debug.header_tests_network")), t("menu.debug.field_check_network"), "",
			MenuSectionTitle(t("menu.debug.header_tests_remapping")), t("menu.debug.composer_check"),
			t("menu.debug.send_probe"), t("menu.debug.hook_probe"), "",
			MenuSectionTitle(t("menu.debug.header_tests_ai")),
			t("menu.debug.ai_runtime_benchmark") . " — " . _MR_ReasonHead(t("platform_reason.ai_benchmark_runs_on_macos"))]
		AssertEqual(Expected.Length, Tests.Length,
			"Tests holds the four Windows checks in two titled groups, then the greyed AI benchmark")
		for Position, Label in Expected
			AssertEqual(Label, Tests[Position], "Tests keeps the topic order at " . Position)
		for Key in ["menu.debug.field_check_network", "menu.debug.composer_check", "menu.debug.send_probe",
				"menu.debug.hook_probe"]
			AssertEqual(-1, _MLG_RowStarting(Built, Key), "no check stays among the Debug rows: " . Key)
	} finally _CTC_ReleaseMenu(Built)
}
Test("menu layout: the user-facing Debug rows come first, Tests closes Diagnostic (debug-tests-submenu)",
	_MLG_DebugTestsCloseTheMenu)

; With no check for Windows, Debug draws no empty Tests submenu and leaves no
; separator behind it.
_MLG_DebugDrawsNoEmptyTests() {
	Root := _MR_GetManifestRoot()
	Saved := Root["debug_tests_menu"]
	Root["debug_tests_menu"] := []
	try {
		Built := _MI_BuildDebuggingMenu()
		try {
			Labels := _MLG_NativeLabels(Built)
			_MLG_AssertCleanSeparators(Labels, "Debug without a check")
			AssertEqual(-1, _MLG_RowStarting(Built, "menu.debug.tests"), "no Tests row without a check")
		} finally _CTC_ReleaseMenu(Built)
	} finally Root["debug_tests_menu"] := Saved
}
Test("menu layout: Debug draws no empty Tests submenu (debug-tests-submenu-empty)",
	_MLG_DebugDrawsNoEmptyTests)

; The shared corpus captions the Debug parent and the Tests submenu closing its
; Diagnostic group in English and French; its row lists belong to macOS and
; Linux, whose Debug rows differ from the Windows ones by declaration. Since
; 2026-12-19 the developer tools follow Tests under their own title, so Tests
; is the row just above the separator that heads them, not the last row.
_MLG_DebugCorpus() {
	global _SharedDir
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\menus\debug_parent.json", "UTF-8"))
	for _, Code in ["en", "fr"] {
		AssertTrue(Corpus.Has(Code), "the corpus captions the " . Code . " Debug parent")
		_MLG_WithLocale(Code, _MLG_CheckDebugCorpus.Bind(Code, Corpus[Code]))
	}
}

_MLG_CheckDebugCorpus(Code, Expected) {
	AssertEqual(Expected["parent"], t("menu.debug.title"), Code . ": the parent caption _MI_StageDebug adds")
	Built := _MI_BuildDebuggingMenu()
	try {
		Labels := _MLG_NativeLabels(Built)
		Header := 0
		for Position, Label in Labels
			if (Label == MenuSectionTitle(t("menu.debug.header_developer_tools")))
				Header := Position
		AssertTrue(Header > 2, Code . ": the developer tools title follows the Diagnostic group")
		AssertEqual("", Labels[Header - 1], Code . ": a separator sets the developer tools apart")
		AssertEqual(Expected["tests"], Labels[Header - 2], Code . ": the Tests submenu closes the Diagnostic group")
	} finally _CTC_ReleaseMenu(Built)
}
Test("menu layout: the Debug parent and its Tests submenu keep their corpus captions (debug-parent)",
	_MLG_DebugCorpus)

; Uninstall closes the Version / Updates submenu, after a separator, and keeps
; its label key and its action owner.
_MLG_UninstallClosesTheAboutMenu() {
	AssertEqual("about_updates, ---, about_changelog, about_releases_page, ---, start_at_login, uninstall",
		_MLG_Order("about_menu"), "about_menu must end with startup immediately above Uninstall")
	Entries := _MM_GetManifestRoot()["about_menu"]
	AssertEqual("menu.global.uninstall", Entries[Entries.Length]["i18n"], "Uninstall keeps its label key")
	Body := _DriverFuncBody("_MI_BuildAboutMenu")
	Assert(Body != "", "the About builder must exist before checking its commands")
	AssertTrue(RegExMatch(Body, '"uninstall",\s+ShowUninstallErgopti') > 0,
		"the About menu must dispatch uninstall to ShowUninstallErgopti")
}
Test("menu layout: Uninstall closes the Version / Updates submenu (menu-about-uninstall)",
	_MLG_UninstallClosesTheAboutMenu)

; Native labels, checked state and callbacks come from the unchanged startup owner.
_MLG_StartupRecord(State, *) {
	State.Calls += 1
	State.Enabled := !State.Enabled
}

_MLG_StartupPrecedesUninstall() {
	global _MenuDispatchCallbacks
	Body := _DriverFuncBody("_MI_BuildAboutMenu")
	Assert(Body != "", "the About builder must exist before checking its owner")
	AssertContains(Body, "StartupCommand := ToggleStartAtLogin", "the default command remains the native owner")
	AssertContains(Body, "StartupState := StartAtLoginEnabled", "the default state remains the native owner")
	for _, Enabled in [false, true] {
		State := { Enabled: Enabled, Calls: 0 }
		Built := _MI_BuildAboutMenu(_MLG_StartupRecord.Bind(State), () => State.Enabled)
		try {
			Count := TrayMenuItemCount(Built)
			AssertTrue(Count >= 3, "the installation group must be drawn")
			Position := Count - 2
			AssertEqual(t("menu.global.start_at_login"), _CTC_LabelAt(Built, Position),
				"startup sits immediately above Uninstall")
			AssertEqual(Enabled, _CTC_IsChecked(Built, Position), "the native owner supplies the checkmark")
			AssertEqual(0, State.Calls, "building the menu never changes startup")
			Id := DllCall("GetMenuItemID", "ptr", Built.Handle, "int", Position, "uint")
			AssertTrue(_MenuDispatchCallbacks.Has(Id), "the startup row retains its dispatcher callback")
			_MenuDispatchCallbacks[Id].Call("", Position + 1, Built)
			AssertEqual(1, State.Calls, "the row invokes its startup owner once")
			AssertEqual(!Enabled, State.Enabled, "the owner toggles the requested state")
		} finally _CTC_ReleaseMenu(Built)
		Rebuilt := _MI_BuildAboutMenu(_MLG_StartupRecord.Bind(State), () => State.Enabled)
		try AssertEqual(!Enabled, _CTC_IsChecked(Rebuilt, TrayMenuItemCount(Rebuilt) - 2),
			"the next build reads the owner's acknowledged state")
		finally _CTC_ReleaseMenu(Rebuilt)
	}
}
Test("menu layout: startup immediately precedes Uninstall and reads its native owner (menu-startup-placement)",
	_MLG_StartupPrecedesUninstall)
