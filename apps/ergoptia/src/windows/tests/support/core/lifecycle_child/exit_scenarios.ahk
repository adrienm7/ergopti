; tests/support/core/lifecycle_child/exit_scenarios.ahk

; ==============================================================================
; MODULE: Lifecycle Exit Scenarios
; DESCRIPTION:
; The exits the child plays: each gate that refuses, what an accepted exit stops,
; and how a deferred one is asked again.
; ==============================================================================

#Requires AutoHotkey v2.0

; Every refusal gate: the exit's answer, who was told, and the errors.
LCW_Gate(Name, Answer) {
	global _LifecycleShutdownVetoAttempts
	Out := ""
	for Attempts in [0, 4] {
		LCW_Reset()
		_LifecycleShutdownVetoAttempts := Attempts
		LCW_Set(Name, Answer)
		Result := Ergopti_OnShutdown("Exit", 0)
		if Attempts == 0 {
			Out .= Result . _LifecycleShutdownVetoAttempts . " cancel=" . LCW_Did("KL_CancelShutdown") . " exit=" . LCW_Times("_Updater_DeferExitIntentRetry")
				. " recovery=" . LCW_Times("_Updater_DeferRecoveryHandoffRetry") . " lease=" . LCW_Times("_ConfigWriteTerminalRelease")
				. " nav=" . LCW_Did("LLM_NavEventOwner_CancelShutdown") . " serve=" . LCW_Did("ExitKeysServeAgain")
				. " uninstall=" . LCW_Did("UninstallCancel") . " released=" . LCW_Did("ExitKeyRelease")
			for Line in LCW.Lines
				if SubStr(Line, 1, 1) == "E"
					Out .= " / " . SubStr(Line, 3)
		} else {
			for Line in LCW.Lines
				if RegExMatch(Line, "last gate: (.*)\); exiting anyway\. Held input release was (\w+)", &Gate)
					Out .= " => " . Result . " " . Gate[1]
		}
	}
	return Out
}

LCW_Gates() {
	Out := ""
	for Row in [["GestureReleaseLeftClick", 0], ["GestureReleaseLeftClick", "1"], ["GestureReleaseLeftClick", "raise"], ["GestureReleaseRightClick", 0],
			["GestureReleaseRightClick", "1"], ["GestureReleaseRightClick", "raise"], ["UserHotstringsInvalidate", 0], ["UserHotstringsInvalidate", "raise"],
			["LLM_NavEventOwner_PrepareShutdown", 0], ["LLM_NavEventOwner_PrepareShutdown", "raise"], ["ConfigWriteAcquireLifecycleBundle", 0],
			["TapHoldShutdownReleaseGate", 0], ["TapHoldShutdownReleaseGate", "raise"], ["LayoutRegistry_PrepareShutdown", 0],
			["LayoutRegistry_PrepareShutdown", "raise"], ["ProgramActions_Stop", 0], ["ProgramActions_Stop", "1"], ["ProgramActions_Stop", "raise"],
			["_ConfigFullSaveSettleTerminal", 0], ["_ConfigFullSaveSettleTerminal", "1"], ["_ConfigFullSaveSettleTerminal", "raise"],
			["_Updater_RecoveryMayEnterTerminalShutdown", 0], ["_Updater_RecoveryMayEnterTerminalShutdown", "raise"], ["KL_FlushShutdownReady", 0],
			["KL_FlushShutdownReady", "raise"], ["KL_AppCat_PrepareShutdown", 0], ["KL_AppCat_PrepareShutdown", "raise"], ["CB_PrepareShutdown", 0],
			["CB_PrepareShutdown", "raise"], ["HotstringPrefixWatcherPrepareShutdown", 0], ["HotstringPrefixWatcherPrepareShutdown", "raise"],
			["LLM_Menu_LocalServersPrepareShutdown", 0], ["LLM_Menu_LocalServersPrepareShutdown", "raise"], ["LLM_Deps_PrepareShutdown", 0],
			["LLM_Deps_PrepareShutdown", "raise"], ["CrashReportWorker_StopAll", 0], ["CrashReportWorker_StopAll", "raise"], ["KLPF_CancelAll", 0],
			["KLPF_CancelAll", "raise"], ["LoggerPrepareShutdown", 0], ["LoggerPrepareShutdown", "raise"], ["FileReadActivityBusy", 1],
			["_Updater_SignalFinalExitForIntent", 0], ["_Updater_SignalFinalExitForIntent", "raise"],
			["_Updater_TransferExitIntentAfterShutdownGates", 0], ["_Updater_TransferExitIntentAfterShutdownGates", "raise"],
			["_Updater_CompleteRecoveryHandoffOnExit", 0], ["_Updater_CompleteRecoveryHandoffOnExit", "raise"]]
		Out .= (Out == "" ? "" : "`n") . Row[1] . " " . Row[2] . ": " . LCW_Gate(Row*)
	return Out
}

