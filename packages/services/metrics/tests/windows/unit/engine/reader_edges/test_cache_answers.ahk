; tests/unit/metrics/engine/reader_edges/test_cache_answers.ahk

; ==============================================================================
; MODULE: Reader Image Answers Tests
; DESCRIPTION:
; What the saved image's steps answer when the disk or the image does not: the
; image kept, the one republished, and a ledger that no longer is what it was.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk
#Include %A_ScriptDir%/support/metrics/stand_ins.ahk





; ===================================
; ===================================
; ======= 1/ The image itself =======
; ===================================
; ===================================

_RQI_Images(Home) {
	KLRCache.disposable := true, KLRCache.saved_at := ""
	Asked := 0
	AssertEqual(1, StandIns_Run([KLR_CacheSave, (*) => 1, KLR_CacheDiscard, (*) => (++Asked, 1)], () => _KLR_CacheRetireUpgradedImage(Home.Root, Home.Log, Map())),
		"an image republished clean is no longer the old one")
	AssertEqual("0 14", Asked . " " . StrLen(KLRCache.saved_at), "nothing is removed, and the save is dated")
	AssertEqual("0 0", StandIns_Run([SQLite_Open, (*) => 0, SQLite_Query, (*) => (++Asked, [])], () => _KLR_CacheStageIsOwned(Home.Root . "none")) . " " . Asked,
		"a stage that does not open is asked nothing")
	Save(Retain) => StandIns_Run([KLR_CacheEnsureDir, (*) => true, FSOpenExclusiveGuard, (*) => 3, FSCloseExclusiveGuard, (*) => true,
		_KLR_CacheMustRetainPeer, (*) => Retain, _KLR_CacheSaveGuarded, (*) => 1], () => KLR_CacheSave(7, Map(), Home.Root, Home.Log, Map()))
	AssertEqual("0 1", Save(true) . " " . Save(false), "a newer image of another worker is kept")
	Retains(Exists) => StandIns_Run([FSExists, (*) => Exists, SQLite_Open, (*) => 0], () => _KLR_CacheMustRetainPeer(Map(), Map(), Home.Root, Home.Log))
	AssertEqual("0 1", Retains(false) . " " . Retains(true), "one that cannot be compared is kept")
}
Test("Reader image answers: an image is replaced only for a better one (cache-answers-images)", ReaderLedger_Build.Bind(_RQI_Images))





_RQI_Opened(Home) {
	Asked := "", KLRCache.disposable := true
	Known := Map("format_version", KLR_CACHE_FORMAT_VERSION, "walker_timings", KL_JsonEncode(KLW_TimingValues()), "saved_at", "then", "unread_with", "")
	Attach(Handle) => (Asked := "", StandIns_Run([KLR_CacheReapStages, (*) => 0, FSExists, (*) => true, KLR_LedgerSnapshot, (*) => Map(), SQLite_Open, (*) => Handle,
		KLR_CacheDiscard, (*) => Asked .= " removed", SQLite_Close, (Db) => Asked .= Db ? " closed " . Db : "", _KLR_CacheMetaValue, (Db, Key) => Known[Key],
		_KLR_CacheHasDurableTypingPayload, (*) => false, SQLite_Query, (*) => [], _KLR_CacheCoversEveryLedger, (*) => true],
		() => KLR_CacheAttach(Home.Root, Home.Log)) . Asked)
	AssertEqual("0 removed", Attach(0), "an image that does not open is removed")
	AssertEqual("1", Attach(8), "one that is used stays open")
	AssertEqual("8 then", KLRCache.db . " " . KLRCache.saved_at)
	KLRCache.db := 0, ReaderHome_Said(Home)
	Saved := StandIns_Run([SQLite_Open, (*) => 8, SQLite_BackupInto, (*) => true, KLR_CacheEnsureTables, (*) => true, SQLite_Exec, (*) => false, SQLite_Close, (*) => 0,
		_KLR_CacheHasDurableTypingPayload, (*) => false], () => _KLR_CacheSaveGuarded(7, Map(), Home.Root, Home.Log, Map()))
	AssertEqual("0 KLR cache save failed: state write", Saved . " " . ReaderHome_Said(Home), "one whose state cannot be written is not saved")
}
Test("Reader image answers: an image that is used stays open (cache-answers-opened)", ReaderLedger_Build.Bind(_RQI_Opened))





; ==============================
; ==============================
; ======= 2/ Its ledgers =======
; ==============================
; ==============================

_RQI_Ledgers(Home) {
	Looked := ""
	Valid(Row, Seen) => StandIns_Run([_KLR_LedgerAttributes, (Path) => (Looked .= "<" . Path . ">", Seen ? 0x20 : -1), KLR_LedgerSnapshot, (*) => Seen],
		() => _KLR_CacheLedgerStillValid(Row, Home.Log))
	AssertEqual("0 <>", Valid(Map("end_offset", 1, "size", 1), 0) . " " . Looked, "a row without a path has no ledger")
	AssertEqual("0 0", Valid(Map("size", 1), 0) . " " . Valid(Map("end_offset", 0), 0), "nor has one without an offset or a size")
	AssertEqual("KLRLedgerSnapshotError: Metrics ledger identity could not be observed.",
		ReaderLedger_Refusal(() => Valid(Map("end_offset", 1, "size", 1, "path", "one"), Map())), "a ledger that says nothing proves nothing")
}
Test("Reader image answers: a ledger must still be the one that was read (cache-answers-ledgers)", ReaderLedger_Build.Bind(_RQI_Ledgers))
