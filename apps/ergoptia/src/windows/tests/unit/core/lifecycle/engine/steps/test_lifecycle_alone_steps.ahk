; tests/unit/core/lifecycle/engine/steps/test_lifecycle_alone_steps.ahk

; ==============================================================================
; MODULE: Lifecycle Without Neighbors
; DESCRIPTION:
; The pause, the reload, the exit and the tray of a driver that has none of its
; optional neighbors (lifecycle_alone_body.ahk): each is left out and nothing else
; changes. A line is the answer, then what was asked in order.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class LifecycleAlonePiece {
	static Llm := " TooltipHide(Suspend,1) LLM_Tooltip_Hide(1)"
	static Metrics := " _LLM_PointerWatch_Stop MF_StopFocusRefresh _Updater_CancelAsyncChecks(suspend) _Updater_QuiesceSelfUpdateForSuspend KLPF_CancelBuild(typing) KLPF_CancelBuild(apps) KLPF_CancelBuild(range:typing) UIASW_Stop(canceled)"
	static Mouse := " GestureReleaseLeftClick GestureReleaseRightClick"
	static Gates := " KL_BeginShutdown KL_FlushShutdownReady KL_AppCat_PrepareShutdown CB_PrepareShutdown HotstringPrefixWatcherPrepareShutdown"
	static Workers := " LLM_Deps_PrepareShutdown CrashReportWorker_StopAll KLPF_CancelAll _TooltipLogRenderAccounting(shutdown preflight) LoggerPrepareShutdown FileReadActivityBusy"
	static Allowed := " _Updater_SignalFinalExitForIntent _Updater_TransferExitIntentAfterShutdownGates _Updater_CompleteRecoveryHandoffOnExit"
	static Hooks := " KL_Stop UIASW_Stop(canceled) MF_StopFocusRefresh SFD_Stop AltGrFamilyStopFollowing LayoutRegistryWatch_Stop KeyboardHookGuard_Stop KeyboardHookGuard_AnswerUntilQuiet LLM_NavEventOwner_Stop(0,1)"
	static Watches := " TooltipReleaseRenderResources MenuPopulation_Shutdown GestureSystemUnwatchMenu TrayMenuFont_Uninstall TrayMenuStyle_Shutdown Updater_ShutdownTrayNotifyHandler UiStyle_StopWatchingSystemAccessibility"
	static Handlers := " WebView_StopWatchingAppearance UIASW_ShutdownHandlers WPMWidget_ShutdownHandlers WidgetDesk_Shutdown MenuStartupCommands_Shutdown CrashReportWorker_StopAll HookDispatcher.Stop KLWV_CloseAll DriverControl_Stop"
	static Pages := " HealthCheck_StopWindowControl _HC_Close WebView_StopBrowserWarmup OllamaWV_Close WPMTrayReadout_Shutdown RawTouchpadStop _Updater_AbortStagingOnExit"
	static Asked := "an ExitApp that named no requester; last hotkey ''  ms ago, active app 'app.exe'.>"
	static Reload := " ReloadHandover_Offer(lease) ReloadHandover_OfferEnv ReloadHandover_LaunchWith(env,,fn) ReloadTimingLaunchStamped(fn)"
	static Waits := " PLC_OpenProcessHandle(4242,7) S<Waiting up to 25 ms for reload successor pid 4242 to ask this instance to close…> TimerArmOneShotMs(fn,500)"
	static Deferred := " KL_CancelShutdown _Updater_DeferExitIntentRetry _Updater_DeferRecoveryHandoffRetry UninstallCancel"
	static Transition := " _LLM_NavEventOwnerApplyExternalSuspendTransition(1,Ergopti_OnSuspendEnter,Ergopti_OnSuspendResume,Suspend,UpdateTrayIcon,fn)"
	static Lease := "_ConfigWriteLeaseSelectOwner(lease,C:\cfg\config.toml)"
	static Answered := " timer(_LifecycleAnswerVetoedQuit,-1)"
}

