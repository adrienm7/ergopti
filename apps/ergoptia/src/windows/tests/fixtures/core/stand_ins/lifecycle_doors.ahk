; tests/fixtures/core/stand_ins/lifecycle_doors.ahk

; ==============================================================================
; MODULE: Doors Of The Lifecycle
; DESCRIPTION:
; The real lifecycle over what it cannot do without: every subsystem it stops,
; asks or tells, and what acts on the session, are events of a story. Nothing
; exits, reloads, launches or types. Included by the bodies.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include stories.ahk

; Each name declared below is a call to somebody else, told and answered by Door.
global AltGrFamilyStopFollowing, BootProfile_Mark, BootProfile_StageAbort, BootProfile_StageBegin, BootProfile_StageEnd, BootProfile_TotalBootMs, BuildLanguageMenuDeferred, CB_PrepareShutdown, ClipboardHistory_Stop
global ConfigTransitionRetainedBarrier, ConfigWriteAcquireLifecycleBundle, ConsoleWindow_Open, CrashReportWorker_StopAll, DiagCallerName, DriverControl_Stop, ErrorNet_Describe, ExitKeyRelease
global ExitKeyReleaseHoldsSuspend, ExitKeysLetThrough, ExitKeysMustServeFirst, ExitKeysServeAgain, ExitMayInterruptKey, FSAtomicMoveReplace, FSDeleteStrict, FSMove, FSRead, FSStrictExists
global FSWriteDurable, FieldRun_ShutdownCause, FieldRun_Stop, FileReadActivityBusy, GestureReleaseLeftClick, GestureReleaseRightClick, GestureSystemUnwatchMenu, Gui_DestroyAll
global HSE_TerminalTransactionPending, HealthCheck_ShowWindow, HealthCheck_StopWindowControl, HotstringPrefixWatcherOnShutdown, HotstringPrefixWatcherPrepareShutdown, HotstringPrefixWatcherStop
global InitSubMenus, KLPF_CancelAll, KLPF_CancelBuild, KLWV_CloseAll, KL_AppCat_PrepareShutdown, KL_AwaitFlushHandoff, KL_BeginShutdown, KL_CancelShutdown, KL_FlushHandoffSettled
global KL_FlushRefusalSettles, KL_LetNextDriverIngest, KL_Stop, KeyboardArbiterEnsureForLedger, KeyboardHookGuard_AnswerUntilQuiet, KeyboardHookGuard_Stop, LLM_Deps_PrepareShutdown, LLM_Engine_CancelTimer
global LLM_Engine_LiveStop, LLM_Engine_StopGeneration, LLM_Menu_RequestBuild, LLM_NavEventOwner_CancelShutdown, LLM_NavEventOwner_PrepareShutdown, LLM_NavEventOwner_Stop
global LLM_OllamaCancelWarmupRetry, LLM_Tooltip_Hide, LayoutRegistryWatch_Stop, LayoutRegistry_PrepareShutdown, LoggerDeferStableFlush, LoggerFlushSettled, LoggerShutdownRefusalSettles, MF_StartFocusRefresh
global MF_StopFocusRefresh, MenuCommandConfigBusy, MenuDispatcher_Shutdown, MenuPopulation_Resume, MenuPopulation_Shutdown, MenuReloadReplay_Publish, MenuStartupCommands_Shutdown
global NotifyQuitRefused, OllamaWV_Close, PLC_CloseNativeHandle, PLC_OpenProcessHandle, PLC_ProcessExitCode, PLC_TerminateProcessHandle, PLC_WaitHandle, QuitRequest_ExitReturned
global QuitRequest_RetryAbandoned, QuitRequest_Run, RawTouchpadStop, RebuildTrayMenu, ReloadHandover_LaunchWith, ReloadHandover_Offer, ReloadHandover_OfferEnv, ReloadHandover_ReleaseKeys
global ReloadTimingLaunchStamped, SFD_Stop, SIHO_StopAll, StopActivitySimulation, TapHoldReleaseSyntheticKeys, TapHoldShutdownReleaseGate, TimerArmOneShotMs, TooltipHide
global TooltipReleaseRenderResources, TrayApplyStateIcon, TrayMenuFont_Uninstall, TrayMenuStage_Abort, TrayMenuStyle_Shutdown, TrayPublishStateTip, UIASW_ShutdownHandlers, UIASW_Stop
global UIASW_WarmStart, UiStyle_StopWatchingSystemAccessibility, Ui_MsgBox, UninstallCancel, UninstallCommit, Updater_ShutdownTrayNotifyHandler, WPMTrayReadout_Shutdown, WPMWidget_ShutdownHandlers
global WidgetDesk_Shutdown, WebView_StopBrowserWarmup, WebView_StopWatchingAppearance, _ConfigFullSaveHasPending, _ConfigFullSaveSettleTerminal, _ConfigWriteLeaseSelectOwner, _ConfigWriteTerminalAuthorize
global _ConfigWriteTerminalCancelShutdown, _ConfigWriteTerminalClaimShutdown, _ConfigWriteTerminalRelease, _GestureUnhook, _HC_Close, _HS_PreScanExtensions, _HS_PreScanPersonal
global _LLM_NavEventOwnerApplyExternalSuspendTransition, _LLM_PointerWatch_Start, _LLM_PointerWatch_Stop, _MagicKeyEditorStopOwned, _TooltipLogRenderAccounting, _TrayRootApiBootProjectionNeeded
global _TrayRootBootIaPopulationNeeded, _TrayRootErrorIsSilent, _TrayRootScheduleBootProjectionIfDisabled, _TrayRootServiceRetainedWork, _Updater_AbortStagingOnExit, _Updater_CancelAsyncChecks
global _Updater_CompleteRecoveryHandoffOnExit, _Updater_DeferExitIntentRetry, _Updater_DeferRecoveryHandoffRetry, _Updater_ExitInvocationOwner, _Updater_QuiesceSelfUpdateForSuspend
global _Updater_RecoveryMayEnterTerminalShutdown, _Updater_SignalFinalExitForIntent, _Updater_TransferExitIntentAfterShutdownGates, initMenu
Doors(A_LineFile)
Doors(Path) {
	global
	loop read Path
		if RegExMatch(A_LoopReadLine, "^global ([\w, ]+)$", &Line)
			for Name in StrSplit(Line[1], ", ")
				%Name% := Door.Bind(Name), %Name%.DefineProp("Name", {value: Name})
}
; What a call answers when the scenario says nothing: most owners say it is done, a question
; says no, and some do what they are given.
class Usual {
	static Answers := Map("ConfigWriteAcquireLifecycleBundle", {Name: "lease"}, "BootProfile_TotalBootMs", 900, "DiagCallerName", "Somebody", "FieldRun_ShutdownCause", "cause", "ReloadHandover_OfferEnv", "env", "ReloadHandover_Offer", "",
		"_ConfigWriteLeaseSelectOwner", {Name: "owner"}, "ReloadHandover_LaunchWith", {Do: (Env, Offer, Launch) => Launch()}, "ReloadTimingLaunchStamped", {Do: (Launch) => Launch()}, "TimerArmOneShotMs", {Do: (Fn, Ms) => Timers.Push(Fn)}, "ReloadTimingLaunched", 1, "_LLM_NavEventOwnerApplyExternalSuspendTransition", 1)
	static No := "ConfigTransitionRetainedBarrier ExitKeyReleaseHoldsSuspend ExitKeysMustServeFirst ExitMayInterruptKey FileReadActivityBusy FSStrictExists HSE_TerminalTransactionPending KL_FlushRefusalSettles LoggerShutdownRefusalSettles MenuCommandConfigBusy _ConfigFullSaveHasPending _Updater_ExitInvocationOwner _TrayRootErrorIsSilent _TrayRootServiceRetained PauseLayoutSwitch_IsUserQuit _ConfigFullSavePublicationDebtNeedsRetention"
}
for Name in StrSplit(Usual.No, " ")
	Usual.Answers[Name] := 0
