; tests/unit/metrics/engine/reader/test_refresh_plan.ahk

; ==============================================================================
; MODULE: Refresh Plan Tests
; DESCRIPTION:
; What a refresh finds when it looks at the ledgers again: nothing new, a tail
; to add, a ledger to wait for, or a store to rebuild; then adding the tails.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk

; What the plan answers: "ok rebuild changed" and each tail as device:text.
_KRP_Plan(Home) {
	ReaderStore_ForgetLines(Home.Lines)
	Plan := KLR_PrepareIncremental(Home.Root, Home.Log)
	Text := Plan["ok"] . Plan["rebuild"] . Plan["changed"]
	for Path, Tail in Plan["tails"]
		Text .= " " . RegExReplace(Path, "^.*by_device\\(.*)\\data\.sql$", "$1") . ":" . Tail["sql"] . ":" . Tail["end_offset"]
	return Text
}

; Marks every ledger as read to its end.
_KRP_Consume(Home) {
	Consumed := ReaderHome_Consumed(Home)
	KLRCache.last_sizes := Consumed.Sizes, KLRCache.ledger_snapshots := Consumed.Snapshots, KLRCache.pending_snapshots := Map()
}

_KRP_Logged(Home, Expected) {
	AssertEqual(1, Home.Lines.Length)
	AssertContains(Home.Lines[1], Expected)
}





; ===========================
; ===========================
; ======= 1/ The plan =======
; ===========================
; ===========================

_KRP_News(Home) {
	AssertEqual("100", _KRP_Plan(Home), "no ledger, nothing new")
	Pc := ReaderHome_Ledger(Home, "pc", "one")
	AssertEqual("101 pc:one:3", _KRP_Plan(Home), "a new device is read from its start")
	_KRP_Consume(Home)
	AssertEqual("100", _KRP_Plan(Home))
	FileAppend("two", Pc)
	ReaderHome_Ledger(Home, "mac", "")
	AssertEqual("101 pc:two:6", _KRP_Plan(Home), "only the new bytes are read")
	Laptop := ReaderHome_Ledger(Home, "laptop", "new")
	AssertEqual("101 laptop:new:3 pc:two:6", _KRP_Plan(Home), "every device's news are taken together")
	Tail := KLR_PrepareIncremental(Home.Root, Home.Log)["tails"][Laptop]
	AssertEqual(_WKB_Text(KLR_LedgerSnapshot(Laptop)), _WKB_Text(Tail["snapshot"]))
	AssertEqual(0, Home.Lines.Length)
}
Test("Refresh plan: only the bytes added since are read (refresh-news)", ReaderHome_Run.Bind(_KRP_News))

_KRP_Rebuilds(Home) {
	Pc := ReaderHome_Ledger(Home, "pc", "0123456789")
	_KRP_Consume(Home)
	KLRCache.ledger_snapshots[Pc]["index_low"] += 1
	AssertEqual("011", _KRP_Plan(Home))
	_KRP_Logged(Home, "[WARNING] [KLReader] Metrics ledger identity changed after consumption for '" . Pc . "'; rebuilding from source.")
	KLRCache.ledger_snapshots := Map()
	AssertEqual("011", _KRP_Plan(Home), "an offset without its identity is worth nothing")
	_KRP_Consume(Home)
	KLRCache.last_sizes[Pc] := 11
	AssertEqual("010", _KRP_Plan(Home))
	_KRP_Logged(Home, "[ERROR] [KLReader] Metrics ledger shrank after its cached offset; rebuilding from source.")
	_KRP_Consume(Home)
	KLRCache.ledger_snapshots[Pc]["write_low"] += 1
	AssertEqual("011", _KRP_Plan(Home))
	_KRP_Logged(Home, "[WARNING] [KLReader] Metrics ledger changed without growth; rebuilding from source.")
	_KRP_Consume(Home)
	KLRCache.last_sizes[Home.Root . "gone"] := 5
	AssertEqual("010", _KRP_Plan(Home))
	_KRP_Logged(Home, "[ERROR] [KLReader] A cached metrics ledger disappeared; rebuilding from source.")
	_KRP_Consume(Home)
	DirDelete(Home.Root . "by_device", true)
	AssertEqual("010", _KRP_Plan(Home))
	_KRP_Logged(Home, "[ERROR] [KLReader] The cached metrics ledger root disappeared; rebuilding from source.")
	KLRCache.last_sizes := Map()
	AssertEqual("100 0", _KRP_Plan(Home) . " " . Home.Lines.Length, "a store that never was read lost nothing")
	KLRCache.pending_snapshots := Map(Pc, 1)
	AssertEqual("101", _KRP_Plan(Home), "a ledger that was waited for is gone too")
}
Test("Refresh plan: a ledger that is no longer the same rebuilds the store (refresh-rebuilds)", ReaderHome_Run.Bind(_KRP_Rebuilds))

