; tests/support/core/lifecycle_child/child.ahk

; ==============================================================================
; MODULE: Lifecycle Child
; DESCRIPTION:
; Runs the real core/lifecycle/engine/lifecycle.ahk in a process of its own. The
; unit runner cannot include that file: it defines ToggleSuspend and the reload
; the runner stubs. Every subsystem it stops, starts or asks is replaced here by
; a recorder, and so are the built-ins that would act on the session (ExitApp,
; Run, Send, SetTimer): nothing exits, reloads, launches or types.
;
; Usage: child.ahk <receipt>. Each scenario writes one record, its name
; and its text; tests/unit/core/lifecycle/engine/test_lifecycle_*.ahk hold what
; each text must be.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, Off

#Include recorders.ahk





; =================================
; =================================
; ======= 1/ The Real Files =======
; =================================
; =================================

global UPDATER_CANCEL_REASON_SUSPEND := "suspend", PLC_WAIT_OBJECT_0 := 0, PLC_WAIT_TIMEOUT := 0x102, PLC_SYNCHRONIZE := 1
global PLC_PROCESS_TERMINATE := 2, PLC_PROCESS_QUERY_LIMITED_INFORMATION := 4, DRIVER_TAKEOVER_WAIT_MS := 50
global _DriverMenuReady := false, _DriverReady := true, _LangMenuBuildPending := false, LANG_MENU_DEFER_MS := 70
global _MenuPopulationBuilding := false, _MenuPopulationPublished := false, _TrayRootBootDetailsPending := true
global _DriverInputInitPending := false, _DriverSmokeInputQuarantined := false, _TrayStartupClick := LCW_StartupClick
global _LLM_Menu := Map("enabled", true), _LLM_Bridge_Active := false, _PrefixIndexRebuildPending := false
global _MagicKeyEditorInputHook := 0, _SpaceHoldInputHook := 0, OneShotShiftEnabled := false, ActivitySimulation := false
global _UpdaterRecoveryExitInvocation := 0, _PathsFile := "C:\cfg\paths.toml", ConfigurationFile := "C:\cfg\config.toml"
global _ScriptShortcutPausedChordsFromReload := false, IconPath := "on.ico", IconPathDisabled := "off.ico", MenuSuspend := "Pause"
global Features := Map("script", Map("prepared_reload", false), "shortcuts", Map("wrap_text_if_selected", false))
global _ReloadInheritedLaunchTick := 5, _ReloadSuccessorStartTick := 0

#Include ../../../../_generated/identifiers.ahk
#Include ../../../../core/logger/engine/tick_count.ahk
#Include ../../../../core/timing/engine/reload_timing.ahk
#Include ../../../../core/lifecycle/engine/shutdown/quit_admission.ahk
#Include ../../../../core/lifecycle/engine/reload/handover.ahk
#Include ../../../../core/lifecycle/engine/lifecycle.ahk
#Include exit_scenarios.ahk
#Include pause_scenarios.ahk
#Include reload_scenarios.ahk
#Include tray_scenarios.ahk





; ================================
; ================================
; ======= 2/ The Scenarios =======
; ================================
; ================================

LCW_Reset() {
	global
	Suspend(0)
	LCW.Answers := Map("GameKeys_ReleaseAll", 1, "ConfigWriteAcquireLifecycleBundle", {Name: "lease"}, "ConfigTransitionRetainedBarrier", 0,
		"FileReadActivityBusy", 0, "ExitKeysMustServeFirst", 0, "UninstallCancel", 1, "_Updater_ExitInvocationOwner", 0,
		"PauseLayoutSwitch_IsUserQuit", 0, "_ConfigFullSavePublicationDebtNeedsRetention", 0, "FieldRun_ShutdownCause", (Reason) => "cause of " . Reason,
		"DiagCallerName", LCW_CallerAt, "ExitMayInterruptKey", 0, "KL_FlushRefusalSettles", 0, "LoggerShutdownRefusalSettles", 0, "ExitKeyReleaseHoldsSuspend", 0,
		"MenuCommandConfigBusy", 0, "HSE_TerminalTransactionPending", 0, "_ConfigFullSaveHasPending", 0, "FSStrictExists", 0,
		"BootProfile_TotalBootMs", 900, "PLC_OpenProcessHandle", 77, "WinGetProcessName", "app.exe", "_TrayRootServiceRetained", 7,
		"_LLM_NavEventOwnerApplyExternalSuspendTransition", LCW_Transition,
		"_TrayRootScheduleBootProjectionIfDisabled", (Enabled, *) => !Enabled)
	LCW.Trace := [], LCW.Lines := [], LCW.Muted := Map()
	_LifecycleShutdownVetoAttempts := 0, _LifecycleShutdownReason := "", _LifecycleAiShutdownAttempt := 0
	_LifecycleFlushExitRetryArmed := false, _LifecycleExitRetryStarted := 0, _LifecycleExitRetryReason := ""
	_LifecycleReloadExitRetrying := false, _LifecycleExitRequester := "", _UpdaterRecoveryExitInvocation := 0
	_SuspendPending := false, _SuspendPendingSince := 0, _LifecycleKeepAwakeAtPause := false
	_QuitRequestWaiting := false, _QuitRequestExitOwed := false, _ReloadTerminalHandoff := false, _ReloadTerminalRetirements := Map()
	_DriverMenuReady := false, _DriverReady := true, _LangMenuBuildPending := false, _MenuPopulationBuilding := false
	_MenuPopulationPublished := false, _TrayRootBootDetailsPending := true, _DriverInputInitPending := false
	_DriverSmokeInputQuarantined := false, _LLM_Bridge_Active := false, _PrefixIndexRebuildPending := false
	_MagicKeyEditorInputHook := 0, _SpaceHoldInputHook := 0, OneShotShiftEnabled := false, ActivitySimulation := false, _LLM_Menu["enabled"] := true
	MetricsShortcuts.enabled := false, _LastSuspendState := A_IsSuspended, _PathsFile := "C:\cfg\paths.toml"
	Features["shortcuts"]["wrap_text_if_selected"] := false, Features["script"]["prepared_reload"] := false
	ReloadHandoverOffered.Event := 0, ReloadHandoverPrepared.Offer := 0, ReloadHandoverPrepared.Files := []
	State := _ReloadDeferralState(), State["armed"] := false, State["attempts"] := 0
}

