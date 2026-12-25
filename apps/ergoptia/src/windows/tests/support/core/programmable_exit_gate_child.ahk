; tests/support/core/programmable_exit_gate_child.ahk

; ==============================================================================
; MODULE: Programmable Exit Gate Child
; DESCRIPTION:
; Recorders around the driver's own OnExit handler, whose text the test puts
; before this file with the programmable owner after it. The report holds every
; call the handler makes, in order, then its answer.
; ==============================================================================

global _LifecycleShutdownReason := "", _LifecycleAiShutdownAttempt := 0
global _LifecycleReloadExitRetrying := false, _LifecycleExitRetryReason := ""

_TPHG_Record(Line) {
	FileAppend(Line . "`n", A_Args[1], "UTF-8-RAW")
	return 1
}
LoggerError(Component, Message, Arguments*) => _TPHG_Record("error " . Format(Message, Arguments*))
LoggerWarn(*) => 1
LoggerInfo(*) => 1
_LifecycleReloadMayInterruptKey(*) => false
_LifecycleLogExitRequest(*) => 1
ExitKeysLetThrough() => true
GestureReleaseLeftClick() => 1
GestureReleaseRightClick() => 1
LLM_NavEventOwner_PrepareShutdown() => _TPHG_Record("next gate") && false
_Updater_DeferExitIntentRetry() => _TPHG_Record("updater exit retry")
_Updater_DeferRecoveryHandoffRetry() => _TPHG_Record("updater recovery retry")
_LifecycleRefuseShutdown(Gate, *) => _TPHG_Record("refuse " . Gate)

try {
	Answer := Ergopti_OnShutdown("Exit", 0)
	_TPHG_Record("answer " . Answer)
} catch as Err {
	_TPHG_Record("raised " . Err.Message)
}
ExitApp(0)
