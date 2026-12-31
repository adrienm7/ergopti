; tests/fixtures/core/lifecycle/entry_probe_builds.ahk

; ==============================================================================
; MODULE: Starts Of A Released Driver
; DESCRIPTION:
; What the entry file does before it loads anything, when it runs as a released
; executable: a copy of the entry whose A_IsCompiled is true and whose own path is
; the one the test gives. The boot stops once the folders are known. The first run
; stops where its wizard opens. Also a driver that prepares beside the one it replaces,
; and one whose menu a pause holds back.
; ==============================================================================

#Requires AutoHotkey v2.0

; What the copied entry reads instead of A_IsCompiled and A_ScriptFullPath.
global ENTRY_PROBE_COMPILED := EntryProbe.Scenario == "released", ENTRY_PROBE_EXE := EnvGet("ENTRY_PROBE_EXE")

; No smoke stops these boots: nothing of them may reach the keyboard or a driver
; that runs beside the test.
EntryProbe_ArmReal() {
	Suspend(true)
	EntryReplace(_DriverTakeSingleOwnership, (*) => EntryFact("ownership", "asked"))
	EntryReplace(_PersonalShortcutsBootAllowsReload, (Compiled, Smoke) => (EntryFact("boot_reload", Compiled . "," . Smoke), false))
}

EntryProbe_ArmReleased() {
	if EnvGet("ERGOPTI_STARTUP_SMOKE_DIR") == ""
		EntryProbe_ArmReal()
	LegacyRename_TakeInheritedRetire.DefineProp("Call", {call: EntryProbe_Retire})
	EntryReplace(Bundle_Init, EntryProbe_Extracted)
}
EntryProbe_Retire(Self, &Outcome) {
	Outcome := "exited"
	return "former.exe"
}

; The bundle mirrors the repository, so the clone stands for an extracted one.
EntryProbe_Extracted(*) {
	global _BundleDir := EntryProbe_Full(A_ScriptDir . "\..\..\..\..")
	EntryReplace(BootProfile_Stamp, (Name) => Name == "Bundle extracted" ? 0 : EntryProbe_ReleasedFacts())
}

EntryProbe_ReleasedFacts() {
	global _BundleDir, _AppDir, _StaticDir, _VendorDir, _ImgDir
	global _DriverOnlyWaits, _UpdaterRecoveryDescriptor, _UpdaterRecoveryPublishTarget, _UpdaterRecoveryPublishStage
	global _UpdaterRecoveryClaimPath, _UpdaterRecoveryCleanupPath, _UpdaterInheritedBootReadyName
	global _UpdaterInheritedSwapFailurePath, _UpdaterInheritedSwapFailure, _LegacyRenameRetirePath, _LegacyRenameOutcome
	for Name, Value in Map("only_waits", _DriverOnlyWaits, "recovery", _UpdaterRecoveryDescriptor is Map ? 1 : 0,
			"publish_target", _UpdaterRecoveryPublishTarget, "publish_stage", _UpdaterRecoveryPublishStage,
			"claim", _UpdaterRecoveryClaimPath, "cleanup", _UpdaterRecoveryCleanupPath,
			"boot_ready", _UpdaterInheritedBootReadyName, "swap_path", _UpdaterInheritedSwapFailurePath,
			"swap_failure", _UpdaterInheritedSwapFailure, "former", _LegacyRenameRetirePath . "," . _LegacyRenameOutcome,
			"app", _AppDir, "static", _StaticDir, "vendor", _VendorDir, "img", _ImgDir)
		EntryFact("released_" . Name, StrReplace(StrReplace(Value, EnvGet("ENTRY_PROBE_DATA"), "<data>"), _BundleDir, "<bundle>"))
	; What a child process would inherit again.
	EntryFact("released_inherited", "[" . EnvGet("ERGOPTI_UPDATER_RECOVERY_CLEANUP") . EnvGet("ERGOPTI_UPDATER_BOOT_READY")
		. EnvGet("ERGOPTI_UPDATER_SWAP_TERMINAL") . "]")
	EntryFact("released_tray", DllCall("GetMenuItemCount", "Ptr", A_TrayMenu.Handle, "Int") > 0 ? 1 : 0)
	DllCall("ExitProcess", "UInt", 0)
}

