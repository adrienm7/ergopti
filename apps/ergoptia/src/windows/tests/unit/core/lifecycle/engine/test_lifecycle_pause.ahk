; tests/unit/core/lifecycle/engine/test_lifecycle_pause.ahk

; ==============================================================================
; MODULE: Lifecycle Pause And Resume Tests
; DESCRIPTION:
; What a pause stops and a resume starts, how an owner that fails is named, the
; keys a pause waits for and for how long, and how a pause survives a reload.
; The child of tests/support/core/lifecycle_child/child.ahk runs the real lifecycle.ahk
; over recorders: no exit, reload or key is real.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../support/core/lifecycle_child/report.ahk





; ============================
; ============================
; ======= 1/ The Pause =======
; ============================
; ============================

_LCXP_SuspendEntered() {
	AssertLifecycleReport("SuspendEntered", [
		"1 awake=1 shift=0",
		"«GameKeys_ReleaseAll | TakeNoteRevokePending | GameChatMode_OnPause(1) | ScriptShortcutPausedChordsOnSuspend(1) | _MI_LayoutRearmForPause | "
			. "TapCopyCheckStop | LLM_NavEventOwner_QuiesceForLifecycle(1) | ProgramActions_Stop(1) | WorkflowsAbortAll | "
			. "UserHotstringsInvalidate(suspend) | LLM_AuxInvalidate(suspend) | LLM_Menu_LocalServersOnSuspend | KL_Watchers_OnSuspend | "
			. "TapHoldReleaseSyntheticKeys | _TrayRootOnSuspendEnter | ScreenBrightnessCancel(suspended) | GestureScreenshotCancelAll(suspended) | "
			. "HotstringPrefixWatcherOnSuspend | GetSelectionCancel | InputHook.Stop | SIHO_StopAll | KeylayoutEmulation_ResetDeadKey | "
			. "_MagicKeyEditorStopOwned | TooltipHide(Suspend,1) | LLM_Tooltip_Hide(1) | WPMTrayReadout_HideForPause | RawTouchpadOnPause | "
			. "LLM_Engine_LiveStop(*) | LLM_Engine_CancelTimer | LLM_Engine_StopGeneration | LLM_Agent_OnSuspend | "
			. "LLM_OllamaCancelWarmupRetry | _LLM_PointerWatch_Stop | MF_StopFocusRefresh | _Updater_CancelAsyncChecks(suspend) | "
			. "_Updater_QuiesceSelfUpdateForSuspend | KLPF_CancelBuild(typing) | KLPF_CancelBuild(apps) | KLPF_CancelBuild(range:typing) | "
			. "UIASW_Stop(canceled) | KL_Mig_OnSuspend | StopActivitySimulation | GestureReleaseLeftClick | GestureReleaseRightClick | DisableCapsWord | "
			. "HSE_HardReset | PauseLayoutSwitch_Apply(pause) | NotifyPauseState(1)»",
		"S * | K *"
	])
	; Nothing is stopped before the native hook accepts, and the user is told last.
	AssertLifecycleOrder("SuspendEntered", 2, "LLM_NavEventOwner_QuiesceForLifecycle", "ProgramActions_Stop", "NotifyPauseState")
	AssertLifecycleOrder("SuspendEntered", 2, "PauseLayoutSwitch_Apply", "NotifyPauseState")
}
Test("pause: it stops every owner the native suspension leaves running (lifecycle-pause)",
	_LCXP_SuspendEntered)

; For each owner: the pause's answer and whether the user was told, when the owner
; answers 0, then when it throws. An owner whose contract acknowledges must answer 1.
_LCXP_Debts(Rows) {
	Expected := []
	for Row in Rows {
		Refused := "", Raised := ""
		for Owner in StrSplit(Row[2], " ")
			Refused .= " <*'" . Owner . "'*>", Raised .= " <*'" . Owner . "'*broken*>"
		Expected.Push(Row[1] . ":" . (Row[3] ? " 00" . Refused : " 11*") . " then 00" . Raised)
	}
	return Expected
}

