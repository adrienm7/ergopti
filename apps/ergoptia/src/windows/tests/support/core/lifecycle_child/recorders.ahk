; tests/support/core/lifecycle_child/recorders.ahk

; ==============================================================================
; MODULE: Lifecycle Recorders
; DESCRIPTION:
; Stands for every subsystem and every session built-in the lifecycle calls: each call
; is recorded and answered, and nothing exits, reloads, launches or types. A question
; that changes nothing is answered without a record: how often, and when, the lifecycle
; asks it is no promise.
; ==============================================================================

#Requires AutoHotkey v2.0

; What the replaced functions answer, 1 unless a scenario says otherwise, what was
; called, and what was logged.
class LCW {
	static Answers := Map(), Trace := [], Lines := [], Muted := Map()
	static Questions := Map()
}
for LCW_Question in ["_ConfigFullSaveHasPending", "_ConfigFullSavePublicationDebtNeedsRetention", "_TrayRootApiBootProjectionNeeded",
		"_TrayRootBootIaPopulationNeeded", "_TrayRootErrorIsSilent", "_TrayRootServiceRetained", "_Updater_ExitInvocationOwner",
		"BootProfile_TotalBootMs", "ConfigTransitionRetainedBarrier", "DiagCallerName", "ErrorNet_Describe", "ExitKeyReleaseHoldsSuspend",
		"ExitKeysMustServeFirst", "ExitMayInterruptKey", "FieldRun_ShutdownCause", "FileReadActivityBusy", "FSStrictExists",
		"HSE_TerminalTransactionPending", "KL_FlushHandoffSettled", "KL_FlushRefusalSettles", "LoggerFlushSettled", "LoggerShutdownRefusalSettles",
		"MenuCommandConfigBusy", "PauseLayoutSwitch_IsUserQuit", "PLC_WaitHandle", "PLC_WaitServing", "WinGetProcessName"]
	LCW.Questions[LCW_Question] := 1

; One replaced call: recorded with its plain arguments, then answered. "raise"
; throws, a function is called with the same arguments.
LCW_Call(Name, Args*) {
	if !LCW.Muted.Has(Name) && !LCW.Questions.Has(Name) {
		Text := ""
		for Arg in Args
			if IsSet(Arg) && !IsObject(Arg)
				Text .= (Text == "" ? "" : ",") . Arg
		LCW.Trace.Push(Name . (Text == "" ? "" : "(" . Text . ")"))
	}
	Answer := LCW.Answers.Get(Name, 1)
	if HasMethod(Answer, "Call")
		return Answer.Call(Args*)
	if !IsObject(Answer) && Answer == "raise"
		throw Error("broken")
	return Answer
}

LCW_Log(Level, Text, Args*) {
	LCW.Lines.Push(Level . " " . Format(Text, Args*))
}
LoggerDebug(Source, Text, Args*) => LCW_Log("D", Text, Args*)
LoggerInfo(Source, Text, Args*) => LCW_Log("I", Text, Args*)
LoggerWarn(Source, Text, Args*) => LCW_Log("W", Text, Args*)
LoggerError(Source, Text, Args*) => LCW_Log("E", Text, Args*)
LoggerStart(Source, Text, Args*) => LCW_Log("S", Text, Args*)
LoggerSuccess(Source, Text, Args*) => LCW_Log("K", Text, Args*)
t(Key) => Key

; The built-ins that act on the session.
ExitApp(Code := 0) => LCW_Call("ExitApp", Code)
SetTimer(Callback := 0, Period := 250) => LCW_Call("SetTimer", LCW_Name(Callback), Period)
; The keys sent, in no order: they are released together.
Send(Keys) => LCW_Call("Send", Sort(StrReplace(StrReplace(Trim(Keys, "{}"), "}{", ","), "}", ""), "D,"))
Edit() => LCW_Call("Edit")
WinGetProcessName(Title) => LCW_Call("WinGetProcessName")
GetKeyState(Key, Mode := "") => LCW.Answers.Get("key " . Key . " " . Mode, 0)
FileExist(Path) => LCW.Answers.Get("FileExist", "")
Run(Target, Dir := "", Options := "", &Pid := 0) {
	LCW_Call("Run", Target)
	Pid := LCW.Answers.Get("pid", 4242)
}