; An exit nothing refuses, call by call.
LCW_AcceptedExit() {
	LCW_Reset()
	Result := Ergopti_OnShutdown("Exit", 3)
	return Result . "`n" . LCW_Trace() . "`n" . LCW_Lines()
}

; A teardown step that fails is logged and never keeps the process.
LCW_FailedTeardown() {
	Out := ""
	for Name in ["GameKeys_ReleaseAll", "ExitKeyRelease", "UninstallCommit", "StopActivitySimulation", "ClipboardHistory_Stop", "KL_Stop", "MF_StopFocusRefresh", "SFD_Stop",
			"AltGrFamilyStopFollowing", "LayoutRegistryWatch_Stop", "KeyboardHookGuard_Stop", "MenuPopulation_Shutdown", "GestureSystemUnwatchMenu",
			"TrayMenuFont_Uninstall", "TrayMenuStyle_Shutdown", "Updater_ShutdownTrayNotifyHandler", "UiStyle_StopWatchingSystemAccessibility",
			"WebView_StopWatchingAppearance", "UIASW_ShutdownHandlers", "WPMWidget_ShutdownHandlers", "WidgetDesk_Shutdown", "MenuStartupCommands_Shutdown", "DriverControl_Stop",
			"FieldRun_Stop", "HealthCheck_StopWindowControl", "WebView_StopBrowserWarmup", "WPMTrayReadout_Shutdown", "RawTouchpadStop",
			"MenuDispatcher_Shutdown", "Gui_DestroyAll", "KL_BeginShutdown", "ExitKeysLetThrough", "ScreenBrightnessCancel", "GestureScreenshotCancelAll",
			"HotstringPrefixWatcherStop", "HotstringPrefixWatcherOnShutdown", "UIASW_Stop",
			"LLM_NavEventOwner_Stop", "TooltipReleaseRenderResources", "KLWV_CloseAll", "_HC_Close", "OllamaWV_Close",
			"_Updater_AbortStagingOnExit", "_GestureUnhook", "_TooltipLogRenderAccounting"] {
		Out .= (Out == "" ? "" : "`n") . Name . ":"
		for Answer in [0, "raise"] {
			LCW_Reset()
			LCW_Set(Name, Answer)
			Result := Ergopti_OnShutdown("Logoff", 0)
			Out .= (A_Index == 1 ? " " : " then ") . (LCW_Did("Gui_DestroyAll") ? Result : "cut short")
			for Line in LCW.Lines
				if SubStr(Line, 1, 1) ~= "[EW]"
					Out .= " <" . SubStr(Line, 3) . ">"
		}
	}
	return Out
}