_LCXP_SuspendDebts() {
	Expected := _LCXP_Debts([
			["LLM_NavEventOwner_QuiesceForLifecycle", "navigation-event", 1],
			["ProgramActions_Stop", "user-programs", 1],
			["WorkflowsAbortAll", "user-workflows", 0],
			["UserHotstringsInvalidate", "user-hotstrings", 1],
			["LLM_AuxInvalidate", "llm-aux-context", 0],
			["LLM_Menu_LocalServersOnSuspend", "llm-local-servers", 1],
			["KL_Watchers_OnSuspend", "keystats-system-intervals", 0],
			["TapHoldReleaseSyntheticKeys", "tap-hold-synthetic-keys", 1],
			["_TrayRootOnSuspendEnter", "tray-root", 0],
			["ScreenBrightnessCancel", "screen-brightness", 1],
			["GestureScreenshotCancelAll", "gesture-screenshot", 0],
			["HotstringPrefixWatcherOnSuspend", "hotstring-prefix-watcher", 0],
			["GetSelectionCancel", "selection-capture", 0],
			["InputHook.Stop", "space-hold-input-hook", 0],
			["SIHO_StopAll", "suppressive-input-hooks", 0],
			["KeylayoutEmulation_ResetDeadKey", "keylayout-dead-key", 0],
			["_MagicKeyEditorStopOwned", "magic-key-editor-input-hook", 1],
			["TooltipHide", "suspend-tooltip", 0],
			["LLM_Tooltip_Hide", "llm-tooltip", 0],
			["WPMTrayReadout_HideForPause", "wpm-tray-readout", 1],
			["RawTouchpadOnPause", "raw-touchpad", 1],
			["LLM_Engine_LiveStop", "llm-live-mode", 0],
			["LLM_Engine_CancelTimer", "llm-generation-timer", 0],
			["LLM_Engine_StopGeneration", "llm-generation", 0],
			["LLM_Agent_OnSuspend", "llm-agent-typing", 0],
			["LLM_OllamaCancelWarmupRetry", "ollama-warmup", 1],
			["_LLM_PointerWatch_Stop", "llm-pointer-watch", 0],
			["MF_StopFocusRefresh", "metrics-focus-refresh", 1],
			["_Updater_CancelAsyncChecks", "updater-checks", 1],
			["_Updater_QuiesceSelfUpdateForSuspend", "updater-self-update", 1],
			["KLPF_CancelBuild", "keystats-prefetch-typing keystats-prefetch-apps keystats-prefetch-range", 1],
			["UIASW_Stop", "uia-selection-worker", 1],
			["KL_Mig_OnSuspend", "keystats-text-migration", 0],
			["StopActivitySimulation", "keep-awake", 1],
			["GestureReleaseLeftClick", "gesture-left-hold", 1],
			["GestureReleaseRightClick", "gesture-right-hold", 1],
			["DisableCapsWord", "caps-word", 0],
			["HSE_HardReset", "hotstring-engine", 0],
			["PauseLayoutSwitch_Apply", "keyboard-layout", 1]])
	; The Layout menu shows the pause: it cannot refuse one.
	Expected.Push("_MI_LayoutRearmForPause: 11* then 11 <*Layout*broken*>")
	AssertLifecycleReport("SuspendDebts", Expected)
}
Test("pause: an owner that fails is named and the pause is not announced (lifecycle-pause)",
	_LCXP_SuspendDebts)

_LCXP_UiaWorker() {
	AssertLifecycleReport("UiaWorker", [
		"1 «UIASW_Stop(canceled)» 1 handle=0 worker_hwnd=0 worker_process_handle=0 pending=0 start_deadline_fn=0 start_failure_tick=0 cleanup_debt=0 process_cleanup_debt=0 cleanup_draining=0 process_cleanup_draining=0 text=0"
	])
}
Test("pause: the selection worker is stopped only when nothing of it is left (lifecycle-pause)",
	_LCXP_UiaWorker)





; =============================
; =============================
; ======= 2/ The Resume =======
; =============================
; =============================

