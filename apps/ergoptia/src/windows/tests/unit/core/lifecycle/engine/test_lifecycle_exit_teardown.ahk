; tests/unit/core/lifecycle/engine/test_lifecycle_exit_teardown.ahk

; ==============================================================================
; MODULE: Lifecycle Exit Teardown Tests
; DESCRIPTION:
; An exit that nothing refuses: which owners stop, in which order, what a step that
; fails logs, and how an exit that belongs to a reload, or takes one over, ends.
; The child of tests/support/core/lifecycle_child/child.ahk runs the real lifecycle.ahk
; over recorders: no exit, reload or key is real.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../support/core/lifecycle_child/report.ahk





; ===================================
; ===================================
; ======= 1/ An Accepted Exit =======
; ===================================
; ===================================

; The owners an accepted exit stops once no gate can refuse, in no promised order.
_LCXT_Teardown(Captures, WithArguments) {
	return Captures . WithArguments . "HotstringPrefixWatcherStop | HotstringPrefixWatcherOnShutdown | ClipboardHistory_Stop | KL_Stop | MF_StopFocusRefresh | SFD_Stop | "
		. "AltGrFamilyStopFollowing | LayoutRegistryWatch_Stop | KeyboardHookGuard_Stop | TooltipReleaseRenderResources | MenuPopulation_Shutdown | "
		. "GestureSystemUnwatchMenu | TrayMenuFont_Uninstall | TrayMenuStyle_Shutdown | Updater_ShutdownTrayNotifyHandler | "
		. "UiStyle_StopWatchingSystemAccessibility | WebView_StopWatchingAppearance | UIASW_ShutdownHandlers | WPMWidget_ShutdownHandlers | "
		. "WidgetDesk_Shutdown | MenuStartupCommands_Shutdown | HookDispatcher.Stop | KLWV_CloseAll | DriverControl_Stop | HealthCheck_StopWindowControl | _HC_Close | "
		. "WebView_StopBrowserWarmup | OllamaWV_Close | WPMTrayReadout_Shutdown | RawTouchpadStop | _Updater_AbortStagingOnExit | _GestureUnhook"
}

; The gates come first, the keys are released before anything that takes time, and
; the hooks are removed again last.
_LCXT_AcceptedExit() {
	AssertLifecycleReport("AcceptedExit", [
		"0",
		"«ExitKeysLetThrough | LLM_Menu_ApiPrivateBeginShutdown | GestureReleaseLeftClick | GestureReleaseRightClick | "
			. "UserHotstringsInvalidate(*) | LLM_NavEventOwner_PrepareShutdown | ConfigWriteAcquireLifecycleBundle | TapHoldShutdownReleaseGate | "
			. "LayoutRegistry_PrepareShutdown | ProgramActions_Stop(0) | _ConfigFullSaveSettleTerminal | _Updater_RecoveryMayEnterTerminalShutdown | "
			. "KL_BeginShutdown | KL_FlushShutdownReady | KL_AppCat_PrepareShutdown | CB_PrepareShutdown | HotstringPrefixWatcherPrepareShutdown | "
			. "LLM_Menu_LocalServersPrepareShutdown | LLM_Deps_PrepareShutdown | CrashReportWorker_StopAll | KLPF_CancelAll | "
			. "_TooltipLogRenderAccounting(*) | LoggerPrepareShutdown | _Updater_SignalFinalExitForIntent | "
			. "_Updater_TransferExitIntentAfterShutdownGates | _Updater_CompleteRecoveryHandoffOnExit | GameKeys_ReleaseAll | ExitKeyRelease | "
			. "UninstallCommit(Exit) | " . _LCXT_Teardown("ScreenBrightnessCancel(shutdown) | GestureScreenshotCancelAll(shutdown) | ",
				"StopActivitySimulation(0) | UIASW_Stop(canceled) | LLM_NavEventOwner_Stop(0,1) | FieldRun_Stop(cause of Exit) | ")
			. " | ExitKeysLetThrough | CrashReportWorker_StopAll | MenuDispatcher_Shutdown | Gui_DestroyAll | ExitKeysLetThrough | "
			. "_ConfigWriteTerminalRelease»",
		"I *Exit*3* | I *Exit*3*"
	])
	; What the exit asks must be settled before the lease of the statistics, and that
	; lease before what drains into it. Nothing is final before the last gate.
	AssertLifecycleOrder("AcceptedExit", 2, "GestureReleaseLeftClick", "ConfigWriteAcquireLifecycleBundle", "TapHoldShutdownReleaseGate",
		"_ConfigFullSaveSettleTerminal", "KL_BeginShutdown", "KL_FlushShutdownReady", "HotstringPrefixWatcherPrepareShutdown",
		"LoggerPrepareShutdown", "_Updater_SignalFinalExitForIntent", "_Updater_TransferExitIntentAfterShutdownGates",
		"_Updater_CompleteRecoveryHandoffOnExit", "GameKeys_ReleaseAll", "ExitKeyRelease", "UninstallCommit")
	for Name in StrSplit(_LCXT_Teardown("ScreenBrightnessCancel | GestureScreenshotCancelAll | ",
			"StopActivitySimulation | UIASW_Stop | LLM_NavEventOwner_Stop | FieldRun_Stop | "), " | ")
		AssertLifecycleOrder("AcceptedExit", 2, "ExitKeyRelease", Name)
	AssertLifecycleOrder("AcceptedExit", 2, "StopActivitySimulation", "KL_Stop")
	AssertLifecycleOrder("AcceptedExit", 2, "KeyboardHookGuard_Stop", "LLM_NavEventOwner_Stop")
	AssertLifecycleOrder("AcceptedExit", 2, "MenuPopulation_Shutdown", "MenuStartupCommands_Shutdown", "MenuDispatcher_Shutdown", "Gui_DestroyAll")
	Calls := LifecycleReport("AcceptedExit")[2]
	AssertEqual(1, InStr(Calls, "«ExitKeysLetThrough | "), "no hook takes a key once the exit has begun")
	Assert(InStr(Calls, "KeyboardHookGuard_Stop | ExitKeysLetThrough | LLM_NavEventOwner_Stop", true),
		"the hooks go again before the hook's thread is joined")
	Assert(InStr(Calls, "ExitKeysLetThrough", true, -1) > InStr(Calls, "Gui_DestroyAll", true), "the hooks installed again go last")
}
Test("exit: an accepted exit stops every owner, the keys first (lifecycle-exit-teardown)",
	_LCXT_AcceptedExit)

