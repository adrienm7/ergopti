; tests/fixtures/core/lifecycle/entry_probe.ahk

; ==============================================================================
; MODULE: Probe Of The Driver's Entry File
; DESCRIPTION:
; Included by a wrapper before the entry file, in a child process of its own. It
; arms the hooks the startup smoke offers, records what the real boot left, and
; answers the calls that would end or relaunch the process. The environment says
; which boot is played and where the facts are written.
; ==============================================================================

#Requires AutoHotkey v2.0

class EntryProbe {
	static Scenario := EnvGet("ENTRY_PROBE_SCENARIO"), Report := EnvGet("ENTRY_PROBE_REPORT")
	; Set while a check calls a function that ends the process: it unwinds instead.
	static Trap := false
	static Said := []
}

class EntryProbeEnd extends Error {
	__New(Kind, Code := 0) {
		super.__New(Kind . " " . Code)
		this.Kind := Kind, this.Code := Code
	}
}

EntryFact(Name, Value) {
	Text := StrReplace(StrReplace(String(Value), "`r", ""), "`n", "\n")
	FileAppend(Name . "`t" . Text . "`n", EntryProbe.Report, "UTF-8-RAW")
}

; The driver must neither end early nor start a successor under a test.
ExitApp(Code := 0) {
	if EntryProbe.Trap
		throw EntryProbeEnd("exit", Code)
	EntryFact("exit_requested", Code)
	; A rejected boot goes on, so that one boot shows every refusal.
	if EntryProbe.Scenario != "rejected"
		DllCall("ExitProcess", "UInt", Code)
}
Reload() {
	if EntryProbe.Trap
		return EntryProbe.Said.Push("reload")
	EntryFact("reload_requested", 1)
}

; Replaces what a function does, keeping every direct call of it.
EntryReplace(Function, By) => Function.DefineProp("Call", {call: (Self, Values*) => By(Values*)})

; The function as it was before any replacement.
EntryOriginal(Function) => (Values*) => (Func.Prototype.Call)(Function, Values*)

EntryProbe_Arm() {
	global _DriverStartupSmokeInspectBootstrap, _DriverStartupSmokeInspect
	OnError(EntryProbe_Uncaught)
	; Wine has no PowerShell, and this warning's window would hold the boot.
	EntryReplace(ShellRunner_CheckWinPsAtStart, (*) => 0)
	_DriverStartupSmokeInspectBootstrap := EntryProbe_AtBootstrap
	_DriverStartupSmokeInspect := EntryProbe_AtReady
	Reveal := EntryOriginal(TrayRevealNamed)
	EntryReplace(TrayRevealNamed, (Values*) => (EntryProbe_Revealing(Values[1]), Reveal(Values*)))
	if EntryProbe.Scenario == "worker" {
		for Main in [KLPF_WorkerMain, UIASW_WorkerMain, BundledApp_Main, KbdRegister_Main]
			EntryReplace(Main, EntryProbe_AsWorker)
	} else if EntryProbe.Scenario == "rejected"
		EntryProbe_ArmRejections(), EntryProbe_ArmIncomplete()
	else if EntryProbe.Scenario == "halted"
		EntryReplace(BuildTrayMenuDeferred, (*) => false)
	else if EntryProbe.Scenario == "paused"
		EntryReplace(InitSubMenus, EntryProbe_PausedOnce)
	else if EntryProbe.Scenario == "held"
		EntryProbe_ArmHeld()
	else if EntryProbe.Scenario == "prepared"
		EntryProbe_ArmPrepared()
	else if EntryProbe.Scenario == "uncommitted"
		EntryReplace(RegisterAllHotstrings, (*) => Map("committed", false))
	else if EntryProbe.Scenario == "first"
		EntryProbe_ArmDeadAltGr()
	else if EntryProbe.Scenario == "started" || EntryProbe.Scenario == "other" || EntryProbe.Scenario == "compact"
		EntryProbe_ArmParts()
	else if EntryProbe.Scenario == "released"
		EntryProbe_ArmReleased()
	else if EntryProbe.Scenario == "wizard"
		EntryProbe_ArmWizard()
}

