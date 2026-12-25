; tests/unit/core/lifecycle/engine/shutdown/test_programmable_hotstring_gate.ahk

; ==============================================================================
; MODULE: Programmable Hotstring Exit Gate
; DESCRIPTION:
; A programmable hotstring whose process or stage is still owned refuses the exit
; like every other owner: the refusal is logged, the updater keeps its retry, and
; an owner that raises refuses too. The gate used to refuse without a line in the
; log and without the updater's retry, and an error of its owner left OnExit.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ The Child =======
; ============================
; ============================

; Runs the driver's own OnExit handler over recorders, in a process of its own: no
; exit, hook or button is real.
; @param {String} OwnerBody What the programmable owner does when asked to stop.
; @returns {String} The recorded calls, one per line, OnExit's answer last.
_TPHG_Child(OwnerBody) {
	Source := "#Requires AutoHotkey v2.0`n#SingleInstance Off`n#NoTrayIcon`n#Warn VarUnset, Off`n"
		. _DriverFuncBody("Ergopti_OnShutdown") . "`n"
		. FileRead(A_ScriptDir . "\support\core\programmable_exit_gate_child.ahk", "UTF-8") . "`n"
		. "UserHotstringsInvalidate(Reason) {`n" . OwnerBody . "`n}`n"
	Root := A_Temp . "\test_programmable_gate_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Root)
	try {
		FileAppend(Source, Root . "\child.ahk", "UTF-8")
		RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . Root . '\child.ahk" "' . Root . '\report.txt"', Root, "Hide")
		return FileExist(Root . "\report.txt") ? FileRead(Root . "\report.txt", "UTF-8") : "no report"
	} finally DirDelete(Root, true)
}





; ===============================
; ===============================
; ======= 2/ The Refusals =======
; ===============================
; ===============================

_TPHG_Refuses() {
	Report := _TPHG_Child("`treturn false")
	AssertEqual("error Shutdown refused because a programmable hotstring process or stage remains owned.`n"
		. "updater exit retry`nupdater recovery retry`n"
		. "refuse a programmable hotstring process or stage remains owned`nanswer 1`n", Report)
}
Test("exit: a running programmable hotstring refuses with a log line and the updater's retry (programmable-exit-gate)",
	_TPHG_Refuses)

_TPHG_RaisingOwner() {
	Report := _TPHG_Child('`tthrow Error("the owner broke")')
	AssertEqual("error Programmable-hotstring shutdown preflight failed: the owner broke.`n"
		. "error Shutdown refused because a programmable hotstring process or stage remains owned.`n"
		. "updater exit retry`nupdater recovery retry`n"
		. "refuse a programmable hotstring process or stage remains owned`nanswer 1`n", Report)
}
Test("exit: a programmable hotstring owner that raises refuses the exit (programmable-exit-gate)", _TPHG_RaisingOwner)

_TPHG_SettledOwner() {
	Report := _TPHG_Child("`treturn true")
	AssertEqual("next gate`nerror Shutdown refused because native keyboard receipts or holds remain owned.`n"
		. "updater exit retry`nupdater recovery retry`n"
		. "refuse native keyboard receipts or holds remain owned`nanswer 1`n", Report,
		"a settled owner lets the next gate decide")
}
Test("exit: a settled programmable hotstring owner lets the next gate decide (programmable-exit-gate)", _TPHG_SettledOwner)
