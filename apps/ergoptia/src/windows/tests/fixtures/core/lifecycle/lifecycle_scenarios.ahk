; tests/fixtures/core/lifecycle/lifecycle_scenarios.ahk

; ==============================================================================
; MODULE: Scenarios Of The Lifecycle
; DESCRIPTION:
; The pause, the reload, the exit and the tray, one line each. Included by the
; bodies that run them with every neighbour of the driver, and with none.
; ==============================================================================

#Requires AutoHotkey v2.0

Fresh() {
	global
	Suspend(0), Critical("Off"), Timers.Length := 0
	_LifecycleShutdownVetoAttempts := 0, _LifecycleShutdownReason := "", _LifecycleAiShutdownAttempt := 0, _LifecycleFlushExitRetryArmed := false, _LifecycleExitRetryStarted := 0, _LifecycleExitRetryReason := "", _LifecycleReloadExitRetrying := false, _LifecycleExitRequester := ""
	_SuspendPending := false, _SuspendPendingSince := 0, _LifecycleKeepAwakeAtPause := false, _ReloadTerminalHandoff := false, _ReloadTerminalRetirements := Map(), _DriverMenuReady := false, _DriverReady := true, _MenuPopulationBuilding := false, _LastSuspendState := false, _TrayRootBootDetailsPending := true, OneShotShiftEnabled := true
	State := _ReloadDeferralState(), State["armed"] := false, State["attempts"] := 0
}
Shown(Answer) => IsObject(Answer) ? Type(Answer) : Answer
Tell(Label, Work, Said := 0, From := "") => Story.One(Label, () => (Fresh(), Shown(Work())), Said, From)
Paused(Work) => () => (Suspend(1), Shown(Work()))
; The timer armed last, run as it would be.
Fire(Index := 0) => Timers.Length ? Shown(Timers[Index ? Index : Timers.Length]()) : "no timer"

; The pause and its end, the quit, and the watch over both.
Tell("pause", Ergopti_OnSuspendEnter), Tell("resume", Ergopti_OnSuspendResume), Tell("quit layout", _LifecycleApplyQuitLayout), Tell("watch", _SuspendStateWatchdog), Tell("watch a pause", Paused(_SuspendStateWatchdog))
Tell("pause refused", () => Ergopti_OnSuspendEnter() . LifecycleTransitionNeedsCompensation("suspend"), Map("SIHO_StopAll1", Error("held")), "SIHO")
Tell("toggle", () => (ToggleSuspend(), A_IsSuspended)), Tell("toggle back", Paused(() => (ToggleSuspend(), A_IsSuspended))), Tell("toggle with a key held", () => (ToggleSuspend(), A_IsSuspended), Map("key1", 1, "key5", 1)), Tell("keys clear while paused", Paused(_SuspendPrefixesAreClear))
Tell("marker path", _SuspendMarkerPath), Tell("chords carried", _SuspendHandoffCarryPausedChords), Tell("native pause", () => _LifecycleSetNavEventOwnerSuspended(true)), Tell("told", _ReloadAnnounce), Tell("failed step", () => _SuspendHandoffFailure("write", "C:\p"))
Tell("before a reload", () => _SuspendHandoffBeforeReload("")), Tell("before a paused reload", () => _SuspendHandoffBeforeReload("C:\p"))

; The reload.
Tell("reload", ReloadPreservingSuspend), Tell("reload asked", () => ActivateReload()), Tell("reload while a write lasts", () => ReloadPreservingSuspend() . Fire(), Map("ConfigWriteAcquireLifecycleBundle1", 0))
Attempts() => (_ReloadDeferralState()["attempts"] := 4, ReloadPreservingSuspend(), _ReloadDeferralState()["attempts"])
Tell("reload after others deferred", Attempts), Tell("successor", () => LifecycleLaunchSuccessor({Name: "lease"}))

; The exit, by each reason, and what stops it.
for Reason in ["Exit", "Menu", "Reload", "Shutdown", "Error"]
	Tell("exit by " . Reason, Ergopti_OnShutdown.Bind(Reason, 3))
