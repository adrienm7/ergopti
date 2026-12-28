; tests/fixtures/metrics/journal/stop_refusals_body.ahk

; ==============================================================================
; MODULE: Refused Stop Cases
; DESCRIPTION:
; What keeps the journal from being closed before anything is stopped, and what a
; computer without a metrics folder is asked to clean.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include keystats_core.ahk

; Asks for the stop, then for what must still be running.
Refused(Body) {
	try Body.Call()
	finally Same("1 0", Keystats.initialized . " " . Keystats._shutting_down, "the journal stays open")
	Same("", Calls("mouse-stop"), "and nothing that captures is stopped")
}

; Bytes of a row that was cut short are still in the ledger: closing would leave them.
Case_LedgerDebt() {
	global _KL_SQL_APPEND_DEBTS
	Path := StrLower(Keystats.data_sql_path)
	_KL_SQL_APPEND_DEBTS[Path] := {File: 0, Boundary: 0, Repairing: true}
	try Refused(() => Same(false, KL_Stop()))
	finally _KL_SQL_APPEND_DEBTS.Delete(Path)
	Same(1, Logged("error Keystats Shutdown retained pending SQL append compensation."))
	Same(true, KL_Stop(), "once they are gone")
}

Case_JournalBusy() {
	Owner := _KL_JournalOwnerFor(), Token := Owner.Acquire()
	try Refused(() => Same(false, KL_Stop(), "a row is being written"))
	finally Owner.Release(Token)
	Same(true, KL_Stop(), "once it is")
}

Case_NoFolder() {
	global LeftCopiesOf := "not asked"
	KL_CleanWhileOff(Child.root . "\absent")
	Same("not asked", LeftCopiesOf, "metrics that never ran left no copy to look for")
	Same("", FileExist(Child.root . "\absent"))
	KL_CleanWhileOff(Child.root)
	Same(Child.root, LeftCopiesOf)
}

Child_Main([Case_LedgerDebt, Case_JournalBusy, Case_NoFolder])
ExitApp(0)
