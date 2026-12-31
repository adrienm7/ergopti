; tests/unit/metrics/engine/reader/test_cache_save.ahk

; ==============================================================================
; MODULE: Reader Image Publication Tests
; DESCRIPTION:
; What a saved reader image records, when a peer's newer image is kept instead,
; and which stores are refused because their ledgers moved since they were read.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_store.ahk

; Runs a body over a home with one ledger and a store to publish: Db, Sizes and
; Snapshots are what a build hands to a save.
_KCS_Run(Body) {
	ReaderHome_Run(_KCS_WithStore.Bind(Body))
}

_KCS_WithStore(Body, Home) {
	Home.Ledger := ReaderHome_Ledger(Home, "pc", "0123456789")
	Home.Path := KLR_CachePath(Home.Root)
	Consumed := ReaderHome_Consumed(Home)
	Home.Sizes := Consumed.Sizes, Home.Snapshots := Consumed.Snapshots
	Home.Db := ReaderStore_Open()
	try {
		AssertTrue(KLR_LoadSchema(Home.Db))
		ReaderStore_Put(Home.Db, "agg_app_day", "device_id", "pc", "date", "2026-03-04", "app", "a.exe", "chars", 5)
		Body.Call(Home)
	} finally SQLite_Close(Home.Db)
}

; A save's answer and the characters the published image then holds, "-" without one.
_KCS_Save(Home) {
	Answer := KLR_CacheSave(Home.Db, Home.Sizes, Home.Root, Home.Log, Home.Snapshots)
	return Answer . " " . _KCS_Published(Home)
}

_KCS_Published(Home) {
	if !FSExists(Home.Path)
		return "-"
	Db := SQLite_Open(Home.Path, SQLiteConst.OPEN_RO)
	try return ReaderHome_Chars(Db)
	finally SQLite_Close(Db)
}

_KCS_Stages(Home) {
	Count := 0
	loop files Home.Path . ".stage.*"
		Count += 1
	return Count
}





; ============================
; ============================
; ======= 1/ The image =======
; ============================
; ============================

_KCS_Content(Home) {
	Second := ReaderHome_Ledger(Home, "it's a laptop", "01234")
	Home.Sizes[Second] := 3, Home.Snapshots[Second] := KLR_LedgerSnapshot(Second)
	Before := A_Now
	AssertEqual("1 5", _KCS_Save(Home))
	AssertEqual("KLR cache saved in Nms 0", ReaderHome_Said(Home) . " " . _KCS_Stages(Home))
	Db := SQLite_Open(Home.Path, SQLiteConst.OPEN_RO)
	try {
		Meta := Map()
		for Row in SQLite_Query(Db, "SELECT key,value FROM klr_cache_meta;")
			Meta[Row["key"]] := Row["value"]
		AssertTrue(Meta["saved_at"] >= Before && Meta["saved_at"] <= A_Now, "the image says when it was saved")
		Meta.Delete("saved_at")
		AssertEqual("{format_version:" . KLR_CACHE_FORMAT_VERSION . " unread_with: walker_timings:" . KL_JsonEncode(KLW_TimingValues()) . "}", _WKB_Text(Meta))
		Rows := SQLite_Query(Db, "SELECT * FROM klr_cache_ledger;")
	} finally SQLite_Close(Db)
	AssertEqual(2, Rows.Length)
	for Row in Rows {
		Expected := Home.Snapshots[Row["path"]].Clone()
		Expected.Delete("ok")
		Expected["path"] := Row["path"], Expected["end_offset"] := Home.Sizes[Row["path"]]
		AssertEqual(_WKB_Text(Expected), _WKB_Text(Row), "each ledger keeps the identity and the offset it was read to")
	}
}
Test("Reader image: a save records its ledgers and its settings (cache-save-content)", _KCS_Run.Bind(_KCS_Content))

