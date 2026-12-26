; tests/unit/metrics/engine/reader/test_cache_attach.ahk

; ==============================================================================
; MODULE: Reader Image Reuse Tests
; DESCRIPTION:
; When the next read starts from the saved image, what it then holds, and what
; happens to an image that is refused, upgraded or only unreadable for now.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_store.ahk

; What a refused read leaves: its answer, the state it holds and the image.
_KCA_Refused(Home, Seam := 0) {
	Answer := KLR_CacheAttach(Home.Root, Home.Log, Seam)
	return Answer . " " . KLRCache.db . " " . (FSExists(KLR_CachePath(Home.Root)) ? "kept" : "gone")
}





; ======================
; ======================
; ======= 1/ Use =======
; ======================
; ======================

_KCA_Resident(Home) {
	AssertEqual("0 0 gone", _KCA_Refused(Home), "without an image there is nothing to reuse")
	AssertEqual("", ReaderHome_Said(Home))
	Ledger := ReaderHome_Ledger(Home, "pc")
	Path := ReaderHome_Image(Home, 7, "UPDATE klr_cache_meta SET value='20260304101112' WHERE key='saved_at';")
	KLRCache.pending_snapshots := Map("old", 1), KLRCache.unread := true
	Called := 0
	AssertEqual(1, KLR_CacheAttach(Home.Root, Home.Log, () => Called += 1))
	AssertEqual("7 0 0 20260304101112 0 0", ReaderHome_Chars(KLRCache.db) . " " . KLRCache.readonly . " " . KLRCache.unread . " "
		. KLRCache.saved_at . " " . KLRCache.pending_snapshots.Count . " " . Called)
	Size := FileGetSize(Ledger)
	AssertEqual("{" . Ledger . ":" . Size . "}", _WKB_Text(KLRCache.last_sizes))
	AssertEqual(_WKB_Text(KLRCache.last_sizes), _WKB_Text(KLRCache.saved_sizes))
	AssertFalse(KLRCache.last_sizes == KLRCache.saved_sizes, "what is read later does not change what was saved")
	AssertEqual(_WKB_Text(Map(Ledger, KLR_LedgerSnapshot(Ledger))), _WKB_Text(KLRCache.ledger_snapshots))
	AssertEqual("KLR cache attached with 1 ledger(s), readonly=0 in Nms.", ReaderHome_Said(Home))
	AssertTrue(SQLite_Exec(KLRCache.db, "UPDATE agg_app_day SET chars=8;"), "the driver writes to its own copy")
	FileDelete(Path)
	AssertFalse(FileExist(Path), "and holds no file open")
}
Test("Reader image: the driver starts from a private copy of it (cache-attach-resident)", ReaderHome_Run.Bind(_KCA_Resident))

_KCA_Worker(Home) {
	ReaderHome_Ledger(Home, "pc")
	ReaderHome_Image(Home, 7)
	KLRCache.disposable := true
	AssertEqual(1, KLR_CacheAttach(Home.Root, Home.Log))
	AssertEqual("7 1", ReaderHome_Chars(KLRCache.db) . " " . KLRCache.readonly)
	AssertFalse(SQLite_Exec(KLRCache.db, "UPDATE agg_app_day SET chars=8;"), "a worker only reads the shared image")
	AssertEqual("KLR cache attached with 1 ledger(s), readonly=1 in Nms.", ReaderHome_Said(Home))
}
Test("Reader image: a worker reads the shared file itself (cache-attach-worker)", ReaderHome_Run.Bind(_KCA_Worker))

_KCA_SealedRows(Home) {
	global KL_VAULT_Known
	Saved := KL_VAULT_Known
	try {
		KL_VAULT_Known := Map("a", 1)
		ReaderHome_Image(Home, 7, "UPDATE klr_cache_meta SET value='keys:a' WHERE key='unread_with';")
		AssertEqual(1, KLR_CacheAttach(Home.Root, Home.Log))
		AssertEqual(1, KLRCache.unread, "the image says it leaves sealed rows out")
		KLR_ResetCache(), ReaderHome_Said(Home)
		KL_VAULT_Known := Map("a", 1, "b", 1)
		AssertEqual("0 0 gone", _KCA_Refused(Home), "a key added since may open them")
		AssertEqual("KLR cache rejected: a key was added since it left sealed rows out|KLR cache discarded", ReaderHome_Said(Home))
	} finally KL_VAULT_Known := Saved
}
Test("Reader image: one that left sealed rows out is good until a key is added (cache-attach-sealed)",
	ReaderHome_Run.Bind(_KCA_SealedRows))





; ===========================
; ===========================
; ======= 2/ Refusals =======
; ===========================
; ===========================