; The pause and its end, the quit, and the watch over both.
_LifecycleAlone_Pause() {
	P := LifecycleAlonePiece
	return ["pause", "1 | TapHoldReleaseSyntheticKeys S<Entering suspend…> SIHO_StopAll" . P.Llm . " LLM_Engine_LiveStop(PRODUCT was paused) LLM_Engine_CancelTimer LLM_Engine_StopGeneration LLM_OllamaCancelWarmupRetry" . P.Metrics . " StopActivitySimulation" . P.Mouse . " OK<Suspend entered — all suspend-bypassing subsystems torn down.>",
		"resume", "1 | S<Resuming from suspend…> OK<Resumed — suspend-bypassing subsystems restarted.>",
		"quit layout", "1 |",
		"watch", " | ExitKeyReleaseHoldsSuspend _TrayRootServiceRetainedWork(0)",
		"watch a pause", " | ExitKeyReleaseHoldsSuspend" . P.Transition,
		"pause refused", "01 | SIHO_StopAll" . P.Llm . " LLM_Engine_LiveStop(PRODUCT was paused) LLM_Engine_CancelTimer LLM_Engine_StopGeneration LLM_OllamaCancelWarmupRetry" . P.Metrics . " StopActivitySimulation" . P.Mouse . " E<suspend transition owner 'suppressive-input-hooks' failed: held.>",
		"toggle", "1 | DiagCallerName(-2) I<Suspend toggle requested by Somebody (currently active).> key(SC138 P) key(SC01D P) key(SC02A P) key(SC11D P) ExitKeyReleaseHoldsSuspend" . P.Transition,
		"toggle back", "0 | DiagCallerName(-2) I<Suspend toggle requested by Somebody (currently suspended).> timer(_SuspendPendingPoll,0) ExitKeyReleaseHoldsSuspend _TrayRootServiceRetainedWork(0)",
		"toggle with a key held", "0 | DiagCallerName(-2) I<Suspend toggle requested by Somebody (currently active).> key(SC138 P) key(SC138 P) key(SC01D P) key(SC02A P) key(SC11D P) timer(_SuspendPendingPoll,25) W<Suspend deferred until custom-combination prefix keys are released (held: SC11D).>",
		"keys clear while paused", " |"]
}

; The marker, the chords and what is told.
_LifecycleAlone_Small() {
	return ["marker path", " |",
		"chords carried", "1 |",
		"native pause", "1 |",
		"told", " |",
		"failed step", " | E<Suspend hand-off stage 'write' failed for 'C:\p'; the state transition was aborted.>",
		"before a reload", " |",
		"before a paused reload", " | I<Reloading while suspended — inert pause intent prepared for 'C:\p'.>"]
}

; The reload.
_LifecycleAlone_Reload() {
	P := LifecycleAlonePiece
	return ["reload", "1 | DiagCallerName(-2) I<Reload requested by Somebody (suspended=false).> ConfigTransitionRetainedBarrier ConfigWriteAcquireLifecycleBundle " . P.Lease . " _ConfigWriteTerminalAuthorize(lease) KLPF_CancelAll UIASW_Stop(canceled)" . P.Reload . ' Run("PROGRAM" /restart /ErrorStdOut "SCRIPT")' . P.Waits,
		"reload asked", " | DiagCallerName(-2) I<Reload requested by Somebody (suspended=false).> ConfigTransitionRetainedBarrier ConfigWriteAcquireLifecycleBundle " . P.Lease . " _ConfigWriteTerminalAuthorize(lease) KLPF_CancelAll UIASW_Stop(canceled)" . P.Reload . ' Run("PROGRAM" /restart /ErrorStdOut "SCRIPT")' . P.Waits,
		"reload while a write lasts", "1 | DiagCallerName(-2) I<Reload requested by Somebody (suspended=false).> ConfigTransitionRetainedBarrier ConfigWriteAcquireLifecycleBundle I<Reload deferred: a configuration write is in progress; it runs when that write ends.> TimerArmOneShotMs(fn,100) ConfigTransitionRetainedBarrier ConfigWriteAcquireLifecycleBundle " . P.Lease . " _ConfigWriteTerminalAuthorize(lease) KLPF_CancelAll UIASW_Stop(canceled)" . P.Reload . ' Run("PROGRAM" /restart /ErrorStdOut "SCRIPT")' . P.Waits,
		"reload after others deferred", "0 | DiagCallerName(-2) I<Reload requested by Somebody (suspended=false).> ConfigTransitionRetainedBarrier ConfigWriteAcquireLifecycleBundle " . P.Lease . " _ConfigWriteTerminalAuthorize(lease) KLPF_CancelAll UIASW_Stop(canceled)" . P.Reload . ' Run("PROGRAM" /restart /ErrorStdOut "SCRIPT")' . P.Waits,
		"successor", "Map | KLPF_CancelAll UIASW_Stop(canceled)" . P.Reload . ' Run("PROGRAM" /restart /ErrorStdOut "SCRIPT") PLC_OpenProcessHandle(4242,7)']
}