_KCS_Replaces(Home) {
	global KL_VAULT_Known
	Saved := KL_VAULT_Known
	try {
		KL_VAULT_Known := Map("a", 1)
		KLRCache.unread := true
		AssertEqual("1 5", _KCS_Save(Home))
		SQLite_Exec(Home.Db, "UPDATE agg_app_day SET chars=6;")
		AssertEqual("1 6", _KCS_Save(Home), "a later save replaces the image")
	} finally KL_VAULT_Known := Saved
	Db := SQLite_Open(Home.Path, SQLiteConst.OPEN_RO)
	try AssertEqual("keys:a 4 1", _KLR_CacheMetaValue(Db, "unread_with") . " " . SQLite_Query(Db, "SELECT COUNT(*) AS n FROM klr_cache_meta;")[1]["n"]
		. " " . SQLite_Query(Db, "SELECT COUNT(*) AS n FROM klr_cache_ledger;")[1]["n"], "an image without its sealed rows names the keys tried")
	finally SQLite_Close(Db)
	Copy := ReaderStore_Open()
	try {
		Source := SQLite_Open(Home.Path, SQLiteConst.OPEN_RO)
		try AssertTrue(SQLite_BackupInto(Copy, Source))
		finally SQLite_Close(Source)
		AssertEqual(1, KLR_CacheSave(Copy, Home.Sizes, Home.Root, Home.Log, Home.Snapshots))
	} finally SQLite_Close(Copy)
	Db := SQLite_Open(Home.Path, SQLiteConst.OPEN_RO)
	try AssertEqual("4 1", SQLite_Query(Db, "SELECT COUNT(*) AS n FROM klr_cache_meta;")[1]["n"] . " "
		. SQLite_Query(Db, "SELECT COUNT(*) AS n FROM klr_cache_ledger;")[1]["n"], "a store read from an image keeps one record of each")
	finally SQLite_Close(Db)
}
Test("Reader image: a later save replaces the image and its records (cache-save-replaces)", _KCS_Run.Bind(_KCS_Replaces))

_KCS_Arguments(Home) {
	for Save in [() => KLR_CacheSave(0, Home.Sizes, Home.Root, Home.Log, Home.Snapshots),
		() => KLR_CacheSave(Home.Db, "", Home.Root, Home.Log, Home.Snapshots),
		() => KLR_CacheSave(Home.Db, Home.Sizes, Home.Root, Home.Log, ""),
		() => KLR_CacheSave(Home.Db, Home.Sizes, Home.Root, Home.Log, Map()),
		() => KLR_CacheSave(Home.Db, Map(), Home.Root, Home.Log, Home.Snapshots)]
		AssertEqual("0  0", Save() . " " . ReaderHome_Said(Home) . " " . DirExist(Home.Root . "cache") . FSExists(Home.Path), "an incomplete store is not saved")
	for Save in [() => _KLR_CacheSaveGuarded(0, Home.Sizes, Home.Root, Home.Log, Home.Snapshots),
		() => _KLR_CacheSaveGuarded(Home.Db, "", Home.Root, Home.Log, Home.Snapshots),
		() => _KLR_CacheSaveGuarded(Home.Db, Home.Sizes, Home.Root, Home.Log, ""),
		() => _KLR_CacheSaveGuarded(Home.Db, Home.Sizes, Home.Root, Home.Log, Map())]
		AssertEqual("0 0", Save() . " " . FSExists(Home.Path))
}
Test("Reader image: an incomplete store is not saved (cache-save-arguments)", _KCS_Run.Bind(_KCS_Arguments))





; ===========================
; ===========================
; ======= 2/ Refusals =======
; ===========================
; ===========================

_KCS_Folder(Home) {
	FileAppend("a file", Home.Root . "cache")
	AssertEqual("0 -", _KCS_Save(Home))
	AssertEqual("KLR cache save failed: cache directory", ReaderHome_Said(Home))
	AssertEqual(0, _KLR_CacheSaveGuarded(Home.Db, Home.Sizes, Home.Root, Home.Log, Home.Snapshots))
	AssertContains(ReaderHome_Said(Home), "KLR cache save failed: ")
}
Test("Reader image: a folder that cannot be made is told (cache-save-folder)", _KCS_Run.Bind(_KCS_Folder))

