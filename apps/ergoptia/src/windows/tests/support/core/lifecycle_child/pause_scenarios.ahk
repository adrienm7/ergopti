; tests/support/core/lifecycle_child/pause_scenarios.ahk

; ==============================================================================
; MODULE: Lifecycle Pause Scenarios
; DESCRIPTION:
; The pauses and resumes the child plays, the toggle, its watchdog and its marker.
; ==============================================================================

#Requires AutoHotkey v2.0

LCW_SuspendEntered() {
	global _SpaceHoldInputHook, _MagicKeyEditorInputHook, ActivitySimulation, OneShotShiftEnabled
	LCW_Reset()
	_SpaceHoldInputHook := LCW_Hook, _MagicKeyEditorInputHook := LCW_Hook, ActivitySimulation := true, OneShotShiftEnabled := true
	Result := Ergopti_OnSuspendEnter()
	return Result . " awake=" . _LifecycleKeepAwakeAtPause . " shift=" . OneShotShiftEnabled . "`n" . LCW_Trace() . "`n" . LCW_Lines()
}

; Each owner's failure is named; the ones that acknowledge must answer 1.
LCW_SuspendDebts() {
	global _SpaceHoldInputHook, _MagicKeyEditorInputHook
	Out := ""
	for Name in ["LLM_NavEventOwner_QuiesceForLifecycle", "ProgramActions_Stop", "WorkflowsAbortAll", "UserHotstringsInvalidate", "LLM_AuxInvalidate",
			"LLM_Menu_LocalServersOnSuspend", "KL_Watchers_OnSuspend", "TapHoldReleaseSyntheticKeys", "_TrayRootOnSuspendEnter", "ScreenBrightnessCancel",
			"GestureScreenshotCancelAll", "HotstringPrefixWatcherOnSuspend", "GetSelectionCancel", "InputHook.Stop", "SIHO_StopAll", "KeylayoutEmulation_ResetDeadKey",
			"_MagicKeyEditorStopOwned", "TooltipHide", "LLM_Tooltip_Hide", "WPMTrayReadout_HideForPause", "RawTouchpadOnPause", "LLM_Engine_LiveStop",
			"LLM_Engine_CancelTimer", "LLM_Engine_StopGeneration", "LLM_Agent_OnSuspend", "LLM_OllamaCancelWarmupRetry", "_LLM_PointerWatch_Stop",
			"MF_StopFocusRefresh", "_Updater_CancelAsyncChecks", "_Updater_QuiesceSelfUpdateForSuspend", "KLPF_CancelBuild", "UIASW_Stop", "KL_Mig_OnSuspend",
			"StopActivitySimulation", "GestureReleaseLeftClick", "GestureReleaseRightClick", "DisableCapsWord", "HSE_HardReset", "PauseLayoutSwitch_Apply",
			"_MI_LayoutRearmForPause"] {
		Out .= (Out == "" ? "" : "`n") . Name . ":"
		for Answer in [0, "raise"] {
			LCW_Reset()
			_SpaceHoldInputHook := LCW_Hook, _MagicKeyEditorInputHook := LCW_Hook
			LCW_Set(Name, Answer)
			UIASWState.handle := Name == "UIASW_Stop" ? {} : 0
			try Result := Ergopti_OnSuspendEnter()
			catch as Err
				Result := "raised " . Err.Message
			UIASWState.handle := 0
			Out .= (A_Index == 1 ? " " : " then ") . Result . LCW_Times("NotifyPauseState")
			for Line in LCW.Lines
				if SubStr(Line, 1, 1) == "E"
					Out .= " <" . SubStr(Line, 3) . ">"
		}
	}
	return Out
}

LCW_Resumed() {
	global _PrefixIndexRebuildPending, _LLM_Bridge_Active, _MagicKeyEditorInputHook, _LifecycleKeepAwakeAtPause
	LCW_Reset()
	Result := Ergopti_OnSuspendResume()
	Out := Result . "`n" . LCW_Trace() . "`n" . LCW_Lines()
	LCW_Reset()
	_PrefixIndexRebuildPending := true, _LLM_Bridge_Active := true, MetricsShortcuts.enabled := true, _LifecycleKeepAwakeAtPause := true
	_MagicKeyEditorInputHook := LCW_Hook, Features["shortcuts"]["wrap_text_if_selected"] := true
	Result := Ergopti_OnSuspendResume()
	return Out . "`n" . Result . " pending=" . _PrefixIndexRebuildPending . "`n" . LCW_Trace()
}

; A whole pause and its resume, with keep-awake running or not when the pause comes.
LCW_KeepAwake() {
	global ActivitySimulation
	Out := ""
	for Running in [true, false] {
		LCW_Reset()
		ActivitySimulation := Running
		Ergopti_OnSuspendEnter()
		ActivitySimulation := false, Paused := LCW_Times("StartActivitySimulation")
		Ergopti_OnSuspendResume()
		Out .= (A_Index == 1 ? "" : "`n") . (Running ? "running" : "off") . ": started " . Paused . " then " . LCW_Times("StartActivitySimulation")
	}
	return Out
}

