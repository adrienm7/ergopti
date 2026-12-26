; tests/unit/metrics/engine/reader_edges/test_cache_edges.ahk

; ==============================================================================
; MODULE: Reader Image Edge Tests
; DESCRIPTION:
; The exact limits of the reader image: when a save is due, a peer that
; publishes at the last moment, left-over typed text that cannot be dropped,
; and what is refused only when a file or a database fails.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_store.ahk
#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Reader image edges: a refused copy, table or guard is no image (cache-edge-refusals)",
	ChildCases_Run.Bind("reader\cache_failure_body.ahk", 8))





; =======================
; =======================
; ======= 1/ Save =======
; =======================
; =======================

_RXC_Due() {
	Now := "20260304120000"
	Due(Seconds, Bytes) => KLR_CacheSaveDue(DateAdd(Now, -Seconds, "Seconds"), Now, Bytes)
	AssertEqual("0 1", Due(3599, 0) . " " . Due(3600, 0), "an image is saved again after an hour")
	AssertEqual("0 1", Due(0, 4194303) . " " . Due(0, 4194304), "or once four mebibytes are waiting")
}
Test("Reader image edges: a save is due after an hour or four mebibytes (cache-edge-due)", _RXC_Due)

; The milliseconds the last line of the reader's file tells.
_RXC_Told(Home) {
	Told := RegExMatch(FileRead(Home.Log, "UTF-8"), "(\d+)ms\.?\R*$", &Found) ? Integer(Found[1]) : -1
	FileDelete(Home.Log)
	return Told
}

_RXC_Elapsed(Home) {
	ReaderHome_Ledger(Home, "pc")
	Consumed := ReaderHome_Consumed(Home)
	Db := ReaderStore_Open()
	try {
		AssertTrue(KLR_LoadSchema(Db))
		Before := A_TickCount
		AssertEqual(1, KLR_CacheSave(Db, Consumed.Sizes, Home.Root, Home.Log, Consumed.Snapshots))
		Whole := A_TickCount - Before, Told := _RXC_Told(Home)
		AssertTrue(Told >= 0 && Told <= Whole, "a save tells its own time: " . Told . " of " . Whole)
	} finally SQLite_Close(Db)
	Before := A_TickCount
	AssertEqual(1, KLR_CacheAttach(Home.Root, Home.Log))
	Whole := A_TickCount - Before, Told := _RXC_Told(Home)
	AssertTrue(Told >= 0 && Told <= Whole, "so does a read: " . Told . " of " . Whole)
}
Test("Reader image edges: the time told is the time taken (cache-edge-elapsed)", ReaderHome_Run.Bind(_RXC_Elapsed))

_RXC_Guarded(Home) {
	Db := ReaderStore_Open()
	try {
		AssertTrue(KLR_LoadSchema(Db))
		ReaderStore_ForgetLines(Home.Lines)
		AssertEqual("0 0  0", _KLR_CacheSaveGuarded(0, Map(), Home.Root, Home.Log, Map()) . " " . _KLR_CacheSaveGuarded(Db, Map(), Home.Root, Home.Log, Map("x", 1))
			. " " . ReaderHome_Said(Home) . " " . Home.Lines.Length, "an incomplete store is not even looked at")
		AssertEqual("1 1", _KLR_CacheSaveGuarded(Db, Map(), Home.Root, Home.Log, Map()) . " " . FSExists(KLR_CachePath(Home.Root)), "a save makes the folder it lacks")
	} finally SQLite_Close(Db)
}
Test("Reader image edges: a save checks its store, then makes its folder (cache-edge-guarded)", ReaderHome_Run.Bind(_RXC_Guarded))





; =======================
; =======================
; ======= 2/ Read =======
; =======================
; =======================

_RXC_Outdated(Home) {
	Path := ReaderHome_Image(Home, 7, "UPDATE klr_cache_meta SET value='20' WHERE key='format_version';")
	Stage := Path . ".stage.4294967295.5"
	FileCopy(Path, Stage)
	AssertEqual("0 0", KLR_CacheAttach(Home.Root, Home.Log) . " " . FSExists(Path), "nobody has to watch a refusal")
	AssertEqual(0, FSExists(Stage), "a read first removes what a dead writer left")
	AssertEqual(1, _KLR_CacheRetireUpgradedImage(Home.Root, Home.Log, Map()), "nor a retirement")
}
Test("Reader image edges: a refusal needs no witness (cache-edge-outdated)", ReaderHome_Run.Bind(_RXC_Outdated))

_RXC_LatePeer(Home) {
	Path := ReaderHome_Image(Home, 7, "UPDATE klr_cache_meta SET value='15' WHERE key='format_version';")
	AssertEqual(0, KLR_CacheAttach(Home.Root, Home.Log, () => ReaderHome_Image(Home, 9)))
	AssertEqual("KLR cache rejected: format '15'|KLR cache could not be discarded", ReaderHome_Said(Home))
	AssertFalse(FileExist(Path . "*.bak"), "the new image is not put aside as the old one")
	Db := SQLite_Open(Path, SQLiteConst.OPEN_RO)
	try AssertEqual(9, ReaderHome_Chars(Db), "it stays where it was published")
	finally SQLite_Close(Db)
}
Test("Reader image edges: an image published during a refusal stays (cache-edge-late-peer)", ReaderHome_Run.Bind(_RXC_LatePeer))

_RXC_StubbornText(Home) {
	for Sql in ["CREATE VIEW klr_reader_typing_payload AS SELECT 1;",
		"CREATE TABLE klr_reader_typing_payload(x);CREATE TRIGGER klr_reader_typing_payload AFTER INSERT ON agg_app_day BEGIN SELECT 1; END;"] {
		Path := ReaderHome_Image(Home, 7, Sql)
		ReaderStore_ForgetLines(Home.Lines)
		AssertEqual("0 0 0", KLR_CacheAttach(Home.Root, Home.Log) . " " . KLRCache.db . " " . FSExists(Path), "an image that keeps its typed text goes")
		AssertContains(Home.Lines[Home.Lines.Length], "[ERROR] [KLReader] Metrics cache upgrade could not drop the durable typing payload; rebuilding.")
	}
}
Test("Reader image edges: typed text that cannot be dropped costs the image (cache-edge-stubborn-text)", ReaderHome_Run.Bind(_RXC_StubbornText))

_RXC_Days() {
	Days(Sql) => _WKB_Text(KLR_CacheAffectedDates(Map("a", Map("sql", Sql))))
	AssertEqual("[2026-03-04]", Days("'2026-03-04'"), "a day may be the very first text of a tail")
	AssertEqual("[2026-03-04]", Days("'2026-03-04'2026-03-05'"), "a quote that ends a day opens no other")
}
Test("Reader image edges: a tail's first day counts (cache-edge-days)", _RXC_Days)
