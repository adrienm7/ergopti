; tests/support/exit_over_flush_harness.ahk

; ==============================================================================
; MODULE: Exit Over A Flush Harness
; DESCRIPTION:
; Runs the extracted Ergopti_OnShutdown under a real OnExit and a real ExitApp, so
; a veto and its retry behave as they do in the driver. Every gate before the
; scenario's refusal is a double that accepts. The receipt is written by a later
; OnExit callback, or by the main thread when the exit stayed refused.
; ==============================================================================

_EOF_Count(Name) {
	global _EOF_State
	_EOF_State[Name] := _EOF_State.Get(Name, 0) + 1
	return true
}





; ==================================
; ==================================
; ======= 1/ Accepting gates =======
; ==================================
; ==================================

LoggerError(Module, Template, Args*) {
	global _EOF_State
	_EOF_Count("errors")
	_EOF_State["last_error"] := Template
	return true
}
LoggerInfo(Module, Template, Args*) {
	global _EOF_State
	_EOF_State["infos"] := _EOF_State.Get("infos", "") . Format(Template, Args*) . "|"
	return true
}
LoggerWarn(*) {
	return true
}
NotifyQuitRefused(*) {
	return _EOF_Count("notices")
}
GestureReleaseLeftClick(*) {
	return 1
}
GestureReleaseRightClick(*) {
	return 1
}
LLM_NavEventOwner_PrepareShutdown(*) {
	return true
}
ReloadTerminalHandoffClaim(*) {
	return false
}
ReloadTerminalHandoffLaunching(*) {
	return false
}
ReloadTerminalHandoffPending(*) {
	return false
}
ReloadTerminalHandoffRefuseForShutdown(*) {
	return false
}
ConfigTransitionRetainedBarrier(*) {
	return false
}
ConfigWriteAcquireLifecycleBundle(*) {
	return Map("fixture", true)
}
_ConfigWriteTerminalRelease(*) {
	return true
}
TapHoldShutdownReleaseGate(*) {
	return true
}
LayoutRegistry_PrepareShutdown(*) {
	return true
}
_ConfigFullSaveSettleTerminal(*) {
	return 1
}
_Updater_RecoveryMayEnterTerminalShutdown(*) {
	return true
}
ExitKeysLetThrough(*) {
	return _EOF_Count("hooks-gone")
}
ExitKeysServeAgain(*) {
	return _EOF_Count("hooks-back")
}
ExitKeysMustServeFirst(*) {
	return false
}
_LifecycleReloadMayInterruptKey(*) {
	return false
}
ExitKeyRelease(*) {
	Suspend(true)
	return true
}
ExitKeyReleaseHoldsSuspend(*) {
	return A_IsSuspended ? true : false
}
_LLM_NavEventOwnerApplyExternalSuspendTransition(*) {
	return _EOF_Count("pauses")
}
_SuspendRestoreFromMarker(*) {
	return false
}
_TrayRootServiceRetainedWork(*) {
	return false
}
Ergopti_OnSuspendEnter(*) {
	return true
}
Ergopti_OnSuspendResume(*) {
	return true
}
UpdateTrayIcon(*) {
	return true
}
LifecycleTransitionNeedsCompensation(*) {
	return false
}
KeyboardHookGuard_AnswerUntilQuiet(*) {
	return true
}
KL_BeginShutdown(*) {
	return true
}
KL_CancelShutdown(*) {
	return _EOF_Count("kl-cancel")
}
class Keystats {
	static _flush_in_progress := false
}
_KL_JournalOwnerFor(*) {
	return {_Token: 0}
}
KL_DataSqlAppendActive() {
	global _EOF_Held, _EOF_Scenario
	return _EOF_Scenario == "append" && _EOF_Held
}
KL_FlushShutdownReady(a := 0, b := 0, &Reason := "") {
	if !KL_DataSqlAppendActive()
		return true
	Reason := "sql_append_in_progress"
	SetTimer(_EOF_Release, -30)
	return false
}
KL_AppCat_PrepareShutdown(*) {
	return true
}
CB_PrepareShutdown(*) {
	return true
}
HotstringPrefixWatcherPrepareShutdown(*) {
	return true
}
LLM_Deps_PrepareShutdown(*) {
	return true
}
CrashReportWorker_StopAll(*) {
	return true
}
KLPF_CancelAll(*) {
	return true
}
_TooltipLogRenderAccounting(*) {
	return true
}
ReloadTerminalHandoffCommit(*) {
	return true
}
_Updater_SignalFinalExitForIntent(*) {
	return true
}
_Updater_TransferExitIntentAfterShutdownGates(*) {
	return true
}
_Updater_CompleteRecoveryHandoffOnExit(*) {
	return true
}
UninstallCancel(*) {
	return true
}
UninstallCommit(*) {
	return true
}
_LifecycleForceReleaseHeldInput(*) {
	return 1
}
; The keep-awake stop that credits a running session at exit (SNU-11).
StopActivitySimulation(*) {
	; Any step of a teardown may let a timer run, and the suspend watchdog ticks for ever.
	_SuspendStateWatchdog()
	return true
}
ClipboardHistory_Stop(*) {
	return true
}
KL_Stop(*) {
	return true
}
; The metrics focus WinEvent hook, which must not outlive OnExit (issue #114).
MF_StopFocusRefresh(*) {
	return _EOF_Count("focus-stop")
}
SFD_Stop(*) {
	return true
}
AltGrFamilyStopFollowing(*) {
	return true
}
LayoutRegistryWatch_Stop(*) {
	return true
}
KeyboardHookGuard_Stop(*) {
	return true
}
MenuPopulation_Shutdown(*) {
	return true
}
MenuStartupCommands_Shutdown(*) {
	return true
}
DriverControl_Stop(*) {
	return true
}
; The shutdown path names its cause for the field run (an interrupted run).
FieldRun_ShutdownCause(*) => 0
FieldRun_Stop(*) {
	return true
}
HealthCheck_StopWindowControl(*) {
	return true
}
WebView_StopBrowserWarmup(*) {
	return true
}
WPMTrayReadout_Shutdown(*) {
	return true
}
RawTouchpadStop(*) {
	return true
}
Gui_DestroyAll(*) {
	return 0
}
MenuDispatcher_Shutdown(*) {
	return true
}
GestureSystemUnwatchMenu(*) {
	return true
}
TrayMenuFont_Uninstall(*) {
	return true
}
TrayMenuStyle_Shutdown(*) {
	return true
}
Updater_ShutdownTrayNotifyHandler(*) {
	return true
}
UiStyle_StopWatchingSystemAccessibility(*) {
	return true
}
WebView_StopWatchingAppearance(*) {
	return true
}
UIASW_ShutdownHandlers(*) {
	return true
}
WPMWidget_ShutdownHandlers(*) {
	return true
}
WidgetDesk_Shutdown(*) {
	return true
}
_LifecycleApplyQuitLayout(*) {
	return _EOF_Count("quit-layout")
}
PauseLayoutSwitch_IsUserQuit(Reason) {
	return Reason = "Menu" || Reason = "Exit"
}
_Updater_DeferExitIntentRetry(*) {
	return _EOF_Count("updater-retry")
}
_Updater_DeferRecoveryHandoffRetry(*) {
	return true
}
_Updater_ExitInvocationOwner(*) {
	global _EOF_Scenario
	return _EOF_Scenario == "updater" ? Map("Id", 1) : 0
}
MenuCommandConfigBusy(*) {
	return false
}
HSE_TerminalTransactionPending(*) {
	return false
}
_ConfigFullSaveHasPending(*) {
	return false
}
TimerArmOneShotMs(Callback, Ms) {
	SetTimer(Callback, -Ms)
}
TickExpired(Started, Ms, Now := unset) {
	return A_TickCount - Started >= Ms
}





; ==============================
; ==============================
; ======= 2/ The refusal =======
; ==============================
; ==============================

; The flush this exit interrupted resumes only once OnExit returned.
_EOF_Release() {
	global _EOF_Held
	_EOF_Held := false
}
LoggerPrepareShutdown(&Refusal := 0, *) {
	global _EOF_Held, _EOF_Scenario
	Refusal := 0
	if !_EOF_Held || _EOF_Scenario == "append"
		return true
	Sink := _EOF_Scenario == "sink"
	Refusal := Map("phase", "repair", "flush_active", Sink ? 0 : 1, "append_owners", Sink ? 0 : 1,
		"append_repairs", 0, "last_append_failure", Sink ? "write" : "none")
	if !Sink && _EOF_Scenario != "budget"
		SetTimer(_EOF_Release, -30)
	return false
}
LoggerFlushSettled() {
	global _EOF_Held
	return !_EOF_Held
}
FileReadActivityBusy() {
	global _EOF_Scenario, _EOF_ReadBusy
	return _EOF_Scenario == "read" && _EOF_ReadBusy
}
_EOF_ReadEnds() {
	global _EOF_ReadBusy
	_EOF_ReadBusy := false
}





; ==============================
; ==============================
; ======= 3/ The receipt =======
; ==============================
; ==============================

_EOF_Receipt(Exited) {
	global _EOF_State, _LifecycleShutdownReason, _LifecycleShutdownVetoAttempts
	global _LifecycleFlushExitRetryArmed, _EOF_ReceiptPath
	Text := "exited=" . Exited . " reason=" . _LifecycleShutdownReason
		. " vetoes=" . _LifecycleShutdownVetoAttempts
		. " armed=" . (_LifecycleFlushExitRetryArmed ? 1 : 0)
		. " errors=" . _EOF_State.Get("errors", 0)
		. " notices=" . _EOF_State.Get("notices", 0)
		. " updater=" . _EOF_State.Get("updater-retry", 0)
		. " quit_layout=" . _EOF_State.Get("quit-layout", 0)
		. " focus_stops=" . _EOF_State.Get("focus-stop", 0)
		. " pauses=" . _EOF_State.Get("pauses", 0)
		. " hooks_gone=" . _EOF_State.Get("hooks-gone", 0)
		. " hooks_back=" . _EOF_State.Get("hooks-back", 0)
		. " error=" . _EOF_State.Get("last_error", "")
		. " infos=" . _EOF_State.Get("infos", "")
	FileAppend(Text, _EOF_ReceiptPath, "UTF-8-RAW")
}

_EOF_OnAccepted(Reason, Code) {
	_EOF_Receipt(1)
	return 0
}

; Ends a process whose exit stayed refused; the receipt says so.
_EOF_GiveUp() {
	global _LifecycleFlushExitRetryArmed
	if _LifecycleFlushExitRetryArmed {
		SetTimer(_EOF_GiveUp, -50)
		return
	}
	_EOF_Receipt(0)
	OnExit(Ergopti_OnShutdown, 0)
	OnExit(_EOF_OnAccepted, 0)
	ExitApp(9)
}

_EOF_Run(Scenario) {
	global _EOF_Scenario, _EOF_Held, _EOF_ReadBusy, LIFECYCLE_FLUSH_EXIT_BUDGET_MS
	_EOF_Scenario := Scenario
	_EOF_Held := Scenario != "read"
	_EOF_ReadBusy := Scenario == "read"
	if Scenario == "read"
		SetTimer(_EOF_ReadEnds, -30)
	if Scenario == "budget"
		LIFECYCLE_FLUSH_EXIT_BUDGET_MS := 150
	OnExit(Ergopti_OnShutdown, -1)
	OnExit(_EOF_OnAccepted, 1)
	SetTimer(_EOF_GiveUp, Scenario == "sink" || Scenario == "updater" ? -500 : -1500)
	if Scenario == "logoff" {
		; AutoHotkey's own WM_ENDSESSION cannot be sent to a test: the handler is
		; called with its reason, and the retry must keep that reason.
		Ergopti_OnShutdown("Logoff", 5)
	} else if Scenario == "updater"
		ExitApp()
	else
		ActivateExitApp()
}

try {
	if A_Args.Length != 2
		throw Error("the harness needs a scenario and a receipt path")
	_EOF_ReceiptPath := A_Args[2]
	_EOF_Run(A_Args[1])
	Persistent()
} catch as Err {
	FileAppend(Err.Message, "**", "UTF-8-RAW")
	ExitApp(1)
}
