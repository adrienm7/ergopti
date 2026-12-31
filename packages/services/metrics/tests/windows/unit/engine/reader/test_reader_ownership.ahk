; tests/unit/metrics/engine/reader/test_reader_ownership.ahk

; ==============================================================================
; MODULE: Reader Store Ownership Tests
; DESCRIPTION:
; Who holds the dashboard's store and when its image is saved: publishing a new
; one, giving one up, saving now, later or never, and upgrading an older one.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk

; A store of the shared schema holding Chars characters of one app day.
_KOW_Store(Chars := 5) {
	Db := ReaderStore_Open()
	AssertTrue(KLR_LoadSchema(Db))
	ReaderStore_Put(Db, "agg_app_day", "device_id", "pc", "date", "2026-03-04", "app", "a.exe", "chars", Chars)
	return Db
}





; =============================
; =============================
; ======= 1/ The handle =======
; =============================
; =============================

_KOW_Publish(Home) {
	Path := Home.Root . "old.sqlite"
	KLRCache.db := SQLite_Open(Path), SQLite_Exec(KLRCache.db, "CREATE TABLE t(x);")
	KLRCache.readonly := true, KLRCache.pending_snapshots := Map("a", 1)
	New := ReaderStore_Open(), Sizes := Map("a", 1), Snapshots := Map("a", 2)
	Previous := Critical("Off")
	try {
		KLR_PublishCandidate(New, Sizes, Snapshots)
		AssertEqual(0, A_IsCritical, "a caller that may be interrupted still may")
		Critical(50)
		KLR_PublishCandidate(New, Sizes, Snapshots)
		AssertEqual(50, A_IsCritical, "and one that may not still may not")
	} finally Critical(Previous)
	AssertEqual("1 0 1 1 0", (KLRCache.db = New) . " " . KLRCache.readonly . " " . (KLRCache.last_sizes == Sizes) . " " . (KLRCache.ledger_snapshots == Snapshots) . " " . KLRCache.pending_snapshots.Count)
	FileDelete(Path)
	AssertFalse(FileExist(Path), "the store it replaces is closed")
	AssertEqual("7", ReaderLedger_Read(New, "SELECT 7;"), "publishing it again does not close it")
}
Test("Reader store: a new one takes over whole (store-publish)", ReaderHome_Run.Bind(_KOW_Publish))

_KOW_Release(Home) {
	Old := ReaderStore_Open()
	KLRCache.db := Old
	Candidate(Name) {
		Db := SQLite_Open(Home.Root . Name)
		SQLite_Exec(Db, "CREATE TABLE t(x);")
		return Db
	}
	Closed(Name) {
		FileDelete(Home.Root . Name)
		return FileExist(Home.Root . Name) ? "open" : "closed"
	}
	AssertEqual("1 closed", (KLR_ReleaseCandidate(Candidate("a")) = Old) . " " . Closed("a"), "the driver keeps the last good store")
	AssertEqual("1 1", (KLR_ReleaseCandidate(0) = Old) . " " . (KLR_ReleaseCandidate(Old) = Old))
	AssertEqual("7", ReaderLedger_Read(Old, "SELECT 7;"))
	KLRCache.disposable := true
	AssertEqual("0 closed 0", KLR_ReleaseCandidate(Candidate("b")) . " " . Closed("b") . " " . KLRCache.db, "a worker has nothing left to show")
	KLRCache.disposable := true, KLRCache.db := ReaderStore_Open()
	AssertEqual("0 0", KLR_ReleaseCandidate(KLRCache.db) . " " . KLRCache.db)
}
Test("Reader store: a failed refresh is given up (store-release)", ReaderHome_Run.Bind(_KOW_Release))

_KOW_Candidates(Home) {
	Cache(Db) => ReaderLedger_Read(Db, "PRAGMA cache_size;")
	Db := KLR_OpenCandidate()
	try AssertTrue(Cache(Db) != -KLReadConst.WORKER_PAGE_CACHE_KIB)
	finally SQLite_Close(Db)
	KLRCache.disposable := true
	Db := KLR_OpenCandidate()
	try AssertEqual(-KLReadConst.WORKER_PAGE_CACHE_KIB, Cache(Db), "a worker's store is bounded in memory")
	finally SQLite_Close(Db)
	Source := _KOW_Store(9), Copy := 0
	try {
		Copy := KLR_CloneCandidate(Source)
		SQLite_Exec(Copy, "UPDATE agg_app_day SET chars=1;")
		AssertEqual("9 1", ReaderHome_Chars(Source) . " " . ReaderHome_Chars(Copy))
	} finally SQLite_Close(Source), SQLite_Close(Copy)
}
Test("Reader store: a refresh writes to a copy of its own (store-candidates)", ReaderHome_Run.Bind(_KOW_Candidates))





