; tests/fixtures/metrics/reader/cache_failure_body.ahk

; ==============================================================================
; MODULE: Reader Image Failure Child
; DESCRIPTION:
; Runs the reader image alone, its files and its databases stood in for, to
; refuse what a healthy machine never refuses: a private copy, a page copy, the
; image's own tables, the release of the save guard.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/engine/reader/cache.ahk

class SQLiteConst {
	static OPEN_RO := "read", ERROR := 1, CORRUPT := 11, NOTADB := 26
}

class KLRCache {
	static db := 0, disposable := false, unread := false, readonly := false, saved_at := "", last_sizes := Map(), saved_sizes := Map()
	static ledger_snapshots := Map(), pending_snapshots := Map()
}

class KLRLedgerSnapshotError extends Error {
}

class KLRLedgerListingError extends OSError {
}

; The databases a case opened and closed, by handle, and what the store holds.
class Store {
	static opened := [], closed := "", payload := false
}

SQLite_Open(Path, Mode := "write") {
	Store.opened.Push(Path)
	return Child.answers.Get("open", 1) ? Store.opened.Length : 0
}

SQLite_Close(Handle) {
	if Handle
		Store.closed .= Handle . " "
}

SQLite_Query(Db, Sql) {
	if InStr(Sql, "'format_version'")
		return [Map("value", KLR_CACHE_FORMAT_VERSION)]
	if InStr(Sql, "'walker_timings'")
		return [Map("value", "timings")]
	if InStr(Sql, "klr_reader_typing_payload")
		return Store.payload ? [Map("name", "klr_reader_typing_payload")] : []
	return []
}

KLR_OpenCandidate() => Child.answers.Get("candidate", 1) ? SQLite_Open("private copy") : 0
SQLite_Q(Text) => "'" . Text . "'"
SQLite_Exec(Db, Sql) => Called("exec")
SQLite_BackupInto(Target, Source) => Child.answers.Get("copy", 1)
SQLite_LastErrorCode(Db) => 0
KL_JsonEncode(Value) => "timings"
KLW_TimingValues() => []
KL_Vault_KnownIds() => ""
KLR_ListLedgerPaths(Folder) => []
KLR_CopyOffsets(Offsets) => Offsets.Clone()
KLR_LedgerSnapshot(Path) => Map("ok", true)
KLR_LedgerSnapshotIsSame(Left, Right) => true
KLR_PrefetchDebug(Path, Text) => Called(RegExReplace(Text, "\d+ms", "Nms"))
FSExists(Path) => Child.answers.Get("image", 0)
FSWriteCreateDurable(Path, Text) => 1
FSOpenExclusiveGuard(Path) => 1
FSCloseExclusiveGuard(Guard) => Child.answers.Get("release", 1)
FSDelete(Path) => Called("delete", RegExReplace(Path, "\d+", "N"))
FSDeleteVerified(Path, Verify) => Called("delete verified")
FSAtomicMoveReplace(Source, Target) => Called("publish")
DirCreate(Path) => 1
DirExist(Path) => ""

global _STAGE := "delete D:\m\cache\reader.sqlite.stage.N.N"

Reset() {
	Store.opened := [], Store.closed := "", Store.payload := false
	KLRCache.db := 0, KLRCache.disposable := false
}

Save() => KLR_CacheSave(9, Map(), "D:\m\", "log", Map())

; What a refused save did once its stage was open: its lines, and no publication.
RefusedSave() {
	Same(0, Save())
	Same("1 ", Store.closed, "the stage is closed")
	Same(1, RegExMatch(Store.opened[1], "^D:\\m\\cache\\reader\.sqlite\.stage\.\d+\.\d+$"), "a stage has its writer and its instant: " . Store.opened[1])
	Text := Calls()
	Same(0, InStr(Text, "publish"), "nothing is published")
	Same(_STAGE, SubStr(Text, -StrLen(_STAGE)), "the stage goes last")
	return Text
}

Case_SavePageCopy() {
	Child.answers["copy"] := 0
	Same(true, InStr(RefusedSave(), "KLR cache save failed: page copy") > 0)
}

Case_SaveTables() {
	; Only the first statement, the image's own tables, is refused.
	Asked := 0
	Child.answers["exec"] := (*) => ++Asked > 1
	Same(true, InStr(RefusedSave(), "KLR cache save failed: state tables") > 0)
}

Case_SaveOpen() {
	Child.answers["open"] := 0
	Same(0, Save())
	Text := Calls()
	Same(true, InStr(Text, _STAGE . ", KLR cache save failed: staging open") > 0, "what a refused opening left is removed: " . Text)
	Same(0, InStr(Text, "publish"))
}

Case_SaveGuard() {
	Same(1, Save())
	Same("", Logs())
	Child.answers["release"] := 0
	Same(0, Save(), "a guard that stays held is no finished save")
	Same("error KLReader Metrics cache publication guard release failed.", Logs())
}

Attach(Expected, Lines, Closed) {
	Child.answers["image"] := 1
	Same(Expected, KLR_CacheAttach("D:\m\", "log"))
	Same(Lines, Calls())
	Same(Closed, Store.closed, "every database a refusal leaves is closed")
}

Case_AttachPrivateCopy() {
	Attach(1, "KLR cache attached with 0 ledger(s), readonly=0 in Nms.", "1 ")
	Same(2, KLRCache.db, "the driver keeps its own copy")
}

Case_AttachNoCopy() {
	Child.answers["candidate"] := 0
	Attach(0, "KLR cache rejected: no private candidate database", "1 ")
	Same(0, KLRCache.db)
}

Case_AttachPageCopy() {
	Child.answers["copy"] := 0
	Attach(0, "", "2 1 ")
	Same("error KLReader Metrics cache page copy failed; retaining the validated image.", Logs())
}

Case_AttachUpgradeRefused() {
	Store.payload := true
	Child.answers["exec"] := 0
	Attach(0, "exec, delete verified, KLR cache discarded", "2 1 ")
	Same("error KLReader Metrics cache upgrade could not drop the durable typing payload; rebuilding.", Logs())
	Same(0, KLRCache.db)
}

Child_RunCases(Reset, Case_SavePageCopy, Case_SaveTables, Case_SaveOpen, Case_SaveGuard, Case_AttachPrivateCopy, Case_AttachNoCopy,
	Case_AttachPageCopy, Case_AttachUpgradeRefused)