Door(Name, Values*) {
	Told := ""
	for Value in Values
		Told .= (A_Index > 1 ? "," : "") . (IsSet(Value) ? Named(Value) : "")
	Answer := Story.Ask(Name, Usual.Answers.Get(Name, 1), Told)
	return IsObject(Answer) && Answer.HasOwnProp("Do") ? (Answer.Do)(Values*) : Answer
}
Named(Value) {
	if Value is Map {
		Text := ""
		for Name, Item in Value
			Text .= (A_Index > 1 ? "," : "") . Name . "=" . Named(Item)
		return "{" . Text . "}"
	}
	return Value is Func && !Value.HasOwnProp("Name") ? (Value is BoundFunc || Value is Closure ? "fn" : Value.Name) : IsObject(Value) ? (Value.HasOwnProp("Name") ? Value.Name : Type(Value)) : Value
}
KL_FlushShutdownReady(From := 0, To := 0, &Reason := "") => (Reason := Story.Said.Get("flush reason", ""), Story.Ask("KL_FlushShutdownReady", 1))
LoggerPrepareShutdown(&Refusal) => (Refusal := Story.Said.Get("log refusal", 0), Story.Ask("LoggerPrepareShutdown", 1))
LoggerDebug(Owner, Text, Values*) => Story.Say("D<" . Format(Text, Values*) . ">")
TickExpired(Since, Ms, Rest*) => Story.Said.Get("expired", 0)
TimingsGet(Section, Name) => 25

