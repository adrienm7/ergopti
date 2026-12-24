; tests/unit/core/lifecycle/engine/test_lifecycle_exit_gates.ahk

; ==============================================================================
; MODULE: Lifecycle Exit Gate Tests
; DESCRIPTION:
; Each owner that can refuse an exit: the exit is vetoed, its lease, native
; admission and hooks come back to the live driver, the reason is logged, and the
; fifth refusal in a row lets the process end. One line reads: the owner and its
; answer, OnExit's answer and the vetoes counted, how often each neighbour was
; told, the errors, then what the spent budget answers and names.
; The child of tests/support/core/lifecycle_child/child.ahk runs the real lifecycle.ahk
; over recorders: no exit, reload or key is real.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../support/core/lifecycle_child/report.ahk





; ===============================
; ===============================
; ======= 1/ The Refusals =======
; ===============================
; ===============================

; Each gate: its owner, what its refusal gives back, the words that name it, and the
; answers that refuse. A « 1 » there is the text, which is no acknowledgement.
; A refusal asks the updater once to try again, releases the lease it took once, and
; withdraws the statistics' and the native hook's shutdown when they had begun. Where
; nothing had begun, or the updater already failed its transaction, « * » asks nothing.
_LCXG_GateRows() {
	return [
		["GestureReleaseLeftClick", "cancel=* exit=1 recovery=1 lease=0 nav=*", "mouse button", [0, 1, "raise"]],
		["GestureReleaseRightClick", "cancel=* exit=1 recovery=1 lease=0 nav=*", "mouse button", [0, 1, "raise"]],
		["LLM_NavEventOwner_PrepareShutdown", "cancel=* exit=1 recovery=1 lease=0 nav=*", "keyboard", [0, "raise"]],
		["ConfigWriteAcquireLifecycleBundle", "cancel=* exit=1 recovery=1 lease=0 nav=1", "configuration transaction", [0]],
		["TapHoldShutdownReleaseGate", "cancel=* exit=1 recovery=1 lease=1 nav=1", "modifier release", [0, "raise"]],
		["LayoutRegistry_PrepareShutdown", "cancel=* exit=1 recovery=1 lease=1 nav=1", "registry download", [0, "raise"]],
		["ProgramActions_Stop", "cancel=* exit=1 recovery=1 lease=1 nav=1", "user program", [0, 1, "raise"]],
		["_ConfigFullSaveSettleTerminal", "cancel=* exit=1 recovery=1 lease=1 nav=1", "configuration save", [0, 1, "raise"]],
		["_Updater_RecoveryMayEnterTerminalShutdown", "cancel=* exit=1 recovery=1 lease=1 nav=1", "recovery executable", [0, "raise"]],
		["KL_FlushShutdownReady", "cancel=1 exit=1 recovery=1 lease=1 nav=1", "keystats", [0, "raise"]],
		["KL_AppCat_PrepareShutdown", "cancel=1 exit=1 recovery=1 lease=1 nav=1", "app categories", [0, "raise"]],
		["CB_PrepareShutdown", "cancel=1 exit=1 recovery=1 lease=1 nav=1", "clipboard", [0, "raise"]],
		["HotstringPrefixWatcherPrepareShutdown", "cancel=1 exit=1 recovery=1 lease=1 nav=1", "hotstring records", [0, "raise"]],
		["LLM_Menu_LocalServersPrepareShutdown", "cancel=1 exit=1 recovery=1 lease=1 nav=1", "local AI server", [0, "raise"]],
		["LLM_Deps_PrepareShutdown", "cancel=1 exit=1 recovery=1 lease=1 nav=1", "installer", [0, "raise"]],
		["CrashReportWorker_StopAll", "cancel=1 exit=1 recovery=1 lease=1 nav=1", "crash-report", [0, "raise"]],
		["KLPF_CancelAll", "cancel=1 exit=1 recovery=1 lease=1 nav=1", "metrics projection", [0, "raise"]],
		["LoggerPrepareShutdown", "cancel=1 exit=1 recovery=1 lease=1 nav=1", "diagnostic records", [0, "raise"]],
		["FileReadActivityBusy", "cancel=1 exit=1 recovery=1 lease=1 nav=1", "file read", [1]],
		["_Updater_SignalFinalExitForIntent", "cancel=1 exit=* recovery=* lease=1 nav=1", "FinalExit", [0, "raise"]],
		["_Updater_TransferExitIntentAfterShutdownGates", "cancel=1 exit=* recovery=* lease=1 nav=1", "updater child", [0, "raise"]],
		["_Updater_CompleteRecoveryHandoffOnExit", "cancel=1 exit=* recovery=1 lease=1 nav=1", "recovery handoff", [0, "raise"]]
	]
}

