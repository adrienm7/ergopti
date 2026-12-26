; tests/unit/menu/builder/test_menu_command_rows.ahk

; ==============================================================================
; MODULE: Debug, Configuration and About Menu Command Rows
; DESCRIPTION:
; Every command row of the three menus menu/ui/builder/menu_init.ahk builds, read
; back from the native menu: a row whose command opens a window or a program must
; be registered with that command's owner, and a row whose command only changes
; state is clicked and its effect asserted.
;
; FEATURES & RATIONALE:
; 1. The click reads the registered callback by native item id, so a row bound to
;    a neighbour's command fails.
; 2. A tray rebuild asked by a click is only queued: the root owner is marked busy.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Harness ==========
; =============================
; =============================

; The first native row whose label starts with the text of an i18n key, searched
; through every submenu. Returns {menu, position, id} or false.
_TMCR_Find(TargetMenu, Key) {
	Prefix := StrReplace(t(Key), "&", "&&")
	loop TrayMenuItemCount(TargetMenu) {
		Position := A_Index - 1
		if InStr(_CTC_LabelAt(TargetMenu, Position), Prefix) == 1
			return {menu: TargetMenu, position: Position,
				id: DllCall("GetMenuItemID", "ptr", TargetMenu.Handle, "int", Position, "uint")}
		Child := DllCall("GetSubMenu", "ptr", TargetMenu.Handle, "int", Position, "ptr")
		if Child {
			Found := _TMCR_Find(MenuFromHandle(Child), Key)
			if IsObject(Found)
				return Found
		}
	}
	return false
}

; The registered command of the row an i18n key names.
_TMCR_Command(TargetMenu, Key) {
	global _MenuDispatchCallbacks
	Row := _TMCR_Find(TargetMenu, Key)
	Assert(IsObject(Row), "the menu draws the row " . Key)
	Assert(_MenuDispatchCallbacks.Has(Row.id), "the row " . Key . " is clickable")
	return _MenuDispatchCallbacks[Row.id]
}

; Runs Body over a configuration fixture while every tray rebuild is only queued,
; then restores the live globals the clicks change.
_TMCR_WithFixture(Body) {
	global ConfigurationFile, _TrayRootActive, _TrayRootRequestedGeneration, _ED_Enabled, LOGGER_MIN_LEVEL
	Fixture := _ScopeOwnerFixture('[script]`n')
	SavedPath := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	SavedActive := _TrayRootActive, SavedGeneration := _TrayRootRequestedGeneration
	SavedDialog := _ED_Enabled, SavedLevel := LOGGER_MIN_LEVEL
	try {
		ConfigurationFile := Fixture.path
		_TrayRootActive := true
		Body.Call(Fixture)
	} finally {
		ConfigurationFile := IsSet(SavedPath) ? SavedPath : unset
		_TrayRootActive := SavedActive
		_TrayRootRequestedGeneration := SavedGeneration
		_ED_Enabled := SavedDialog
		LOGGER_MIN_LEVEL := SavedLevel
		_LoggerRefreshFastFlags()
		_ScopeOwnerCleanup(Fixture)
	}
}

; Runs Body while collecting the log lines and the notices shown.
; @returns {Object} {log, notices}
_TMCR_Observe(Body) {
	global _NotifierDisplaySink, LOGGER_MIN_LEVEL
	SavedSink := _NotifierDisplaySink, SavedLevel := LOGGER_MIN_LEVEL
	Seen := {log: "", notices: []}
	Record(Line) => Seen.log .= Line . "`n"
	Show(Message, Title, Flag) {
		Seen.notices.Push(Message)
		return 1
	}
	try {
		LOGGER_MIN_LEVEL := "DEBUG"
		_LoggerRefreshFastFlags()
		LoggerSetTestSink(Record)
		NotifierSetDisplaySink(Show)
		Body.Call()
	} finally {
		LoggerClearTestSink()
		NotifierSetDisplaySink(SavedSink)
		LOGGER_MIN_LEVEL := SavedLevel
		_LoggerRefreshFastFlags()
	}
	return Seen
}