LCW_ResumeDebts() {
	global _PrefixIndexRebuildPending, _LLM_Bridge_Active, _MagicKeyEditorInputHook
	Out := ""
	for Name in ["_MagicKeyEditorStopOwned", "ProgramActions_Stop", "LLM_NavEventOwner_QuiesceForLifecycle", "KeyboardArbiterEnsureForLedger", "HotstringPrefixWatcherOnResume",
			"_ResetPrefixBuffer", "HotstringPrefixWatcherRebuildIndex", "_LLM_PointerWatch_Start", "MF_StartFocusRefresh", "KLWV_OnSuspendResume",
			"WebViewHost_OnSuspendResume", "KL_Mig_OnResume", "LLM_Menu_OnResume", "Updater_OnSuspendResume", "SetTimer", "PauseLayoutSwitch_Apply",
			"LLM_Menu_LocalServersResumeFinished", "_MI_LayoutRearmForPause"] {
		Out .= (Out == "" ? "" : "`n") . Name . ":"
		for Answer in [0, "raise"] {
			LCW_Reset()
			_PrefixIndexRebuildPending := true, _LLM_Bridge_Active := true, MetricsShortcuts.enabled := true
			_MagicKeyEditorInputHook := LCW_Hook, Features["shortcuts"]["wrap_text_if_selected"] := true
			LCW_Set(Name, Answer)
			Result := Ergopti_OnSuspendResume()
			Out .= (A_Index == 1 ? " " : " then ") . Result . LCW_Times("NotifyPauseState")
			for Line in LCW.Lines
				if SubStr(Line, 1, 1) == "E"
					Out .= " <" . SubStr(Line, 3) . ">"
		}
	}
	return Out
}

; The keys a pause waits for, and the toggle's answers.
LCW_Prefixes() {
	LCW_Reset()
	Out := _SuspendPrefixesAreClear() . _SuspendHeldPrefixKeys()
	for Key in ["SC138", "SC01D", "SC02A", "SC11D", "SC038"] {
		LCW_Reset()
		LCW_Set("key " . Key . " P", 1)
		Out .= " " . _SuspendPrefixesAreClear() . _SuspendHeldPrefixKeys()
	}
	LCW_Set("key SC138 P", 1, "key SC02A P", 1)
	Out .= " " . _SuspendHeldPrefixKeys()
	_ReleasePhantomModifiers()
	return Out . "`n" . LCW_Trace()
}

LCW_Toggles() {
	global _SuspendPending, _SuspendPendingSince, _DriverSmokeInputQuarantined, _LastSuspendState
	Out := ""
	for Row in [["pause"], ["resume"], ["cancel"], ["held", "key SC138 P", 1],
			["timer refused", "key SC138 P", 1, "SetTimer", "raise"], ["refused", "LLM_NavEventOwner_QuiesceForLifecycle", 0], ["quarantined"]] {
		LCW_Reset()
		LCW.Muted := Map("_TrayRootServiceRetainedWork", 1)
		Label := Row.RemoveAt(1)
		LCW_Set(Row*)
		if Label == "resume"
			Suspend(1), _LastSuspendState := true, _SuspendPending := true
		if Label == "cancel"
			_SuspendPending := true
		_DriverSmokeInputQuarantined := Label == "quarantined"
		try ToggleSuspend()
		catch as Err
			Label .= " raises"
		Out .= (Out == "" ? "" : "`n") . Label . ": suspended=" . A_IsSuspended . " pending=" . _SuspendPending . " since=" . (_SuspendPendingSince > 0) . " " . LCW_Trace()
			. " <" . LCW_Lines() . ">"
	}
	; The deferred pause: released, still held, stuck, or a phantom.
	for Row in [["clear", 0, 0, 0], ["held", 1, 1000, 0], ["stuck", 1, 2000, 0], ["phantom", 1, 2000, 1], ["none", 0, 0, 0], ["refused", 0, 0, 0]] {
		LCW_Reset()
		LCW.Muted := Map("_TrayRootServiceRetainedWork", 1)
		LCW_Set("key SC01D P", Row[2], "Send", Row[4] ? (*) => LCW_Set("key SC01D P", 0) : 1)
		if Row[1] == "refused"
			LCW_Set("LLM_NavEventOwner_QuiesceForLifecycle", 0)
		_SuspendPending := Row[1] != "none", _SuspendPendingSince := A_TickCount - Row[3]
		_SuspendPendingPoll()
		Out .= "`npoll " . Row[1] . ": suspended=" . A_IsSuspended . " pending=" . _SuspendPending . " " . LCW_Trace() . " <" . LCW_Lines() . ">"
	}
	LCW_Reset()
	return Out
}

