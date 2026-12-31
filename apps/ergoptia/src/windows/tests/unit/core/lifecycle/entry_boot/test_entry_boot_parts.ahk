; tests/unit/core/lifecycle/entry_boot/test_entry_boot_parts.ahk

; ==============================================================================
; MODULE: The Parts A Boot Starts
; DESCRIPTION:
; Boots the real entry file as a user's, past what a smoke stops at, and reads
; which parts it started, in which order and with what: a part the entry forgets,
; starts too early or gives another file is a feature the user does not get.
; ==============================================================================

#Requires AutoHotkey v2.0

; The parts up to the point the keyboard is served, then the ones after it.
global ENTRY_BOOT_PREPARED := [
	'ReloadTimingTakeInherited()',
	'ReloadTakeOver("boot")',
	'StartupSmokeArmDeadline()',
	'Bundle_Init()',
	'ReloadTakeOver_Own(A11ySystem_AnnounceUiaUse)',
	'SFD_ConfigureUiaWorker(UIASW_RequestPassword, UIASW_Start, UIASW_ContextMatches)',
	'ReloadTakeOver_Own(KLPF_InitializeCleanup)',
	'_InstallSafeBootstrapTray()',
	'ConfigSchemaPrepareSource("<data>\config\autohotkey\config.toml")',
	'HotstringsConfigApplyMagicKey("§")',
	'HotstringsSeedLanguageCategoryGates(Map)',
	'ReloadTakeOver_Own(LoggerInit)',
	'ErrorDialog_Init(Map)',
	'ReadingPrefs_Init(Map)',
	'QuitConfirmation_Init(Map)',
	'TrayMenuStyle_Init()',
	'TrayMenuFont_Init()',
	'ProxyOverride_Init(Map)',
	'Updater_ConfigureManagedFailurePresenter(ManagedNetworkFailureContract, _Updater_ShowManagedDownloadFailure, _Updater_RetireManagedDownloadFailure)',
	'Updater_ConfigureDownloadProgressPresenter(Class)',
	'Updater_LoadChannel()',
	'ReloadTakeOver_Own(_DriverStartUpdateChecks)',
	'ReloadHandover_ReportFallback()',
	'HotPath_StartStatistics()',
	'I18nPreload()',
	'ConfigNotifyOlderSchemaAtBoot()',
	'UiStyle_WatchSystemAccessibility()',
	'WebView_WatchAppearance()',
	'HotstringsConfigLoadLlmPredictionColor()',
	'EnsurePersonalInfoTomlFile("<data>\config\personal_info.toml")',
	'EnsurePersonalHotstringFeature("mine")',
	'HotstringExtensions_Prepare(Map, Array)',
	'HotstringsTerminatorRecordsInitBoot(Object)',
	'HotstringsOverridesBoot()',
	'HotstringsDelimitersBoot()',
	'TapHoldMigrateFile("<data>\config\autohotkey\tap_hold.toml", "<shared>\tap_hold\data\defaults.toml")',
	'LoadTapHoldToml("<data>\config\autohotkey\tap_hold.toml", "<shared>\tap_hold\data\defaults.toml")',
	'ReloadTakeOver_Own(GestureSystemRetireDismissals)',
	'PersonalShortcutsInventorySeal(Map)',
	'MasterGateInitialize(Map, Map, IsCategoryGated, LoggerDebug)',
	'ReadScriptShortcutsConfig()',
	'WPMWidget_LoadConfig(Map)',
	'WPMTrayReadout_LoadConfig(Map)',
	'TapKeysReadConfig(Map)',
	'KeyCombinationsReadConfig(Map)',
	'TapHoldLoneTapReadConfig(Map)',
	'TapHoldOneShotTimeoutReadConfig(Map)',
	'ReloadTakeOver_Own(function)',
	'ReloadTakeOver_Own(_DriverReplayMenuCommands)',
	'ReloadTakeOver_Own(_DriverQueueBootFullSave)',
	'ReloadTakeOver_OwnKeys(_DriverStartKeyboardHook)',
	'BootHotkeyWindowOpen()',
	'HomeRowLoad("<data>\config\autohotkey\tap_hold.toml")',
	'HomeRowKeysCreate()',
	'_RegisterScriptAltGrHotkeys()',
	'DigitRow_RegisterBindings()',
	'GameKeys_RegisterReleases()',
	'GameChatMode_Init()',
	'KeylayoutEmulation_Boot("<data>\config\")',
	'KeyboardShortcutsBindAll()',
	'CapsWordAutoOffReadConfig(Map)',
	'StarSlotStart()',
	'BootHotkeyWindowClose()',
	'_InstallNativeStartupTray(function) requests quit',
	'ReloadTakeOver_Own(function)',
	'ReloadTakeOver_OwnKeys(_ReleasePhantomModifiers)',
	'RegisterAllHotstrings(1, 1)',
	'ReloadTakeOver_Keys("everything is prepared")',
	'HotstringPrefixWatcherInit()'
]
global ENTRY_BOOT_SERVED := [
	'ReloadTimingKeysServed("", <number>)',
	'ReloadTakeOver("the keys are served")',
	'LoggerDebug("Startup", "Metrics enabled — WPMWidget.visible={1}, show_graph={2}.", 1, 1)',
	'MF_StartFocusRefresh()',
	'BootProfile_Step("metrics", "focus refresh")',
	'BootProfile_Step("metrics", "keystats initialisation")',
	'BootProfile_Step("metrics", "keyboard capture")',
	'BootProfile_Step("metrics", "session watchers")',
	'BootProfile_Step("metrics", "mouse")',
	'BootProfile_Step("metrics", "sensors")',
	'BootProfile_Step("metrics", "window topology")',
	'BootProfile_Step("metrics", "audio and video")',
	'BootProfile_Step("metrics", "network")',
	'BootProfile_Step("metrics", "clipboard")',
	'BootProfile_Step("metrics", "regions of interest")',
	'ConfigRegistryCacheFlushPending()',
	'SuspendWatchdogStart()',
	'LLM_Menu_ActivateRuntime()',
	'MenuStartupCommands.NotifyReady()',
	'MenuPopulation.Start()',
	'ProxyOverride_ScheduleSealAtStart()',
	'HTTP_ScheduleCurlCheck(0)',
	'HealthCheck_StartWindowControl()',
	'ReportShortcut_Init()',
	'PerfCount("config_migrate.registry_checks", <number>)',
	'PerfCount("config_migrate.registry_deep_compares", <number>)',
	'PerfCounters_Flush()',
	'HSE_DeferredRegistrationStart()',
	'TimerArmOneShotMs(HotstringPrefixWatcherRebuildIndex, 1)',
	'TimerArmOneShotMs(function, 1)',
	'TimerArmOneShotMs(function, 1)',
	'TimerArmOneShotMs(function, 1)',
	'TimerArmOneShotMs(DictionaryLayer_BootStart, 1)',
	'TimerArmOneShotMs(TypographyLayer_BootStart, 1)',
	'KL_IngestStart()',
	'TrayStartupCommands.NotifyReady()',
	'TrayStartupClick.NotifyReady()',
	'PerfBudget_Report("BootProfile", "boot", <number>, <number>)',
	'DevSourceWatcher_Start("<driver>", "<clone>\.git", ReloadPreservingSuspend)',
	'FieldRun_Start("<clone>", function)',
	'_Updater_ArmRecoveryMaintenanceAfterReady()',
	'_Updater_ArmInheritedSwapFailureNotice()',
	'WebView_BeginBrowserWarmup()',
	'ConfigVolumeWarnIfRemote("<data>\config\")',
	'WPMTrayReadout_BootStart()',
	'KLWV_WarmSchedule("<data>\config\metrics", 20000)',
	'AltGrFamilyStartFollowing()',
	'HotPath_TimerSpan("Layout.Poll", CheckKeyboardLayoutChange)',
	'LayoutRegistryWatch_Start(CheckKeyboardLayoutChange)',
	'KeyboardHookGuard_Start()',
	'MenuRenderer_BetweenRows(KeyboardHookGuard_ServeHook)'
]
; What is armed for later: once each, but for the layout poll.
global ENTRY_BOOT_LATER := [
	'again and again CheckKeyboardLayoutChange()',
	'once ConfigUnusedKeysOffer("<data>\config\autohotkey\config.toml")',
	'once OnboardingImportRequest_OpenPending(OpenPersonalEditorImport)',
	'once SFD_StartFieldWatch(function) 1',
	'once ShellRunner_CheckWinPsAtStart()',
	'once TooltipPositionWarmStart()',
	'once UIASW_WarmStart()',
	'once WPMWidget_BootShow()',
	'once WPMWidget_PrewarmGraph()'
]