_KCA_Rejected(Home) {
	Ledger := ReaderHome_Name(Home, ReaderHome_Ledger(Home, "pc"))
	for Sample in [["UPDATE klr_cache_meta SET value='20' WHERE key='format_version';", "KLR cache rejected: format '20'"],
		["DELETE FROM klr_cache_meta WHERE key='format_version';", "KLR cache rejected: format ''"],
		["UPDATE klr_cache_meta SET value='[1,2,3,4,5,6]' WHERE key='walker_timings';", "KLR cache rejected: walker timing configuration changed or missing"],
		["DELETE FROM klr_cache_meta WHERE key='walker_timings';", "KLR cache rejected: walker timing configuration changed or missing"],
		["UPDATE klr_cache_ledger SET index_low=index_low+1;", "KLR cache rejected: ledger replaced " . Ledger],
		["DELETE FROM klr_cache_ledger;", "KLR cache rejected: new ledger " . Ledger]] {
		ReaderHome_Image(Home, 7, Sample[1])
		Called := 0
		AssertEqual("0 0 gone", _KCA_Refused(Home, () => Called += 1))
		AssertEqual(Sample[2] . "|KLR cache discarded 1", ReaderHome_Said(Home) . " " . Called)
		AssertEqual("00", KLRCache.saved_at . KLRCache.last_sizes.Count . KLRCache.saved_sizes.Count, "a refused image leaves no state")
	}
	AssertEqual(0, Home.Lines.Length, "an outdated image is no error")
}
Test("Reader image: an outdated one is refused, named and removed (cache-attach-rejected)", ReaderHome_Run.Bind(_KCA_Rejected))

_KCA_Damaged(Home) {
	ReaderHome_Ledger(Home, "pc")
	for Damage in ["DROP TABLE klr_cache_meta;", "DROP TABLE klr_cache_ledger;", ""] {
		Path := ReaderHome_Image(Home, 7, Damage)
		if Damage = "" {
			FileDelete(Path)
			loop 100
				FileAppend("this is no database at all ", Path)
		}
		ReaderStore_ForgetLines(Home.Lines)
		AssertEqual("0 0 gone", _KCA_Refused(Home))
		AssertEqual(1, Home.Lines.Length)
		AssertContains(Home.Lines[1], "[ERROR] [KLReader] Metrics cache read failed: SQLite query ")
		AssertContains(Home.Lines[1], "Rebuilding the rejected image.")
	}
}
Test("Reader image: a damaged one is removed with an error (cache-attach-damaged)", ReaderHome_Run.Bind(_KCA_Damaged))

_KCA_NotNow(Home) {
	Ledger := ReaderHome_Ledger(Home, "pc")
	Path := ReaderHome_Image(Home, 7)
	Expect(Needle) {
		ReaderStore_ForgetLines(Home.Lines)
		AssertEqual("0 0 kept", _KCA_Refused(Home), "an image that cannot be judged now is kept")
		AssertEqual(1, JoinedCount(Needle), "it is told: " . Needle)
		ReaderHome_Said(Home)
	}
	JoinedCount(Needle) {
		Count := 0
		for Line in Home.Lines
			Count += InStr(Line, "[ERROR] [KLReader] " . Needle, true) ? 1 : 0
		return Count
	}
	Writer := SQLite_Open(Path)
	try {
		AssertTrue(SQLite_Exec(Writer, "BEGIN EXCLUSIVE;"))
		Expect("Metrics cache read failed: SQLite query")
		AssertContains(Home.Lines[Home.Lines.Length], "Retaining the unadmitted image.")
	} finally SQLite_Close(Writer)
	Guard := FSOpenExclusiveGuard(Ledger)
	try Expect("Metrics cache source snapshot failed: Metrics ledger identity could not be observed. Retaining the image.")
	finally FSCloseExclusiveGuard(Guard)
	DirCreate(Home.Root . "by_device\broken\data.sql")
	Expect("Metrics cache source discovery failed: ")
	DirDelete(Home.Root . "by_device\broken", true)
	Guard := FSOpenExclusiveGuard(Path)
	try {
		Called := 0
		AssertEqual("0 0 kept", _KCA_Refused(Home, () => Called += 1))
		AssertEqual("KLR cache rejected: unreadable image|KLR cache could not be discarded 1", ReaderHome_Said(Home) . " " . Called)
	} finally FSCloseExclusiveGuard(Guard)
	AssertEqual(1, KLR_CacheAttach(Home.Root, Home.Log), "the next read reuses it")
}
Test("Reader image: one that cannot be judged now is kept (cache-attach-not-now)", ReaderHome_Run.Bind(_KCA_NotNow))