; A first run, up to the wizard, which waits for the user and then reloads.
EntryProbe_ArmWizard() {
	EntryProbe_ArmReal()
	for Part in [ReloadTakeOver, _InstallSafeBootstrapTray, ConfigSchemaPrepareSource]
		EntryProbe_Watch(Part, true)
	EntryReplace(Onboarding_Run, EntryProbe_Wizard)
}
EntryProbe_Wizard(*) {
	global _DriverBootPhase, _DriverSmokeInputQuarantined, _ALTGR_KANA_FIXUP
	for Started in ENTRY_PROBE_STARTED
		EntryFact("started", EntryProbe_Steady(Started))
	EntryProbe_ClickFacts()
	EntryFact("wizard_state", _DriverBootPhase . "," . _DriverSmokeInputQuarantined . "," . _ALTGR_KANA_FIXUP)
	EntryFact("inspected", 1)
	DllCall("ExitProcess", "UInt", 0)
}

; What a click on the icon of a booting driver is answered with.
EntryProbe_ClickFacts() {
	global _TrayStartupClick
	Click := _TrayStartupClick
	EntryFact("click_shows", Click.ShowFn.IsVariadic ? "nothing" : "menu")
	EntryFact("click_ports", EntryProbe_Shown(Click.PopupFn) . "," . EntryProbe_Shown(Click.CloseFn) . ","
		. EntryProbe_Shown(Click.EarlyOwnerFn) . "," . EntryProbe_Shown(Click.EarlyNativeFn))
}

; A reload that prepares beside the driver it replaces: it asks for the keys once.
EntryProbe_ArmPrepared() {
	EntryReplace(ReloadHandover_TakeInherited, (*) => (BootHotkeyWindowOpen(), true))
	EntryReplace(ReloadHandover_Ask, (Reason) => EntryFact("asked", Reason))
	; A write asks too, so a first start would not go on preparing.
	EntryReplace(ReloadTakeOver_BeforeWrite, EntryProbe_WriteAsks)
	Register := EntryOriginal(RegisterAllHotstrings)
	EntryReplace(RegisterAllHotstrings, (Values*) => (EntryProbe_Preparing("hotstrings"), Register(Values*)))
	Started := EntryOriginal(ReloadTimingKeysServed)
	EntryReplace(ReloadTimingKeysServed, (Values*) => (EntryProbe_Preparing("served"), Started(Values*)))
}
EntryProbe_WriteAsks(*) {
	static Told := false
	if !Told
		EntryFact("write_asks", 1)
	Told := true
}
EntryProbe_Preparing(When) => EntryFact("preparing_" . When, BootHotkeyWindowIsOpen() . "," . ReloadTakeOver_IsDone())

; The user pauses while the first tray menu is built, and again while the watchdog
; builds it: the driver is ready before its menu.
EntryProbe_ArmHeld() {
	EntryReplace(InitSubMenus, (*) => (EntryProbe_PausedOnce(), EntryReplace(_SuspendStateWatchdog, (*) => 0)))
	EntryReplace(SuspendWatchdogStart, (*) => 0)
	; An AI that waits asks for no menu either: at ready, none exists.
	EntryReplace(LLM_Menu_ActivateRuntime, (*) => 0)
	Release := EntryOriginal(ConfigTomlBootReadsRelease)
	EntryReplace(ConfigTomlBootReadsRelease, (Values*) => (EntryFact("held_population", Type(_MenuPopulationPublished)), Release(Values*)))
	TrayStartupClick.Prototype.DefineProp("NotifyReady", {call: (*) => EntryFact("click_released", 1)})
}
