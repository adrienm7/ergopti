; tests/unit/metrics/engine/reader/test_typing_counts.ahk

; ==============================================================================
; MODULE: Typing Projection Tests
; DESCRIPTION:
; The keystrokes and the thinking pauses each typing event is counted for, which
; events are counted again, and the clear text kept only for a replay.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/open_vault.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk

; The counts kept, "id:chars pauses time threshold", and the texts kept, as ids.
_KTY_Counts(Db) => ReaderLedger_Read(Db, "SELECT event_id||':'||chars||' '||COALESCE(pauses,'-')||' '||COALESCE(think_time_ms,'-')||' '||COALESCE(think_pause_ms,'-')"
	. " FROM klr_reader_typing_counts ORDER BY device_id,event_id;")
_KTY_Texts(Db) => ReaderLedger_Read(Db, "SELECT event_id FROM temp.klr_reader_typing_payload ORDER BY device_id,event_id;")





; ============================
; ============================
; ======= 1/ One event =======
; ============================
; ============================

_KTY_ThinkingTime() {
	Add(Total, Added) => _KLR_AddThinkingTime(Total, Added)
	AssertEqual("5 Integer 5.5 Float", Add(2, 3) . " " . Type(Add(2, 3)) . " " . Add(2, 3.5) . " " . Type(Add(2, 3.5)))
	AssertEqual("7 Integer", Add(2, "5") . " " . Type(Add(2, "5")))
	Largest := 0x7FFFFFFFFFFFFFFF
	AssertEqual(Largest, Add(Largest - 1, 1))
	AssertEqual("ValueError: Thinking-time integer sum exceeds its native domain.", ReaderLedger_Refusal(() => Add(Largest, 1)))
	AssertEqual("ValueError: Thinking-time sum must remain finite and nonnegative.", ReaderLedger_Refusal(() => Add(1.7e308, 1.7e308)))
	for Sample in [[-1, 1], [1, -1], [1.0e308 * 10, 1], [1, 1.0e308 * 10]]
		AssertEqual("ValueError: Thinking-time inputs must be finite and nonnegative.", ReaderLedger_Refusal(_KLR_AddThinkingTime.Bind(Sample[1], Sample[2])))
	AssertEqual("0 0", Add(0, 0) . " " . _KLR_ThinkingTimeSql(0))
	AssertEqual("9223372036854775807 0.10000000000000001", _KLR_ThinkingTimeSql(Largest) . " " . _KLR_ThinkingTimeSql(0.1))
}
Test("Typing counts: a thinking time is exact or refused (typing-thinking-time)", _KTY_ThinkingTime)

_KTY_Pauses() {
	Count(Events*) => _WKB_Text(_KLR_TypingPauseCounts(Events, 2000))
	AssertEqual("[0 0]", Count())
	AssertEqual("[1 2001]", Count(["a", 2000], ["b", 2001]), "a pause is longer than the limit")
	AssertEqual("[2 7000]", Count(["a", 3000], ["[BS]", 4000, Map("kc", 8)]), "a typed Backspace counts too")
	AssertEqual("[1 3000]", Count("a", ["a"], ["a", 9000, Map("s", 1)], ["a", 9000, Map("sc", "Ctrl+C")], ["a", 3000, "x"]), "generated text and shortcuts do not")
	AssertEqual("[1 3000]", Count(["a", 3000, Map("s", 0, "sc", "")]))
}
Test("Typing counts: a pause is a typed key after a long wait (typing-pauses)", _KTY_Pauses)