; ===============================
; ===============================
; ======= 2/ Debug menu =========
; ===============================
; ===============================

_TMCR_DebugOwners() {
	Built := _MI_BuildDebuggingMenu()
	try {
		for Key, Owner in Map("menu.debug.window_spy", WindowSpy, "menu.debug.list_vars", ActivateListVars,
				"menu.debug.key_history", ActivateKeyHistory, "menu.debug.open_logs", OpenLogsFolder,
				"menu.debug.open_today_log", OpenTodayLog, "menu.debug.open_error_log", OpenErrorLog,
				"menu.debug.field_check_network", NetworkCheck_Command,
				"menu.debug.composer_check", ComposerCheck_Command,
				"menu.debug.send_probe", InputProbe_SendComparisonCommand,
				"menu.debug.hook_probe", InputProbe_HookOrderCommand)
			AssertTrue(_TMCR_Command(Built, Key) == Owner, Key . " runs its own command")
		Health := _TMCR_Command(Built, "menu.debug.healthcheck")
		AssertTrue(Health is MenuStartupUiCommand, "the diagnostics window opens before input readiness")
		AssertTrue(Health.Callback == ShowHealthCheck, "the diagnostics row opens the diagnostics window")
		AssertTrue(Health.ReadyFn == MenuStartupDiagnosticsReady, "it waits for its own cleanup owner only")
	} finally _CTC_ReleaseMenu(Built)
}
Test("menu rows: each Debug row is bound to its own command", _TMCR_DebugOwners)

; The report rows are clicked with an unreadable diagnostics configuration: the
; command starts, refuses and says so, and opens nothing.
_TMCR_DebugReports() {
	global _HC_Config
	Saved := IsSet(_HC_Config) ? _HC_Config : 0
	Built := _MI_BuildDebuggingMenu()
	try {
		_HC_Config := Map()
		for Key, Lines in Map(
				"menu.debug.report_bug", ["Reporting a bug from the Debug menu", "Bug report failed"],
				"menu.debug.suggest_feature", ["Opening the feature request form", "Feature request failed"]) {
			Command := _TMCR_Command(Built, Key)
			Answer := ""
			Seen := _TMCR_Observe(() => Answer := Command.Call())
			AssertFalse(Answer, Key . " answers its refusal")
			for Line in Lines
				AssertContains(Seen.log, Line, Key . " runs its own report")
			AssertEqual(1, Seen.notices.Length, Key . " tells the user once")
			AssertEqual(t("notify.github_report_failed"), Seen.notices[1])
		}
	} finally {
		_HC_Config := Saved
		_CTC_ReleaseMenu(Built)
	}
}
Test("menu rows: the bug and feature rows run their own report", _TMCR_DebugReports)

; With no logs folder to read, the export starts, fails and says so.
_TMCR_DebugExport() {
	global _LogsDir
	SavedDir := IsSet(_LogsDir) ? _LogsDir : ""
	Name := AppDirsWindowsLogsBaseEnv(), SavedEnv := EnvGet(Name)
	Built := _MI_BuildDebuggingMenu()
	try {
		Command := _TMCR_Command(Built, "menu.debug.export_logs")
		_LoggerFlush(true)
		_LogsDir := ""
		EnvSet(Name, "")
		Seen := _TMCR_Observe(() => Command.Call())
		AssertContains(Seen.log, "Exporting the logs as one archive.")
		AssertContains(Seen.log, "The logs could not be exported")
		AssertEqual(1, Seen.notices.Length, "the refusal is shown")
	} finally {
		EnvSet(Name, SavedEnv)
		_LogsDir := SavedDir
		_CTC_ReleaseMenu(Built)
	}
}
Test("menu rows: the export row exports the logs", _TMCR_DebugExport)