LCW_Name(Callback) => (Callback is Func) && !(Callback is BoundFunc) ? Callback.Name : Type(Callback)

; Two functions answer through a reference as well.
KL_FlushShutdownReady(A := 0, B := 0, &Reason := "") {
	Reason := LCW.Answers.Get("flush reason", "")
	return LCW_Call("KL_FlushShutdownReady")
}
LoggerPrepareShutdown(&Refusal) {
	Refusal := LCW.Answers.Get("log refusal", 0)
	return LCW_Call("LoggerPrepareShutdown")
}

; The state the lifecycle reads from its neighbours.
class UIASWState {
	static handle := 0, worker_hwnd := 0, worker_process_handle := 0, pending := 0, start_deadline_fn := 0
	static start_failure_tick := 0, cleanup_debt := [], process_cleanup_debt := []
	static cleanup_draining := false, process_cleanup_draining := false
}
class MetricsShortcuts {
	static enabled := false
}
class HookDispatcher {
	static Stop() => LCW_Call("HookDispatcher.Stop")
}
class MenuPopulation {
	Pending := Map("row", 1)
	Start() => LCW_Call("MenuPopulation.Start")
}
class LCW_StartupClick {
	static NotifyReady() => LCW_Call("NotifyReady")
}
class LCW_Hook {
	static Stop() => LCW_Call("InputHook.Stop")
}