; A stopped UIA worker is one that left nothing behind.
LCW_UiaWorker() {
	LCW_Reset()
	Out := _LifecycleStopUIAWorkerForSuspend() . " " . LCW_Trace()
	LCW_Set("UIASW_Stop", 0)
	Out .= " " . _LifecycleStopUIAWorkerForSuspend()
	for Row in [["handle", {}], ["worker_hwnd", 5], ["worker_process_handle", 5], ["pending", {}], ["start_deadline_fn", {}], ["start_failure_tick", 5],
			["cleanup_debt", [1]], ["process_cleanup_debt", [1]], ["cleanup_draining", true], ["process_cleanup_draining", true]] {
		Name := Row[1], Saved := UIASWState.%Name%
		UIASWState.%Name% := Row[2]
		Out .= " " . Name . "=" . _LifecycleStopUIAWorkerForSuspend()
		UIASWState.%Name% := Saved
	}
	LCW_Set("UIASW_Stop", "1")
	UIASWState.handle := {}
	Out .= " text=" . _LifecycleStopUIAWorkerForSuspend()
	UIASWState.handle := 0
	return Out
}

; The watchdog's first look restores a pause, its next ones follow the state.
LCW_Watchdog() {
	global _LastSuspendState, _SuspendWatchdogStarted
	LCW_Reset()
	Looked := 0
	LCW_Set("ExitKeyReleaseHoldsSuspend", 1, "FSStrictExists", (Path) => (Looked := Looked || Path == _SuspendMarkerPath(), 0))
	_SuspendStateWatchdog()
	Out := "exiting: looked=" . Looked . " " . LCW_Trace()
	LCW_Set("ExitKeyReleaseHoldsSuspend", 0)
	_SuspendStateWatchdog()
	Out .= "`nfirst: looked=" . Looked . " " . LCW_Trace()
	Looked := 0
	_SuspendStateWatchdog()
	Out .= "`nquiet: looked=" . Looked . " " . LCW_Trace()
	; The pause is lifted, and the timer ticks, while its reactor still runs.
	Suspend(1)
	Args := []
	LCW_Set("_LLM_NavEventOwnerApplyExternalSuspendTransition",
		(Values*) => (Args := Values, LCW_Transition(Values*), Suspend(0), _SuspendStateWatchdog(), 1))
	_SuspendStateWatchdog()
	Out .= "`nchanged: " . LCW_Times("_LLM_NavEventOwnerApplyExternalSuspendTransition") . " " . LCW_Trace() . " " . Args[1] . " " . LCW_Name(Args[2]) . " " . LCW_Name(Args[3]) . " " . LCW_Name(Args[4]) . " " . LCW_Name(Args[5])
	LCW_Set("_LLM_NavEventOwnerApplyExternalSuspendTransition", LCW_Transition)
	_SuspendStateWatchdog()
	Out .= "`nnext tick: " . LCW_Trace()
	Suspend(1)
	LCW_Set("_LLM_NavEventOwnerApplyExternalSuspendTransition", (Values*) => (LCW_Transition(Values*), LCW_Raise()))
	try _SuspendStateWatchdog()
	LCW_Trace()
	LCW_Set("_LLM_NavEventOwnerApplyExternalSuspendTransition", LCW_Transition)
	Suspend(0)
	_SuspendStateWatchdog()
	Out .= "`nafter a failure: " . LCW_Trace()
	LCW_Reset()
	_LastSuspendState := 5
	Out .= "`nstart: " . SuspendWatchdogStart() . _LastSuspendState . " " . LCW_Trace()
	try SuspendWatchdogStart()
	catch as Err
		Out .= " " . Err.Message
	_SuspendWatchdogStarted := false
	return Out
}

LCW_Raise() {
	throw Error("broken")
}

; The marker's path and what a boot does with the chords of pause time.
LCW_Marker() {
	global _PathsFile, _ScriptShortcutPausedChordsFromReload
	LCW_Reset()
	Out := _SuspendMarkerPath()
	_PathsFile := ""
	Out .= " <" . _SuspendMarkerPath() . ">"
	_ScriptShortcutPausedChordsFromReload := true
	_SuspendRestoreFromMarker()
	Out .= " " . _ScriptShortcutPausedChordsFromReload . LCW_Trace()
	for Present in ["C:\cfg\suspend_restore.marker", "C:\cfg\suspend_restore.marker.claim", "none", "raise"] {
		LCW_Reset()
		_ScriptShortcutPausedChordsFromReload := Present == "none"
		LCW_Set("FSStrictExists", Present == "raise" ? "raise" : LCW_IsPath.Bind(Present))
		_SuspendRestoreFromMarker()
		Out .= "`nsuspended=" . A_IsSuspended . " chords=" . _ScriptShortcutPausedChordsFromReload . " moved=" . LCW_Did("FSMove") . " deleted=" . LCW_Did("FSDeleteStrict") . " <" . LCW_Lines() . ">"
	}
	LCW_Reset()
	_SuspendHandoffBeforeToggle()
	_SuspendHandoffFailure("claim", "C:\m")
	_SuspendHandoffBeforeReload("")
	_SuspendHandoffBeforeReload("C:\m")
	Out .= "`n" . LCW_Trace() . "`n" . LCW_Lines()
	First := _SuspendHandoffNewIntent(), Second := _SuspendHandoffNewIntent()
	return Out . "`n" . RegExMatch(First, "^1 " . ProcessExist() . "-\d+-\d+$") . (First == Second)
}
LCW_IsPath(Expected, Path) => Path == Expected