; What the log must hold: a refusal names its condition, and an owner that threw its
; cause. The owners listed first refuse without a line of the lifecycle's own, and the
; next two lose the cause: neither is a promise, so neither is required here.
_LCXG_Said(Owner, Words, Answer) {
	static Unsaid := Map("LLM_Menu_LocalServersPrepareShutdown", 1, "_Updater_CompleteRecoveryHandoffOnExit", 1, "FileReadActivityBusy", 1)
	static Causeless := Map("TapHoldShutdownReleaseGate", 1, "_Updater_RecoveryMayEnterTerminalShutdown", 1)
	if Unsaid.Has(Owner)
		return Answer == "raise" ? " /*broken*" : "*"
	return (Answer == "raise" && !Causeless.Has(Owner) ? " /*broken*" : "") . " /*" . Words . "*"
}

_LCXG_Gates() {
	Expected := []
	for Gate in _LCXG_GateRows() {
		for Answer in Gate[4]
			Expected.Push(Gate[1] . " " . Answer . ": 11 " . Gate[2] . " serve=1 uninstall=1 released=0" . _LCXG_Said(Gate[1], Gate[3], Answer)
				. " => 0 *" . Gate[3] . "*")
	}
	AssertLifecycleReport("Gates", Expected)
}
Test("exit: every owner that refuses keeps a complete driver and says why (lifecycle-exit-gates)",
	_LCXG_Gates)

_LCXG_ProgrammableGate() {
	AssertLifecycleReport("ProgrammableGate", ["11 => 0 *programmable hotstring*"])
}
Test("exit: a programmable hotstring still running refuses it (lifecycle-exit-gates)",
	_LCXG_ProgrammableGate)

; OnExit reports « Exit » for every ExitApp: a retried exit keeps the reason it had.
_LCXG_RetriedReasons() {
	AssertLifecycleReport("RetriedReasons", [
		"Exit 0<> | Reload 0<> | Logoff 0<> | Error 0<>"
	])
}
Test("exit: a retried exit keeps its first reason, once (lifecycle-exit-gates)",
	_LCXG_RetriedReasons)





; =============================
; =============================
; ======= 2/ The Budget =======
; =============================
; =============================

; A native stop, a save not written yet or a successor still to stop is honored past
; the budget; a step of the refusal that fails never turns it into an exit.
_LCXG_Vetoes() {
	Refused := "«UninstallCancel | KL_CancelShutdown | ExitKeysServeAgain | LLM_Menu_ApiPrivateRefuseShutdown(0) | "
		. "LLM_Menu_LocalServersShutdownRefused(0) | SetTimer(_LifecycleAnswerVetoedQuit,-1)»"
	Released := "«UninstallCancel | GestureReleaseLeftClick | GestureReleaseRightClick | TapHoldReleaseSyntheticKeys»"
	AssertLifecycleReport("Vetoes", [
		"0=1111 3=1141 4=0050 5=0060",
		"native 1 " . Refused,
		"debt 1 " . Refused,
		"stop 1 " . Refused,
		"1 E *emoval*broken*",
		"1 E *hooks*broken*",
		"1 E *AI server*",
		"0 " . Released . " E *5*last*INCOMPLETE*",
		"0 " . Released . " E *5*last*INCOMPLETE*",
		"0 " . Released . " E *broken* | E *5*last*INCOMPLETE*",
		"1"
	])
}
Test("exit: the fifth veto ends the process unless something would be lost (lifecycle-exit-gates)",
	_LCXG_Vetoes)