; The second run has something to give back in every optional owner.
_LCXP_Resumed() {
	AssertLifecycleReport("Resumed", [
		"1",
		"«GameChatMode_OnPause(0) | ScriptShortcutPausedChordsOnSuspend(0) | _MI_LayoutRearmForPause | ProgramActions_Stop(0) | "
			. "LLM_NavEventOwner_QuiesceForLifecycle(0) | KeyboardArbiterEnsureForLedger | HotstringPrefixWatcherOnResume | _ResetPrefixBuffer | "
			. "KLWV_OnSuspendResume | WebViewHost_OnSuspendResume | KL_Mig_OnResume | LLM_Menu_OnResume | Updater_OnSuspendResume | "
			. "PauseLayoutSwitch_Apply(resume) | LLM_Menu_LocalServersResumeFinished | NotifyPauseState(0)»",
		"S * | K *",
		"1 pending=0",
		"«GameChatMode_OnPause(0) | ScriptShortcutPausedChordsOnSuspend(0) | _MI_LayoutRearmForPause | _MagicKeyEditorStopOwned | "
			. "ProgramActions_Stop(0) | LLM_NavEventOwner_QuiesceForLifecycle(0) | KeyboardArbiterEnsureForLedger | HotstringPrefixWatcherOnResume | "
			. "_ResetPrefixBuffer | HotstringPrefixWatcherRebuildIndex | _LLM_PointerWatch_Start | MF_StartFocusRefresh | KLWV_OnSuspendResume | "
			. "WebViewHost_OnSuspendResume | KL_Mig_OnResume | LLM_Menu_OnResume | Updater_OnSuspendResume | SetTimer(UIASW_WarmStart,-1) | "
			. "PauseLayoutSwitch_Apply(resume) | LLM_Menu_LocalServersResumeFinished | StartActivitySimulation | NotifyPauseState(0)»"
	])
	for Line in [2, 5]
		AssertLifecycleOrder("Resumed", Line, "PauseLayoutSwitch_Apply", "LLM_Menu_LocalServersResumeFinished", "NotifyPauseState")
}
Test("resume: it starts what the pause stopped, and only that (lifecycle-pause)",
	_LCXP_Resumed)

; The pause always stops keep-awake: only the user who had it on finds it on again.
_LCXP_KeepAwake() {
	AssertLifecycleReport("KeepAwake", ["running: started 0 then 1", "off: started 0 then 0"])
}
Test("resume: keep-awake starts again only when it ran at the pause (lifecycle-pause)",
	_LCXP_KeepAwake)

_LCXP_ResumeDebts() {
	Expected := _LCXP_Debts([
			["_MagicKeyEditorStopOwned", "magic-key-editor-input-hook", 1],
			["ProgramActions_Stop", "user-programs", 1],
			["LLM_NavEventOwner_QuiesceForLifecycle", "navigation-event", 1],
			["HotstringPrefixWatcherOnResume", "hotstring-prefix-watcher", 0],
			["_ResetPrefixBuffer", "prefix-buffer", 0],
			["HotstringPrefixWatcherRebuildIndex", "prefix-index", 0],
			["_LLM_PointerWatch_Start", "llm-pointer-watch", 0],
			["MF_StartFocusRefresh", "metrics-focus-refresh", 1],
			["KLWV_OnSuspendResume", "keystats-webview", 0],
			["WebViewHost_OnSuspendResume", "webview-readiness", 0],
			["KL_Mig_OnResume", "keystats-text-migration", 0],
			["LLM_Menu_OnResume", "llm-menu", 0],
			["Updater_OnSuspendResume", "updater", 0],
			["SetTimer", "uia-selection-worker", 0],
			["PauseLayoutSwitch_Apply", "keyboard-layout", 1]])
	; A press ledger that cannot start costs the order of the first keys, never the resume.
	Expected.InsertAt(4, "KeyboardArbiterEnsureForLedger: 11* then *")
	Expected.Push("LLM_Menu_LocalServersResumeFinished: 11* then 11 <*AI server*>",
		"_MI_LayoutRearmForPause: 11* then 11 <*Layout*broken*>")
	AssertLifecycleReport("ResumeDebts", Expected)
}
Test("resume: an owner that fails is named and the resume is not announced (lifecycle-pause)",
	_LCXP_ResumeDebts)





; =============================
; =============================
; ======= 3/ The Toggle =======
; =============================
; =============================

_LCXP_Prefixes() {
	AssertLifecycleReport("Prefixes", [
		"1(none) 0SC138 0SC01D 0SC02A 0SC11D 1(none) SC138, SC02A",
		"«Send(Blind,LAlt up,LCtrl up,LShift up,LWin up,RAlt up,RCtrl up,RShift up,RWin up,SC138 up)»"
	])
}
Test("pause: it waits for the four keys AutoHotkey combines (lifecycle-pause)",
	_LCXP_Prefixes)

