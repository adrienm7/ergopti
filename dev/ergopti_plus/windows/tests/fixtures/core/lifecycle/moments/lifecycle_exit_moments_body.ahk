; tests/fixtures/core/lifecycle/moments/lifecycle_exit_moments_body.ahk

; ==============================================================================
; MODULE: Exit Moments Of The Lifecycle
; DESCRIPTION:
; One refusal, retry or failure of an exit per line. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, Off
#Include ..\..\stand_ins\lifecycle_moments.ahk

; Story lines answer in few words: the calls themselves are not the point here.
Moment(Label, Work, Said := 0) => Story.One(Label, () => (Fresh(), Answer := Work(), Story.Trace := "", Answer), Said)

; A reload whose successor asked while a key was still owed: it is asked again.
Retried(Reason) {
	Pending()
	Answer := Ergopti_OnShutdown("Reload", 0)
	Due(20)
	return Answer . " asked again=" . Told("ExitApp(0")
}
Moment("a key the reload interrupted", () => Retried("interrupted"), Map("ExitMayInterruptKey1", 1))
Moment("a key already taken", () => Retried("taken"), Map("ExitKeysMustServeFirst1", 1))

; The same refusals when the reload cannot wait: the caller is told which gate refused.
GivenUp(Commit := 0) {
	global SuccessorAlive
	Pending(Commit)
	SuccessorAlive := false
	Answer := Ergopti_OnShutdown("Reload", 0)
	Due(1)
	return Answer . " " . RefusedFor
}
Moment("an interrupted key, no wait left", () => GivenUp(), Map("ExitMayInterruptKey1", 1, "_ConfigWriteTerminalCancelShutdown1", 0))
Moment("a taken key, no wait left", () => GivenUp(), Map("ExitKeysMustServeFirst1", 1, "_ConfigWriteTerminalCancelShutdown1", 0))
Moment("a commit that refuses", () => GivenUp(() => 0))

Ceiling() {
	global _LifecycleShutdownVetoAttempts
	Pending()
	_LifecycleShutdownVetoAttempts := 4
	return Ergopti_OnShutdown("Reload", 0)
}
Moment("a taken key past the last veto", Ceiling, Map("ExitKeysMustServeFirst1", 1))

Unclaimed() {
	Pending()
	Answer := Ergopti_OnShutdown("Reload", 0)
	return Answer . " stopped=" . Told("terminate") . " leased=" . Told("ConfigWriteAcquireLifecycleBundle")
}
Moment("a reload request that claims nothing", Unclaimed, Map("_ConfigWriteTerminalClaimShutdown1", 0))

Moment("a modifier still down", () => Ergopti_OnShutdown("Exit", 0) . " released later=" . Told("timer(TapHoldReleaseSyntheticKeys,-1)"), Map("TapHoldShutdownReleaseGate1", 0))

; The retry of an exit that waited: whether what it waits for is over, and what the log says.
Waiting := {Do: (Retry, Abandon, Limit, Poll, Arm, Zero, Settled) => (Story.Say("settled " . Settled()), Retry())}
Waited(Gate) {
	global Timers
	Answer := Ergopti_OnShutdown("Exit", 4)
	Timers[1]()
	return Answer . " over=" . Told("settled 1") . " said=" . Told("I<The " . Gate . " settled; retrying the deferred exit.>")
}
Moment("a keystats flush", () => Waited("keystats flush"), Map("KL_FlushShutdownReady1", 0, "flush reason", "flush_in_progress", "KL_FlushRefusalSettles1", 1, "KL_AwaitFlushHandoff1", Waiting))
Moment("a log flush", () => Waited("log flush"), Map("LoggerPrepareShutdown1", 0, "log refusal", Map("phase", "flush", "flush_active", 1, "append_owners", 0, "last_append_failure", "none"), "LoggerShutdownRefusalSettles1", 1, "KL_AwaitFlushHandoff1", Waiting))
Moment("a file read", () => Waited("file read"), Map("FileReadActivityBusy1", 1, "KL_AwaitFlushHandoff1", Waiting))

; An exit that superseded a reload whose successor was slow to stop resumes by itself.
Superseded() {
	global SuccessorAlive
	Pending()
	Answer := Ergopti_OnShutdown("Exit", 0)
	Story.Trace := "", SuccessorAlive := false
	Due(500)
	Due(1)
	return Answer . " exits=" . Told("ExitApp(0 by the retry of an exit that superseded a reload") . " answers the quit=" . Told("QuitRequest_ExitReturned(_LifecycleQuitRetryOwned,NotifyQuitRefused)")
}
Moment("a successor slow to stop", Superseded)

; A record another owner damaged while the exit ran: each step says so and keeps its promise.
Damaged(*) {
	global _ReloadTerminalHandoff
	_ReloadTerminalHandoff.Delete("state")
	return 1
}
Broken(Reason, Said) {
	Pending()
	Answer := Ergopti_OnShutdown(Reason, 0)
	return Answer . " logged=" . Told("E<" . Said)
}
Moment("a commit that raises", () => Broken("Reload", "Reload terminal commit failed before teardown:"), Map("KL_AppCat_PrepareShutdown1", {Do: Damaged}))
Moment("a successor that cannot be retired", () => Broken("Exit", "Superseded reload retirement failed:"), Map("KL_AppCat_PrepareShutdown1", {Do: Damaged}))
Finalized() => Broken("Reload", "Reload terminal success finalization failed:") . " after teardown=" . Told("E<Reload terminal finalization failed after irreversible teardown; exit will continue.>")
; Finalized clears nothing before both questions: Broken leaves what was told in place.
Moment("a finalization that raises", Finalized, Map("MF_StopFocusRefresh1", {Do: Damaged}))