LCW_Set(Pairs*) {
	loop Pairs.Length // 2
		LCW.Answers[Pairs[A_Index * 2 - 1]] := Pairs[A_Index * 2]
}

; The caller is the one two frames up, as DiagCallerName documents it.
LCW_CallerAt(Offset) => Offset == -2 ? "Caller" : "frame " . Offset

; The real owner records the state before it runs a reactor, and answers what that did.
LCW_Transition(Suspended, *) {
	global _LastSuspendState := Suspended
	return 1
}

; The calls between « and », or the lines, so far, then none.
LCW_Take(List) {
	Text := ""
	for Item in List
		Text .= (A_Index == 1 ? "" : " | ") . Item
	List.Length := 0
	return Text
}
LCW_Trace() => "«" . LCW_Take(LCW.Trace) . "»"
LCW_Lines() => LCW_Take(LCW.Lines)

; How often Name was called so far.
LCW_Times(Name) {
	Count := 0
	for Item in LCW.Trace
		Count += Item == Name || InStr(Item, Name . "(") == 1
	return Count
}

; Whether Name was called so far, where how often is no promise.
LCW_Did(Name) => LCW_Times(Name) > 0

; A reload under way over a successor the scenario drives. Its launch is not traced.
LCW_Pending(Alive := true) {
	World := {Alive: Alive, Armed: [], Now: 1000, Told: ""}
	Port := Map("alive", (*) => World.Alive, "terminate", (*) => (World.Told .= "terminate ", 1), "close", (*) => (World.Told .= "close ", 1),
		"arm", (Callback, Ms) => World.Armed.Push({Run: Callback, Ms: Ms}), "now", () => World.Now)
	ReloadTerminalInvoke({Name: "pending"}, () => World.Told .= "success ", (*) => Map("pid", 31), Port,
		() => (World.Told .= "commit ", LCW.Answers.Get("commit", 1)), 0, (Reason) => World.Told .= "refused<" . Reason . "> ")
	World.Record := ReloadTerminalHandoffPending()
	World.Fire := (Self) => (Due := Self.Armed, Self.Armed := [], LCW_FireAll(Due))
	LCW.Trace.Length := 0, LCW.Lines.Length := 0
	return World
}
LCW_FireAll(Due) {
	for Entry in Due
		Entry.Run.Call()
}

LCW_Main() {
	Receipt := FileOpen(A_Args[1], "w", "UTF-8-RAW")
	for Scenario in [LCW_Watchdog, LCW_Gates, LCW_AcceptedExit, LCW_FailedTeardown, LCW_SettlingExits, LCW_ReloadExits, LCW_EarlyRequests, LCW_HandoverFaults, LCW_SupersedingExits, LCW_RetriedReasons,
			LCW_ArmedRetries, LCW_RetryEnds, LCW_Requesters, LCW_Vetoes, LCW_SuspendEntered, LCW_SuspendDebts, LCW_Resumed, LCW_KeepAwake, LCW_ResumeDebts, LCW_Prefixes,
			LCW_Toggles, LCW_UiaWorker, LCW_Marker, LCW_Reloads, LCW_JoinedReloads, LCW_Workers, LCW_Launches, LCW_Handover, LCW_Quits, LCW_Commands, LCW_TrayBuilds] {
		try Text := Scenario.Call()
		catch as Err
			Text := "SCENARIO RAISED " . Err.Message . " line " . Err.Line
		Receipt.Write(SubStr(Scenario.Name, 5) . Chr(2) . Text . Chr(3))
	}
	Receipt.Close()
	DllCall("ExitProcess", "UInt", 0)
}
LCW_Main()