; What acts on the session.
ExitApp(Code := 0) => Story.Ask("ExitApp", 0, Code . " by " . _LifecycleExitRequester . " because " . _LifecycleExitRetryReason)
Send(Keys) => Story.Ask("Send", 0, Keys)
Edit() => Story.Ask("Edit", 0)
Run(Target, Folder := "", Options := "", &Id := 0) => (Id := 4242, Story.Ask("Run", 0, Target))
; Where this script and its program are changes with the machine, and the product has a name of its own.
Story.Tidy := (Text) => RegExReplace(StrReplace(StrReplace(Text, A_ScriptFullPath, "SCRIPT"), A_AhkPath, "PROGRAM"), "LiveStop\(\S+ was", "LiveStop(PRODUCT was")
Timers := []
SetTimer(Fn, Ms) => (Timers.Push(Fn), Story.Say("timer(" . Named(Fn) . "," . Ms . ")"))
GetKeyState(Key, Mode) => Story.Ask("key", 0, Key . " " . Mode)
FileExist(Path) => ""
WinGetProcessName(Which) => Story.Ask("active", "app.exe")

; The state read from the neighbors.
class UIASWState {
	static handle := 0, worker_hwnd := 0, worker_process_handle := 0, pending := 0, start_deadline_fn := 0, start_failure_tick := 0, cleanup_debt := [], process_cleanup_debt := [], cleanup_draining := false, process_cleanup_draining := false
}
class HookDispatcher {
	static Stop() => Story.Ask("HookDispatcher.Stop", 1)
}
class MenuPopulation {
	Pending := Map("row", 1)
	Start() => Story.Ask("MenuPopulation.Start", 1)
}
UPDATER_CANCEL_REASON_SUSPEND := "suspend", PLC_WAIT_OBJECT_0 := 0, PLC_WAIT_TIMEOUT := 0x102, PLC_SYNCHRONIZE := 1, PLC_PROCESS_TERMINATE := 2, PLC_PROCESS_QUERY_LIMITED_INFORMATION := 4, SUSPEND_MARKER_FILENAME := "paused"
_DriverMenuReady := false, _DriverReady := true, _LangMenuBuildPending := true, LANG_MENU_DEFER_MS := 70, _MenuPopulationBuilding := false, _MenuPopulationPublished := false, _TrayRootBootDetailsPending := true, _LLM_Menu := Map("enabled", true), OneShotShiftEnabled := true
_UpdaterRecoveryExitInvocation := 0, ConfigurationFile := "C:\cfg\config.toml", _ScriptShortcutPausedChordsFromReload := false, IconPath := "on.ico", IconPathDisabled := "off.ico", MenuSuspend := "Pause"
#Include ..\..\..\..\core\lifecycle\engine\lifecycle.ahk