; Exits that go on alone: the quit's layout, an interrupted flush, file read or log.
LCW_SettlingExits() {
	Out := ""
	for Row in [["quit", "PauseLayoutSwitch_IsUserQuit", 1], ["flush", "KL_FlushRefusalSettles", 1, "KL_FlushShutdownReady", 0, "flush reason", "busy"],
			["log", "LoggerShutdownRefusalSettles", 1, "LoggerPrepareShutdown", 0, "log refusal", Map("phase", "p", "flush_active", 1, "append_owners", 2, "last_append_failure", "f")],
			["sink", "LoggerPrepareShutdown", 0, "log refusal", Map("phase", "p", "flush_active", 0, "append_owners", 0, "last_append_failure", "f")],
			["read", "FileReadActivityBusy", 1]] {
		LCW_Reset()
		Label := Row.RemoveAt(1)
		LCW_Set(Row*)
		Result := Ergopti_OnShutdown("Exit", 3)
		Out .= (Out == "" ? "" : "`n") . Label . ": " . Result . " armed=" . _LifecycleFlushExitRetryArmed . " layout=" . LCW_Times("PauseLayoutSwitch_Apply")
		for Line in LCW.Lines
			if !InStr(Line, "Exit requested:") && !InStr(Line, "Exit accepted:")
				Out .= " <" . Line . ">"
	}
	return Out
}

; A reload's exit: accepted, kept waiting, or refused after the commit.
LCW_ReloadExits() {
	Out := ""
	for Row in [["accepted"], ["key", "ExitKeysMustServeFirst", 1], ["key raise", "ExitKeysMustServeFirst", "raise"],
			["flush", "KL_FlushRefusalSettles", 1, "KL_FlushShutdownReady", 0, "flush reason", "busy"],
			["log", "LoggerShutdownRefusalSettles", 1, "LoggerPrepareShutdown", 0, "log refusal", Map("phase", "p", "flush_active", 1, "append_owners", 2, "last_append_failure", "f")],
			["read", "FileReadActivityBusy", 1], ["commit", "commit", 0], ["late", "_Updater_SignalFinalExitForIntent", 0]] {
		LCW_Reset()
		Label := Row.RemoveAt(1)
		LCW_Set(Row*)
		World := LCW_Pending()
		Result := Ergopti_OnShutdown("Reload", 0)
		Out .= (Out == "" ? "" : "`n") . Label . ": " . Result . " " . World.Record["state"] . " told=" . RTrim(World.Told) . " armed=" . _LifecycleFlushExitRetryArmed
			. " replay=" . LCW_Times("MenuReloadReplay_Publish") . " lease=" . LCW_Times("ConfigWriteAcquireLifecycleBundle") . "/" . LCW_Times("_ConfigWriteTerminalRelease")
			. " unhook=" . LCW_Times("_GestureUnhook")
		for Line in LCW.Lines
			if SubStr(Line, 1, 1) != "S" && !InStr(Line, "Exit requested:") && !InStr(Line, "Exit accepted:") && !InStr(Line, "asked this instance")
				Out .= " <" . Line . ">"
	}
	return Out
}

; What an accepted reload hands over, or says of itself, and could not: it still ends.
LCW_HandoverFaults() {
	global _LifecycleExitRequester
	Out := ""
	for Row in [["keys", "PLC_SetEventHandle"], ["menu", "MenuReloadReplay_Publish"], ["request", ""]] {
		LCW_Reset()
		World := LCW_Pending()
		if Row[2] != ""
			LCW_Set(Row[2], "raise")
		ReloadHandoverOffered.Event := Row[1] == "keys" ? 66 : 0
		_LifecycleExitRequester := Row[1] == "request" ? {} : ""
		try Result := Ergopti_OnShutdown("Reload", 0)
		finally ReloadHandoverOffered.Event := 0, _LifecycleExitRequester := ""
		Out .= (Out == "" ? "" : "`n") . Row[1] . ": " . Result . " " . World.Record["state"] . " ended=" . LCW_Did("Gui_DestroyAll")
		for Line in LCW.Lines
			if SubStr(Line, 1, 1) ~= "[EW]"
				Out .= " <" . Line . ">"
	}
	return Out
}