; ==================================
; ==================================
; ======= 2/ Saving an image =======
; ==================================
; ==================================

_KOW_SaveDue() {
	Hour := KLR_CACHE_MIN_SAVE_INTERVAL_S, Bytes := KLR_CACHE_MAX_UNSAVED_BYTES
	Now := "20260304120000"
	Due(SavedAt, Unsaved := 0) => KLR_CacheSaveDue(SavedAt, Now, Unsaved)
	AssertEqual("1 1", Due("") . " " . Due("not a time"), "an image never saved is due")
	AssertEqual("0 0 1", Due(Now) . " " . Due(DateAdd(Now, 1 - Hour, "Seconds")) . " " . Due(DateAdd(Now, -Hour, "Seconds")))
	AssertEqual("1", Due(DateAdd(Now, 1, "Seconds")), "one saved in the future is not trusted")
	AssertEqual("0 1", Due(Now, Bytes - 1) . " " . Due(Now, Bytes), "much unsaved history is due at once")
}
Test("Reader store: its image is saved every hour, or after much typing (store-save-due)", _KOW_SaveDue)

; A worker's store with nothing saved yet.
_KOW_Worker(Home, Chars := 5) {
	KLR_ResetCache()
	Consumed := ReaderHome_Consumed(Home)
	KLRCache.db := _KOW_Store(Chars), KLRCache.disposable := true
	KLRCache.last_sizes := Consumed.Sizes, KLRCache.ledger_snapshots := Consumed.Snapshots
}

_KOW_Saves(Home) {
	Ledger := ReaderHome_Ledger(Home, "pc")
	Path := KLR_CachePath(Home.Root), Checkpoint := KLR_RebuildCheckpointPath(Home.Root)
	Save(Args*) => KLR_CacheSaveIfOwned(Home.Root, Home.Log, Args*) . " " . (FSExists(Path) ? 1 : 0)
	AssertEqual("0 0", Save(), "nothing to save")
	_KOW_Worker(Home), KLRCache.disposable := false
	AssertEqual("0 0", Save(), "the driver saves nothing")
	KLRCache.disposable := true, KLRCache.readonly := true
	AssertEqual("0 0", Save(), "nor a worker that only reads")
	KLRCache.readonly := false
	DirCreate(Home.Root . "cache"), FileAppend("x", Checkpoint)
	Before := A_Now
	AssertEqual("1 1", Save())
	AssertTrue(KLRCache.saved_at >= Before && KLRCache.saved_at <= A_Now)
	AssertEqual(_WKB_Text(KLRCache.last_sizes) . " 0 1", _WKB_Text(KLRCache.saved_sizes) . " " . (KLRCache.saved_sizes == KLRCache.last_sizes) . " " . FSExists(Checkpoint))
	AssertEqual("0 1", Save(true) . "", "an image just saved is not saved again")
	AssertTrue(FSExists(Checkpoint), "so its checkpoint stays")
	KLRCache.saved_at := ""
	AssertEqual("1 1 0", Save(true) . " " . FSExists(Checkpoint), "a saved image replaces its checkpoint")
	KLRCache.saved_at := "", KLRCache.saved_sizes := Map(), KLRCache.ledger_snapshots := Map()
	AssertEqual("0  0", _KLR_CacheSaveNow(Home.Root, Home.Log, false) . " " . KLRCache.saved_at . " " . KLRCache.saved_sizes.Count, "a refused save is not one")
}
Test("Reader store: only the worker that made it saves its image (store-saves)", ReaderHome_Run.Bind(_KOW_Saves))

