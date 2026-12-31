; tests/fixtures/metrics/reader/upgrade_failure_body.ahk

; ==============================================================================
; MODULE: Older Store Upgrade Failure Child
; DESCRIPTION:
; Upgrades an older statistics store whose copy cannot be made, then one whose
; copy cannot be closed. The second refusal holds until the process ends, so it
; runs in one of its own.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/engine/reader/db.ahk

class SQLiteConst {
	static OK := 0
}

class KLRLedgerSnapshotError extends Error {
}

class KLRLedgerListingError extends OSError {
}

SQLite_Query(Db, Sql) => [Map("n", 0)]
SQLite_CloneInto(Source, OpenFn) => Called("copy", Source)
SQLite_CloseChecked(Db) => Called("close", Db)

Reset() {
	KLRCache.db := 7, KLRCache.last_sizes := Map("a", 1)
	Child.answers["copy"] := 8
}

; The message an upgrade was refused with, "" when it was not.
Refusal() {
	try KLR_UpgradeMediaCache((*) => false)
	catch as Failure
		return Failure.Message
	return ""
}

Case_NoCopy() {
	Child.answers["copy"] := 0
	Same(false, KLR_UpgradeMediaCache())
	Same("copy 7", Calls(), "there is nothing to close")
	Same("7 1", KLRCache.db . " " . KLRCache.last_sizes["a"], "the store in use stays")
}

Case_HeldCopy() {
	Child.answers["close"] := 0
	Same("Semantic media cache schema installation failed.", Refusal())
	Same("copy 7, close 8", Calls(), "a closed copy leaves nothing behind")
	Child.answers["close"] := 5
	Same("Semantic media cache schema installation failed. | Semantic media cache candidate close refused: 5", Refusal(), "both reasons are told")
	Same("copy 7, close 8", Calls())
	Same("Semantic media cache upgrade has an unretired candidate.", Refusal())
	Same("", Calls(), "no second copy beside one that stays open")
	Same(7, KLRCache.db)
}

Child_RunCases(Reset, Case_NoCopy, Case_HeldCopy)