; The successor asks while the call that launched it has not returned.
LCW_EarlyRequests() {
	LCW_Reset()
	World := {Armed: [], Told: "", Answer: ""}
	Port := Map("alive", (*) => true, "terminate", (*) => (World.Told .= "terminate ", 1), "close", (*) => (World.Told .= "close ", 1),
		"arm", (Callback, Ms) => World.Armed.Push({Run: Callback, Ms: Ms}), "now", () => 1000)
	Launch(*) {
		World.Answer := Ergopti_OnShutdown("Reload", 5)
		return Map("pid", 31)
	}
	ReloadTerminalInvoke({Name: "pending"}, () => World.Told .= "success ", Launch, Port, () => (World.Told .= "commit ", 1))
	Out := World.Answer . " " . ReloadTerminalHandoffPending()["state"] . " told=" . RTrim(World.Told) . " lease=" . LCW_Times("ConfigWriteAcquireLifecycleBundle")
		. " unhook=" . LCW_Times("_GestureUnhook") . " exits=" . LCW_Times("ExitApp")
	LCW_Lines()
	Due := World.Armed, World.Armed := []
	LCW_FireAll(Due)
	Out .= "`nexits=" . LCW_Times("ExitApp")
	return Out . "`n" . Ergopti_OnShutdown("Reload", 5) . " told=" . RTrim(World.Told)
}

; An ordinary exit over a reload: the successor is stopped first, whatever the budget.
LCW_SupersedingExits() {
	global _LifecycleShutdownVetoAttempts
	LCW_Reset()
	World := LCW_Pending()
	_LifecycleShutdownVetoAttempts := 9
	First := Ergopti_OnShutdown("Exit", 6)
	Out := First . " " . World.Record["state"] . " told=" . RTrim(World.Told) . " released=" . LCW_Did("ExitKeyRelease") . " serve=" . LCW_Did("ExitKeysServeAgain")
		. " cancel=" . LCW_Did("KL_CancelShutdown")
	LCW_Trace(), LCW_Lines()
	World.Alive := false
	World.Fire()
	World.Fire()
	Out .= "`n" . World.Record["state"] . " " . LCW_Trace() . " requester=" . _LifecycleExitRequester
	Second := Ergopti_OnShutdown("Exit", 6)
	Out .= "`n" . Second . " " . World.Record["state"] . " told=" . RTrim(World.Told) . " lease=" . LCW_Times("ConfigWriteAcquireLifecycleBundle")
	; A logoff asks for no continuation.
	LCW_Reset()
	World := LCW_Pending()
	Ergopti_OnShutdown("Logoff", 0)
	Out .= "`n" . "resumes=" . HasMethod(World.Record["resume_exit"], "Call") . " " . World.Record["stop_reason"]
	; A retained barrier is borrowed, never released.
	LCW_Reset()
	LCW_Set("ConfigTransitionRetainedBarrier", {Name: "barrier"})
	Result := Ergopti_OnShutdown("Exit", 0)
	return Out . "`n" . Result . " lease=" . LCW_Times("ConfigWriteAcquireLifecycleBundle") . "/" . LCW_Times("_ConfigWriteTerminalRelease")
}

; The reason a retried exit keeps, read once.
LCW_RetriedReasons() {
	global _LifecycleReloadExitRetrying, _LifecycleExitRetryReason
	Out := ""
	for Row in [[0, "", "Exit"], [1, "", "Exit"], [0, "Logoff", "Exit"], [0, "", "Error"]] {
		LCW_Reset()
		_LifecycleReloadExitRetrying := Row[1], _LifecycleExitRetryReason := Row[2]
		LCW_Set("GestureReleaseLeftClick", 0)
		Ergopti_OnShutdown(Row[3], 0)
		Out .= (Out == "" ? "" : " | ") . _LifecycleShutdownReason . " " . _LifecycleReloadExitRetrying . "<" . _LifecycleExitRetryReason . ">"
	}
	return Out
}