_KTY_Normalize(Home) {
	Read(Raw) {
		ReaderStore_ForgetLines(Home.Lines)
		Answer := KLR_NormalizeTypingEventsJson(Raw, "pc", 7, &Clear, &Events)
		return Answer . " " . Clear . " " . (IsSet(Events) ? _WKB_Text(Events) : "-") . " " . Home.Lines.Length
	}
	AssertEqual('1 [["a",5]] [[a 5]] 0', Read('[["a",5]]'))
	for Raw in ["", "{}", "broken", "5"]
		AssertEqual("1 [] [] 0", Read(Raw), "an older unreadable event counts nothing")
	OpenVault_Attach()
	try {
		Sealed := KL_Enc_Encrypt('[["é",5]]')
		AssertTrue(KL_Enc_IsEncrypted(Sealed))
		AssertEqual('1 [["é",5]] [[é 5]] 0', Read(Sealed))
		AssertEqual("0 {} - 1", Read(KL_Enc_Encrypt("{}")))
		AssertContains(Home.Lines[1], "[ERROR] [KLReader] Encrypted typing projection decoded to an invalid payload for device=pc id=7.")
		AssertFalse(KLRCache.unread)
	} finally OpenVault_Detach()
	AssertEqual("1 [] [] 1 1", Read(Sealed) . " " . KLRCache.unread, "an event no key opens here counts nothing, and is told")
	AssertContains(Home.Lines[1], "[WARNING] [KLReader] Sealed rows that no key opens on this computer are left out of the totals.")
	AssertEqual("1 [] [] 0", Read(Sealed), "once")
}
Test("Typing counts: a stored event is opened, or counts nothing (typing-normalize)", ReaderHome_Run.Bind(_KTY_Normalize))





; =============================
; =============================
; ======= 2/ The tables =======
; =============================
; =============================

_KTY_Tables(Home) {
	Db := ReaderStore_Open()
	try {
		SQLite_Exec(Db, "CREATE TABLE klr_reader_typing_counts(device_id TEXT,event_id INTEGER,chars INTEGER,PAUSES INTEGER);INSERT INTO klr_reader_typing_counts VALUES('pc',1,5,2);")
		AssertTrue(KLR_EnsureTypingProjectionTable(Db) && KLR_EnsureTypingProjectionTable(Db))
		AssertEqual("1:5 2 - -", _KTY_Counts(Db), "an older count keeps its row and says what it lacks")
		AssertEqual("2", ReaderLedger_Read(Db, "PRAGMA temp_store;"), "clear text stays in memory")
		AssertEqual("", _KTY_Texts(Db))
	} finally SQLite_Close(Db)
	Db := ReaderStore_Open()
	try {
		SQLite_Exec(Db, "CREATE TEMP TABLE mine(x);")
		AssertEqual(0, KLR_EnsureTypingProjectionTable(Db))
		AssertEqual(1, Home.Lines.Length)
		AssertContains(Home.Lines[1], "[ERROR] [KLReader] Typing projection storage initialization failed: Typing projection requires ownership of temporary storage.")
		AssertEqual("1", ReaderLedger_Read(Db, "SELECT COUNT(*) FROM sqlite_temp_master;"), "another owner's table stays")
	} finally SQLite_Close(Db)
	Path := Home.Root . "read-only.sqlite"
	ReaderHome_Alter(Path, "CREATE TABLE t(x);")
	Db := SQLite_Open(Path, SQLiteConst.OPEN_RO)
	try AssertEqual(0, KLR_EnsureTypingProjectionTable(Db))
	finally SQLite_Close(Db)
	ReaderHome_Alter(Path, "CREATE TABLE klr_reader_typing_counts(device_id TEXT,event_id INTEGER,chars INTEGER);")
	Db := SQLite_Open(Path, SQLiteConst.OPEN_RO)
	try AssertEqual(0, KLR_EnsureTypingProjectionTable(Db), "a column that cannot be added")
	finally SQLite_Close(Db)
}
Test("Typing counts: their table is made, or completed (typing-tables)", ReaderHome_Run.Bind(_KTY_Tables))





; =============================
; =============================
; ======= 3/ The events =======
; =============================
; =============================

