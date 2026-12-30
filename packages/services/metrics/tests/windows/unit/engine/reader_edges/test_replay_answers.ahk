; tests/unit/metrics/engine/reader_edges/test_replay_answers.ahk

; ==============================================================================
; MODULE: Reader Replay Answers Tests
; DESCRIPTION:
; The stored events walked again: in which order, for which device, what a
; replay that stops keeps to say why, and the live counts written in one piece.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk
#Include %A_ScriptDir%/support/metrics/stand_ins.ahk





; ======================================
; ======================================
; ======= 1/ A replay that stops =======
; ======================================
; ======================================

_RQY_Broken(Text, *) {
	throw Error(Text)
}

; What a call answers with Steps in place, the failure it keeps, then what is
; noted and reported.
_RQY_Ask(Home, Call, Steps*) {
	global KLRLastReplayFailure := Map()
	Home.Story := "", ReaderStore_ForgetLines(Home.Lines)
	try Result := StandIns_Run(Steps, Call)
	catch Error as Failure
		Result := "throws " . Failure.Message
	Kept := ""
	if KLRLastReplayFailure.Count {
		for Name in ["sweep", "device_id", "row_index", "row_id", "timestamp", "message"]
			Kept .= " " . KLRLastReplayFailure[Name]
		Kept := " kept" . Kept . (KLRLastReplayFailure["root_error"] = 0 ? "" : " " . Type(KLRLastReplayFailure["root_error"]))
	}
	for Line in ReaderLedger_Said(Home.Lines)
		Home.Story .= " // " . RegExReplace(Line, "^.*\[KLReader\] ")
	return "<" . _WKB_Text(Result) . ">" . Kept . Home.Story
}

_RQY_Note(Home, Name, Answer := true) => (Args*) => (Home.Story .= " " . Name . _WKB_Text(Args), Answer)

; Replays with every step answered; Steps replace those that go through.
_RQY_Replay(Home, Steps*) {
	Sweep(Db, Sql, Consumer, Name, Device) => (Home.Story .= " " . Name . ":" . Device, true)
	return _RQY_Ask(Home, () => KLR_RebuildWalkerAggregates(7, true), KLR_RebuildTitleCounts, (*) => true, SQLite_Query, (*) => [Map("device_id", "pc")],
		KLR_LegacyRowOffset, (*) => "", KLR_ReplaySweep, Sweep, KLR_ReplayFlush, () => true, KLR_TrimTitles, (*) => true, Steps*)
}

; Answers a sweep that stops at Last.
_RQY_Until(Home, Last, Db, Sql, Consumer, Name, Device) {
	if Name = Last
		Home.Story .= " until " . Name
	return Name != Last
}