_KCS_Busy(Home) {
	AssertEqual("1 5", _KCS_Save(Home))
	SQLite_Exec(Home.Db, "UPDATE agg_app_day SET chars=6;"), ReaderHome_Said(Home)
	Guard := FSOpenExclusiveGuard(Home.Path . ".publish.lock")
	try AssertEqual("0 5", _KCS_Save(Home))
	finally AssertTrue(FSCloseExclusiveGuard(Guard), "a refused save leaves the guard to its owner")
	AssertEqual("KLR cache save skipped: publication guard unavailable", ReaderHome_Said(Home))
	Reader := SQLite_Open(Home.Path, SQLiteConst.OPEN_RO)
	try AssertEqual("0 5", _KCS_Save(Home), "an image being read stays")
	finally SQLite_Close(Reader)
	AssertEqual("KLR cache save failed: atomic publish 0", ReaderHome_Said(Home) . " " . _KCS_Stages(Home), "and no stage is left")
	AssertEqual("1 6", _KCS_Save(Home), "every save gives the guard back")
}
Test("Reader image: one in use is not replaced, and nothing is left behind (cache-save-busy)", _KCS_Run.Bind(_KCS_Busy))

_KCS_MovedLedger(Home) {
	Refused := "KLR cache save refused: consumed ledger identity changed " . ReaderHome_Name(Home, Home.Ledger)
	Consumed := Home.Snapshots[Home.Ledger]
	Check(Reason, Size, Changes := unset) {
		Home.Sizes[Home.Ledger] := Size
		Home.Snapshots[Home.Ledger] := Consumed.Clone()
		if IsSet(Changes)
			for Field, Value in Changes
				Home.Snapshots[Home.Ledger][Field] := Value
		AssertEqual(Reason, _KCS_Save(Home) . " " . ReaderHome_Said(Home))
	}
	for Offset in [-1, "5", 5.0]
		Check("0 - KLR cache save refused: invalid consumed offset", Offset)
	Check("0 - " . Refused, 10, Map("index_low", 1))
	Check("0 - " . Refused, 10, Map("ok", false))
	Check("0 - " . Refused, 10, Map("size", 9))
	Check("0 - " . Refused, 11, Map("size", 11))
	Check("0 - " . Refused, 10, Map("write_low", 1))
	Check("1 5 KLR cache saved in Nms", 0)
	Check("1 5 KLR cache saved in Nms", 9, ReaderHome_Shorter(Home.Ledger, 9))
	Check("0 5 " . Refused, 9, Map("size", 9, "write_low", 1))
	Home.Snapshots[Home.Ledger] := Consumed.Clone(), Home.Snapshots[Home.Ledger].Delete("tail")
	AssertEqual("0 5 " . Refused, _KCS_Save(Home) . " " . ReaderHome_Said(Home), "what cannot be compared is not recorded")
	FileAppend("more", Home.Ledger)
	Check("1 5 KLR cache saved in Nms", 10)
	; The file now has these bytes, but the store never read them.
	Check("0 5 " . Refused, 14)
	FileDelete(Home.Ledger)
	Check("0 5 " . Refused, 10)
	Home.Snapshots := Map("other", Consumed)
	AssertEqual("0 5 " . Refused, _KCS_Save(Home) . " " . ReaderHome_Said(Home), "an offset without its identity proves nothing")
}
Test("Reader image: a ledger that moved since it was read is not recorded (cache-save-moved-ledger)", _KCS_Run.Bind(_KCS_MovedLedger))

_KCS_TypedText(Home) {
	SQLite_Exec(Home.Db, "CREATE TABLE klr_reader_typing_payload(x);")
	AssertEqual("0 -", _KCS_Save(Home))
	AssertEqual(" 1", ReaderHome_Said(Home) . " " . Home.Lines.Length)
	AssertContains(Home.Lines[1], "[ERROR] [KLReader] Metrics cache publication refused: Ordered typing payloads must not belong to the durable main schema.")
	SQLite_Exec(Home.Db, "DROP TABLE klr_reader_typing_payload;CREATE TEMP TABLE klr_reader_typing_payload(x);")
	AssertEqual("1 5", _KCS_Save(Home), "typed text kept in memory is not published")
}
Test("Reader image: typed text in the store is never published (cache-save-typed-text)", _KCS_Run.Bind(_KCS_TypedText))