; Four events of two devices on three days.
_KTY_Seed(Db) {
	ReaderLedger_PutTyping(Db, "pc", 1, "2026-03-04", "a.exe", '[["a",100],["b",3000],["c",50,{"s":1}],["[BS]",10]]')
	ReaderLedger_PutTyping(Db, "pc", 2, "2026-03-05", "a.exe", '[["d",2001]]')
	ReaderLedger_PutTyping(Db, "pc", 3, "2026-03-06", "a.exe", "[]")
	ReaderLedger_PutTyping(Db, "qc", 4, "2026-03-05", "a.exe", '[["e",1]]')
}

_KTY_Prepared(Db, Lines) {
	Saved := KLWConst.THINK_PAUSE_MS
	try {
		KLWConst.THINK_PAUSE_MS := 2000
		_KTY_Seed(Db)
		All := "1:3 1 3000 2000|2:1 1 2001 2000|3:0 0 0 2000|4:1 0 0 2000"
		AssertEqual("1 1|2|3|4", KLR_PrepareTypingProjection(Db) . " " . _KTY_Texts(Db))
		AssertEqual(All, _KTY_Counts(Db))
		SQLite_Exec(Db, "DELETE FROM temp.klr_reader_typing_payload;UPDATE klr_reader_typing_counts SET chars=9;")
		AssertEqual("1  1:9 1 3000 2000|2:9 1 2001 2000|3:9 0 0 2000|4:9 0 0 2000", KLR_PrepareTypingProjection(Db, 0, false) . " " . _KTY_Texts(Db) . " " . _KTY_Counts(Db),
			"a count already made is kept")
		AssertEqual("1 1|2|3|4", KLR_PrepareTypingProjection(Db) . " " . _KTY_Texts(Db), "a replay needs the texts again")
		AssertEqual(All, _KTY_Counts(Db))
		for Field in ["pauses", "think_time_ms", "think_pause_ms"] {
			SQLite_Exec(Db, "UPDATE klr_reader_typing_counts SET chars=9," . Field . "=NULL WHERE event_id=2;")
			AssertEqual("1 " . All, KLR_PrepareTypingProjection(Db, 0, false) . " " . _KTY_Counts(Db), "a count without " . Field . " is made again")
		}
		KLWConst.THINK_PAUSE_MS := 3000
		AssertEqual("1 1:3 0 0 3000|2:1 0 0 3000|3:0 0 0 3000|4:1 0 0 3000", KLR_PrepareTypingProjection(Db, 0, false) . " " . _KTY_Counts(Db), "another limit counts all again")
	} finally KLWConst.THINK_PAUSE_MS := Saved
	AssertEqual(0, Lines.Length)
}
Test("Typing counts: an event is counted once, and again when its count is incomplete (typing-prepared)", ReaderStore_Run.Bind(_KTY_Prepared))

_KTY_SomeDays(Db, Lines) {
	_KTY_Seed(Db)
	Keys() => ReaderLedger_Read(Db, "SELECT COUNT(*) FROM sqlite_temp_master WHERE name='klr_reader_typing_keys';")
	Ids() => ReaderLedger_Read(Db, "SELECT event_id FROM klr_reader_typing_counts ORDER BY 1;")
	AssertEqual("1  ", KLR_PrepareTypingProjection(Db, []) . " " . Ids() . " " . _KTY_Texts(Db), "no day, no event")
	AssertEqual("1 2|4  0", KLR_PrepareTypingProjection(Db, ["2026-03-05"], false) . " " . Ids() . " " . _KTY_Texts(Db) . " " . Keys())
	AssertEqual("1 2|4 2|4", KLR_PrepareTypingProjection(Db, ["2026-03-05"]) . " " . Ids() . " " . _KTY_Texts(Db))
	SQLite_Exec(Db, "DELETE FROM temp.klr_reader_typing_payload;CREATE TEMP TABLE klr_replay_scope(device_id,date,app);INSERT INTO temp.klr_replay_scope VALUES('qc','2026-03-05','a.exe');")
	AssertEqual("1 1|2|4 1|4", KLR_PrepareTypingProjection(Db, ["2026-03-04", "2026-03-05"], true, true) . " " . Ids() . " " . _KTY_Texts(Db),
		"only a replayed app needs its text, and an uncounted event")
	SQLite_Exec(Db, "CREATE TEMP TABLE klr_reader_typing_keys(x);")
	AssertEqual("0 1", KLR_PrepareTypingProjection(Db, ["2026-03-05"]) . " " . Keys(), "another owner's table stays")
	AssertContains(Lines[Lines.Length], "[ERROR] [KLReader] Scoped typing projection failed; discard the private candidate.")
}
Test("Typing counts: a refresh counts its own days (typing-some-days)", ReaderStore_Run.Bind(_KTY_SomeDays))