; The user pauses and resumes while the first tray menu is being built: the keys
; are served by then. The smoke refuses that press, so its guard is lifted for it.
EntryProbe_PausedOnce(*) {
	global _DriverSmokeInputQuarantined
	InitSubMenus.DeleteProp("Call")
	InitSubMenus()
	_DriverSmokeInputQuarantined := false
	ToggleSuspend(), ToggleSuspend()
	_DriverSmokeInputQuarantined := true
	EntryFact("paused_while_building", A_IsSuspended)
}

; A Kana AltGr whose key the layout gives no virtual key.
EntryProbe_ArmDeadAltGr() {
	Original := EntryOriginal(HotstringEngineInit)
	EntryReplace(HotstringEngineInit, (Values*) => (Original(Values*), EntryProbe_DeadAltGr()))
}
EntryProbe_DeadAltGr() {
	global _ALTGR_LAYOUT_PROBE, _ALTGR_KANA_FIXUP
	_ALTGR_LAYOUT_PROBE := _ALTGR_LAYOUT_PROBE.Clone()
	_ALTGR_LAYOUT_PROBE["altgr_vk"] := 0, _ALTGR_LAYOUT_PROBE["source"] := "probe"
	_ALTGR_KANA_FIXUP := true
}

EntryProbe_Uncaught(Thrown, *) {
	EntryFact("uncaught_first", Thrown.Message)
	EntryFact("uncaught", Thrown.Message . " " . Thrown.Extra . " " . Thrown.Stack)
	; The lines still queued are what the test reads.
	try _LoggerFlush(true)
	DllCall("ExitProcess", "UInt", 3)
}

; What the icon is named when it appears, and what a click on it then offers.
EntryProbe_Revealing(Name) {
	Row := Buffer(1024, 0)
	DllCall("GetMenuStringW", "Ptr", A_TrayMenu.Handle, "UInt", 0, "Ptr", Row, "Int", 512, "UInt", 0x400)
	EntryFact("revealed_as", Name)
	EntryFact("revealed_row", StrGet(Row, "UTF-16"))
	EntryProbe_StillBooting()
}

; What a click or a key meets while the driver still boots.
EntryProbe_StillBooting() {
	global _DriverReady, _DriverBootTailPending, _DriverMenuReady, _TrayRootBootDetailsPending, SpaceAroundSymbols
	global _TrayStartupCommands
	; A first run shows its icon before any of them is set.
	if !IsSet(_DriverReady)
		return
	EntryFact("booting_flags", _DriverReady . "," . _DriverBootTailPending . "," . _DriverMenuReady . ","
		. _TrayRootBootDetailsPending)
	EntryFact("booting_commands", _TrayStartupCommands.InputReady())
	EntryFact("booting_space", "[" . SpaceAroundSymbols . "]")
	if EntryProbe.Scenario == "other"
		Suspend(true)
}

; The first tray: what a user can click while the driver still boots.
EntryProbe_AtBootstrap() {
	global _TrayStartupCommands, _TrayStartupClick
	; The AI menu sets it again: here it is still what the entry chose.
	EntryFact("boot_priority", DllCall("GetPriorityClass", "Ptr", DllCall("GetCurrentProcess", "Ptr"), "UInt"))
	EntryFact("boot_icon_hidden", A_IconHidden ? 1 : 0)
	; The navigation layer raises it later: here it is still what the entry chose.
	EntryFact("boot_hotkey_limit", A_MaxHotkeysPerInterval)
	EntryFact("boot_tray_rows", DllCall("GetMenuItemCount", "Ptr", A_TrayMenu.Handle, "Int"))
	EntryFact("boot_commands", IsObject(_TrayStartupCommands) ? 1 : 0)
}

EntryProbe_AtReady() {
	global Features, _DriverStartupSmokeDir
	; What the boot armed for later must not run between two observations.
	Critical("On")
	EntryProbe_ProcessFacts()
	EntryProbe_PathFacts()
	EntryProbe_StateFacts()
	if EntryProbe.Scenario == "healthy" {
		EntryProbe_FilesChecks()
		EntryProbe_MessageChecks()
		EntryProbe_GateChecks()
		EntryProbe_TailChecks()
	}
	EntryFact("inspected", 1)
}