; For each owner: OnExit's answer when it answers 0, then when it throws, and what the
; log says. A third column of 1 marks the owners whose 0 is a failure to report. The
; last ones are stopped as best the driver can: only that the exit goes on is promised.
; A word that may open a sentence is written without its first letter.
_LCXT_FailedTeardown() {
	Expected := []
	for Row in [["GameKeys_ReleaseAll", "game", 0],
			["ExitKeyRelease", "keys", 0],
			["UninstallCommit", "emoval", 0],
			["StopActivitySimulation", "eep-awake", 0],
			["ClipboardHistory_Stop", "lipboard history", 0],
			["KL_Stop", "eystats", 1],
			["MF_StopFocusRefresh", "etrics focus", 1],
			["SFD_Stop", "ecure-field", 1],
			["AltGrFamilyStopFollowing", "AltGr", 1],
			["LayoutRegistryWatch_Stop", "layout registry", 1],
			["KeyboardHookGuard_Stop", "hook guard", 1],
			["MenuPopulation_Shutdown", "menu", 0],
			["GestureSystemUnwatchMenu", "estures menu", 0],
			["TrayMenuFont_Uninstall", "menu font", 0],
			["TrayMenuStyle_Shutdown", "menu style", 1],
			["Updater_ShutdownTrayNotifyHandler", "pdater", 0],
			["UiStyle_StopWatchingSystemAccessibility", "ystem style", 0],
			["WebView_StopWatchingAppearance", "ppearance", 0],
			["UIASW_ShutdownHandlers", "UIA", 0],
			["WPMWidget_ShutdownHandlers", "WPM widget", 0],
			["WidgetDesk_Shutdown", "esktop widgets", 0],
			["MenuStartupCommands_Shutdown", "tartup menu", 0],
			["DriverControl_Stop", "reload control", 0],
			["FieldRun_Stop", "field run", 0],
			["HealthCheck_StopWindowControl", "iagnostics", 0],
			["WebView_StopBrowserWarmup", "warmup", 0],
			["WPMTrayReadout_Shutdown", "readout", 1],
			["RawTouchpadStop", "touchpad", 1],
			["MenuDispatcher_Shutdown", "egistered menu", 0],
			["Gui_DestroyAll", "windows", 0],
			["KL_BeginShutdown", "eystats", 0],
			["ExitKeysLetThrough", "hook", 1]]
		Expected.Push(Row[1] . ": 0" . (Row[3] ? " <*" . Row[2] . "*>" : "*") . " then 0 <*" . Row[2] . "*broken*>")
	for Name in ["ScreenBrightnessCancel", "GestureScreenshotCancelAll", "HotstringPrefixWatcherStop", "HotstringPrefixWatcherOnShutdown", "UIASW_Stop",
			"LLM_NavEventOwner_Stop", "TooltipReleaseRenderResources", "KLWV_CloseAll", "_HC_Close",
			"OllamaWV_Close", "_Updater_AbortStagingOnExit", "_GestureUnhook", "_TooltipLogRenderAccounting"]
		Expected.Push(Name . ": 0* then 0*")
	AssertLifecycleReport("FailedTeardown", Expected)
}
Test("exit: a teardown step that fails is logged and keeps nobody (lifecycle-exit-teardown)",
	_LCXT_FailedTeardown)

