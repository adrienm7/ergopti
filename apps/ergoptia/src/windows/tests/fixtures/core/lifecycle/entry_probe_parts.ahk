; tests/fixtures/core/lifecycle/entry_probe_parts.ahk

; ==============================================================================
; MODULE: The Parts A Boot Starts
; DESCRIPTION:
; Records, in one boot, each part the entry file starts and what it hands to it.
; The smoke is turned off after its last check but one, so the entry goes on as it
; does for a user, up to what it arms for the moments after the driver is ready.
; ==============================================================================

#Requires AutoHotkey v2.0

; How long what the entry arms for after ready is waited for: twice its longest delay,
; so a part that would come back is seen twice. The other choices arm nothing later
; than the second poll of the layout.
global ENTRY_PROBE_AFTER_MS := EntryProbe.Scenario == "other" ? 2800 : 5300

; Parts that do their work, and parts that would reach outside this test.
global ENTRY_PROBE_PARTS := [ReloadTakeOver_Own, ReloadTakeOver_OwnKeys, ReloadTakeOver, ReloadTakeOver_Keys,
	ReloadTimingTakeInherited, SFD_ConfigureUiaWorker, StartupSmokeArmDeadline, Bundle_Init,
	_InstallSafeBootstrapTray, ConfigSchemaPrepareSource, HotstringsConfigApplyMagicKey,
	HotstringsSeedLanguageCategoryGates, ErrorDialog_Init, ReadingPrefs_Init, QuitConfirmation_Init,
	TrayMenuStyle_Init, TrayMenuFont_Init, ProxyOverride_Init, Updater_ConfigureManagedFailurePresenter,
	Updater_ConfigureDownloadProgressPresenter, Updater_LoadChannel, ReloadHandover_ReportFallback,
	HotPath_StartStatistics, I18nPreload, ConfigNotifyOlderSchemaAtBoot, UiStyle_WatchSystemAccessibility,
	WebView_WatchAppearance, HotstringsConfigLoadLlmPredictionColor, EnsurePersonalInfoTomlFile,
	EnsurePersonalHotstringFeature, HotstringExtensions_Prepare, HotstringsTerminatorRecordsInitBoot,
	HotstringsOverridesBoot, HotstringsDelimitersBoot, TapHoldMigrateFile, LoadTapHoldToml,
	PersonalShortcutsInventorySeal, MasterGateInitialize, ReadScriptShortcutsConfig, WPMWidget_LoadConfig,
	WPMTrayReadout_LoadConfig, TapKeysReadConfig, KeyCombinationsReadConfig, TapHoldLoneTapReadConfig,
	TapHoldOneShotTimeoutReadConfig, BootHotkeyWindowOpen, HomeRowLoad, HomeRowKeysCreate,
	_RegisterScriptAltGrHotkeys, DigitRow_RegisterBindings, GameKeys_RegisterReleases, GameChatMode_Init,
	KeylayoutEmulation_Boot, KeyboardShortcutsBindAll, CapsWordAutoOffReadConfig, StarSlotStart,
	BootHotkeyWindowClose, _InstallNativeStartupTray, RegisterAllHotstrings, HotstringPrefixWatcherInit,
	ReloadTimingKeysServed, MF_StartFocusRefresh, BootProfile_Step, ConfigRegistryCacheFlushPending,
	SuspendWatchdogStart, LLM_Menu_ActivateRuntime, HealthCheck_StartWindowControl, ReportShortcut_Init,
	PerfCount, PerfBudget_Report, LoggerDebug, PerfCounters_Flush, HSE_DeferredRegistrationStart, TimerArmOneShotMs, KL_IngestStart,
	HotPath_TimerSpan]
global ENTRY_PROBE_OUTER_PARTS := [KeyboardArbiterEnsureForLedger, PauseLayoutSwitch_ApplyStartup,
	ProxyOverride_ScheduleSealAtStart, HTTP_ScheduleCurlCheck, _Updater_ArmRecoveryMaintenanceAfterReady,
	_Updater_ArmInheritedSwapFailureNotice, LegacyRename_ArmAfterReady, LegacyRename_TakeInheritedRetire,
	UIASW_WarmStart, TooltipPositionWarmStart, WebView_BeginBrowserWarmup, ConfigUnusedKeysOffer,
	OnboardingImportRequest_OpenPending, ConfigVolumeWarnIfRemote, BuildLanguageMenuDeferred,
	WPMWidget_PrewarmGraph, WPMWidget_BootShow, WPMTrayReadout_BootStart, KLWV_WarmSchedule,
	AltGrFamilyStartFollowing, CheckKeyboardLayoutChange, LayoutRegistryWatch_Start, KeyboardHookGuard_Start,
	MenuRenderer_BetweenRows, ShellRunner_CheckWinPsAtStart, SFD_StartFieldWatch, DevSourceWatcher_Start,
	FieldRun_Start]