_RQY_Stops(Home) {
	AssertEqual("<0> logical:pc window:pc system:pc", _RQY_Replay(Home), "whole")
	AssertEqual("<-1>{activity:{} device_id:pc entries_since_flush:0 legacy_offset: legacy_rows:0 ok:1 replayed:0}", _RQY_Replay(Home, KLR_ReplaySweep, (*) => (KLRReplay.Delete("db"), Home.Story .= _WKB_Text(KLRReplay), false)), "state")
	for Stop in ["logical", "window", "system"]
		AssertEqual("<-1> until " . Stop, _RQY_Replay(Home, KLR_ReplaySweep, _RQY_Until.Bind(Home, Stop)), "a sweep that stops")
	AssertEqual("<0>", _RQY_Replay(Home, SQLite_Query, (*) => [Map()]), "nobody")
	AssertEqual("<-1> kept flush pc 0 unknown unknown walker aggregate flush failed logical:pc window:pc system:pc", _RQY_Replay(Home, KLR_ReplayFlush, () => false), "flush")
	AssertEqual("<-1> kept title-cap unknown 0 unknown unknown final title pruning failed logical:pc window:pc system:pc", _RQY_Replay(Home, KLR_TrimTitles, (*) => false), "trim")
	AssertEqual("<-1> kept title-counts unknown 0 unknown unknown title count restoration failed", _RQY_Replay(Home, KLR_RebuildTitleCounts, (*) => false), "titles")
	AssertEqual("<-1> kept driver unknown 0 unknown unknown no devices Error", _RQY_Replay(Home, SQLite_Query, _RQY_Broken.Bind("no devices")), "query")
	Walk(Args*) => () => KLR_RebuildWalkerAggregates(Args*)
	AssertEqual("<-1> kept typing-projection unknown 0 unknown unknown typing projection preparation failed typing[7 0 1 0]", _RQY_Ask(Home, Walk(7), KLR_PrepareTypingProjection, _RQY_Note(Home, "typing", false)), "typing")
	AssertEqual("<-1>", _RQY_Ask(Home, Walk(0), KLR_PrepareTypingProjection, _RQY_Note(Home, "typing", false)), "no store")
	AssertEqual("<0>", _RQY_Ask(Home, Walk(7, true, []), KLR_RebuildTitleCounts, _RQY_Note(Home, "titles", false)), "no day")
	Each(Fields*) => (Db, Sql, Consumer, YieldEvery, Failure) => (Home.Story .= " every " . YieldEvery, (Fields.Length ? Failure["error"] := Fields[1] : 0), -1)
	Row() => KLR_ReplaySweep(7, "sql", 0, "window", "pc")
	AssertEqual("<0> kept window pc 0 unknown unknown bad row ValueError every 0", _RQY_Ask(Home, Row, SQLite_EachRow, Each(ValueError("bad row"))), "row")
	AssertEqual("<0> kept window pc 0 unknown unknown SQLite row iteration failed every 0", _RQY_Ask(Home, Row, SQLite_EachRow, Each()), "rows")
}
Test("Reader replay: a replay that stops keeps why, and shows nothing (reader-replay-stops)", ReaderLedger_Build.Bind(_RQY_Stops))





; ===========================
; ===========================
; ======= 2/ Each row =======
; ===========================
; ===========================

_RQY_Order(Home) {
	Db := ReaderStore_Open()
	try {
		AssertTrue(KLR_LoadSchema(Db))
		for Id in [1, 3]
			ReaderLedger_PutTyping(Db, "pc", Id, "2026-03-04", "a.exe", ReaderLedger_Keys("ab"))
		ReaderStore_Put(Db, "events_shortcut", "device_id", "pc", "id", 2, "ts", "2026-03-04 10:00:00.000", "date", "2026-03-04", "app", "a.exe", "key", "Ctrl+C")
		for Id, Hour in Map(1, "12", 2, "11") {
			ReaderStore_Put(Db, "events_window_switch", "device_id", "pc", "id", Id, "ts", "2026-03-04 " . Hour . ":00:00.000", "date", "2026-03-04", "app", "w" . Hour, "duration_ms", 5)
			ReaderStore_Put(Db, "events_system", "device_id", "pc", "id", Id, "ts", "2026-03-04 " . Hour . ":00:00.000", "date", "2026-03-04", "action", "s" . Hour)
		}
		Seen := ""
		Note(Field) => (Row) => (Seen .= " " . Row[Field], true)
		StandIns_Run([KLR_ReplayLogicalRow, Note("id"), KLR_ReplayWindowRow, Note("app"), KLR_ReplaySystemRow, Note("action")],
			() => AssertEqual(0, KLR_RebuildWalkerAggregates(Db)))
		AssertEqual(" 1 2 3 w11 w12 s11 s12", Seen, "typing as it was stored, windows and system by the clock")
	} finally SQLite_Close(Db)
}
Test("Reader replay: events are walked in the order they came (reader-replay-order)", ReaderLedger_Build.Bind(_RQY_Order))