_TMCR_DebugFieldReport() {
	Built := _MI_BuildDebuggingMenu()
	Said := []
	try {
		Command := _TMCR_Command(Built, "menu.debug.field_report")
		_FieldReport_SetBusy(true)
		TestMsgBoxResponder((Text, *) => Said.Push(Text))
		Seen := _TMCR_Observe(() => Command.Call())
		AssertContains(Seen.log, "The field report refused: it is still running.")
		AssertEqual(1, Said.Length, "the user is told why nothing new opens")
		AssertEqual(t("field_check.busy"), Said[1])
	} finally {
		TestMsgBoxResponder("")
		_FieldReport_SetBusy(false)
		_CTC_ReleaseMenu(Built)
	}
}
Test("menu rows: the field report row starts the field report", _TMCR_DebugFieldReport)

_TMCR_DebugSwitches(Fixture) {
	global _ED_Enabled, LOGGER_MIN_LEVEL, _TrayRootRequestedGeneration
	for Start in [false, true] {
		_ED_Enabled := Start
		Built := _MI_BuildDebuggingMenu()
		try {
			Row := _TMCR_Find(Built, "menu.debug.show_error_dialog")
			AssertEqual(Start, _CTC_IsChecked(Row.menu, Row.position), "the tick is the live setting")
			Before := _TrayRootRequestedGeneration
			AssertTrue(_TMCR_Command(Built, "menu.debug.show_error_dialog").Call())
			AssertEqual(!Start, _ED_Enabled, "one click flips the error window setting")
			AssertEqual(Before + 1, _TrayRootRequestedGeneration, "the tray is rebuilt so the tick follows")
		} finally _CTC_ReleaseMenu(Built)
	}
	; Without an injected setter the detailed log is stored by the logger itself.
	LOGGER_MIN_LEVEL := "INFO"
	Built := _MI_BuildDebuggingMenu()
	try {
		AssertTrue(_TMCR_Command(Built, "menu.debug.detailed_log").Call())
		AssertEqual("DEBUG", LOGGER_MIN_LEVEL, "the click turns the detailed log on")
		AssertEqual("DEBUG", TOML_ParseFreshFile(Fixture.path)["script"][ConfigLeaf.LOG_LEVEL])
	} finally _CTC_ReleaseMenu(Built)
}
Test("menu rows: the two Debug switches store what they toggle", _TMCR_WithFixture.Bind(_TMCR_DebugSwitches))





; =======================================
; =======================================
; ======= 3/ Configuration menu =========
; =======================================
; =======================================

_TMCR_ConfigurationOwners() {
	global _Stub_OnboardingMenuOpens
	Built := _MI_BuildConfigurationMenu()
	try {
		for Key, Owner in Map("menu.global.clean_unused_keys", ShowUnusedConfigKeysCleanup,
				"menu.global.config_folder", FilePathsEditor, "menu.debug.proxy_override", ProxyOverride_Command,
				"menu.configuration.network_connections", Updater_OpenNetworkDocument)
			AssertTrue(_TMCR_Command(Built, Key) == Owner, Key . " runs its own command")
		Before := _Stub_OnboardingMenuOpens
		_TMCR_Command(Built, "menu.global.setup_wizard").Call()
		AssertEqual(Before + 1, _Stub_OnboardingMenuOpens, "the wizard row opens the setup wizard")
	} finally _CTC_ReleaseMenu(Built)
}
Test("menu rows: each Configuration row is bound to its own command", _TMCR_ConfigurationOwners)

_TMCR_ConfirmQuit(Fixture) {
	global _TrayRootRequestedGeneration
	Initial := QuitConfirmation_IsEnabled()
	try {
		for Step in [!Initial, Initial] {
			Built := _MI_BuildConfigurationMenu()
			try {
				Row := _TMCR_Find(Built, "menu.configuration.confirm_quit")
				AssertEqual(!Step, _CTC_IsChecked(Row.menu, Row.position), "the tick is the live setting")
				Before := _TrayRootRequestedGeneration
				_TMCR_Command(Built, "menu.configuration.confirm_quit").Call()
				AssertEqual(Step, QuitConfirmation_IsEnabled(), "one click flips the confirmation")
				AssertEqual(Before + 1, _TrayRootRequestedGeneration)
			} finally _CTC_ReleaseMenu(Built)
		}
	} finally {
		if QuitConfirmation_IsEnabled() != Initial
			QuitConfirmation_SetEnabled(Initial, , , () => 0)
	}
}
Test("menu rows: the Quit confirmation row toggles and stores it", _TMCR_WithFixture.Bind(_TMCR_ConfirmQuit))

