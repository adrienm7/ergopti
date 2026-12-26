; tests/unit/metrics/engine/reader/test_rebuild_rounds.ahk

; ==============================================================================
; MODULE: Rebuild Round Tests
; DESCRIPTION:
; Which copy of a repeated event a backward replay keeps, which days a round
; counts and counts again, and what a refused step says.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk

; Runs a body over a store ready for a backward replay.
_KRR_Run(Body) {
	ReaderLedger_Rebuild(_KRR_WithStore.Bind(Body))
}

_KRR_WithStore(Body, Home) {
	Db := ReaderStore_Open()
	try {
		AssertTrue(KLR_LoadSchema(Db) && KLR_EnsureTypingProjectionTable(Db) && _KLR_RebuildInstallFirstWins(Db))
		Body.Call(Home, Db)
	} finally SQLite_Close(Db)
}





; ==================================
; ==================================
; ======= 1/ Repeated events =======
; ==================================
; ==================================

_KRR_Tables() {
	Db := ReaderStore_Open()
	try {
		SQLite_Exec(Db, "CREATE TABLE events_a(v,k1,date,k2,PRIMARY KEY(k1,k2));CREATE TABLE events_b(date);CREATE TABLE eventsx(k PRIMARY KEY);"
			. "CREATE TABLE meta(key PRIMARY KEY,value);CREATE TABLE agg(k PRIMARY KEY);CREATE VIEW events_v AS SELECT 1 AS k;")
		AssertEqual("[{dated:1 keys:[k1 k2] name:events_a} {dated:0 keys:[key] name:meta}]", _WKB_Text(_KLR_RebuildFirstWinsTables(Db)), "a raw table needs a key to have copies")
		AssertEqual("[]", _WKB_Text(_KLR_RebuildSeenTables(Db)))
	} finally SQLite_Close(Db)
}
Test("Rebuild rounds: the raw tables with a key can hold a copy (rebuild-first-tables)", _KRR_Tables)

_KRR_FirstCopy(Home, Db) {
	Put(Day, Text) => ReaderLedger_Typing(1, Day, "a.exe", Text)
	Meta(Value) => "INSERT OR IGNORE INTO meta (key,value) VALUES ('k'," . SQLite_Q(Value) . ");"
	State() => ReaderLedger_Read(Db, "SELECT date FROM events_typing;") . " " . ReaderLedger_Read(Db, "SELECT value FROM meta WHERE key='k';") . " "
		. ReaderLedger_Read(Db, "SELECT date FROM temp.klr_rebuild_displaced ORDER BY 1;")
	_KLR_RebuildExecute(Db, Put("2026-03-04", "a") . Put("2026-03-05", "b") . Meta("new") . Meta("later"))
	AssertEqual("2026-03-04 new ", State(), "in one read the first copy wins")
	SQLite_Exec(Db, "INSERT INTO klr_reader_typing_counts(device_id,event_id,chars) VALUES('pc',1,1),('pc',2,1);")
	_KLR_RebuildExecute(Db, Put("2026-03-02", "c") . Meta("old"))
	AssertEqual("2026-03-02 old *|2026-03-04", State(), "an older read's copy came first in the ledger")
	AssertEqual("2", ReaderLedger_Read(Db, "SELECT event_id FROM klr_reader_typing_counts;"), "the count of the lost copy goes with it")
	Names := _KLR_RebuildSeenTables(Db)
	AssertTrue(Names.Length > 2)
	AssertTrue(SQLite_Exec(Db, _KLR_RebuildDropFirstWinsSql(Db)))
	AssertEqual("0 0", _KLR_RebuildSeenTables(Db).Length . " " . ReaderLedger_Read(Db, "SELECT COUNT(*) FROM sqlite_temp_master WHERE name LIKE 'klr_rebuild%';"))
	SQLite_Exec(Db, Put("2026-03-09", "d"))
	AssertEqual("2026-03-02", ReaderLedger_Read(Db, "SELECT date FROM events_typing;"), "a finished store keeps its rows as any other")
}
Test("Rebuild rounds: the first copy in the ledger wins, read backward too (rebuild-first-copy)", _KRR_Run.Bind(_KRR_FirstCopy))

_KRR_Execute(Home, Db) {
	Refused(Sql) => ReaderLedger_Refusal(() => _KLR_RebuildExecute(Db, Sql))
	AssertEqual("", Refused("CREATE TABLE q(x);`n-- the day ends here"))
	AssertEqual("KLRRebuildRefusal: a ledger batch was rejected by SQLite", Refused("INSERT INTO none VALUES(1);"))
	AssertEqual("KLRRebuildRefusal: a ledger segment ended inside a statement", Refused("INSERT INTO q VALUES('a"))
	AssertEqual("KLRRebuildRefusal: a ledger segment ended inside a transaction", Refused("BEGIN;INSERT INTO q VALUES(1);"))
	AssertEqual("0 1", ReaderLedger_Read(Db, "SELECT COUNT(*) FROM q;") . " " . SQLite_IsAutocommit(Db), "an open transaction is undone")
	SQLite_Exec(Db, _KLR_RebuildDropFirstWinsSql(Db))
	AssertEqual("KLRRebuildRefusal: per-span first-copy ownership could not be reset", Refused("SELECT 1;"))
}
Test("Rebuild rounds: a batch is whole or refused (rebuild-execute)", _KRR_Run.Bind(_KRR_Execute))