_KCA_OldKeys(Home) {
	Old := "UPDATE klr_cache_meta SET value='15' WHERE key='format_version';"
	Path := ReaderHome_Image(Home, 7, Old)
	Backup := Path . ".pre-ngram-encoding-2.bak"
	AssertEqual("0 0 gone", _KCA_Refused(Home))
	AssertEqual("KLR cache rejected: format '15'|KLR cache kept as the pre-encoding backup", ReaderHome_Said(Home))
	AssertContains(Home.Lines[1], "[INFO] [KLReader] Metrics image kept as " . Backup . " before the n-gram keys are rebuilt.")
	ReaderHome_Image(Home, 9, Old)
	AssertEqual("0 0 gone", _KCA_Refused(Home), "a second old image is not needed")
	AssertEqual("KLR cache rejected: format '15'|KLR cache discarded", ReaderHome_Said(Home))
	Db := SQLite_Open(Backup, SQLiteConst.OPEN_RO)
	try AssertEqual(7, ReaderHome_Chars(Db), "the first backup stays")
	finally SQLite_Close(Db)
}
Test("Reader image: the last one with the old keys is kept aside once (cache-attach-old-keys)", ReaderHome_Run.Bind(_KCA_OldKeys))





; ===========================
; ===========================
; ======= 3/ Upgrades =======
; ===========================
; ===========================

global _KCA_PAYLOAD := "CREATE TABLE KLR_Reader_Typing_Payload(x);"
global _KCA_UPGRADED := "KLR cache upgraded: durable ordered typing payload dropped"

_KCA_HasPayload(Path) {
	Db := SQLite_Open(Path, SQLiteConst.OPEN_RO)
	try return _KLR_CacheHasDurableTypingPayload(Db)
	finally SQLite_Close(Db)
}

_KCA_UpgradeResident(Home) {
	Path := ReaderHome_Image(Home, 7, _KCA_PAYLOAD)
	AssertEqual(1, _KCA_HasPayload(Path))
	Called := 0
	AssertEqual(1, KLR_CacheAttach(Home.Root, Home.Log, () => Called += 1))
	AssertEqual("7 0 0 0 1", ReaderHome_Chars(KLRCache.db) . " " . _KLR_CacheHasDurableTypingPayload(KLRCache.db) . " " . KLRCache.readonly
		. " " . FSExists(Path) . " " . Called, "the typed text leaves the copy, and the file that held it goes")
	AssertEqual(_KCA_UPGRADED . "|KLR cache discarded|KLR cache attached with 0 ledger(s), readonly=0 in Nms.", ReaderHome_Said(Home))
	AssertContains(Home.Lines[1], "[INFO] [KLReader] Metrics cache upgraded in place: a leftover typing payload table was dropped.")
	AssertEqual(1, Home.Lines.Length)
}
Test("Reader image: the driver drops left-over typed text and its file (cache-upgrade-resident)", ReaderHome_Run.Bind(_KCA_UpgradeResident))

_KCA_UpgradeWorker(Home) {
	Path := ReaderHome_Image(Home, 7, _KCA_PAYLOAD . "UPDATE klr_cache_meta SET value='20200101000000' WHERE key='saved_at';")
	KLRCache.disposable := true
	AssertEqual(1, KLR_CacheAttach(Home.Root, Home.Log))
	AssertEqual("7 0 1 0", ReaderHome_Chars(KLRCache.db) . " " . KLRCache.readonly . " " . FSExists(Path) . " " . _KCA_HasPayload(Path),
		"a worker publishes the cleaned image at once")
	AssertTrue(DateDiff(A_Now, KLRCache.saved_at, "Seconds") < 60, "and counts it as saved now")
	AssertEqual(_KCA_UPGRADED . "|KLR cache saved in Nms|KLR cache attached with 0 ledger(s), readonly=0 in Nms.", ReaderHome_Said(Home))
}
Test("Reader image: a worker publishes the cleaned image at once (cache-upgrade-worker)", ReaderHome_Run.Bind(_KCA_UpgradeWorker))

_KCA_UpgradeRetirement(Home) {
	Path := ReaderHome_Image(Home, 7, _KCA_PAYLOAD)
	Observed := KLR_LedgerSnapshot(Path)
	Retire(Seen, Seam := 0) {
		ReaderStore_ForgetLines(Home.Lines)
		return _KLR_CacheRetireUpgradedImage(Home.Root, Home.Log, Seen, Seam) . " " . FSExists(Path) . " " . Home.Lines.Length
	}
	Reader := FileOpen(Path, "r")
	try AssertEqual("0 1 2", Retire(Observed), "an image in use cannot go")
	finally Reader.Close()
	AssertContains(Home.Lines[2], "[ERROR] [KLReader] Metrics cache upgrade could not retire the image that still holds typing payloads.")
	KLRCache.disposable := true
	AssertEqual("1 0 2", Retire(Observed), "a worker without a store to publish retires the old file")
	AssertContains(Home.Lines[2], "[WARNING] [KLReader] Metrics cache upgrade could not republish the cleaned image; retiring the old one.")
	KLRCache.disposable := false
	AssertEqual("1 0 1", Retire(Observed), "a file already gone is retired")
	ReaderHome_Image(Home, 9)
	AssertEqual("1 1 1", Retire(Observed), "a peer's new image is not the unsafe one")
}
Test("Reader image: an unsafe file is retired or told (cache-upgrade-retirement)", ReaderHome_Run.Bind(_KCA_UpgradeRetirement))