_KTY_Pages(Db, Lines) {
	Sql := "BEGIN;"
	for Device in ["a", "b"]
		loop 150
			Sql .= ReaderLedger_Insert("events_typing", ReaderLedger_TypingFields(Device, A_Index, "2026-03-04", "a.exe", '[["a",1]]')*)
	AssertTrue(SQLite_Exec(Db, Sql . "COMMIT;"))
	Count() => ReaderLedger_Read(Db, "SELECT COUNT(*),SUM(chars) FROM klr_reader_typing_counts;")
	AssertEqual("1 300 300", KLR_PrepareTypingProjection(Db) . " " . Count())
	SQLite_Exec(Db, "DELETE FROM klr_reader_typing_counts;")
	AssertEqual("1 300 300", KLR_PrepareTypingProjection(Db, ["2026-03-04"]) . " " . Count(), "many events are all counted, by device and number")
}
Test("Typing counts: a long history is counted page after page (typing-pages)", ReaderStore_Run.Bind(_KTY_Pages))

_KTY_Refusals(Db, Lines) {
	global KLRLastReplayFailure
	Saved := KLRLastReplayFailure
	try {
		KLRLastReplayFailure := Map()
		ReaderLedger_PutTyping(Db, "pc", 1, "2026-03-04", "a.exe", '[["a",1]]'), ReaderLedger_PutTyping(Db, "pc", 7, "2026-03-04", "a.exe", '[["a","x"]]')
		AssertEqual(0, KLR_PrepareTypingProjection(Db))
		AssertContains(Lines[Lines.Length], "[ERROR] [KLReader] Typing pause projection failed for device=pc id=7.")
		AssertEqual("typing-projection pc 2 7 2026-03-04 09:37:00.000 1", KLRLastReplayFailure["sweep"] . " " . KLRLastReplayFailure["device_id"] . " " . KLRLastReplayFailure["row_index"] . " "
			. KLRLastReplayFailure["row_id"] . " " . KLRLastReplayFailure["timestamp"] . " " . (KLRLastReplayFailure["root_error"].Message == KLRLastReplayFailure["message"]))
		SQLite_Exec(Db, "DELETE FROM events_typing WHERE id=7;CREATE TRIGGER stop BEFORE INSERT ON klr_reader_typing_counts BEGIN SELECT RAISE(ABORT,'no'); END;")
		AssertEqual(0, KLR_PrepareTypingProjection(Db))
		AssertContains(Lines[Lines.Length], "[ERROR] [KLReader] Typing projection cache write failed; retaining the last-good dashboard projection.")
		if !SQLite_IsAutocommit(Db)
			SQLite_Exec(Db, "ROLLBACK;")
		SQLite_Exec(Db, "DROP TRIGGER stop;DROP TABLE events_typing;")
		AssertEqual(0, KLR_PrepareTypingProjection(Db))
		AssertContains(Lines[Lines.Length], "[ERROR] [KLReader] Typing projection query failed: ")
	} finally KLRLastReplayFailure := Saved
}
Test("Typing counts: an event that cannot be counted stops the count (typing-refusals)", ReaderStore_Run.Bind(_KTY_Refusals))