; The exit by each reason.
_LifecycleAlone_Exits() {
	P := LifecycleAlonePiece
	return ["exit by Exit", "0 | ExitMayInterruptKey ExitKeysLetThrough LoggerDeferStableFlush(1) active I<Exit requested: reason=Exit code=3 by=" . P.Asked . P.Mouse . " LLM_NavEventOwner_PrepareShutdown ConfigTransitionRetainedBarrier ConfigWriteAcquireLifecycleBundle TapHoldShutdownReleaseGate LayoutRegistry_PrepareShutdown _ConfigFullSaveSettleTerminal(lease) _Updater_RecoveryMayEnterTerminalShutdown" . P.Gates . P.Workers . P.Allowed . " ExitKeyRelease I<Exit accepted: reason=Exit code=3; no gate refused it.> UninstallCommit(Exit) HotstringPrefixWatcherStop HotstringPrefixWatcherOnShutdown StopActivitySimulation(0) ClipboardHistory_Stop KL_LetNextDriverIngest(0) KL_Stop UIASW_Stop(canceled) MF_StopFocusRefresh SFD_Stop AltGrFamilyStopFollowing LayoutRegistryWatch_Stop KeyboardHookGuard_Stop ExitKeysLetThrough LLM_NavEventOwner_Stop(0,1)" . P.Watches . P.Handlers . " FieldRun_ShutdownCause(Exit) FieldRun_Stop(cause)" . P.Pages . " _GestureUnhook MenuDispatcher_Shutdown Gui_DestroyAll ExitKeysLetThrough _ConfigWriteTerminalRelease(lease)",
		"exit by Menu", "0 | ExitMayInterruptKey ExitKeysLetThrough LoggerDeferStableFlush(1) active I<Exit requested: reason=Menu code=3 by=AutoHotkey's own tray command; last hotkey ''  ms ago, active app 'app.exe'.>" . P.Mouse . " LLM_NavEventOwner_PrepareShutdown ConfigTransitionRetainedBarrier ConfigWriteAcquireLifecycleBundle TapHoldShutdownReleaseGate LayoutRegistry_PrepareShutdown _ConfigFullSaveSettleTerminal(lease) _Updater_RecoveryMayEnterTerminalShutdown" . P.Gates . P.Workers . P.Allowed . " ExitKeyRelease I<Exit accepted: reason=Menu code=3; no gate refused it.> UninstallCommit(Menu) HotstringPrefixWatcherStop HotstringPrefixWatcherOnShutdown StopActivitySimulation(0) ClipboardHistory_Stop KL_LetNextDriverIngest(0) KL_Stop UIASW_Stop(canceled) MF_StopFocusRefresh SFD_Stop AltGrFamilyStopFollowing LayoutRegistryWatch_Stop KeyboardHookGuard_Stop ExitKeysLetThrough LLM_NavEventOwner_Stop(0,1)" . P.Watches . P.Handlers . " FieldRun_ShutdownCause(Menu) FieldRun_Stop(cause)" . P.Pages . " _GestureUnhook MenuDispatcher_Shutdown Gui_DestroyAll ExitKeysLetThrough _ConfigWriteTerminalRelease(lease)",
		"exit by Reload", "0 | ExitMayInterruptKey ExitKeysLetThrough LoggerDeferStableFlush(1) active I<Exit requested: reason=Reload code=3 by=a reload; last hotkey ''  ms ago, active app 'app.exe'.>" . P.Mouse . " LLM_NavEventOwner_PrepareShutdown ConfigTransitionRetainedBarrier ConfigWriteAcquireLifecycleBundle TapHoldShutdownReleaseGate LayoutRegistry_PrepareShutdown _ConfigFullSaveSettleTerminal(lease) _Updater_RecoveryMayEnterTerminalShutdown" . P.Gates . P.Workers . P.Allowed . " ExitKeyRelease I<Exit accepted: reason=Reload code=3; no gate refused it.> UninstallCommit(Reload) HotstringPrefixWatcherStop HotstringPrefixWatcherOnShutdown StopActivitySimulation(0) ClipboardHistory_Stop KL_LetNextDriverIngest(0) KL_Stop UIASW_Stop(canceled) MF_StopFocusRefresh SFD_Stop AltGrFamilyStopFollowing LayoutRegistryWatch_Stop KeyboardHookGuard_Stop ExitKeysLetThrough LLM_NavEventOwner_Stop(0,1)" . P.Watches . P.Handlers . " FieldRun_ShutdownCause(Reload) FieldRun_Stop(cause)" . P.Pages . " _GestureUnhook MenuDispatcher_Shutdown Gui_DestroyAll ExitKeysLetThrough _ConfigWriteTerminalRelease(lease)",
		"exit by Shutdown", "0 | ExitMayInterruptKey ExitKeysLetThrough LoggerDeferStableFlush(1) active I<Exit requested: reason=Shutdown code=3 by=the Windows session ending; last hotkey ''  ms ago, active app 'app.exe'.>" . P.Mouse . " LLM_NavEventOwner_PrepareShutdown ConfigTransitionRetainedBarrier ConfigWriteAcquireLifecycleBundle TapHoldShutdownReleaseGate LayoutRegistry_PrepareShutdown _ConfigFullSaveSettleTerminal(lease) _Updater_RecoveryMayEnterTerminalShutdown" . P.Gates . P.Workers . P.Allowed . " ExitKeyRelease I<Exit accepted: reason=Shutdown code=3; no gate refused it.> UninstallCommit(Shutdown) HotstringPrefixWatcherStop HotstringPrefixWatcherOnShutdown StopActivitySimulation(0) ClipboardHistory_Stop KL_LetNextDriverIngest(0) KL_Stop UIASW_Stop(canceled) MF_StopFocusRefresh SFD_Stop AltGrFamilyStopFollowing LayoutRegistryWatch_Stop KeyboardHookGuard_Stop ExitKeysLetThrough LLM_NavEventOwner_Stop(0,1)" . P.Watches . P.Handlers . " FieldRun_ShutdownCause(Shutdown) FieldRun_Stop(cause)" . P.Pages . " _GestureUnhook MenuDispatcher_Shutdown Gui_DestroyAll ExitKeysLetThrough _ConfigWriteTerminalRelease(lease)",
		"exit by Error", "0 | ExitMayInterruptKey ExitKeysLetThrough LoggerDeferStableFlush(1) active I<Exit requested: reason=Error code=3 by=an unhandled error; last hotkey ''  ms ago, active app 'app.exe'.>" . P.Mouse . " LLM_NavEventOwner_PrepareShutdown ConfigTransitionRetainedBarrier ConfigWriteAcquireLifecycleBundle TapHoldShutdownReleaseGate LayoutRegistry_PrepareShutdown _ConfigFullSaveSettleTerminal(lease) _Updater_RecoveryMayEnterTerminalShutdown" . P.Gates . P.Workers . P.Allowed . " ExitKeyRelease I<Exit accepted: reason=Error code=3; no gate refused it.> UninstallCommit(Error) HotstringPrefixWatcherStop HotstringPrefixWatcherOnShutdown StopActivitySimulation(0) ClipboardHistory_Stop KL_LetNextDriverIngest(0) KL_Stop UIASW_Stop(canceled) MF_StopFocusRefresh SFD_Stop AltGrFamilyStopFollowing LayoutRegistryWatch_Stop KeyboardHookGuard_Stop ExitKeysLetThrough LLM_NavEventOwner_Stop(0,1)" . P.Watches . P.Handlers . " FieldRun_ShutdownCause(Error) FieldRun_Stop(cause)" . P.Pages . " _GestureUnhook MenuDispatcher_Shutdown Gui_DestroyAll ExitKeysLetThrough _ConfigWriteTerminalRelease(lease)",
		"handed over", "0 | ExitMayInterruptKey ExitKeysLetThrough LoggerDeferStableFlush(1) active I<Exit requested: reason=Reload code=0 by=a reload; last hotkey ''  ms ago, active app 'app.exe'.>" . P.Mouse . " LLM_NavEventOwner_PrepareShutdown _ConfigWriteTerminalClaimShutdown(pending)! OK<Reload successor pid 31 asked this instance to close after 0 ms.> TapHoldShutdownReleaseGate ExitKeysMustServeFirst LayoutRegistry_PrepareShutdown _ConfigFullSaveSettleTerminal(pending) _Updater_RecoveryMayEnterTerminalShutdown" . P.Gates . P.Workers . P.Allowed . " ExitKeyRelease ReloadHandover_ReleaseKeys I<Exit accepted: reason=Reload code=0; no gate refused it.> UninstallCommit(Reload) MenuReloadReplay_Publish HotstringPrefixWatcherStop HotstringPrefixWatcherOnShutdown StopActivitySimulation(0) ClipboardHistory_Stop KL_LetNextDriverIngest(1) KL_Stop UIASW_Stop(canceled) MF_StopFocusRefresh SFD_Stop AltGrFamilyStopFollowing LayoutRegistryWatch_Stop KeyboardHookGuard_Stop ExitKeysLetThrough LLM_NavEventOwner_Stop(0,1)" . P.Watches . P.Handlers . " FieldRun_ShutdownCause(Reload) FieldRun_Stop(cause)" . P.Pages . " _GestureUnhook MenuDispatcher_Shutdown Gui_DestroyAll ExitKeysLetThrough",
		"superseded", "1 | ExitMayInterruptKey ExitKeysLetThrough LoggerDeferStableFlush(1) active I<Exit requested: reason=Exit code=0 by=" . P.Asked . P.Mouse . " LLM_NavEventOwner_PrepareShutdown TapHoldShutdownReleaseGate LayoutRegistry_PrepareShutdown _ConfigFullSaveSettleTerminal(pending) _Updater_RecoveryMayEnterTerminalShutdown" . P.Gates . P.Workers . " terminate arm 500 KL_CancelShutdown UninstallCancel KL_CancelShutdown LoggerDeferStableFlush(0) ExitKeysServeAgain" . P.Answered . " LLM_NavEventOwner_CancelShutdown"]
}

