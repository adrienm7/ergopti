; tests/unit/updater/engine/test_staged_files_debt.ahk

; ==============================================================================
; MODULE: Prepared Update Handle Debt Tests
; DESCRIPTION:
; Ending a prepared update first ends its download. A handle Windows refuses to
; close at that moment keeps the update in the queue, or nobody would close it.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\test_staged_files.ahk

; A download whose end leaves a handle of the prepared update open.
class _UpdDebt_Download extends _UpdaterCurlCaptureLedger {
	Owner := 0
	Retire() {
		this.Owner.ProbeCloseDebt.Push(77)
		return true
	}
}

_UpdDebt_Case(Folder) {
	for Made in [false, true] {
		Download := _UpdDebt_Download()
		Owner := _UpdStg_New(Folder . "\new" . A_Index . ".exe", Folder . "\swap" . A_Index . ".ps1", Download)
		if Made
			AssertTrue(Owner.AcquireExclusive())
		Download.Owner := Owner
		AssertEqual(false, Owner.Retire(), "a handle is still open")
		AssertFalse(Owner.Retired)
		AssertEqual(77, Owner.ProbeCloseDebt[1], "it is not forgotten")
		AssertEqual(Made, FileExist(Folder . "\new" . A_Index . ".exe") != "", "its files wait too")
		Owner.ProbeCloseDebt := [], Owner.Capture := 0
		AssertTrue(Owner.Retire(), "once it is closed, the update ends")
	}
}
Test("Prepared update: a handle left open by its download keeps it (updater-staged-files)",
	() => CaptureFiles_With(_UpdDebt_Case))
