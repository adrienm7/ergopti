; tests/support/core/lifecycle_child/tray_scenarios.ahk

; ==============================================================================
; MODULE: Lifecycle Quit And Tray Scenarios
; DESCRIPTION:
; The tray's Quit, its developer rows and its two menu builds, as the child plays them.
; ==============================================================================

#Requires AutoHotkey v2.0

LCW_Quits() {
	global _LifecycleFlushExitRetryArmed, _QuitRequestExitOwed
	Out := ""
	for Row in [["free"], ["busy", "MenuCommandConfigBusy", 1], ["output", "HSE_TerminalTransactionPending", 1], ["save", "_ConfigFullSaveHasPending", 1], ["reload"], ["retry"], ["abandoning"]] {
		LCW_Reset()
		Label := Row.RemoveAt(1)
		LCW_Set(Row*)
		_LifecycleFlushExitRetryArmed := Label == "retry"
		World := Label == "reload" || Label == "abandoning" ? LCW_Pending() : 0
		if Label == "abandoning"
			ReloadTerminalHandoffPrepareAbandon(World.Record, "Exit", (*) => 0)
		Facts := _LifecycleQuitFacts()
		Out .= (Out == "" ? "" : "`n") . Label . ": " . Facts["owner_available"] . Facts["exit_pending"] . Facts["reload_pending"] . Facts["writer_active"] . Facts["publication_pending"]
			. " owned=" . _LifecycleQuitRetryOwned()
	}
	LCW_Reset()
	World := LCW_Pending()
	ReloadTerminalHandoffPrepareAbandon(World.Record, "Exit")
	Out .= " " . _LifecycleQuitRetryOwned()
	LCW_Reset()
	Out .= "`n" . _LifecycleQuitSchedule(250, "poll") . LCW_Trace()
	LCW_Set("TimerArmOneShotMs", "raise")
	Out .= " " . _LifecycleQuitSchedule(250, "poll") . LCW_Lines()
	LCW_Reset()
	LCW_Set("ExitApp", (*) => Out .= "`nby " . _LifecycleExitRequester)
	Out .= " " . ActivateExitApp("row") . " " . LCW_Trace()
	LCW_Reset()
	LCW_Set("MenuCommandConfigBusy", 1)
	Out .= "`n" . ActivateExitApp() . " " . LCW_Trace() . " " . LCW_Lines()
	LCW_Reset()
	return Out
}

LCW_Commands() {
	LCW_Reset()
	Out := ""
	for Command in [WindowSpy, WindowSpy, ActivateListVars, ActivateKeyHistory, ShowHealthCheck, ActivateEdit, _ReloadAnnounce] {
		Command()
		Out .= LCW_Trace()
		LCW_Set("FileExist", "A")
	}
	SplitPath(A_AhkPath, , &Folder), SplitPath(Folder, , &Parent)
	Out := StrReplace(Out, Parent, "PARENT")
	for Suspended in [0, 1] {
		Suspend(Suspended)
		UpdateTrayIcon()
		Out .= "`n" . LCW_Trace()
	}
	LCW_Reset()
	return Out
}

LCW_TrayBuilds() {
	global _LangMenuBuildPending, _DriverInputInitPending, _MenuPopulationBuilding, _LLM_Menu, _TrayRootBootDetailsPending
	Out := ""
	for Row in [["plain"], ["language"], ["input"], ["no api", "_TrayRootApiBootProjectionNeeded", 0], ["no ia", "_TrayRootBootIaPopulationNeeded", 0], ["refused", "initMenu", 0], ["text", "initMenu", "1"],
			["ai off", "_TrayRootApiBootProjectionNeeded", 0]] {
		LCW_Reset()
		Label := Row.RemoveAt(1)
		LCW_Set(Row*)
		_LangMenuBuildPending := Label == "language" || Label == "input", _DriverInputInitPending := Label == "input"
		_LLM_Menu["enabled"] := Label != "ai off"
		Result := _TrayRootBuildBoot("authorize")
		Out .= (Out == "" ? "" : "`n") . Label . ": " . Result . " ready=" . _DriverReady . _DriverMenuReady . " building=" . (_MenuPopulationBuilding is MenuPopulation)
			. " details=" . _TrayRootBootDetailsPending . " " . LCW_Trace() . " <" . LCW_Lines() . ">"
	}
	LCW_Reset()
	Seen := 0
	LCW_Set("initMenu", (*) => (Seen := _MenuPopulationBuilding, _DriverReady ? 0 : "raise"))
	_TrayRootBuildBoot("authorize")
	Out .= "`nretired rows=" . Seen.Pending.Count
	LCW_Set("initMenu", (*) => (Seen := _MenuPopulationBuilding, LCW_Publish(Seen), 1))
	_TrayRootBuildBoot("authorize")
	Out .= " published rows=" . Seen.Pending.Count
	_MenuPopulationBuilding := MenuPopulation()
	try _TrayRootBuildBoot("authorize")
	catch as Err
		Out .= " " . Err.Message
	for Row in [["shell"], ["shell refused", "initMenu", 0], ["shell raise", "initMenu", "raise", "ErrorNet_Describe", "why"]] {
		LCW_Reset()
		Label := Row.RemoveAt(1)
		LCW_Set(Row*)
		try Result := _TrayRootBuildShell("authorize")
		catch as Err
			Result := "raised " . Err.Message
		Out .= "`n" . Label . ": " . Result . " ready=" . _DriverReady . " " . LCW_Trace() . " <" . LCW_Lines() . ">"
	}
	LCW_Reset()
	_TrayRootBootDetailsPending := false
	Worker := ""
	LCW_Set("RebuildTrayMenu", (Authorize, Fn, Narrow) => (Worker .= LCW_Name(Fn) . Authorize . Narrow . " ", 1))
	Out .= "`n" . BuildReadyTrayShell() . _TrayRootBootDetailsPending . BuildTrayMenuDeferred() . " " . Worker
	for Row in [[0, 0, 0], ["1", 0, 0], [0, 1, 0], ["raise", 0, 0], ["raise", 0, 1]] {
		LCW_Reset()
		LCW_Set("RebuildTrayMenu", Row[1], "_TrayRootErrorIsSilent", Row[3])
		Suspend(Row[2])
		Result := BuildTrayMenuDeferred()
		Suspend(0)
		Out .= "`n" . Row[1] . Row[2] . Row[3] . ": " . Result . " " . LCW_Trace() . " <" . RegExReplace(LCW_Lines(), "\[.*\]", "[WHERE]") . ">"
	}
	LCW_Reset()
	return Out
}
LCW_Publish(Owner) {
	global _MenuPopulationPublished := Owner
}