; =================================
; =================================
; ======= 3/ A peer's image =======
; =================================
; =================================

_KCS_NewerPeer(Home) {
	Laptop := ReaderHome_Ledger(Home, "laptop")
	PeerSizes := Home.Sizes.Clone(), PeerSnapshots := Home.Snapshots.Clone()
	PeerSizes[Laptop] := 2, PeerSnapshots[Laptop] := KLR_LedgerSnapshot(Laptop)
	Peer(Offset, Sql := "") {
		if FileExist(Home.Path)
			FileDelete(Home.Path)
		PeerSizes[Home.Ledger] := Offset
		SQLite_Exec(Home.Db, "UPDATE agg_app_day SET chars=9;")
		AssertEqual(1, KLR_CacheSave(Home.Db, PeerSizes, Home.Root, "", PeerSnapshots))
		SQLite_Exec(Home.Db, "UPDATE agg_app_day SET chars=5;")
		if Sql != ""
			ReaderHome_Alter(Home.Path, Sql)
	}
	Kept := "0 9 KLR cache save skipped: existing image retained"
	Peer(5)
	AssertEqual(Kept, _KCS_Save(Home) . " " . ReaderHome_Said(Home), "an image of one more device is kept")
	Home.Sizes := Map(Home.Ledger, 5, Laptop, 2), Home.Snapshots := PeerSnapshots
	Peer(6)
	AssertEqual(Kept, _KCS_Save(Home) . " " . ReaderHome_Said(Home), "so is one that read further")
	for Offset in [5, 4] {
		Peer(Offset)
		AssertEqual("1 5", _KCS_Save(Home), "one that read no further is replaced")
	}
	for Sql in ["UPDATE klr_cache_meta SET value='20' WHERE key='format_version';", "UPDATE klr_cache_meta SET value='[]' WHERE key='walker_timings';",
		"CREATE TABLE klr_reader_typing_payload(x);", "UPDATE klr_cache_ledger SET index_low=index_low+1;",
		"DELETE FROM klr_cache_ledger WHERE end_offset=2;"] {
		Peer(6, Sql)
		AssertEqual("1 5", _KCS_Save(Home), "one no reader would accept is replaced: " . Sql)
	}
	ReaderHome_Said(Home)
}
Test("Reader image: a peer's image that read further is kept (cache-save-newer-peer)", _KCS_Run.Bind(_KCS_NewerPeer))

_KCS_UnknownPeer(Home) {
	Must() => _KLR_CacheMustRetainPeer(Home.Sizes, Home.Snapshots, Home.Root, Home.Log)
	AssertEqual("0 ", Must() . " " . ReaderHome_Said(Home), "nobody published yet")
	_KCS_Save(Home), ReaderHome_Said(Home)
	AssertEqual("0 ", Must() . " " . ReaderHome_Said(Home))
	Home.Snapshots[Home.Ledger] := Map("ok", false)
	Home.Sizes[Home.Ledger] := 1
	AssertEqual(0, Must(), "the offsets of two different files are not compared")
	Guard := FSOpenExclusiveGuard(Home.Path)
	try AssertEqual("1 KLR cache peer comparison failed: image open", Must() . " " . ReaderHome_Said(Home))
	finally FSCloseExclusiveGuard(Guard)
	ReaderHome_Alter(Home.Path, "DROP TABLE klr_cache_ledger;")
	AssertEqual("1 KLR cache peer comparison failed: metadata read", Must() . " " . ReaderHome_Said(Home), "an image that cannot be judged is kept")
	FileDelete(Home.Path)
	AssertFalse(FileExist(Home.Path), "the comparison closes what it opened")
}
Test("Reader image: a peer's image that cannot be judged is kept (cache-save-unknown-peer)", _KCS_Run.Bind(_KCS_UnknownPeer))
