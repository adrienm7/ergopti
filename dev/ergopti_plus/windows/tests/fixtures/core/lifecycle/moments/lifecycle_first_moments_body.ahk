; tests/fixtures/core/lifecycle/moments/lifecycle_first_moments_body.ahk

; ==============================================================================
; MODULE: First Moments Of The Lifecycle
; DESCRIPTION:
; What a driver that has done nothing yet does: nothing is put back between the
; lines, and their order matters. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, Off
#Include ..\..\stand_ins\lifecycle_doors.ahk

StartActivitySimulation := (*) => (Story.Say("keep awake started"), true)
Told(Text) => InStr(Story.Trace, Text, true) ? 1 : 0

Story.One("a resume at boot starts keep-awake", () => (Ergopti_OnSuspendResume(), Told("keep awake started") . (Story.Trace := "")))
Story.One("the first toggle pauses", () => (ToggleSuspend(), Paused := A_IsSuspended, Suspend(0), _LastSuspendState := false, Story.Trace := "", Paused))

; The first exit is one the log flush refuses for a moment, with nothing asked before.
Noted := {Do: (Retry, Abandon, Limit, *) => Story.Say("deadline ahead " . (Limit > A_TickCount))}
FirstExit() {
	global Timers
	Timers.Length := 0
	Answer := Ergopti_OnShutdown("Exit", 0)
	Named := Told("Exit requested: reason=Exit code=0 by=an ExitApp that named no requester")
	Waits := Told("TimerArmOneShotMs(fn,100)")
	if Waits
		Timers[1]()
	Said := Answer . " named=" . Named . " waits=" . Waits . " ahead=" . Told("deadline ahead 1")
	Story.Trace := ""
	return Said
}
Story.One("the first exit, over a log flush", FirstExit, Map("LoggerPrepareShutdown1", 0, "log refusal", Map("phase", "flush", "flush_active", 1, "append_owners", 2, "last_append_failure", "none"),
	"LoggerShutdownRefusalSettles1", 1, "KL_AwaitFlushHandoff1", Noted))
Four() {
	Answers := ""
	loop 4
		Answers .= Ergopti_OnShutdown("Exit", 0)
	Story.Trace := ""
	return Answers
}
Story.One("four more, a mouse button held", Four, Map("GestureReleaseLeftClick1", 0, "GestureReleaseLeftClick2", 0, "GestureReleaseLeftClick3", 0, "GestureReleaseLeftClick4", 0))
Quit() {
	ActivateExitApp()
	Said := Told("timeout=12000")
	Story.Trace := ""
	return Said
}
Story.One("a quit waits twelve seconds for a writer", Quit)