; Which refused exits are retried, and until when.
LCW_ArmedRetries() {
	global _LifecycleFlushExitRetryArmed, _LifecycleExitRetryStarted, _UpdaterRecoveryExitInvocation
	Out := ""
	for Kind in ["Exit", "Menu", "Close", "Single", "Logoff", "Shutdown", "Reload", "Error", "SettingChange"] {
		LCW_Reset()
		Out .= (Out == "" ? "" : " ") . Kind . "=" . _LifecycleArmFlushExitRetry(Kind, 0) . LCW_Times("TimerArmOneShotMs")
	}
	LCW_Reset()
	_LifecycleFlushExitRetryArmed := true
	Out .= "`nalready " . _LifecycleArmFlushExitRetry("Exit", 0) . LCW_Times("TimerArmOneShotMs")
	LCW_Reset()
	LCW_Set("_Updater_ExitInvocationOwner", Map())
	Out .= " updater " . _LifecycleArmFlushExitRetry("Exit", 0) . LCW_Times("TimerArmOneShotMs")
	LCW_Reset()
	_UpdaterRecoveryExitInvocation := 4
	Out .= " recovery " . _LifecycleArmFlushExitRetry("Error", 0) . LCW_Times("TimerArmOneShotMs")
	for Age in [9000, 10500] {
		LCW_Reset()
		_LifecycleExitRetryStarted := Started := A_TickCount - Age
		Out .= " age" . Age . " " . _LifecycleArmFlushExitRetry("Exit", 0) . " " . (_LifecycleExitRetryStarted == Started ? "kept" : _LifecycleExitRetryStarted)
	}
	LCW_Reset()
	LCW_Set("TimerArmOneShotMs", "raise")
	Out .= "`n" . _LifecycleArmFlushExitRetry("Exit", 0) . _LifecycleFlushExitRetryArmed . _LifecycleExitRetryStarted . " " . LCW_Lines()
	; What the armed timer waits with.
	LCW_Reset()
	Armed := []
	LCW_Set("TimerArmOneShotMs", (Callback, Ms) => Armed.Push([Callback, Ms]), "KL_AwaitFlushHandoff", (Args*) => Armed.Push(Args))
	_LifecycleArmFlushExitRetry("Exit", 0, "settled", "file read")
	Armed[1][1].Call()
	Wait := Armed[2]
	Out .= "`n" . Armed[1][2] . " " . (Wait[3] - _LifecycleExitRetryStarted) . " " . Wait[4] . " " . LCW_Name(Wait[5]) . " " . Wait[6] . " " . Wait[7]
	Wait[2].Call()
	return Out . " " . LCW_Lines()
}

; The ends of a retry: a new attempt, or the refusal told.
LCW_RetryEnds() {
	global _QuitRequestExitOwed, _LifecycleFlushExitRetryArmed, _LifecycleExitRetryStarted
	Out := ""
	for Again in [0, 1] {
		LCW_Reset()
		_QuitRequestExitOwed := true, _LifecycleFlushExitRetryArmed := true, _LifecycleExitRetryStarted := 7
		Seen := ""
		LCW_Set("ExitApp", LCW_RetrySeen.Bind(&Seen, Again))
		_LifecycleRetryExitNow(4, "Logoff", "log flush")
		Out .= (Out == "" ? "" : "`n") . Seen . " then <" . _LifecycleExitRetryReason . "> " . _LifecycleExitRetryStarted . " owed=" . _QuitRequestExitOwed
			. " " . LCW_Trace() . " " . LCW_Lines()
	}
	LCW_Reset()
	_QuitRequestExitOwed := true, _LifecycleFlushExitRetryArmed := true, _LifecycleExitRetryStarted := 7
	_LifecycleAbandonExitRetry("log flush")
	Out .= "`n" . _LifecycleFlushExitRetryArmed . _LifecycleExitRetryStarted . _QuitRequestExitOwed . " " . LCW_Trace() . " " . LCW_Lines()
	_QuitRequestExitOwed := true
	_LifecycleAnswerVetoedQuit()
	Out .= "`n" . _QuitRequestExitOwed . " " . LCW_Trace()
	Retry := _LifecycleReloadRetry("settled", 8)
	LCW_Set("ExitApp", (Code) => Out .= "`nreload " . _LifecycleReloadExitRetrying . " " . Code)
	Retry.Run.Call("ignored")
	Out .= " " . _LifecycleReloadExitRetrying . " " . Retry.Settled . " " . Retry.BudgetMs . " " . Retry.PollMs
	; Only the record whose stop was proven resumes the exit.
	for Row in [["abandon_ready", 1], ["abandon_ready", 0], ["pending", 1], ["other", 1]] {
		LCW_Reset()
		World := LCW_Pending()
		if Row[1] != "other"
			World.Record["state"] := Row[1]
		World.Record["stop_acknowledged"] := Row[2]
		_LifecycleRetrySupersededExit(2, Row[1] == "other" ? Map("state", "abandon_ready", "stop_acknowledged", 1) : World.Record)
		Out .= "`n" . Row[1] . Row[2] . " " . LCW_Trace() . " " . _LifecycleExitRequester
	}
	return Out
}
LCW_RetrySeen(&Seen, Again, Code) {
	global _LifecycleFlushExitRetryArmed
	Seen := "exit " . Code . " as " . _LifecycleExitRetryReason . " armed=" . _LifecycleFlushExitRetryArmed . " by " . _LifecycleExitRequester
	_LifecycleFlushExitRetryArmed := Again
}