; What the entry tells, once the driver is ready, to those that kept a click waiting.
global ENTRY_PROBE_TOLD := [[MenuStartupCommands, "NotifyReady"], [TrayStartupCommands, "NotifyReady"],
	[TrayStartupClick, "NotifyReady"], [MenuPopulation, "Start"]]
global ENTRY_PROBE_STARTED := [], ENTRY_PROBE_LATER := Map()

EntryProbe_ArmParts() {
	for Part in ENTRY_PROBE_PARTS
		EntryProbe_Watch(Part, true)
	for Part in ENTRY_PROBE_OUTER_PARTS
		EntryProbe_Watch(Part, false)
	for Pair in ENTRY_PROBE_TOLD
		EntryProbe_WatchTold(Pair[1], Pair[2])
	; A checkout is a clone, whatever its folder: the driver is told of one of its own.
	Close := EntryOriginal(ConfigMigrateBootReadsClose)
	EntryReplace(ConfigMigrateBootReadsClose, (Values*) => (EntryProbe_AsClone(), Close(Values*)))
	if EntryProbe.Scenario == "other"
		EntryReplace(LLM_Menu_ActivateRuntime, EntryProbe_NotYet)
	; It writes which AI graph the next start of this checkout loads.
	EntryReplace(AiOffVariant_ScheduleRefresh, (*) => 0)
	; Under Wine the menu style logs an error, whose window needs a browser.
	EntryReplace(_ErrorDialog_Present, (*) => 0)
	EntryReplace(FieldReport_ShowInterruptedRun, EntryProbe_LeaveSmoke)
}

EntryProbe_AsClone() {
	; A pause pressed just before ready rebuilds the menu and leaves its languages for later.
	if EntryProbe.Scenario == "other"
		global _LangMenuBuildPending := true
	EntryReplace(DevSource_Root, (*) => "<clone>")
	EntryReplace(DevSource_Resolution, (*) => Map("root", "<clone>", "origin", "the test"))
	EntryReplace(DevSource_GitDir, (Root) => Root . "\.git")
}

; AI commands that wait for a dependency, in a boot that is no quarantined smoke.
EntryProbe_NotYet(*) {
	global _LLM_Menu, _LLM_Menu_RuntimeActivated := false, _DriverSmokeInputQuarantined := false
	; Without its server the AI turns itself off, sooner or later than this line.
	_LLM_Menu["enabled"] := true
}

EntryProbe_WatchTold(Owner, Name) {
	Told := Owner.Prototype.GetOwnPropDesc(Name).Call
	Owner.Prototype.DefineProp(Name, {call: Watched})
	Watched(Self, Values*) {
		if EntryProbe_Caller() == "entry"
			ENTRY_PROBE_STARTED.Push(Owner.Prototype.__Class . "." . Name . "()")
		return Told(Self, Values*)
	}
}

; What a function handed to a part answers, where its name says nothing.
EntryProbe_Asked(Part, Values) {
	global _DriverSmokeInputQuarantined
	; From here on, this boot is one the user can type in.
	if Part == HotstringPrefixWatcherInit && EntryProbe.Scenario == "other"
		_DriverSmokeInputQuarantined := false
	if Part == SFD_StartFieldWatch
		return Values[1].Call()
	if Part != _InstallNativeStartupTray
		return ""
	; The icon that appears next is that of a driver nobody paused.
	if EntryProbe.Scenario == "other"
		Suspend(false)
	Request := TrayStartupCommands.Prototype.GetOwnPropDesc("Request")
	TrayStartupCommands.Prototype.DefineProp("Request", {call: (Self, Id, *) => "requests " . Id})
	try return Values[1].Call("quit")
	catch as Refused
		return Type(Refused)
	finally TrayStartupCommands.Prototype.DefineProp("Request", Request)
}

