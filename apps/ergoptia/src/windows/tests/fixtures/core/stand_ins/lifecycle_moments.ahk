; tests/fixtures/core/stand_ins/lifecycle_moments.ahk

; ==============================================================================
; MODULE: Moments Of The Lifecycle
; DESCRIPTION:
; For the bodies that try one moment at a time over lifecycle_doors.ahk: a driver
; put back as it was, a reload under way over a successor the story drives, and
; questions put to what was told so far.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include lifecycle_doors.ahk

Armed := Map(), SuccessorAlive := true, RefusedFor := ""

Fresh() {
	global
	Suspend(0), Critical("Off"), Timers.Length := 0, Armed := Map(), SuccessorAlive := true, RefusedFor := ""
	_LifecycleShutdownVetoAttempts := 0, _LifecycleShutdownReason := "", _LifecycleAiShutdownAttempt := 0, _LifecycleFlushExitRetryArmed := false, _LifecycleExitRetryStarted := 0, _LifecycleExitRetryReason := "", _LifecycleReloadExitRetrying := false, _LifecycleExitRequester := ""
	_SuspendPending := false, _ReloadTerminalHandoff := false, _ReloadTerminalRetirements := Map(), _LastSuspendState := false, _MenuPopulationBuilding := false
}
; Whether this was told so far.
Told(Text) => InStr(Story.Trace, Text, true) ? 1 : 0
; A reload under way: its successor is launched and has not asked this driver to close yet.
Pending(Commit := 0) {
	Port := Map("alive", (*) => SuccessorAlive, "terminate", (*) => (Story.Say("terminate"), 1), "close", (*) => 1,
		"arm", (Callback, Ms) => Armed[Ms] := Callback, "now", () => 1000)
	ReloadTerminalInvoke({Name: "pending"}, 0, (*) => Map("pid", 31), Port, Commit, 0, Refused)
	Story.Trace := ""
}
Refused(Reason) {
	global RefusedFor := Reason
}
; Runs what the reload armed for this delay, if anything.
Due(Ms) {
	if !Armed.Has(Ms)
		return "nothing armed"
	Armed.Delete(Ms).Call()
}