_EB_StartedFiles() {
	Files := _EB_HealthyFiles(), Config := "config\autohotkey\config.toml"
	Files[Config] := StrReplace(StrReplace(Files[Config], "[category_enabled]`n", "[category_enabled]`nshortcuts = true`n"),
		"[metrics]`n", "[shortcuts]`nwrap_text_if_selected = true`n"
		. "[metrics]`nwpm_widget_visible = true`nwpm_widget_graph = true`n")
	return Files
}

; The facts of one name, in the order they were written.
_EB_FactList(Boot, Name) {
	Found := []
	for Line in StrSplit(FileRead(Boot["root"] . "\facts.tsv", "UTF-8"), "`n", "`r")
		if InStr(Line, Name . "`t") == 1
			Found.Push(SubStr(Line, StrLen(Name) + 2))
	return Found
}

_EB_SameList(Expected, Actual, What) {
	for Index, Item in Expected
		AssertEqual(Item, Index <= Actual.Length ? Actual[Index] : "<nothing>", What . " " . Index)
	AssertEqual(Expected.Length, Actual.Length, What . ": nothing more")
}

_EB_Started() {
	Boot := _EB_Boot("started", _EB_StartedFiles())
	AssertEqual(0, Boot["code"], Boot["facts"].Get("uncaught", "") . SubStr(Boot["errors"], -1500))
	_EB_Fact(Boot, "inspected", "1")
	_EB_Fact(Boot, "screen_reader_flag", "0")
	_EB_Fact(Boot, "layout_poll_ms", "1000")
	_EB_Fact(Boot, "revealed_as", _EB_App() . " (pausiert)")
	_EB_Fact(Boot, "error_net", "ErgoptiGlobalErrorHandler")
	; The logs close last: they still take what the driver says while it leaves.
	_EB_Fact(Boot, "shutdown", "driver,logs")
	Expected := ENTRY_BOOT_PREPARED.Clone()
	Expected.Push(ENTRY_BOOT_SERVED*)
	_EB_SameList(Expected, _EB_FactList(Boot, "started"), "part")
	_EB_SameList(ENTRY_BOOT_LATER, _EB_FactList(Boot, "later"), "later part")
}
Test("entry boot: a boot starts every part, in order and with what the user chose (entry-boot)", _EB_Started)