; Each reading row offers its values; the last one that is not ticked is chosen.
_TMCR_ReadingChoices(Fixture) {
	global _MenuDispatchCallbacks
	for Leaf, Key in Map(ConfigLeaf.READING_FONT, "menu.configuration.reading_font",
			ConfigLeaf.READING_SPACING, "menu.configuration.reading_spacing") {
		Saved := ReadingPrefs_Get(Leaf)
		Built := _MI_BuildConfigurationMenu()
		try {
			Row := _TMCR_Find(Built, Key)
			Assert(IsObject(Row), Key . " is drawn")
			Choices := MenuFromHandle(DllCall("GetSubMenu", "ptr", Row.menu.Handle, "int", Row.position, "ptr"))
			Ticked := 0, Other := -1
			loop TrayMenuItemCount(Choices) {
				if _CTC_IsChecked(Choices, A_Index - 1)
					Ticked += 1
				else
					Other := A_Index - 1
			}
			AssertEqual(1, Ticked, Key . " ticks its current value")
			Assert(Other >= 0, Key . " offers another value")
			Id := DllCall("GetMenuItemID", "ptr", Choices.Handle, "int", Other, "uint")
			_MenuDispatchCallbacks[Id].Call("", Other + 1, Choices)
			Chosen := ReadingPrefs_Get(Leaf)
			AssertTrue(Chosen != Saved, Key . " applies the chosen value")
			AssertEqual(Chosen, TOML_ParseFreshFile(Fixture.path)["script"][Leaf], Key . " stores it")
		} finally {
			_CTC_ReleaseMenu(Built)
			if ReadingPrefs_Get(Leaf) != Saved
				ReadingPrefs_Set(Leaf, Saved, , , () => 0)
		}
	}
}
Test("menu rows: the reading choices apply and store the chosen value", _TMCR_WithFixture.Bind(_TMCR_ReadingChoices))

; Both reset rows reach the global scope owner, which refuses an empty
; configuration path before it writes anything.
_TMCR_ResetRows() {
	global ConfigurationFile
	Saved := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	Built := _MI_BuildConfigurationMenu()
	try {
		ConfigurationFile := ""
		for Key in ["common.restore_recommended", "common.clear_to_system"] {
			Command := _TMCR_Command(Built, Key)
			Said := ""
			try Command.Call()
			catch as Err
				Said := Err.Message
			AssertEqual("The global configuration path is invalid.", Said, Key . " reaches the global scope")
		}
	} finally {
		ConfigurationFile := IsSet(Saved) ? Saved : unset
		_CTC_ReleaseMenu(Built)
	}
}
Test("menu rows: the reset rows of Configuration apply the global scope", _TMCR_ResetRows)

_TMCR_GlobalModes() {
	for Id, Touched in Map(MenuCommand.SCOPE_RESTORE, 0, MenuCommand.SCOPE_CLEAR, 1) {
		Fixture := _ScopeOwnerFixture()
		Fixture.options["path"] := ""
		try {
			Commands := _MI_GlobalScopeCommands(Fixture.options)
			AssertEqual(2, Commands.Count, "the group is the restore and the clear")
			Assert(Commands.Has(Id), Id)
			AssertThrows(Commands[Id], Id . " reads the injected path")
			AssertEqual(0, Fixture.touchpad.Length, "a refused scope leaves the touchpad alone")
		} finally _ScopeOwnerCleanup(Fixture)
	}
}
Test("menu rows: the global scope commands read the injected owners", _TMCR_GlobalModes)





; ===============================
; ===============================
; ======= 4/ About menu =========
; ===============================
; ===============================