; What stops an exit, and its retry.
_LifecycleAlone_Stopped() {
	P := LifecycleAlonePiece
	return ["key interrupted", "1 | ExitMayInterruptKey _ConfigWriteTerminalClaimShutdown(pending)! OK<Reload successor pid 31 asked this instance to close after 0 ms.> I<Reload asked again once the key it may have interrupted is served.> UninstallCancel LoggerDeferStableFlush(0) ExitKeysServeAgain _ConfigWriteTerminalCancelShutdown(pending)! _ConfigWriteTerminalAuthorize(pending)! arm 20" . P.Answered,
		"key interrupted, unknown", "0 | ExitMayInterruptKey E<The key the exit may interrupt could not be looked for: no key.> ExitKeysLetThrough LoggerDeferStableFlush(1) active I<Exit requested: reason=Exit code=0 by=an ExitApp that named no requester; last hotkey ''  ms ago, active app ''.>" . P.Mouse . " LLM_NavEventOwner_PrepareShutdown ConfigTransitionRetainedBarrier ConfigWriteAcquireLifecycleBundle TapHoldShutdownReleaseGate LayoutRegistry_PrepareShutdown _ConfigFullSaveSettleTerminal(lease) _Updater_RecoveryMayEnterTerminalShutdown" . P.Gates . P.Workers . P.Allowed . " ExitKeyRelease I<Exit accepted: reason=Exit code=0; no gate refused it.> UninstallCommit(Exit) HotstringPrefixWatcherStop HotstringPrefixWatcherOnShutdown StopActivitySimulation(0) ClipboardHistory_Stop KL_LetNextDriverIngest(0) KL_Stop UIASW_Stop(canceled) MF_StopFocusRefresh SFD_Stop AltGrFamilyStopFollowing LayoutRegistryWatch_Stop KeyboardHookGuard_Stop ExitKeysLetThrough LLM_NavEventOwner_Stop(0,1)" . P.Watches . P.Handlers . " FieldRun_ShutdownCause(Exit) FieldRun_Stop(cause)" . P.Pages . " _GestureUnhook MenuDispatcher_Shutdown Gui_DestroyAll ExitKeysLetThrough _ConfigWriteTerminalRelease(lease)",
		"mouse held", "1 | ExitMayInterruptKey ExitKeysLetThrough LoggerDeferStableFlush(1) active I<Exit requested: reason=Exit code=0 by=" . P.Asked . P.Mouse . " E<Shutdown refused because a synthetic mouse button release remains pending.> timer(GestureReleaseLeftClick,-1) timer(GestureReleaseRightClick,-1) _Updater_DeferExitIntentRetry _Updater_DeferRecoveryHandoffRetry UninstallCancel LoggerDeferStableFlush(0) ExitKeysServeAgain" . P.Answered,
		"commit raising", "1 | LoggerPrepareShutdown E<Reload terminal commit failed: lost.>" . P.Deferred . " LoggerDeferStableFlush(0) ExitKeysServeAgain terminate arm 500" . P.Answered . " LLM_NavEventOwner_CancelShutdown",
		"metrics stop raising", "0 | KL_Stop E<Terminal keystats stop failed: busy.> E<Terminal keystats stop retained persistence debt; exit will continue under the durable journal contract.> UIASW_Stop(canceled) MF_StopFocusRefresh SFD_Stop AltGrFamilyStopFollowing LayoutRegistryWatch_Stop KeyboardHookGuard_Stop ExitKeysLetThrough LLM_NavEventOwner_Stop(0,1)" . P.Watches . P.Handlers . " FieldRun_ShutdownCause(Exit) FieldRun_Stop(cause)" . P.Pages . " _GestureUnhook MenuDispatcher_Shutdown Gui_DestroyAll ExitKeysLetThrough _ConfigWriteTerminalRelease(lease)",
		"log flush settles", "1 | LoggerPrepareShutdown LoggerShutdownRefusalSettles({append_owners=2,flush_active=1,last_append_failure=none,phase=flush}) _Updater_ExitInvocationOwner TimerArmOneShotMs(fn,100) I<Shutdown deferred while the log flush it interrupted settles (phase=flush, flush_active=1, append_owners=2).>" . P.Deferred . " LoggerDeferStableFlush(0) ExitKeysServeAgain" . P.Answered . " _ConfigWriteTerminalRelease(lease) LLM_NavEventOwner_CancelShutdown",
		"log flush stays", "1 | LoggerPrepareShutdown LoggerShutdownRefusalSettles({append_owners=2,flush_active=1,last_append_failure=none,phase=flush}) E<Shutdown refused because diagnostic records are not durable yet (phase=flush, flush_active=1, append_owners=2, last_append_failure=none).>" . P.Deferred . " LoggerDeferStableFlush(0) ExitKeysServeAgain" . P.Answered . " _ConfigWriteTerminalRelease(lease) LLM_NavEventOwner_CancelShutdown",
		"log raising", "1 | LoggerPrepareShutdown E<Logger shutdown preflight failed: disk.> LoggerShutdownRefusalSettles(0) E<Shutdown refused because diagnostic records are not durable yet (phase=raised, flush_active=?, append_owners=?, last_append_failure=?).>" . P.Deferred . " LoggerDeferStableFlush(0) ExitKeysServeAgain" . P.Answered . " _ConfigWriteTerminalRelease(lease) LLM_NavEventOwner_CancelShutdown",
		"log flush of a reload settles", "1 | LoggerPrepareShutdown LoggerShutdownRefusalSettles({append_owners=2,flush_active=1,last_append_failure=none,phase=flush}) I<Reload deferred while the log flush it interrupted settles (phase=flush, flush_active=1, append_owners=2).>" . P.Deferred . " LoggerDeferStableFlush(0) ExitKeysServeAgain _ConfigWriteTerminalCancelShutdown(pending)! _ConfigWriteTerminalAuthorize(pending)! arm 20" . P.Answered . " LLM_NavEventOwner_CancelShutdown",
		"file read lasts", "1 | LoggerPrepareShutdown FileReadActivityBusy KL_CancelShutdown _Updater_ExitInvocationOwner TimerArmOneShotMs(fn,100) _Updater_DeferExitIntentRetry _Updater_DeferRecoveryHandoffRetry UninstallCancel LoggerDeferStableFlush(0) ExitKeysServeAgain" . P.Answered . " _ConfigWriteTerminalRelease(lease) LLM_NavEventOwner_CancelShutdown",
		"file read lasts at a reload", "1 | LoggerPrepareShutdown FileReadActivityBusy" . P.Deferred . " LoggerDeferStableFlush(0) ExitKeysServeAgain terminate arm 500" . P.Answered . " LLM_NavEventOwner_CancelShutdown",
		"refused five times", "111101 | UninstallCancel LoggerDeferStableFlush(0) ExitKeysServeAgain" . P.Answered . " UninstallCancel LoggerDeferStableFlush(0) ExitKeysServeAgain" . P.Answered . " UninstallCancel LoggerDeferStableFlush(0) ExitKeysServeAgain" . P.Answered . " UninstallCancel LoggerDeferStableFlush(0) ExitKeysServeAgain" . P.Answered . " UninstallCancel" . P.Mouse . " TapHoldReleaseSyntheticKeys E<Shutdown veto budget exhausted after 5 refusals (last gate: e); exiting anyway. Held input release was proven.> UninstallCancel KL_CancelShutdown LoggerDeferStableFlush(0) ExitKeysServeAgain" . P.Answered,
		"retried exit", " | I<The log flush settled; retrying the deferred exit.> ExitApp(3 by the retry of an exit deferred by the log flush because Menu) QuitRequest_ExitReturned(_LifecycleQuitRetryOwned,NotifyQuitRefused)",
		"abandoned exit", " | E<Deferred exit abandoned: the log flush did not settle within 10000 ms.> QuitRequest_RetryAbandoned(NotifyQuitRefused)"]
}

