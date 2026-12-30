; tests/fixtures/metrics/reader/upgrade_retirement_body.ahk

; ==============================================================================
; MODULE: Reader Image Upgrade Child
; DESCRIPTION:
; Upgrades an older reader image with its databases stood in for, until the
; private copy refuses to close: that copy is kept for the life of the process,
; so no other test may share it.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/engine/reader/db.ahk

; Named by a catch of the reader: without it the file does not load.
class KLRLedgerSnapshotError extends Error {
}

class SQLiteConst {
	static OK := 0
}

SQLite_CloneInto(Source, Open) => Child.answers.Get("copy", 9)
SQLite_CloseChecked(Handle) => Called("close", Handle)
SQLite_Close(Handle) => Called("close later", Handle)
SQLite_Query(Db, Sql) => [Map("n", Db = 9 ? 2 : 1)]

Reset() {
	KLR_UtcOffsetMissing.DefineProp("Call", {call: (This, Db) => []})
	KLRCache.db := 5, Child.answers["close"] := 0
}

; What an upgrade is refused with, "" when it answered True.
Upgrade(Loads) {
	try return KLR_UpgradeMediaCache((Candidate) => Loads) = true ? "" : "refused"
	catch Error as Failure
		return Failure.Message
}

Case_GoesThrough() {
	Same("", Upgrade(true))
	Same("9 close later 5", KLRCache.db . " " . Calls(), "the copy replaces the image")
}

Case_NoCopy() {
	Child.answers["copy"] := 0
	Same("refused", Upgrade(true))
	Same("5 ", KLRCache.db . " " . Calls())
}

Case_Refused() {
	Same("Semantic media cache schema installation failed.", Upgrade(false))
	Same("5 close 9", KLRCache.db . " " . Calls(), "the copy is closed and the image stays")
}

; The last case: the copy it leaves refuses every later upgrade.
Case_StaysOpen() {
	Child.answers["close"] := 6
	Same("Semantic media cache schema installation failed. | Semantic media cache candidate close refused: 6", Upgrade(false))
	Same("5 close 9", KLRCache.db . " " . Calls())
	Same("Semantic media cache upgrade has an unretired candidate.", Upgrade(true))
	Same("5 ", KLRCache.db . " " . Calls(), "no other copy is made")
}

Child_RunCases(Reset, Case_GoesThrough, Case_NoCopy, Case_Refused, Case_StaysOpen)