EntryProbe_ProcessFacts() {
	global DriverPid, _DriverMutexDecision, _DriverMutexHandle
	EntryFact("pid_is_own", DriverPid == ProcessExist() ? 1 : 0)
	EntryFact("priority", DllCall("GetPriorityClass", "Ptr", DllCall("GetCurrentProcess", "Ptr"), "UInt"))
	EntryFact("suspended", A_IsSuspended)
	EntryFact("title_is_worker", InStr(EntryProbe_Title(), "detached worker") ? 1 : 0)
	EntryProbe_ClickFacts()
	EntryFact("menu_mask", A_MenuMaskKey)
	EntryFact("key_delay", A_KeyDelay)
	EntryFact("send_mode", A_SendMode)
	EntryFact("icon_hidden", A_IconHidden ? 1 : 0)
	EntryFact("working_dir_is_driver", A_WorkingDir = A_ScriptDir ? 1 : 0)
	EntryFact("mutex_handle", _DriverMutexHandle)
	EntryFact("mutex_decision", _DriverMutexDecision)
	EntryProbe_StartFacts()
}

; What a start that is no update, no recovery and no reload leaves.
EntryProbe_StartFacts() {
	global DRIVER_MUTEX_NAME, DRIVER_MUTEX_WAIT_MS, DRIVER_TAKEOVER_WAIT_MS, _DriverOnlyWaits, _DriverAfterReload
	global _UpdaterRecoveryDescriptor, _UpdaterRecoveryPublishTarget, _UpdaterRecoveryPublishStage, _UpdaterRecoveryClaimPath
	global _UpdaterRecoveryCleanupPath, _UpdaterRecoveryPublishAttemptCount, _UpdaterRecoveryCleanupAttemptCount
	global _UpdaterRecoveryHandoffPending, _UpdaterRecoveryExitInvocation, _UpdaterRecoverySuspendPrepared
	global _UpdaterInheritedBootReadyName, _UpdaterInheritedSwapFailurePath, _UpdaterInheritedSwapFailure
	global _LegacyRenameRetirePath, _LegacyRenameOutcome, _ReloadInheritedLaunchTick, _PersonalShortcutsRegistry
	EntryFact("lock_is_session_wide", InStr(DRIVER_MUTEX_NAME, "Local\") == 1 && StrLen(DRIVER_MUTEX_NAME) > 6 ? 1 : 0)
	EntryFact("lock_waits", DRIVER_MUTEX_WAIT_MS . "," . (DRIVER_TAKEOVER_WAIT_MS
		== TimingsGet("ui", "user_quit_deadline_ms") + TimingsGet("ui", "quit_handshake_margin_ms")))
	EntryFact("start_kind", _DriverOnlyWaits . "," . _DriverAfterReload . "," . _UpdaterRecoveryHandoffPending . ","
		. _UpdaterRecoveryExitInvocation . "," . _UpdaterRecoverySuspendPrepared . "," . _UpdaterRecoveryPublishAttemptCount
		. "," . _UpdaterRecoveryCleanupAttemptCount . "," . _UpdaterRecoveryDescriptor)
	EntryFact("start_paths", "[" . _UpdaterRecoveryPublishTarget . _UpdaterRecoveryPublishStage . _UpdaterRecoveryClaimPath
		. _UpdaterRecoveryCleanupPath . _UpdaterInheritedBootReadyName . _UpdaterInheritedSwapFailurePath
		. _UpdaterInheritedSwapFailure . _LegacyRenameRetirePath . _LegacyRenameOutcome . _ReloadInheritedLaunchTick . "]")
	EntryFact("start_environment", EnvGet("ERGOPTI_UPDATER_RECOVERY_CLEANUP") . "," . EnvGet("ERGOPTI_UPDATER_BOOT_READY")
		. "," . EnvGet("ERGOPTI_UPDATER_SWAP_TERMINAL"))
	EntryFact("shortcut_order", _PersonalShortcutsRegistry["__Order"] is Array ? 1 : 0)
	EntryFact("writes_open", IsObject(FSWriteGate.Fn) ? "held" : FSWriteGate.Fn)
}

EntryProbe_PathFacts() {
	global _AppDir, _SharedDir, _DriverDir, _VendorDir, _ImgDir, _StaticDir, _ExtensionsDir
	EntryFact("driver_dir", _DriverDir = A_ScriptDir ? 1 : 0)
	for Name, Pair in Map("app", [_AppDir, ".."], "shared", [_SharedDir, "..\_shared"],
			"vendor", [_VendorDir, "vendor"], "extensions", [_ExtensionsDir, "..\extensions"])
		EntryFact(Name . "_dir", EntryProbe_Same(Pair[1], A_ScriptDir . "\" . Pair[2]))
	EntryFact("img_dir", DirExist(_ImgDir) && InStr(_ImgDir, "img") ? 1 : 0)
	EntryFact("static_dir", EntryProbe_Same(_StaticDir, A_ScriptDir . "\..\..\.."))
}

; Whether two paths name the same folder.
EntryProbe_Same(Left, Right) {
	Full := (Path) => RTrim(EntryProbe_Full(Path), "\")
	return Full(Left) = Full(Right) ? 1 : 0
}
EntryProbe_Full(Path) {
	Buffer_ := Buffer(65536, 0)
	DllCall("GetFullPathNameW", "Str", Path, "UInt", 32768, "Ptr", Buffer_, "Ptr", 0)
	return StrGet(Buffer_, "UTF-16")
}

EntryProbe_StateFacts() {
	global Features, ScriptInformation, SpaceAroundSymbols, PersonalInformation
	global CapsWordEnabled, LayerEnabled, TapHold, _DriverBootPhase, _DriverReady
	global _DriverInputInitPending, _DriverBootTailPending, _DriverUiCleanupReady
	global _SaveFullConfigReady, _DriverMenuReady, LANG_MENU_DEFER_MS, MENU_BUILD_DEFER_MS
	EntryFact("phase", _DriverBootPhase)
	EntryFact("menu_delays", LANG_MENU_DEFER_MS . "," . MENU_BUILD_DEFER_MS)
	EntryFact("ready_flags", _DriverReady . "," . _DriverInputInitPending . ","
		. _DriverBootTailPending . "," . _DriverUiCleanupReady . "," . _SaveFullConfigReady . "," . _DriverMenuReady)
	; What the user wants on, less what is on once whole categories are off.
	EntryFact("gated_off", DiagSnapshot_CountFeatures(MasterGateState()["features"])["enabled"]
		- DiagSnapshot_CountFeatures(Features)["enabled"])
	EntryFact("caps_layer", CapsWordEnabled . "," . LayerEnabled)
	EntryFact("magic_key", ScriptInformation["MagicKey"])
	EntryFact("space_around", "[" . SpaceAroundSymbols . "]")
	Personal := Features["hotstrings"]["personal"]
	EntryFact("own_section", Personal.Has("mine") ? 1 : 0)
	EntryFact("separator_section", Personal.Has("-") ? 1 : 0)
	EntryFact("own_section_enabled", Personal.Has("mine") && Personal["mine"].Has("enabled")
		? (Personal["mine"]["enabled"] ? 1 : 0) : -1)
	EntryFact("first_name", PersonalInformation.Has("first_name") ? PersonalInformation["first_name"] : "")
	EntryFact("tap_hold_keys", TapHold is Map && TapHold.Has("keys") ? TapHold["keys"].Count : -1)
}

EntryProbe_Title() {
	WasHidden := A_DetectHiddenWindows
	DetectHiddenWindows(true)
	Title := WinGetTitle("ahk_id " . A_ScriptHwnd)
	DetectHiddenWindows(WasHidden)
	return Title
}

; Who answers an error nobody caught, once the probe no longer does.
EntryProbe_NetFact() {
	OnError(EntryProbe_Uncaught, 0)
	Answered := Map("by", "nobody")
	for Handler in [ErgoptiGlobalErrorHandler, DetachedWorkerErrorHandler]
		EntryReplace(Handler, EntryProbe_Answers.Bind(Answered, Handler.Name))
	OnError(EntryProbe_Answers.Bind(Answered, "nobody"))
	SetTimer(EntryProbe_Throw.Bind("nobody caught it"), -1)
	Sleep(50) ; host-bound: lets the timer above run once
	EntryFact("error_net", Answered["by"])
}
EntryProbe_Answers(Answered, Name, *) {
	Answered["by"] := Name
	return 1
}

; A detached worker: released hotkeys and a window title of its own.
EntryProbe_AsWorker(*) {
	EntryFact("worker_suspended", A_IsSuspended)
	EntryFact("worker_title", EntryProbe_Title())
	EntryProbe_NetFact()
	EntryFact("worker_pid", ProcessExist())
	EntryFact("worker_priority", DllCall("GetPriorityClass", "Ptr", DllCall("GetCurrentProcess", "Ptr"), "UInt"))
	DllCall("ExitProcess", "UInt", 0)
}