; The tray and its commands.
_LifecycleAlone_Tray() {
	return ["awake again, without its module", "10 |",
		"tray", "11 | BootProfile_StageBegin(tray menu) InitSubMenus initMenu(0) ready 0 TrayApplyStateIcon(0,on.ico) TrayPublishStateTip(0) MenuPopulation_Resume BootProfile_StageEnd(tray menu,published) MenuPopulation.Start timer(BuildLanguageMenuDeferred,-70) BootProfile_Mark(Configured tray menu published) _TrayRootBootIaPopulationNeeded _TrayRootScheduleBootProjectionIfDisabled(1,fn,SetTimer,200) D<Deferred root published; arming boot IA submenu build in 200 ms.> _TrayRootApiBootProjectionNeeded _TrayRootBootIaPopulationNeeded timer(fn,-200) BootProfile_TotalBootMs I<Complete configured menu usable at 900 ms since process start; input initialization pending=false.>",
		"tray shell", "11 | BootProfile_StageBegin(tray global commands) initMenu(0,1) ready 0 TrayApplyStateIcon(0,on.ico) TrayPublishStateTip(0) MenuPopulation_Resume BootProfile_StageEnd(tray global commands,published; feature submenus are pending) BootProfile_TotalBootMs I<Tray global commands usable at 900 ms since process start.>",
		"tray shell refused", "01 | BootProfile_StageBegin(tray global commands) initMenu(0,1) BootProfile_StageAbort(tray global commands,publication refused)",
		"tray later", "1 | _HS_PreScanExtensions _HS_PreScanPersonal RebuildTrayMenu(0,_TrayRootBuildBoot,0)",
		"icon", " | TrayApplyStateIcon(0,on.ico) TrayPublishStateTip(0) MenuPopulation_Resume",
		"icon of a pause", " | TrayApplyStateIcon(1,off.ico) TrayPublishStateTip(1) MenuPopulation_Resume"]
}

_LifecycleAlone_All() {
	Expected := _LifecycleAlone_Pause()
	Expected.Push(_LifecycleAlone_Small()*)
	Expected.Push(_LifecycleAlone_Reload()*)
	Expected.Push(_LifecycleAlone_Exits()*)
	Expected.Push(_LifecycleAlone_Stopped()*)
	Expected.Push(_LifecycleAlone_Tray()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\lifecycle\lifecycle_alone_body.ahk"))
}
Test("lifecycle: a driver without its optional neighbors pauses, reloads and quits (lifecycle-alone-steps)", _LifecycleAlone_All)