; ===========================
; ===========================
; ======= 2/ The days =======
; ===========================
; ===========================

_KRR_DaysBetween(Home, Db) {
	Row(Table, Day, Extra*) => ReaderStore_Put(Db, Table, "device_id", "pc", "id", Integer(SubStr(Day, -2)), "ts", Day . " 10:00:00", "date", Day, Extra*)
	ReaderLedger_PutTyping(Db, "pc", 1, "2026-03-01", "a", "[]")
	Row("events_app_switch", "2026-03-02", "duration_ms", 1), Row("events_window_switch", "2026-03-03", "app", "a", "duration_ms", 1)
	Row("events_shortcut", "2026-03-04", "app", "a", "key", "k"), Row("events_system", "2026-03-05", "action", "wake")
	Row("events_hotstring", "2026-03-06", "app", "a", "kind", "fired", "trigger", "t", "replacement", "r"), Row("events_llm", "2026-03-07", "app", "a", "kind", "accepted")
	Row("events_mouse", "2026-03-08", "app", "a", "kind", "k"), Row("events_shortcut", "2026-03-06", "app", "a", "key", "k")
	Days(Low, High) => StrReplace(_WKB_Text(_KLR_RebuildDaysBetween(Db, Low, High)), "2026-03-")
	AssertEqual("[01 02 03 04 05 06 07]", Days("", "9999-99-99"), "every table a day is counted from")
	AssertEqual("[03 04 05]", Days("2026-03-02", "2026-03-05"), "after the first day, up to the last one")
	AssertEqual("[]", Days("2026-03-07", "9999-99-99"))
}
Test("Rebuild rounds: a day is counted from any of its tables (rebuild-days)", _KRR_Run.Bind(_KRR_DaysBetween))

_KRR_Rounds(Home, Db) {
	State := _KLR_RebuildNewState(Db, [ReaderHome_Ledger(Home, "pc")]), Ledger := State["ledgers"][1]
	for Day in ["2026-03-01", "2026-03-02", "2026-03-03", "2026-03-04", "2026-03-05"]
		ReaderLedger_PutTyping(Db, "pc", A_Index, Day, "a.exe", ReaderLedger_Keys("ab"))
	Counted() => ReaderLedger_Read(Db, "SELECT substr(date,9)||':'||chars FROM agg_app_day ORDER BY date;")
	Limits() => State["done_boundary"] . " " . State["oldest_complete"] . " " . State["newest_complete"] . " " . _WKB_Text(State["dirty"]) . " " . State["rounds"]
	Ledger["frontier"] := "2026-03-03", State["dirty"]["2026-03-02"] := true
	_KLR_RebuildRound(State, false)
	AssertEqual("04:2|05:2", Counted(), "only the days after the limit are whole")
	AssertEqual("2026-03-03 2026-03-04 2026-03-05 {2026-03-02:1} 1", Limits(), "an earlier changed day waits for its turn")
	AssertEqual("1|2|3|4|5 0", ReaderLedger_Read(Db, "SELECT id FROM events_typing ORDER BY id;") . " " . ReaderLedger_Read(Db, "SELECT COUNT(*) FROM temp.klr_reader_typing_payload;"),
		"typed text is let go once its day is counted")
	SQLite_Exec(Db, "UPDATE agg_app_day SET chars=99;")
	_KLR_RebuildRound(State, false)
	AssertEqual("04:99|05:99", Counted(), "a round without news counts nothing again")
	State["dirty"]["2026-03-05"] := true
	SQLite_Exec(Db, "INSERT INTO temp.klr_rebuild_displaced VALUES('2026-03-04');")
	_KLR_RebuildRound(State, false)
	AssertEqual("04:2|05:2 0", Counted() . " " . ReaderLedger_Read(Db, "SELECT COUNT(*) FROM temp.klr_rebuild_displaced;"), "a changed or displaced day is counted again")
	SQLite_Exec(Db, "UPDATE agg_app_day SET chars=99;INSERT INTO temp.klr_rebuild_displaced VALUES('*');")
	Ledger["frontier"] := "2026-03-02"
	_KLR_RebuildRound(State, false)
	AssertEqual("03:2|04:2|05:2", Counted(), "a displaced row without a day counts every whole day again")
	AssertEqual("2026-03-02 2026-03-03 2026-03-05 {2026-03-02:1} 4", Limits())
	_KLR_RebuildRound(State, true)
	AssertEqual("01:2|02:2|03:2|04:2|05:2", Counted(), "the last round counts what is left")
	AssertEqual(" 2026-03-01 2026-03-05 {} 5", Limits())
}
Test("Rebuild rounds: a round counts the whole days, and changed ones again (rebuild-rounds)", _KRR_Run.Bind(_KRR_Rounds))