Handed(Work, Commit := 0) => () => (ReloadTerminalInvoke({Name: "pending"}, 0, (*) => Map("pid", 31), Port(), Commit, 0, (Reason) => Story.Say("reload refused<" . Reason . ">")), Story.Trace := "", Shown(Work()))
Lost(*) {
	throw Error("lost")
}
Port() => Map("alive", (*) => 1, "terminate", (*) => (Story.Say("terminate"), 1), "close", (*) => (Story.Say("close"), 1), "arm", (Callback, Ms) => (Timers.Push(Callback), Story.Say("arm " . Ms)), "now", () => 1000)
Tell("handed over", Handed(() => Ergopti_OnShutdown("Reload", 0))), Tell("superseded", Handed(() => Ergopti_OnShutdown("Exit", 0)))
Tell("key interrupted", Handed(() => Ergopti_OnShutdown("Reload", 0)), Map("ExitMayInterruptKey1", 1)), Tell("key interrupted, unknown", () => Ergopti_OnShutdown("Exit", 0), Map("ExitMayInterruptKey1", Error("no key"), "active1", Error("no window")), "ExitMay")
Tell("mouse held", () => Ergopti_OnShutdown("Exit", 0), Map("GestureReleaseLeftClick1", 0)), Tell("commit raising", Handed(() => Ergopti_OnShutdown("Reload", 0), Lost), 0, "LoggerPrepare")
Tell("metrics stop raising", () => Ergopti_OnShutdown("Exit", 0), Map("KL_Stop1", Error("busy")), "KL_Stop")
Last(Name, Work, Said) => Tell(Name, Work, Said, "LoggerPrepare|FileReadActivity")
Refusal := Map("phase", "flush", "flush_active", 1, "append_owners", 2, "last_append_failure", "none")
Last("log flush settles", () => Ergopti_OnShutdown("Exit", 4), Map("LoggerPrepareShutdown1", 0, "log refusal", Refusal, "LoggerShutdownRefusalSettles1", 1)), Last("log flush stays", () => Ergopti_OnShutdown("Exit", 4), Map("LoggerPrepareShutdown1", 0, "log refusal", Refusal)), Last("log raising", () => Ergopti_OnShutdown("Exit", 4), Map("LoggerPrepareShutdown1", Error("disk")))
Last("log flush of a reload settles", Handed(() => Ergopti_OnShutdown("Reload", 4)), Map("LoggerPrepareShutdown1", 0, "log refusal", Refusal, "LoggerShutdownRefusalSettles1", 1)), Last("file read lasts", () => Ergopti_OnShutdown("Exit", 4), Map("FileReadActivityBusy1", 1)), Last("file read lasts at a reload", Handed(() => Ergopti_OnShutdown("Reload", 4)), Map("FileReadActivityBusy1", 1))
; Refused until nobody listens any more, then the retry of an exit that waited.
Tell("refused five times", () => _LifecycleRefuseShutdown("a") . _LifecycleRefuseShutdown("b") . _LifecycleRefuseShutdown("c") . _LifecycleRefuseShutdown("d") . _LifecycleRefuseShutdown("e") . _LifecycleRefuseShutdown("f", true))
Tell("retried exit", () => _LifecycleRetryExitNow(3, "Menu", "log flush")), Tell("abandoned exit", () => _LifecycleAbandonExitRetry("log flush"))

; The tray and its commands.
Building(What) => (Story.Say("ready " . _DriverReady), 1)
Tell("tray", () => _TrayRootBuildBoot(0) . _DriverReady, Map("initMenu1", () => Building("menu"))), Tell("tray shell", () => _TrayRootBuildShell(0) . _DriverReady, Map("initMenu1", () => Building("shell"))), Tell("tray shell refused", () => _TrayRootBuildShell(0) . _DriverReady, Map("initMenu1", 0)), Tell("tray later", BuildTrayMenuDeferred), Tell("icon", UpdateTrayIcon), Tell("icon of a pause", Paused(UpdateTrayIcon))