; Records the calls of the entry file, and those of a timer, then lets the part work.
EntryProbe_Watch(Part, Works) {
	Part.DefineProp("Call", {call: Watched})
	Watched(Self, Values*) {
		From := EntryProbe_Caller()
		Said := Part.Name . "(" . EntryProbe_Values(Values) . ")"
		if From != "" && (Asked := EntryProbe_Asked(Part, Values)) !== ""
			Said .= " " . Asked
		if From == "entry"
			ENTRY_PROBE_STARTED.Push(Said)
		else if From == "timer"
			ENTRY_PROBE_LATER[Said] := ENTRY_PROBE_LATER.Get(Said, 0) + 1
		if !Works && From != ""
			return true
		Part.DeleteProp("Call")
		try
			return Part(Values*)
		finally
			Part.DefineProp("Call", {call: Watched})
	}
}

; Who called the watched part: "" for another file of the driver.
EntryProbe_Caller() {
	; This function, the watched part, then the line that called it.
	; Taken on a line of its own: a stack quotes the line it is asked on.
	Stack := Error("").Stack
	Lines := StrSplit(Stack, "`n", "`r")
	if InStr(Lines[3], ">") == 1 || InStr(Lines[3], " : [_HotPathRunTimerSpan] ")
		return "timer"
	return RegExMatch(Lines[3], "\\(" . EntryProbe_AppStem() . "\.ahk|\.ergopti_entry_released\.tmp) \(\d+\) : \[\] ") ? "entry" : ""
}

EntryProbe_AppStem() => RepoPaths.Products["app.file_stem"]

EntryProbe_Values(Values) {
	Text := ""
	for Index, Value in Values
		Text .= (Index > 1 ? ", " : "") . EntryProbe_Shown(Value?)
	return Text
}
EntryProbe_Shown(Value := "<default>") {
	if Value is Func
		return Value.Name == "" ? "function" : Value.Name
	if IsObject(Value)
		return Type(Value)
	Text := StrReplace(String(Value), EnvGet("ENTRY_PROBE_DATA"), "<data>")
	return Value is String ? '"' . Text . '"' : Text
}

; What changes from one run to the next: a tick, how many operations were counted.
EntryProbe_Steady(Started) {
	Text := StrReplace(StrReplace(Started, _SharedDir, "<shared>"), _DriverDir, "<driver>")
	if InStr(Text, "PerfBudget_Report(") == 1
		return RegExReplace(Text, "\d+, \d+\)$", "<number>, <number>)")
	return RegExReplace(Text, InStr(Text, "PerfCount(") == 1 ? "\d+\)$" : "\d{6,}\)$", "<number>)")
}

EntryProbe_LeaveSmoke(*) {
	global _DriverStartupSmokeDir := "", ENTRY_PROBE_COMPILED := true
	SetTimer(EntryProbe_AfterReady, -ENTRY_PROBE_AFTER_MS)
}

EntryProbe_AfterReady() {
	global IUIAutomationActivateScreenReader
	for Started in ENTRY_PROBE_STARTED
		EntryFact("started", EntryProbe_Steady(Started))
	for Started, Times in ENTRY_PROBE_LATER
		EntryFact("later", (Times == 1 ? "once " : "again and again ") . Started)
	EntryFact("layout_poll_ms", _LAYOUT_POLL_INTERVAL_MS)
	; Windows would otherwise start talking to a screen reader nobody uses.
	EntryFact("screen_reader_flag", IUIAutomationActivateScreenReader)
	EntryProbe_NetFact()
	EntryFact("inspected", 1)
	try _LoggerFlush(true)
	; The driver ends as a session end asks it to: its shutdown handler answers.
	EntryReplace(Ergopti_OnShutdown, EntryProbe_ShutDown)
	EntryReplace(_LoggerOnExitFlush, (*) => (EntryFact("shutdown", "logs"), 0))
	SetTimer(() => DllCall("ExitProcess", "UInt", 4), -1000)
	DllCall("PostMessageW", "Ptr", A_ScriptHwnd, "UInt", 0x10, "Ptr", 0, "Ptr", 0)
}

EntryProbe_ShutDown(*) {
	EntryFact("shutdown", "driver")
	return 0
}
