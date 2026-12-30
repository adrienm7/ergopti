; tests/unit/metrics/engine/reader/test_cache_files.ahk

; ==============================================================================
; MODULE: Reader Image File Tests
; DESCRIPTION:
; Where the reader image lives, when a stored ledger still describes the file on
; disk, which files of the cache folder may be removed, and the days a tail adds.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_store.ahk





; =========================
; =========================
; ======= 1/ Folder =======
; =========================
; =========================

_KCF_Folder(Home) {
	AssertEqual("D:\m\cache\ D:\m\cache\reader.sqlite", KLR_CacheDir("D:\m\") . " " . KLR_CachePath("D:\m\"))
	AssertEqual(1, KLR_CacheEnsureDir(Home.Root))
	Ignore := Home.Root . "cache\.gitignore"
	AssertEqual("# Rebuilt reader projection. Derived from data.sql, never synced.`n*`n", FileRead(Ignore, "UTF-8"),
		"nothing of the folder is ever synced")
	FileDelete(Ignore), FileAppend("mine", Ignore)
	AssertEqual(1, KLR_CacheEnsureDir(Home.Root))
	AssertEqual("mine", FileRead(Ignore), "a rule already there is kept")
	FileAppend("a file", Home.Root . "taken")
	DirCreate(Home.Root . "other"), FileAppend("a file", Home.Root . "other\cache")
	AssertEqual(0, KLR_CacheEnsureDir(Home.Root . "other\"), "a file in place of the folder is told")
}
Test("Reader image: its folder is created with its ignore rule (cache-folder)", ReaderHome_Run.Bind(_KCF_Folder))

_KCF_Meta(Home) {
	global KL_VAULT_Known
	Db := ReaderStore_Open(), Saved := KL_VAULT_Known
	try {
		AssertTrue(KLR_CacheEnsureTables(Db) && KLR_CacheEnsureTables(Db), "the tables are made once")
		AssertEqual("", _KLR_CacheMetaValue(Db, "k"))
		AssertEqual("none", _KLR_CacheMetaValue(Db, "k", "none"), "an absent value is the caller's")
		ReaderStore_Put(Db, "klr_cache_meta", "key", "it's", "value", "v")
		AssertEqual("v", _KLR_CacheMetaValue(Db, "it's", "none"))
		AssertEqual(0, SQLite_Query(Db, "SELECT path,end_offset,volume,index_high,index_low,size,write_high,write_low FROM klr_cache_ledger;").Length)
		KL_VAULT_Known := Map()
		AssertEqual("keys:", _KLR_CacheKeysTried())
		KL_VAULT_Known := Map("b", 1, "a", 1)
		AssertEqual("keys:a,b", _KLR_CacheKeysTried(), "the keys are named in one order")
	} finally {
		KL_VAULT_Known := Saved
		SQLite_Close(Db)
	}
}
Test("Reader image: its own values are read back by name (cache-meta)", ReaderHome_Run.Bind(_KCF_Meta))





; =================================
; =================================
; ======= 2/ Stored ledgers =======
; =================================
; =================================

; The stored row of a ledger, with some of its fields replaced or removed.
_KCF_Row(Path, Changes := unset, Missing := "") {
	Row := KLR_LedgerSnapshot(Path)
	Row["path"] := Path, Row["end_offset"] := Row["size"]
	if IsSet(Changes)
		for Field, Value in Changes
			Row[Field] := Value
	if Missing != ""
		Row.Delete(Missing)
	return Row
}

_KCF_LedgerValid(Home) {
	Path := ReaderHome_Ledger(Home, "pc", "0123456789"), Named := ReaderHome_Name(Home, Path)
	Check(Expected, Reason, Row) {
		AssertEqual(Expected, _KLR_CacheLedgerStillValid(Row, Home.Log), "valid: " . Reason)
		AssertEqual(Reason, ReaderHome_Said(Home))
	}
	Check(1, "", _KCF_Row(Path))
	Check(1, "", _KCF_Row(Path, Map("end_offset", 0)))
	Invalid := "KLR cache rejected: invalid consumed offset"
	for Changes in [Map("end_offset", -1), Map("end_offset", 11), Map("end_offset", "5"), Map("size", "10"), Map("end_offset", 5.0)]
		Check(0, Invalid, _KCF_Row(Path, Changes))
	Check(0, Invalid, _KCF_Row(Path, , "end_offset"))
	Check(0, Invalid, _KCF_Row(Path, Map("end_offset", 0), "size"))
	for Other in ["", Home.Root . "none", Home.Root . "by_device"]
		Check(0, "", _KCF_Row(Path, Map("path", Other)))
	Check(0, "", _KCF_Row(Path, , "path"))
	for Field in ["volume", "index_high", "index_low"] {
		Check(0, "KLR cache rejected: ledger replaced " . Named, _KCF_Row(Path, Map(Field, 987654321)))
		Check(0, "KLR cache rejected: ledger replaced " . Named, _KCF_Row(Path, , Field))
	}
	Check(0, "KLR cache rejected: ledger shrank " . Named, _KCF_Row(Path, Map("size", 20, "end_offset", 11)))
	Check(1, "", _KCF_Row(Path, Map("size", 20, "end_offset", 10)))
	Check(0, "KLR cache rejected: ledger changed without growth " . Named, _KCF_Row(Path, Map("write_low", 1)))
	Check(0, "KLR cache rejected: ledger changed without growth " . Named, _KCF_Row(Path, Map("write_high", 1)))
	Shorter := ReaderHome_Shorter(Path, 9), Shorter["end_offset"] := 9
	Check(1, "", _KCF_Row(Path, Shorter))
	Shorter["tail"] := KLR_LedgerSnapshot(Path)["tail"]
	Check(0, "KLR cache rejected: ledger rewritten " . Named, _KCF_Row(Path, Shorter))
	Check(0, "KLR cache rejected: ledger rewritten " . Named, _KCF_Row(Path, Map("tail", ReaderHome_Shorter(Path, 9)["tail"])))
	Row := _KCF_Row(Path)
	Guard := FSOpenExclusiveGuard(Path)
	try {
		Refused := ""
		try _KLR_CacheLedgerStillValid(Row, Home.Log)
		catch KLRLedgerSnapshotError as Err
			Refused := Err.Message
	} finally FSCloseExclusiveGuard(Guard)
	AssertEqual("Metrics ledger identity could not be observed.", Refused, "a locked ledger proves nothing against its image")
}
Test("Reader image: a stored ledger is checked field by field (cache-ledger-valid)", ReaderHome_Run.Bind(_KCF_LedgerValid))

_KCF_Coverage(Home) {
	Pc := ReaderHome_Ledger(Home, "pc")
	AssertEqual(1, _KLR_CacheCoversEveryLedger(Home.Root, Map(Pc, 1), Home.Log))
	Laptop := ReaderHome_Ledger(Home, "laptop")
	AssertEqual(0, _KLR_CacheCoversEveryLedger(Home.Root, Map(Pc, 1), Home.Log))
	AssertEqual("KLR cache rejected: new ledger " . ReaderHome_Name(Home, Laptop), ReaderHome_Said(Home))
	AssertEqual(1, _KLR_CacheCoversEveryLedger(Home.Root, Map(Pc, 1, Laptop, 1), Home.Log))
	DirCreate(Home.Root . "empty")
	AssertEqual(1, _KLR_CacheCoversEveryLedger(Home.Root . "empty\", Map(), Home.Log), "no ledger, none missing")
	AssertEqual(0, _KLR_CacheCoversEveryLedger(Home.Root . "empty\", Map(Pc, 1), Home.Log), "an image of another folder covers nothing")
	AssertEqual("", ReaderHome_Said(Home))
}
Test("Reader image: a new device's ledger is one it does not cover (cache-coverage)", ReaderHome_Run.Bind(_KCF_Coverage))





; ===========================
; ===========================
; ======= 3/ Removals =======
; ===========================
; ===========================

_KCF_Discard(Home) {
	AssertEqual(1, KLR_CacheDiscard(Home.Root, Home.Log, Map()), "an absent image is already gone")
	Path := ReaderHome_Image(Home)
	Observed := KLR_LedgerSnapshot(Path)
	Other := Observed.Clone(), Other["size"] += 1
	AssertEqual(0, KLR_CacheDiscard(Home.Root, Home.Log, Other))
	AssertEqual("KLR cache could not be discarded 1", ReaderHome_Said(Home) . " " . FSExists(Path), "another image than the one judged stays")
	AssertEqual(1, KLR_CacheDiscard(Home.Root, Home.Log, Observed))
	AssertEqual("KLR cache discarded 0", ReaderHome_Said(Home) . " " . FSExists(Path))
}
Test("Reader image: only the image that was judged is discarded (cache-discard)", ReaderHome_Run.Bind(_KCF_Discard))

_KCF_Retire(Home) {
	AssertEqual(1, KLR_CacheRetire(Home.Root), "an absent image is retired")
	Path := ReaderHome_Image(Home)
	Guard := FSOpenExclusiveGuard(Path . ".publish.lock")
	try AssertEqual("0 1", KLR_CacheRetire(Home.Root) . " " . FSExists(Path), "a save in progress keeps its image")
	finally FSCloseExclusiveGuard(Guard)
	Reader := FileOpen(Path, "r")
	try AssertEqual("0 1", KLR_CacheRetire(Home.Root) . " " . FSExists(Path), "so does a reader")
	finally Reader.Close()
	AssertEqual("1 0", KLR_CacheRetire(Home.Root) . " " . FSExists(Path))
	Guard := FSOpenExclusiveGuard(Path . ".publish.lock")
	AssertTrue(FSCloseExclusiveGuard(Guard), "a retirement gives the save guard back")
}
Test("Reader image: a reset removes it unless it is in use (cache-retire)", ReaderHome_Run.Bind(_KCF_Retire))

_KCF_StageOwner(Home) {
	Path := ReaderHome_Image(Home)
	Owned() => _KLR_CacheStageIsOwned(Path)
	AssertEqual(1, Owned())
	for Suffix in ["-journal", "-wal", "-shm"] {
		FileAppend("x", Path . Suffix)
		AssertEqual(0, Owned(), "an image with a " . Suffix . " file still has work in it")
		FileDelete(Path . Suffix)
	}
	for Version in ["3", "4", "5", "6", "7", "8", "9", "10", "11", "12", "13", "14", "15", "16", "17", "18", "19", "20", "21"] {
		ReaderHome_Alter(Path, "UPDATE klr_cache_meta SET value='" . Version . "' WHERE key='format_version';")
		AssertEqual(1, Owned(), "version " . Version . " was ours")
	}
	for Version in ["", "2", String(KLR_CACHE_FORMAT_VERSION + 1), "x"] {
		ReaderHome_Alter(Path, "UPDATE klr_cache_meta SET value='" . Version . "' WHERE key='format_version';")
		AssertEqual(0, Owned(), "version <" . Version . "> never was")
	}
	ReaderHome_Alter(Path, "UPDATE klr_cache_meta SET value='21' WHERE key='format_version';ALTER TABLE events_typing RENAME TO other;")
	AssertEqual(0, Owned(), "a database of other tables is not an image")
	AssertEqual(0, _KLR_CacheStageIsOwned(Home.Root . "none"), "nor is a missing file")
	FileDelete(Path)
	AssertFalse(FileExist(Path), "the check closes what it opened")
}
Test("Reader image: a left-over stage is recognized by its tables and version (cache-stage-owner)", ReaderHome_Run.Bind(_KCF_StageOwner))

_KCF_Stages(Home) {
	Image := ReaderHome_Image(Home)
	Stage(Name, Text := "") {
		Path := Image . ".stage." . Name
		if Text = ""
			FileCopy(Image, Path)
		else
			FileAppend(Text, Path)
		return Path
	}
	Dead := 0xFFFFFFFF
	Kept := [Stage(A_ScriptHwnd . ".5"), Stage("4294967296.5"), Stage("0.5"), Stage(Dead . ".x"), Stage(Dead . ".9999999999999999999"),
		Stage(Dead . ".5.bak"), Stage("1" . Dead . ".5")]
	KLR_CacheReapStages(Home.Root, Home.Log)
	AssertEqual("", ReaderHome_Said(Home), "a stage of a live writer or of another name is not looked at")
	Gone := Stage(Dead . ".5")
	KLR_CacheReapStages(Home.Root, Home.Log)
	AssertEqual("KLR orphan cache stage retired 0", ReaderHome_Said(Home) . " " . FSExists(Gone))
	Broken := Stage(Dead . ".6", "not a database, only text that stands where one was expected")
	KLR_CacheReapStages(Home.Root, Home.Log)
	AssertEqual("KLR orphan cache stage retained: verification failed 1", ReaderHome_Said(Home) . " " . FSExists(Broken))
	FileDelete(Broken)
	Busy := Stage(Dead . ".9223372036854775807")
	Reader := FileOpen(Busy, "r")
	try KLR_CacheReapStages(Home.Root, Home.Log)
	finally Reader.Close()
	AssertEqual("KLR orphan cache stage retained 1", ReaderHome_Said(Home) . " " . FSExists(Busy))
	Kept.Push(Image)
	for Path in Kept
		AssertTrue(FSExists(Path), "kept: " . Path)
}
Test("Reader image: only a dead writer's stage is removed (cache-stages)", ReaderHome_Run.Bind(_KCF_Stages))





; ================================
; ================================
; ======= 4/ A tail's days =======
; ================================
; ================================

_KCF_AffectedDays() {
	AssertEqual("[]", _WKB_Text(KLR_CacheAffectedDates("")))
	AssertEqual("[]", _WKB_Text(KLR_CacheAffectedDates(Map("a", "text", "b", Map(), "c", Map("sql", "")))))
	AssertEqual("[2026-03-01 2026-03-02 2026-03-04 2026-03-05]", _WKB_Text(KLR_CacheAffectedDates(Map(
		"a", Map("sql", "'2026-03-04','2026-03-05','2026-03-04' 2026-01-01 '2026-01-02 10:00' '26-03-03' '2026-03-01'"),
		"b", Map("sql", "('2026-03-02')"), "c", Map("sql", "INSERT")))), "each quoted day of each ledger is named once")
}
Test("Reader image: a tail names the days it adds to (cache-affected-days)", _KCF_AffectedDays)