; Who asked, and the line that says so.
LCW_Requesters() {
	global _LifecycleExitRequester
	Out := ""
	for Reason in ["Close", "Single", "Menu", "Reload", "Error", "Logoff", "Shutdown", "Exit"]
		Out .= (Out == "" ? "" : "`n") . Reason . ": " . _LifecycleExitRequesterText(Reason, "")
	Out .= "`n" . _LifecycleExitRequesterText("Close", "the user")
	LCW_Reset()
	LifecycleNoteExitRequester("the test")
	_LifecycleLogExitRequest("Exit", 5)
	LCW_Set("WinGetProcessName", "raise")
	_LifecycleLogExitRequest("Exit", 6)
	return Out . "`n" . RegExReplace(LCW_Lines(), "last hotkey '.*?' -?\d* ms ago", "last hotkey")
}

; What a refusal extends past the ceiling, and what it always does.
LCW_Vetoes() {
	global _LifecycleShutdownVetoAttempts, _LifecycleShutdownReason
	Out := ""
	for Attempts in [0, 3, 4, 5] {
		LCW_Reset()
		_LifecycleShutdownVetoAttempts := Attempts
		Honored := LifecycleShutdownVetoHonored()
		Out .= (Out == "" ? "" : " ") . Attempts . "=" . Honored . _LifecycleRefuseShutdown("gate") . _LifecycleShutdownVetoAttempts . LCW_Did("ExitKeysServeAgain")
	}
	for Row in [["native", 1, 0, 0], ["debt", 0, 1, 0], ["stop", 0, 0, 1]] {
		LCW_Reset()
		if Row[4]
			LCW_Pending()
		_LifecycleShutdownVetoAttempts := 4
		LCW_Set("_ConfigFullSavePublicationDebtNeedsRetention", Row[3])
		Out .= "`n" . Row[1] . " " . (Row[2] ? _LifecycleRefuseNativeRetirement("gate") : _LifecycleRefuseShutdown("gate")) . " " . LCW_Trace()
	}
	; Each of its own steps may fail; the refusal stands.
	for Name in ["UninstallCancel", "ExitKeysServeAgain", "LLM_Menu_LocalServersShutdownRefused"] {
		LCW_Reset()
		LCW_Set(Name, "raise")
		Out .= "`n" . _LifecycleRefuseShutdown("gate") . " " . LCW_Lines()
	}
	for Row in [["GestureReleaseLeftClick", 0], ["GestureReleaseRightClick", "1"], ["TapHoldReleaseSyntheticKeys", "raise"]] {
		LCW_Reset()
		LCW_Set(Row*)
		_LifecycleShutdownVetoAttempts := 4
		Out .= "`n" . _LifecycleRefuseShutdown("last") . " " . LCW_Trace() . " " . LCW_Lines()
	}
	LCW_Reset()
	return Out . "`n" . _LifecycleForceReleaseHeldInput()
}