; The neighbours.
_ConfigFullSaveHasPending(Args*) => LCW_Call("_ConfigFullSaveHasPending", Args*)
_ConfigFullSavePublicationDebtNeedsRetention(Args*) => LCW_Call("_ConfigFullSavePublicationDebtNeedsRetention", Args*)
_ConfigFullSaveSettleTerminal(Args*) => LCW_Call("_ConfigFullSaveSettleTerminal", Args*)
_ConfigWriteLeaseSelectOwner(Args*) => LCW_Call("_ConfigWriteLeaseSelectOwner", Args*)
_ConfigWriteTerminalAuthorize(Args*) => LCW_Call("_ConfigWriteTerminalAuthorize", Args*)
_ConfigWriteTerminalCancelShutdown(Args*) => LCW_Call("_ConfigWriteTerminalCancelShutdown", Args*)
_ConfigWriteTerminalClaimShutdown(Args*) => LCW_Call("_ConfigWriteTerminalClaimShutdown", Args*)
_ConfigWriteTerminalRelease(Args*) => LCW_Call("_ConfigWriteTerminalRelease", Args*)
_GestureUnhook(Args*) => LCW_Call("_GestureUnhook", Args*)
_HC_Close(Args*) => LCW_Call("_HC_Close", Args*)
_HS_PreScanExtensions(Args*) => LCW_Call("_HS_PreScanExtensions", Args*)
_HS_PreScanPersonal(Args*) => LCW_Call("_HS_PreScanPersonal", Args*)
_LLM_NavEventOwnerApplyExternalSuspendTransition(Args*) => LCW_Call("_LLM_NavEventOwnerApplyExternalSuspendTransition", Args*)
_LLM_PointerWatch_Start(Args*) => LCW_Call("_LLM_PointerWatch_Start", Args*)
_LLM_PointerWatch_Stop(Args*) => LCW_Call("_LLM_PointerWatch_Stop", Args*)
_MagicKeyEditorStopOwned(Args*) => LCW_Call("_MagicKeyEditorStopOwned", Args*)
_MI_LayoutRearmForPause(Args*) => LCW_Call("_MI_LayoutRearmForPause", Args*)
_ResetPrefixBuffer(Args*) => LCW_Call("_ResetPrefixBuffer", Args*)
_TooltipLogRenderAccounting(Args*) => LCW_Call("_TooltipLogRenderAccounting", Args*)
_TrayRootApiBootProjectionNeeded(Args*) => LCW_Call("_TrayRootApiBootProjectionNeeded", Args*)
_TrayRootBootIaPopulationNeeded(Args*) => LCW_Call("_TrayRootBootIaPopulationNeeded", Args*)
_TrayRootErrorIsSilent(Args*) => LCW_Call("_TrayRootErrorIsSilent", Args*)
_TrayRootOnSuspendEnter(Args*) => LCW_Call("_TrayRootOnSuspendEnter", Args*)
_TrayRootScheduleBootProjectionIfDisabled(Args*) => LCW_Call("_TrayRootScheduleBootProjectionIfDisabled", Args*)
_TrayRootServiceRetained(Args*) => LCW_Call("_TrayRootServiceRetained", Args*)
_TrayRootServiceRetainedWork(Args*) => LCW_Call("_TrayRootServiceRetainedWork", Args*)
_Updater_AbortStagingOnExit(Args*) => LCW_Call("_Updater_AbortStagingOnExit", Args*)
_Updater_CancelAsyncChecks(Args*) => LCW_Call("_Updater_CancelAsyncChecks", Args*)
_Updater_CompleteRecoveryHandoffOnExit(Args*) => LCW_Call("_Updater_CompleteRecoveryHandoffOnExit", Args*)
_Updater_DeferExitIntentRetry(Args*) => LCW_Call("_Updater_DeferExitIntentRetry", Args*)
_Updater_DeferRecoveryHandoffRetry(Args*) => LCW_Call("_Updater_DeferRecoveryHandoffRetry", Args*)
_Updater_ExitInvocationOwner(Args*) => LCW_Call("_Updater_ExitInvocationOwner", Args*)
_Updater_QuiesceSelfUpdateForSuspend(Args*) => LCW_Call("_Updater_QuiesceSelfUpdateForSuspend", Args*)
_Updater_RecoveryMayEnterTerminalShutdown(Args*) => LCW_Call("_Updater_RecoveryMayEnterTerminalShutdown", Args*)
_Updater_SignalFinalExitForIntent(Args*) => LCW_Call("_Updater_SignalFinalExitForIntent", Args*)
_Updater_TransferExitIntentAfterShutdownGates(Args*) => LCW_Call("_Updater_TransferExitIntentAfterShutdownGates", Args*)
AiOffVariant_ScheduleRefresh(Args*) => LCW_Call("AiOffVariant_ScheduleRefresh", Args*)
AltGrFamilyStopFollowing(Args*) => LCW_Call("AltGrFamilyStopFollowing", Args*)
BootProfile_Mark(Args*) => LCW_Call("BootProfile_Mark", Args*)
BootProfile_StageAbort(Args*) => LCW_Call("BootProfile_StageAbort", Args*)
BootProfile_StageBegin(Args*) => LCW_Call("BootProfile_StageBegin", Args*)
BootProfile_StageEnd(Args*) => LCW_Call("BootProfile_StageEnd", Args*)
BootProfile_TotalBootMs(Args*) => LCW_Call("BootProfile_TotalBootMs", Args*)
BuildLanguageMenuDeferred(Args*) => LCW_Call("BuildLanguageMenuDeferred", Args*)
CB_PrepareShutdown(Args*) => LCW_Call("CB_PrepareShutdown", Args*)
ConfigTransitionRetainedBarrier(Args*) => LCW_Call("ConfigTransitionRetainedBarrier", Args*)
ConfigWriteAcquireLifecycleBundle(Args*) => LCW_Call("ConfigWriteAcquireLifecycleBundle", Args*)
ConsoleWindow_Open(Args*) => LCW_Call("ConsoleWindow_Open", Args*)
CrashReportWorker_StopAll(Args*) => LCW_Call("CrashReportWorker_StopAll", Args*)
DiagCallerName(Args*) => LCW_Call("DiagCallerName", Args*)
DisableCapsWord(Args*) => LCW_Call("DisableCapsWord", Args*)
DriverControl_Stop(Args*) => LCW_Call("DriverControl_Stop", Args*)
ErrorNet_Describe(Args*) => LCW_Call("ErrorNet_Describe", Args*)
ExitKeyRelease(Args*) => LCW_Call("ExitKeyRelease", Args*)
ExitKeyReleaseHoldsSuspend(Args*) => LCW_Call("ExitKeyReleaseHoldsSuspend", Args*)
ExitMayInterruptKey(Args*) => LCW_Call("ExitMayInterruptKey", Args*)
ExitKeysLetThrough(Args*) => LCW_Call("ExitKeysLetThrough", Args*)
ExitKeysMustServeFirst(Args*) => LCW_Call("ExitKeysMustServeFirst", Args*)
ExitKeysServeAgain(Args*) => LCW_Call("ExitKeysServeAgain", Args*)
FieldRun_ShutdownCause(Args*) => LCW_Call("FieldRun_ShutdownCause", Args*)
FieldRun_Stop(Args*) => LCW_Call("FieldRun_Stop", Args*)
FileReadActivityBusy(Args*) => LCW_Call("FileReadActivityBusy", Args*)
FSAtomicMoveReplace(Args*) => LCW_Call("FSAtomicMoveReplace", Args*)
FSDeleteStrict(Args*) => LCW_Call("FSDeleteStrict", Args*)
FSMove(Args*) => LCW_Call("FSMove", Args*)
FSRead(Args*) => LCW_Call("FSRead", Args*)
FSStrictExists(Args*) => LCW_Call("FSStrictExists", Args*)
FSWriteDurable(Args*) => LCW_Call("FSWriteDurable", Args*)
GameChatMode_OnPause(Args*) => LCW_Call("GameChatMode_OnPause", Args*)
GameKeys_ReleaseAll(Args*) => LCW_Call("GameKeys_ReleaseAll", Args*)
GestureReleaseLeftClick(Args*) => LCW_Call("GestureReleaseLeftClick", Args*)
GestureReleaseRightClick(Args*) => LCW_Call("GestureReleaseRightClick", Args*)
GestureScreenshotCancelAll(Args*) => LCW_Call("GestureScreenshotCancelAll", Args*)
GestureSystemUnwatchMenu(Args*) => LCW_Call("GestureSystemUnwatchMenu", Args*)
GetSelectionCancel(Args*) => LCW_Call("GetSelectionCancel", Args*)
Gui_DestroyAll(Args*) => LCW_Call("Gui_DestroyAll", Args*)
HealthCheck_ShowWindow(Args*) => LCW_Call("HealthCheck_ShowWindow", Args*)
HealthCheck_StopWindowControl(Args*) => LCW_Call("HealthCheck_StopWindowControl", Args*)
HotstringPrefixWatcherOnResume(Args*) => LCW_Call("HotstringPrefixWatcherOnResume", Args*)
HotstringPrefixWatcherOnShutdown(Args*) => LCW_Call("HotstringPrefixWatcherOnShutdown", Args*)
HotstringPrefixWatcherOnSuspend(Args*) => LCW_Call("HotstringPrefixWatcherOnSuspend", Args*)
HotstringPrefixWatcherPrepareShutdown(Args*) => LCW_Call("HotstringPrefixWatcherPrepareShutdown", Args*)
HotstringPrefixWatcherRebuildIndex(Args*) => LCW_Call("HotstringPrefixWatcherRebuildIndex", Args*)
HotstringPrefixWatcherStop(Args*) => LCW_Call("HotstringPrefixWatcherStop", Args*)
HSE_HardReset(Args*) => LCW_Call("HSE_HardReset", Args*)
HSE_TerminalTransactionPending(Args*) => LCW_Call("HSE_TerminalTransactionPending", Args*)
initMenu(Args*) => LCW_Call("initMenu", Args*)
InitSubMenus(Args*) => LCW_Call("InitSubMenus", Args*)
KeyboardArbiterEnsureForLedger(Args*) => LCW_Call("KeyboardArbiterEnsureForLedger", Args*)
KeyboardHookGuard_AnswerNow(Args*) => LCW_Call("KeyboardHookGuard_AnswerNow", Args*)
KeyboardHookGuard_AnswerUntilQuiet(Args*) => LCW_Call("KeyboardHookGuard_AnswerUntilQuiet", Args*)
KeyboardHookGuard_RemoveHooks(Args*) => LCW_Call("KeyboardHookGuard_RemoveHooks", Args*)
KeyboardHookGuard_Stop(Args*) => LCW_Call("KeyboardHookGuard_Stop", Args*)
KeylayoutEmulation_ResetDeadKey(Args*) => LCW_Call("KeylayoutEmulation_ResetDeadKey", Args*)
KL_AppCat_PrepareShutdown(Args*) => LCW_Call("KL_AppCat_PrepareShutdown", Args*)
KL_AwaitFlushHandoff(Args*) => LCW_Call("KL_AwaitFlushHandoff", Args*)
KL_BeginShutdown(Args*) => LCW_Call("KL_BeginShutdown", Args*)
KL_CancelShutdown(Args*) => LCW_Call("KL_CancelShutdown", Args*)
KL_FlushHandoffSettled(Args*) => LCW_Call("KL_FlushHandoffSettled", Args*)
KL_FlushRefusalSettles(Args*) => LCW_Call("KL_FlushRefusalSettles", Args*)
KL_Mig_OnResume(Args*) => LCW_Call("KL_Mig_OnResume", Args*)
KL_Mig_OnSuspend(Args*) => LCW_Call("KL_Mig_OnSuspend", Args*)
KL_Stop(Args*) => LCW_Call("KL_Stop", Args*)
KL_Watchers_OnSuspend(Args*) => LCW_Call("KL_Watchers_OnSuspend", Args*)
KLPF_CancelAll(Args*) => LCW_Call("KLPF_CancelAll", Args*)
KLPF_CancelBuild(Args*) => LCW_Call("KLPF_CancelBuild", Args*)
KLWV_CloseAll(Args*) => LCW_Call("KLWV_CloseAll", Args*)
KLWV_OnSuspendResume(Args*) => LCW_Call("KLWV_OnSuspendResume", Args*)
LayoutRegistry_PrepareShutdown(Args*) => LCW_Call("LayoutRegistry_PrepareShutdown", Args*)
LayoutRegistryWatch_Stop(Args*) => LCW_Call("LayoutRegistryWatch_Stop", Args*)
LLM_Agent_OnSuspend(Args*) => LCW_Call("LLM_Agent_OnSuspend", Args*)
LLM_AuxInvalidate(Args*) => LCW_Call("LLM_AuxInvalidate", Args*)
LLM_Deps_PrepareShutdown(Args*) => LCW_Call("LLM_Deps_PrepareShutdown", Args*)
LLM_Engine_CancelTimer(Args*) => LCW_Call("LLM_Engine_CancelTimer", Args*)
LLM_Engine_LiveStop(Args*) => LCW_Call("LLM_Engine_LiveStop", Args*)
LLM_Engine_StopGeneration(Args*) => LCW_Call("LLM_Engine_StopGeneration", Args*)
LLM_Menu_ApiPrivateBeginShutdown(Args*) => LCW_Call("LLM_Menu_ApiPrivateBeginShutdown", Args*)
LLM_Menu_ApiPrivateRefuseShutdown(Args*) => LCW_Call("LLM_Menu_ApiPrivateRefuseShutdown", Args*)
LLM_Menu_LocalServersOnSuspend(Args*) => LCW_Call("LLM_Menu_LocalServersOnSuspend", Args*)
LLM_Menu_LocalServersPrepareShutdown(Args*) => LCW_Call("LLM_Menu_LocalServersPrepareShutdown", Args*)
LLM_Menu_LocalServersResumeFinished(Args*) => LCW_Call("LLM_Menu_LocalServersResumeFinished", Args*)
LLM_Menu_LocalServersShutdownRefused(Args*) => LCW_Call("LLM_Menu_LocalServersShutdownRefused", Args*)
LLM_Menu_OnResume(Args*) => LCW_Call("LLM_Menu_OnResume", Args*)
LLM_Menu_RequestBuild(Args*) => LCW_Call("LLM_Menu_RequestBuild", Args*)
LLM_Menu_ServiceBuilds(Args*) => LCW_Call("LLM_Menu_ServiceBuilds", Args*)
LLM_NavEventOwner_CancelShutdown(Args*) => LCW_Call("LLM_NavEventOwner_CancelShutdown", Args*)
LLM_NavEventOwner_PrepareShutdown(Args*) => LCW_Call("LLM_NavEventOwner_PrepareShutdown", Args*)
LLM_NavEventOwner_QuiesceForLifecycle(Args*) => LCW_Call("LLM_NavEventOwner_QuiesceForLifecycle", Args*)
LLM_NavEventOwner_Stop(Args*) => LCW_Call("LLM_NavEventOwner_Stop", Args*)
LLM_OllamaCancelWarmupRetry(Args*) => LCW_Call("LLM_OllamaCancelWarmupRetry", Args*)
LLM_Tooltip_Hide(Args*) => LCW_Call("LLM_Tooltip_Hide", Args*)
LoggerFlushSettled(Args*) => LCW_Call("LoggerFlushSettled", Args*)
LoggerShutdownRefusalSettles(Args*) => LCW_Call("LoggerShutdownRefusalSettles", Args*)
MenuCommandConfigBusy(Args*) => LCW_Call("MenuCommandConfigBusy", Args*)
MenuDispatcher_Shutdown(Args*) => LCW_Call("MenuDispatcher_Shutdown", Args*)
MenuPopulation_Resume(Args*) => LCW_Call("MenuPopulation_Resume", Args*)
MenuPopulation_Shutdown(Args*) => LCW_Call("MenuPopulation_Shutdown", Args*)
MenuReloadReplay_Publish(Args*) => LCW_Call("MenuReloadReplay_Publish", Args*)
MenuStartupCommands_Shutdown(Args*) => LCW_Call("MenuStartupCommands_Shutdown", Args*)
MF_StartFocusRefresh(Args*) => LCW_Call("MF_StartFocusRefresh", Args*)
MF_StopFocusRefresh(Args*) => LCW_Call("MF_StopFocusRefresh", Args*)
NotifierSend(Args*) => LCW_Call("NotifierSend", Args*)
NotifyPauseState(Args*) => LCW_Call("NotifyPauseState", Args*)
NotifyQuitRefused(Args*) => LCW_Call("NotifyQuitRefused", Args*)
OllamaWV_Close(Args*) => LCW_Call("OllamaWV_Close", Args*)
PauseLayoutSwitch_Apply(Args*) => LCW_Call("PauseLayoutSwitch_Apply", Args*)
PauseLayoutSwitch_IsUserQuit(Args*) => LCW_Call("PauseLayoutSwitch_IsUserQuit", Args*)
PLC_AskReloadClose(Args*) => LCW_Call("PLC_AskReloadClose", Args*)
PLC_CloseNativeHandle(Args*) => LCW_Call("PLC_CloseNativeHandle", Args*)
PLC_CreateNamedManualResetEvent(Args*) => LCW_Call("PLC_CreateNamedManualResetEvent", Args*)
PLC_OpenNamedEvent(Args*) => LCW_Call("PLC_OpenNamedEvent", Args*)
PLC_OpenProcessHandle(Args*) => LCW_Call("PLC_OpenProcessHandle", Args*)
PLC_SetEventHandle(Args*) => LCW_Call("PLC_SetEventHandle", Args*)
PLC_WaitHandle(Args*) => LCW_Call("PLC_WaitHandle", Args*)
PLC_WaitServing(Args*) => LCW_Call("PLC_WaitServing", Args*)
ProgramActions_Stop(Args*) => LCW_Call("ProgramActions_Stop", Args*)
RawTouchpadOnPause(Args*) => LCW_Call("RawTouchpadOnPause", Args*)
RawTouchpadStop(Args*) => LCW_Call("RawTouchpadStop", Args*)
RebuildTrayMenu(Args*) => LCW_Call("RebuildTrayMenu", Args*)
ScreenBrightnessCancel(Args*) => LCW_Call("ScreenBrightnessCancel", Args*)
ScriptShortcutPausedChordsCarry(Args*) => LCW_Call("ScriptShortcutPausedChordsCarry", Args*)
ScriptShortcutPausedChordsOnSuspend(Args*) => LCW_Call("ScriptShortcutPausedChordsOnSuspend", Args*)
SFD_Stop(Args*) => LCW_Call("SFD_Stop", Args*)
SIHO_StopAll(Args*) => LCW_Call("SIHO_StopAll", Args*)
StartActivitySimulation(Args*) => LCW_Call("StartActivitySimulation", Args*)
StopActivitySimulation(Args*) => LCW_Call("StopActivitySimulation", Args*)
TakeNoteRevokePending(Args*) => LCW_Call("TakeNoteRevokePending", Args*)
TapCopyCheckStop(Args*) => LCW_Call("TapCopyCheckStop", Args*)
TapHoldReleaseSyntheticKeys(Args*) => LCW_Call("TapHoldReleaseSyntheticKeys", Args*)
TapHoldShutdownReleaseGate(Args*) => LCW_Call("TapHoldShutdownReleaseGate", Args*)
TimerArmOneShotMs(Args*) => LCW_Call("TimerArmOneShotMs", Args*)
TimerSetCallback(Args*) => LCW_Call("TimerSetCallback", Args*)
TooltipHide(Args*) => LCW_Call("TooltipHide", Args*)
TooltipReleaseRenderResources(Args*) => LCW_Call("TooltipReleaseRenderResources", Args*)
TrayApplyStateIcon(Args*) => LCW_Call("TrayApplyStateIcon", Args*)
TrayMenu_RebuildForPauseState(Args*) => LCW_Call("TrayMenu_RebuildForPauseState", Args*)
TrayMenuFont_Uninstall(Args*) => LCW_Call("TrayMenuFont_Uninstall", Args*)
TrayMenuStage_Abort(Args*) => LCW_Call("TrayMenuStage_Abort", Args*)
TrayMenuStyle_Shutdown(Args*) => LCW_Call("TrayMenuStyle_Shutdown", Args*)
TrayPublishStateTip(Args*) => LCW_Call("TrayPublishStateTip", Args*)
Ui_MsgBox(Args*) => LCW_Call("Ui_MsgBox", Args*)
UIASW_ShutdownHandlers(Args*) => LCW_Call("UIASW_ShutdownHandlers", Args*)
UIASW_Stop(Args*) => LCW_Call("UIASW_Stop", Args*)
UIASW_WarmStart(Args*) => LCW_Call("UIASW_WarmStart", Args*)
UiStyle_StopWatchingSystemAccessibility(Args*) => LCW_Call("UiStyle_StopWatchingSystemAccessibility", Args*)
UninstallCancel(Args*) => LCW_Call("UninstallCancel", Args*)
UninstallCommit(Args*) => LCW_Call("UninstallCommit", Args*)
Updater_OnSuspendResume(Args*) => LCW_Call("Updater_OnSuspendResume", Args*)
Updater_ShutdownTrayNotifyHandler(Args*) => LCW_Call("Updater_ShutdownTrayNotifyHandler", Args*)
UserHotstringsInvalidate(Args*) => LCW_Call("UserHotstringsInvalidate", Args*)
WebView_StopBrowserWarmup(Args*) => LCW_Call("WebView_StopBrowserWarmup", Args*)
WebView_StopWatchingAppearance(Args*) => LCW_Call("WebView_StopWatchingAppearance", Args*)
WebViewHost_OnSuspendResume(Args*) => LCW_Call("WebViewHost_OnSuspendResume", Args*)
WorkflowsAbortAll(Args*) => LCW_Call("WorkflowsAbortAll", Args*)
WPMTrayReadout_HideForPause(Args*) => LCW_Call("WPMTrayReadout_HideForPause", Args*)
WPMTrayReadout_Shutdown(Args*) => LCW_Call("WPMTrayReadout_Shutdown", Args*)
WPMWidget_ShutdownHandlers(Args*) => LCW_Call("WPMWidget_ShutdownHandlers", Args*)
TimingsGet(Section, Key) => Map("suspend_pending_poll_ms", 25, "reload_successor_deadline_ms", 30000)[Key]
UpdateFormerNameData() => Map()