_LCXP_Toggles() {
	Transition := "_LLM_NavEventOwnerApplyExternalSuspendTransition(1) | TrayMenu_RebuildForPauseState | LLM_Menu_ServiceBuilds"
	Release := "Send(Blind,LAlt up,LCtrl up,LShift up,LWin up,RAlt up,RCtrl up,RShift up,RWin up,SC138 up)"
	AssertLifecycleReport("Toggles", [
		"pause: suspended=1 pending=0 since=0 «LLM_NavEventOwner_QuiesceForLifecycle(1) | " . Transition . "» <I *Caller*>",
		"resume: suspended=0 pending=0 since=0 «SetTimer(_SuspendPendingPoll,0) | " . StrReplace(Transition, "(1)", "(0)") . "» <I *Caller*>",
		"cancel: suspended=0 pending=0 since=0 «SetTimer(_SuspendPendingPoll,0)» <I *Caller* | I *cancel*>",
		"held: suspended=0 pending=1 since=1 «SetTimer(_SuspendPendingPoll,25)» <I *Caller* | W *SC138*>",
		; A refused poller leaves no pending pause: the next press pauses instead of canceling.
		"timer refused raises: suspended=0 pending=0 since=0 «SetTimer(_SuspendPendingPoll,25)» <I *Caller*>",
		"refused: suspended=0 pending=0 since=0 «LLM_NavEventOwner_QuiesceForLifecycle(1)» <I *Caller*>",
		"quarantined: suspended=0 pending=0 since=0 «» <I *quarantined*>",
		"poll clear: suspended=1 pending=0 «SetTimer(_SuspendPendingPoll,0) | LLM_NavEventOwner_QuiesceForLifecycle(1) | " . Transition . "» <>",
		"poll held: suspended=0 pending=1 «» <>",
		"poll stuck: suspended=1 pending=0 «" . Release . " | SetTimer(_SuspendPendingPoll,0) | LLM_NavEventOwner_QuiesceForLifecycle(1) | "
			. Transition . "» <E *2000 ms*SC01D*>",
		"poll phantom: suspended=1 pending=0 «" . Release . " | SetTimer(_SuspendPendingPoll,0) | LLM_NavEventOwner_QuiesceForLifecycle(1) | "
			. Transition . "» <W *SC01D*>",
		"poll none: suspended=0 pending=0 «SetTimer(_SuspendPendingPoll,0)» <>",
		"poll refused: suspended=0 pending=0 «SetTimer(_SuspendPendingPoll,0) | LLM_NavEventOwner_QuiesceForLifecycle(1)» <>"
	])
}
Test("pause: a held key defers it two seconds, a second toggle cancels it (lifecycle-pause)",
	_LCXP_Toggles)

_LCXP_Watchdog() {
	Transition := "_LLM_NavEventOwnerApplyExternalSuspendTransition(0) | TrayMenu_RebuildForPauseState | LLM_Menu_ServiceBuilds"
	AssertLifecycleReport("Watchdog", [
		"exiting: looked=0 «»",
		"first: looked=1 «_TrayRootServiceRetainedWork»",
		"quiet: looked=0 «_TrayRootServiceRetainedWork»",
		"changed: 1 «" . StrReplace(Transition, "(0)", "(1)") . "» 1 Ergopti_OnSuspendEnter Ergopti_OnSuspendResume Suspend UpdateTrayIcon",
		"next tick: «" . Transition . "»",
		"after a failure: «" . Transition . "»",
		"start: 10 «SetTimer(_SuspendStateWatchdog,500)» *already started*"
	])
}
Test("pause: one transition runs at a time, and none while the driver ends (lifecycle-pause)",
	_LCXP_Watchdog)

_LCXP_Marker() {
	AssertLifecycleReport("Marker", [
		"C:\cfg\suspend_restore.marker <> 0«»",
		"suspended=1 chords=1 moved=1 deleted=1 <*>",
		"suspended=1 chords=1 moved=0 deleted=1 <*>",
		"suspended=0 chords=0 moved=0 deleted=0 <>",
		"suspended=0 chords=0 moved=0 deleted=0 <E *suspend_restore.marker* | E *chords*broken* | E *suspend_restore.marker*>",
		"«NotifierSend(onboarding.error.write_failed)»",
		"I * | E *claim*C:\m* | I *C:\m*",
		"10"
	])
}
Test("pause: a reload's marker restores it with its chords (lifecycle-pause)",
	_LCXP_Marker)