_KOW_Deferred(Home) {
	ReaderHome_Ledger(Home, "pc")
	Path := KLR_CachePath(Home.Root), Checkpoint := KLR_RebuildCheckpointPath(Home.Root)
	_KOW_Worker(Home), KLRCache.defer_saves := true
	AssertEqual("0 0", KLR_CacheCommitDeferredSave() . " " . KLR_CacheDropDeferredSave(), "nothing was asked")
	AssertEqual("0 0", KLR_CacheSaveIfOwned(Home.Root, Home.Log) . " " . FSExists(Path), "a save waits for the end of the read")
	AssertEqual("{checkpoint:0 log:" . Home.Log . " md:" . Home.Root . "}", _WKB_Text(KLRCache.deferred_save))
	KLR_CacheSaveIfOwned(Home.Root, Home.Log, true), KLR_CacheSaveIfOwned(Home.Root, Home.Log)
	AssertEqual(1, KLRCache.deferred_save["checkpoint"], "a finished rebuild is not forgotten by a later save")
	AssertEqual("1 0 0 0", KLR_CacheDropDeferredSave() . " " . KLRCache.deferred_save . " " . KLR_CacheCommitDeferredSave() . " " . FSExists(Path), "an incomplete read saves nothing")
	KLR_CacheSaveIfOwned(Home.Root, Home.Log, true)
	DirCreate(Home.Root . "cache"), FileAppend("x", Checkpoint)
	AssertEqual("1 1 0 0", KLR_CacheCommitDeferredSave() . " " . FSExists(Path) . " " . FSExists(Checkpoint) . " " . KLRCache.deferred_save)
	for Field, Value in Map("disposable", false, "readonly", true) {
		KLRCache.saved_at := "", KLR_CacheSaveIfOwned(Home.Root, Home.Log)
		Saved := KLRCache.%Field%, KLRCache.%Field% := Value
		AssertEqual("0 0", KLR_CacheCommitDeferredSave() . " " . KLRCache.deferred_save, "a store that changed hands is not saved")
		KLRCache.%Field% := Saved
	}
	KLR_CacheSaveIfOwned(Home.Root, Home.Log)
	SQLite_Close(KLRCache.db), KLRCache.db := 0
	AssertEqual(0, KLR_CacheCommitDeferredSave())
}
Test("Reader store: a save asked for during a read waits for its end (store-deferred)", ReaderHome_Run.Bind(_KOW_Deferred))





; =================================
; =================================
; ======= 3/ An older store =======
; =================================
; =================================

_KOW_Upgrade(Home) {
	KLRCache.db := Old := _KOW_Store(5)
	AssertEqual("1 1", KLR_UpgradeMediaCache() . " " . (KLRCache.db = Old), "a store of today stays")
	for Sql in ["DROP TABLE ngram_media_keys;", "DROP TABLE agg_app_day_media_hold;", "DROP TRIGGER metrics_purge_timed_guard_roi;DROP TRIGGER metrics_purge_timed_apply;ALTER TABLE events_roi DROP COLUMN utc_offset_min;"] {
		KLR_ResetCache()
		KLRCache.db := Old := _KOW_Store(5)
		AssertTrue(SQLite_Exec(Old, Sql))
		Sizes := KLRCache.last_sizes := Map("a", 1), KLRCache.ledger_snapshots := Map("a", Map("size", 1))
		AssertEqual("Error: Semantic media cache schema installation failed.", ReaderLedger_Refusal(() => KLR_UpgradeMediaCache((*) => false)))
		AssertEqual("Error: Semantic media cache schema installation is incomplete.", ReaderLedger_Refusal(() => KLR_UpgradeMediaCache((*) => true)))
		AssertEqual("1 1", (KLRCache.db = Old) . " " . (KLRCache.last_sizes == Sizes), "a failed upgrade changes nothing")
		AssertEqual("1 0 5", KLR_UpgradeMediaCache() . " " . (KLRCache.db = Old) . " " . ReaderHome_Chars(KLRCache.db), Sql)
		AssertEqual("2 0 {a:1} {a:{size:1}}", ReaderLedger_Read(KLRCache.db, "SELECT COUNT(*) FROM sqlite_master WHERE name IN ('ngram_media_keys','agg_app_day_media_hold');") . " "
			. KLR_UtcOffsetMissing(KLRCache.db).Length . " " . _WKB_Text(KLRCache.last_sizes) . " " . _WKB_Text(KLRCache.ledger_snapshots))
	}
}
Test("Reader store: an older one is upgraded on a copy (store-upgrade)", ReaderHome_Run.Bind(_KOW_Upgrade))