_TMCR_AboutOwners() {
	Built := _MI_BuildAboutMenu((*) => 0, () => false)
	try {
		AssertTrue(_TMCR_Command(Built, "menu.about.changelog") == Updater_ShowChangelog,
			"the changelog row opens the changelog")
		AssertTrue(_TMCR_Command(Built, "menu.about.open_releases_page") == Updater_OpenReleasesPage,
			"the releases row opens the releases page")
		Uninstall := _TMCR_Find(Built, "menu.global.uninstall")
		Assert(IsObject(Uninstall), "the uninstall row is drawn")
		State := DllCall("GetMenuState", "ptr", Built.Handle, "uint", Uninstall.position, "uint", 0x400, "uint")
		AssertTrue((State & 0x3) != 0, "a source run has nothing to uninstall: the row is greyed")
	} finally _CTC_ReleaseMenu(Built)
}
Test("menu rows: each About row is bound to its own command", _TMCR_AboutOwners)

_TMCR_InstalledRows() {
	global UPDATER_LATEST_RELEASE
	Saved := IsSet(UPDATER_LATEST_RELEASE) ? UPDATER_LATEST_RELEASE : ""
	Identity := Map("kind", "release", "version", "1.2.3", "commit", "abcdef123")
	try {
		UPDATER_LATEST_RELEASE := ""
		Rows := _MI_AboutUpdateRows(false, (*) => 0, () => Identity)
		Version := Updater_VersionRowLabel("release", "1.2.3", "abcdef123")
		AssertEqual(Updater_PendingVersionLabel(Version, ""), Rows[1]["label"])
		AssertTrue(Rows[1]["action"] == Updater_OpenCurrentRelease, "the version row opens its release")
		AssertTrue(Rows[4]["action"] == Updater_OneClickUpdate, "the check row checks and updates")
		AssertFalse(Rows[4]["disabled"], "an idle updater can be asked to check")
		UPDATER_LATEST_RELEASE := {Tag: "v9.9.9"}
		Pending := _MI_AboutUpdateRows(false, (*) => 0, () => Identity)
		AssertEqual(Updater_PendingVersionLabel(Version, "v9.9.9"), Pending[1]["label"],
			"a release already found is named on the version row")
		AssertTrue(Pending[1]["label"] != Rows[1]["label"])
	} finally UPDATER_LATEST_RELEASE := Saved
}
Test("menu rows: an installed build's version row names and opens its release", _TMCR_InstalledRows)

_TMCR_Cadence() {
	global UPDATER_CHECK_INTERVAL
	Saved := UPDATER_CHECK_INTERVAL
	Asked := []
	Record(Seconds, *) => (Asked.Push(Seconds), true)
	try {
		UPDATER_CHECK_INTERVAL := 86400
		Modes := _MI_UpdateModeRow(Record, false)["items"]
		AssertEqual(2, Modes.Length)
		for Item in Modes
			Item["action"].Call()
		AssertEqual(2, Asked.Length, "both modes write an interval")
		Zeros := (Asked[1] == 0) + (Asked[2] == 0)
		AssertEqual(1, Zeros, "one mode turns the checks off")
		AssertEqual(86400, Asked[1] + Asked[2], "the other keeps the interval in force")
		AssertEqual(UpdateSchedule_ModeChoice(86400), _MI_UpdateModeChoice())
		UPDATER_CHECK_INTERVAL := 0
		AssertEqual(UpdateSchedule_ModeChoice(0), _MI_UpdateModeChoice(), "the choice follows the live interval")
		UPDATER_CHECK_INTERVAL := 86400
		Asked.Length := 0
		Items := _MI_FrequencyPickerRow(Record, false)["items"]
		for Item in Items
			Item["action"].Call()
		Presets := UpdateSchedule_Presets()
		AssertEqual(Presets.Length, Asked.Length)
		for Index, Preset in Presets
			AssertEqual(Preset["seconds"], Asked[Index], "preset row " . Index . " writes its own interval")
	} finally UPDATER_CHECK_INTERVAL := Saved
}
Test("menu rows: the update mode and frequency write the chosen interval", _TMCR_Cadence)