_KRP_NotNow(Home) {
	Pc := ReaderHome_Ledger(Home, "pc", "0123")
	Guard := FSOpenExclusiveGuard(Pc)
	try AssertEqual("000", _KRP_Plan(Home))
	finally FSCloseExclusiveGuard(Guard)
	AssertContains(Home.Lines[Home.Lines.Length], "[ERROR] [KLReader] Incremental ledger snapshot failed for '" . Pc . "'.")
	Writer := FileOpen(Pc, "a")
	try AssertEqual("001", _KRP_Plan(Home), "a ledger being written is read next time")
	finally Writer.Close()
	DirCreate(Home.Root . "by_device\broken\data.sql")
	AssertEqual("000", _KRP_Plan(Home))
	_KRP_Logged(Home, "[ERROR] [KLReader] Incremental ledger discovery failed: ")
}
Test("Refresh plan: a ledger that cannot be read now is left for later (refresh-not-now)", ReaderHome_Run.Bind(_KRP_NotNow))

_KRP_Waiting(Home) {
	Pc := ReaderHome_Ledger(Home, "pc", "0123")
	_KRP_Consume(Home)
	FileAppend("cut", Pc)
	Wait(End := 7, Changes := unset) {
		Snapshot := KLR_LedgerSnapshot(Pc)
		if IsSet(Changes)
			for Field, Value in Changes
				Snapshot[Field] := Value
		KLRCache.pending_snapshots := Map(Pc, Map("snapshot", Snapshot, "end_offset", End))
		return _KRP_Plan(Home)
	}
	AssertEqual("100 0", Wait() . " " . Home.Lines.Length, "the same cut tail is not read again")
	AssertEqual("101 pc:cut:7", Wait(, Map("write_low", 1)), "a tail repaired in place is")
	AssertEqual("101 pc:cut:7", Wait(6))
	AssertEqual("101 pc:cut:7", Wait(3), "a boundary before what was read is no boundary")
	AssertEqual("011", Wait(, Map("index_low", 1)))
	_KRP_Logged(Home, "[WARNING] [KLReader] Metrics ledger identity changed for '" . Pc . "' while a writer tail was pending; rebuilding from source.")
	Wait()
	ReaderHome_Ledger(Home, "mac", "new")
	AssertEqual("101 mac:new:3 pc:cut:7", _KRP_Plan(Home), "news of one device read every tail again")
	DirDelete(Home.Root . "by_device\mac", true)
	Wait()
	KLRCache.pending_snapshots[Home.Root . "gone"] := Map()
	AssertEqual("101 pc:cut:7", _KRP_Plan(Home), "a ledger waited for that is gone ends the wait")
}
Test("Refresh plan: a cut tail waits until its ledger changes (refresh-waiting)", ReaderHome_Run.Bind(_KRP_Waiting))





; ===================================
; ===================================
; ======= 2/ Adding the tails =======
; ===================================
; ===================================