_KRR_Progress(Home, Db) {
	State := _KLR_RebuildNewState(Db, [ReaderHome_Ledger(Home, "pc", "0123456789")])
	State["ledgers"][1]["cursor"] := 3, State["resumed_bytes"] := 2, State["rounds"] := 4, State["run_start"] := 400
	State["oldest_complete"] := "2026-03-04", State["newest_complete"] := "2026-03-05"
	_KLR_RebuildNotify(State, false)
	Seen := []
	KLRRebuild.observer := (Info) => Seen.Push(Info)
	_KLR_RebuildNotify(State, true), _KLR_RebuildNotify(State, false, false)
	AssertEqual(Db, Seen[1].Delete("db"), "after a round the store may be looked at")
	Common := "done_bytes:7 elapsed_ms:600 final:"
	Rest := " newest_complete:2026-03-05 oldest_complete:2026-03-04 round:4 run_bytes:5 total_bytes:10}"
	AssertEqual("{" . Common . 1 . Rest, _WKB_Text(Seen[1]))
	AssertEqual("{" . Common . 0 . Rest, _WKB_Text(Seen[2]), "between two rounds it may not")
	AssertEqual(2, Seen.Length)
}
Test("Rebuild rounds: progress counts the bytes of this run apart (rebuild-progress)", _KRR_Run.Bind(_KRR_Progress))

_KRR_Refusals(Home, Db) {
	global KLRReplayDiagnosticFn
	Saved := KLRReplayDiagnosticFn
	ReaderLedger_PutTyping(Db, "pc", 7, "2026-03-04", "a.exe", ReaderLedger_Keys("ab"))
	Seen := []
	Failing(Setup, Undo) {
		AssertTrue(SQLite_Exec(Db, Setup))
		Message := ReaderLedger_Refusal(() => _KLR_RebuildRollUp(Db, ["2026-03-04"]))
		if !SQLite_IsAutocommit(Db)
			SQLite_Exec(Db, "ROLLBACK;")
		AssertTrue(SQLite_Exec(Db, Undo))
		return Message
	}
	Stop(Name, Event) => "TRIGGER stop BEFORE " . Event . " ON " . Name . " BEGIN SELECT RAISE(ABORT,'no'); END;"
	try {
		KLRReplayDiagnosticFn := (Failure) => Seen.Push(Failure)
		AssertEqual("KLRRebuildRefusal: aggregate rollup failed", Failing("CREATE " . Stop("agg_app_day", "INSERT"), "DROP TRIGGER stop;"))
		AssertEqual("KLRRebuildRefusal: aggregate rollup failed", Failing("ALTER TABLE agg_app_day_burst RENAME TO away;", "ALTER TABLE away RENAME TO agg_app_day_burst;"))
		AssertEqual(0, Seen.Length)
		AssertEqual("KLRRebuildRefusal: walker replay failed", Failing("CREATE " . Stop("ngram_chars", "INSERT"), "DROP TRIGGER stop;"))
		AssertEqual("1 flush pc", Seen.Length . " " . Seen[1]["sweep"] . " " . Seen[1]["device_id"])
		KLRReplayDiagnosticFn := 0
		AssertEqual("KLRRebuildRefusal: walker replay failed", Failing("CREATE " . Stop("ngram_chars", "INSERT"), "DROP TRIGGER stop;"), "nobody has to listen")
		AssertEqual("KLRRebuildRefusal: replayed typing payloads could not be released",
			Failing("CREATE TEMP " . Stop("klr_reader_typing_payload", "DELETE"), "DROP TRIGGER temp.stop;"))
		AssertEqual("KLRRebuildRefusal: typing projection failed", Failing("ALTER TABLE events_typing RENAME COLUMN events_json TO away;DELETE FROM klr_reader_typing_counts;",
			"ALTER TABLE events_typing RENAME COLUMN away TO events_json;"))
		State := _KLR_RebuildNewState(Db, [])
		SQLite_Exec(Db, "INSERT INTO temp.klr_rebuild_displaced VALUES('2026-03-04');CREATE TEMP " . Stop("klr_rebuild_displaced", "DELETE"))
		AssertEqual("KLRRebuildRefusal: the displaced-day journal could not be cleared", ReaderLedger_Refusal(() => _KLR_RebuildRound(State, true)))
	} finally KLRReplayDiagnosticFn := Saved
}
Test("Rebuild rounds: a refused step stops the rebuild and says which (rebuild-refusals)", _KRR_Run.Bind(_KRR_Refusals))