_RQY_Rows(Home) {
	Walked := [KLR_ReplayActivityEntry, _RQY_Note(Home, "walked"), KLR_ReplayCountAndMaybeFlush, () => "counted"]
	for Name, Row in Map("no events", Map("events_json", "{}"), "not marked", Map("source_kind", "llm_accepted", "context", "x"), "nothing", Map())
		AssertEqual("<1>", _RQY_Ask(Home, KLR_ReplayLogicalRow.Bind(Row), Walked*), Name . ": the row is left out and the replay goes on")
	AssertEqual("", KLR_RowValue(Map(), "x"), "a value a row lacks")
	Entry := () => KLR_ReplayActivityEntry(Map("timestamp", "2026-03-04 10:00:00.000"))
	Saved := KLRReplay
	try {
		global KLRReplay := Map("activity", Map())
		_RQY_Ask(Home, Entry, KLW_WalkTypingEntry, (*) => 0, KLW_NewActivity, () => "new")
		AssertEqual("{Unknown:{2026-03-04:new}}", _WKB_Text(KLRReplay["activity"]), "an entry without an application")
	} finally KLRReplay := Saved
}
Test("Reader replay: a row that says nothing is passed (reader-replay-rows)", ReaderLedger_Build.Bind(_RQY_Rows))





; ===================================
; ===================================
; ======= 3/ All or nothing =========
; ===================================
; ===================================

; Answers a store that refuses the statement Refused; Idle says, call after
; call, whether no transaction is open.
_RQY_Store(Home, Refused, Idle*) {
	Run(Db, Sql) => (Home.Story .= " " . (Verb := RegExReplace(Sql, "^(\w+)[\s\S]*$", "$1")), !(Verb ~= "^(" . Refused . ")$"))
	return [SQLite_Exec, Run, SQLite_IsAutocommit, (*) => Idle.Length ? Idle.RemoveAt(1) : true, SQLite_LastError, (*) => "why", KLR_RebuildAggregates, (*) => true,
		KLW_BuildBatchSql, () => "write", KLR_ResetCache, () => Home.Story .= " reset"]
}

_RQY_Whole(Home) {
	Refresh() => KLR_RefreshResidentAggregates(7)
	Drain() => KLR_InjectKlwBatch(7)
	Ask(Call, Refused) => _RQY_Ask(Home, Call, _RQY_Store(Home, Refused, true, false)*)
	Failed := " // Resident aggregate refresh failed: Resident aggregate refresh "
	AssertEqual("<1> BEGIN COMMIT", Ask(Refresh, "none"), "counts written in one piece")
	AssertEqual("<0> BEGIN" . Failed . "begin failed: why.", Ask(Refresh, "BEGIN"))
	AssertEqual("<0> BEGIN COMMIT ROLLBACK" . Failed . "commit failed: why.", Ask(Refresh, "COMMIT"))
	AssertEqual("<0> BEGIN COMMIT ROLLBACK" . Failed . "commit failed: why | Rollback failed: why.", Ask(Refresh, "COMMIT|ROLLBACK"), "a private store is left alone")
	Stopped := "Live walker drain commit failed: why", Told := " // Live walker drain failed: "
	AssertEqual("<1> BEGIN write COMMIT", Ask(Drain, "none"), "the live counts too")
	AssertEqual("<throws Live walker drain begin failed: why> BEGIN" . Told . "Live walker drain begin failed: why.", Ask(Drain, "BEGIN"))
	AssertEqual("<throws " . Stopped . "> BEGIN write COMMIT ROLLBACK" . Told . Stopped . ".", Ask(Drain, "COMMIT"))
	Stopped .= " | Rollback failed: why"
	AssertEqual("<throws " . Stopped . "> BEGIN write COMMIT ROLLBACK" . Told . Stopped . ".", Ask(Drain, "COMMIT|ROLLBACK"))
	AssertEqual("<1>", _RQY_Ask(Home, Drain, KLW_BuildBatchSql, () => "", SQLite_IsAutocommit, (*) => true, SQLite_Exec, _RQY_Note(Home, "run")), "no count")
	Saved := KLRReplay
	try {
		global KLRReplay := Map("device_id", "pc", "entries_since_flush", 3, "db", 7)
		AssertEqual("<1> build[pc 0]", _RQY_Ask(Home, KLR_ReplayFlush, KLW_BuildBatchSql, _RQY_Note(Home, "build", ""), SQLite_Exec, _RQY_Note(Home, "run")), "no flush")
	} finally KLRReplay := Saved
}
Test("Reader replay: counts are written whole or not at all (reader-replay-whole)", ReaderLedger_Build.Bind(_RQY_Whole))