_KRP_Apply(Home) {
	Db := ReaderStore_Open()
	Apply(Sqls*) {
		Tails := Map()
		for Sql in Sqls
			Tails["d" . A_Index] := Map("sql", Sql, "end_offset", 100)
		ReaderStore_ForgetLines(Home.Lines), ReaderHome_Said(Home)
		return _WKB_Text(KLR_ApplyIncremental(Db, Tails, Home.Log)) . " " . ReaderHome_Said(Home)
	}
	try {
		AssertTrue(KLR_LoadSchema(Db))
		SQLite_Exec(Db, "CREATE TABLE t(x UNIQUE);DROP TRIGGER metrics_purge_timed_apply;")
		KLRCache.last_sizes := Map("d1", 60)
		AssertEqual("{incomplete:0 ok:1} KLR incremental: 140 new byte(s) validated", Apply("INSERT INTO t VALUES(1);", "INSERT INTO t VALUES(2);"))
		AssertEqual("1|2 1", ReaderLedger_Read(Db, "SELECT x FROM t;") . " " . ReaderLedger_Read(Db, "SELECT COUNT(*) FROM sqlite_master WHERE name='metrics_purge_timed_apply';"),
			"an older store gets the purge rules first")
		AssertEqual("{incomplete:0 ok:0 retry:1} ", Apply("INSERT INTO t VALUES(1);"))
		AssertContains(Home.Lines[Home.Lines.Length], "[ERROR] [KLReader] Incremental metrics SQL execution failed; retaining the last-good dashboard projection.")
		AssertEqual("{incomplete:0 ok:0 retry:0} ", Apply("INSERT INTO none VALUES(1);"))
		AssertEqual("{incomplete:1 ok:0} KLR incremental writer boundary incomplete for d1", Apply("INSERT INTO t VALUES('a"))
		AssertEqual("{incomplete:1 ok:0} KLR incremental writer boundary incomplete for d1", Apply("BEGIN;INSERT INTO t VALUES(3);"))
		SQLite_Exec(Db, "ROLLBACK;")
		AssertEqual("{incomplete:0 ok:1} KLR incremental skipped 2 NUL byte(s) for d1|KLR incremental: 40 new byte(s) validated", Apply(Chr(0) . Chr(0) . "INSERT INTO t VALUES(4);"))
		AssertContains(Home.Lines[1], "[WARNING] [KLReader] Metrics ledger 'd1' contains 2 NUL byte(s) from an interrupted append; the hole was skipped.")
	} finally SQLite_Close(Db)
	Path := Home.Root . "read-only.sqlite"
	ReaderHome_Alter(Path, "CREATE TABLE t(x);")
	Db := SQLite_Open(Path, SQLiteConst.OPEN_RO)
	try AssertEqual("{incomplete:0 ok:0 retry:0} ", Apply("SELECT 1;"))
	finally SQLite_Close(Db)
	AssertContains(Home.Lines[Home.Lines.Length], "[ERROR] [KLReader] Metrics purge triggers could not be installed; retaining the last-good dashboard projection.")
}
Test("Refresh: a tail is added whole or not at all (refresh-apply)", ReaderHome_Run.Bind(_KRP_Apply))

_KRP_Copies() {
	Offsets := Map("a", 1), Copy := KLR_CopyOffsets(Offsets)
	AssertTrue(_WKB_Text(Copy) == "{a:1}" && Copy != Offsets)
	Snapshots := Map("a", Map("size", 1)), Copy := KLR_CopyLedgerSnapshots(Snapshots)
	AssertTrue(_WKB_Text(Copy) == "{a:{size:1}}" && Copy["a"] != Snapshots["a"], "a copy shares nothing")
	Snapshot := Map("size", 1)
	Pending := KLR_TailSnapshots(Map("a", Map("sql", "big", "end_offset", 5, "snapshot", Snapshot)))
	AssertEqual("{a:{end_offset:5 snapshot:{size:1}}}", _WKB_Text(Pending), "the text of a tail is not kept")
	AssertEqual("0 7 0", KLR_CacheUnsavedBytes(Map(), Map("a", 9)) . " " . KLR_CacheUnsavedBytes(Map("a", 5, "b", 4), Map("a", 2)) . " " . KLR_CacheUnsavedBytes(Map("a", 1), Map("a", 2)))
}
Test("Refresh: the state it keeps is a copy without text (refresh-copies)", _KRP_Copies)

_KRP_Identity() {
	One := Map("ok", true, "volume", 1, "index_high", 2, "index_low", 3, "size", 4, "write_high", 5, "write_low", 6)
	Compare(Field, Value) {
		Other := One.Clone()
		if Value = "none"
			Other.Delete(Field)
		else
			Other[Field] := Value
		return KLR_LedgerFileIsSame(One, Other) . KLR_LedgerFileIsSame(Other, One) . KLR_LedgerSnapshotIsSame(One, Other) . KLR_LedgerWriteTimeIsSame(One, Other)
	}
	AssertEqual("1111", Compare("ok", true))
	for Field, Expected in Map("ok", "0001", "volume", "0001", "index_high", "0001", "index_low", "0001", "size", "1101", "write_high", "1100", "write_low", "1100") {
		AssertEqual(Expected, Compare(Field, Field = "ok" ? false : 9), "another " . Field)
		AssertEqual(Expected, Compare(Field, "none"), "no " . Field)
	}
	AssertEqual("0 0", KLR_LedgerFileIsSame(One, 0) . " " . KLR_LedgerFileIsSame(0, One))
	AssertEqual("0 0", KLR_LedgerWriteTimeIsSame(Map(), Map()) . " " . KLR_LedgerFileIsSame(Map("ok", 1), Map("ok", 1)), "two unknown files are not the same one")
}
Test("Refresh: a ledger is the same by its file, its size and its last write (refresh-identity)", _KRP_Identity)