_LCXT_SettlingExits() {
	AssertLifecycleReport("SettlingExits", [
		"quit: 0 armed=0 layout=1",
		"flush: 1 armed=1 layout=0 <I *keystats*busy*>",
		"log: 1 armed=1 layout=0 <I *log flush*>",
		"sink: 1 armed=0 layout=0 <E *diagnostic records*>",
		"read: 1 armed=1 layout=0*"
	])
}
Test("exit: a flush, a log or a read it interrupted retries the exit by itself (lifecycle-exit-teardown)",
	_LCXT_SettlingExits)





; =======================================
; =======================================
; ======= 2/ An Exit And A Reload =======
; =======================================
; =======================================

_LCXT_ReloadExits() {
	AssertLifecycleReport("ReloadExits", [
		"accepted: 0 finished told=commit success armed=0 replay=1 lease=0/0 unhook=1",
		"key: 1 pending told= armed=0 replay=0 lease=0/0 unhook=0 <I *key*>",
		"key raise: 0 finished told=commit success armed=0 replay=1 lease=0/0 unhook=1 <E *keys*broken*>",
		"flush: 1 pending told= armed=0 replay=0 lease=0/0 unhook=0 <I *keystats*busy*>",
		"log: 1 pending told= armed=0 replay=0 lease=0/0 unhook=0 <I *log flush*>",
		"read: 1 stopping told=commit terminate armed=0 replay=0 lease=0/0 unhook=0*",
		"commit: 1 stopping told=commit terminate armed=0 replay=0 lease=0/0 unhook=0*",
		"late: 1 stopping told=commit terminate armed=0 replay=0 lease=0/0 unhook=0 <E *FinalExit*>"
	])
}
Test("exit: a reload's exit commits, waits or hands the reload back (lifecycle-exit-teardown)",
	_LCXT_ReloadExits)

; The next driver may lose its first keys or the held menu commands; it never waits
; for a driver that would not end.
_LCXT_HandoverFaults() {
	AssertLifecycleReport("HandoverFaults", [
		"keys: 0 finished ended=1 <E *keys*prepared driver*broken*>",
		"menu: 0 finished ended=1 <E *enu commands*reload successor*broken*>",
		"request: 0 finished ended=1 <E *exit request*logged*>"
	])
}
Test("exit: a reload that cannot hand its keys or commands over still ends (lifecycle-exit-teardown)",
	_LCXT_HandoverFaults)

_LCXT_EarlyRequests() {
	AssertLifecycleReport("EarlyRequests", [
		"1 pending told= lease=0 unhook=0 exits=0",
		"exits=1",
		"0 told=commit success"
	])
}
Test("exit: a successor that asks before its launch returned is served after it (reload-asked-while-launching)",
	_LCXT_EarlyRequests)

_LCXT_SupersedingExits() {
	AssertLifecycleReport("SupersedingExits", [
		"1 stopping told=terminate released=0 serve=1 cancel=1",
		"abandon_ready «ExitApp(6)» requester=*reload*",
		"0 abandoned told=terminate close lease=0",
		"resumes=0 Logoff",
		"0 lease=0/0"
	])
}
Test("exit: an ordinary exit over a reload stops its successor first (lifecycle-exit-teardown)",
	_LCXT_SupersedingExits)
