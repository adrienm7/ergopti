; tests/unit/metrics/engine/reader_edges/test_first_steps.ahk

; ==============================================================================
; MODULE: Reader First Steps Tests
; DESCRIPTION:
; What the reader starts from, the bounds it opens its databases with, and what
; it answers when the first step of a refresh is refused.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk
#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk
#Include %A_ScriptDir%/support/metrics/stand_ins.ahk





; ================================
; ================================
; ======= 1/ What it opens =======
; ================================
; ================================

Test("Reader start: a process that has read nothing holds nothing (reader-start-nothing)",
	ChildCases_Run.Bind("reader\first_state_body.ahk", 4))

_RQF_Opens(Home) {
	Opened := []
	Open() => StandIns_Run([SQLite_Open, (Path) => "in " . Path, SQLite_OpenPrivateDisk, (KiB) => "on disk, " . KiB . " KiB in memory",
		SQLite_OpenCopyOnWrite, (Source, Bytes, KiB) => Source . " grows by " . (Bytes - KLReadConst.WORKER_OVERLAY_SLACK_BYTES) . ", " . KiB . " KiB in memory"],
		() => KLR_OpenCandidate() . " | " . KLR_OpenOverlayCandidate(7, Map("one", Map("sql", "abc"), "two", Map("sql", "defg")))
			. " | " . KLR_OpenOverlayCandidate(7, Map()))
	Overlays := " | 7 grows by 224, 65536 KiB in memory | 7 grows by 0, 65536 KiB in memory"
	AssertEqual("in :memory:" . Overlays, Open(), "the driver's own store never goes to a disk")
	KLRCache.disposable := true
	AssertEqual("on disk, 65536 KiB in memory" . Overlays, Open(), "a worker keeps 64 MiB of its store in memory")
}
Test("Reader start: a store is opened within its bounds (reader-start-bounds)", ReaderLedger_Build.Bind(_RQF_Opens))

_RQF_Bounded(Home) {
	global KLRReplay
	for Code, Sql in KLR_NgramProjectionQueries("2026-03-04", "2026-03-04") {
		Limited := RegExMatch(Sql, " LIMIT (\d+)$", &Found) ? Found[1] : "none"
		AssertEqual(KLR_NGRAM_TYPE_TABLE.Has(Code) ? "50000" : "none", Limited, "the rows of " . Code)
	}
	Flushed := 0, Saved := KLRReplay
	Row() => (KLR_ReplayCountAndMaybeFlush(), Flushed)
	Count() {
		loop 499
			Row()
		return Flushed . " " . Row()
	}
	try {
		KLRReplay := Map("replayed", 0, "entries_since_flush", 0)
		AssertEqual("0 1", StandIns_Run([KLR_ReplayFlush, () => ++Flushed], Count), "a replay writes its counts every 500 rows")
	} finally KLRReplay := Saved
}
Test("Reader start: what is held at once is bounded (reader-start-held)", ReaderLedger_Build.Bind(_RQF_Bounded))





; =================================
; =================================
; ======= 2/ A step refused =======
; =================================
; =================================

; Takes one ledger tail in a store whose purge triggers are Purges; Ran is what
; running the tail answers.
_RQF_Take(Home, Ran, Purges := true) {
	KLRCache.last_sizes := Map("one", 4), ReaderStore_ForgetLines(Home.Lines)
	Text := _WKB_Text(StandIns_Run([KLR_LoadPurgeSchema, (*) => Purges, SQLite_ExecReturnCarry, (*) => Ran, SQLite_IsAutocommit, (*) => true],
		() => KLR_ApplyIncremental(7, Map("one", Map("sql", "x", "end_offset", 9)), Home.Log)))
	for Line in ReaderLedger_Said(Home.Lines)
		Text .= " // " . RegExReplace(Line, "^.*\[KLReader\] ")
	return Text . " // " . ReaderHome_Said(Home)
}

_RQF_Refused(Home) {
	Kept := " retaining the last-good dashboard projection. // ", Failed := " // Incremental metrics SQL execution failed;" . Kept
	AssertEqual("{incomplete:0 ok:0 retry:0} // Metrics purge triggers could not be installed;" . Kept, _RQF_Take(Home, Map("ok", true), false), "no purge trigger")
	AssertEqual("{incomplete:0 ok:1} // KLR incremental: 5 new byte(s) validated", _RQF_Take(Home, Map("ok", true)), "a tail that is run whole")
	AssertEqual("{incomplete:0 ok:0 retry:0}" . Failed, _RQF_Take(Home, Map()), "one the store does not answer for")
	AssertEqual("{incomplete:0 ok:0 retry:1}" . Failed, _RQF_Take(Home, Map("ok", false, "retry", true)), "one to try again")
	AssertEqual("{incomplete:1 ok:0} // KLR incremental writer boundary incomplete for one", _RQF_Take(Home, Map("ok", true, "carry", "INS")), "one cut short")
	AssertFalse(StandIns_Run([KLR_EnsureUtcOffsetColumn, (*) => false, SQLite_Exec, (*) => true], () => KLR_LoadPurgeSchema(7)), "a store that cannot be brought up to date")
	AssertFalse(StandIns_Run([KLR_EnsureTypingProjectionTable, (*) => false, SQLite_Exec, (*) => true], () => KLR_ReplayScopeBegin(7)), "a store that cannot hold clear text")
}
Test("Reader start: a refresh whose first step is refused takes nothing (reader-start-refused)", ReaderLedger_Build.Bind(_RQF_Refused))

_RQF_Prepared(Home) {
	Db := ReaderStore_Open(), Altered := 0
	Exec(This, Store, Sql) => (Altered += InStr(Sql, "ALTER TABLE") > 0, (Func.Prototype.Call)(This, Store, Sql))
	try AssertTrue(StandIns_Run([SQLite_Exec, {call: Exec}], () => KLR_EnsureTypingProjectionTable(Db)), "a new store is prepared")
	finally SQLite_Close(Db)
	AssertEqual(0, Altered, "and its table is made whole at once")
	AssertEqual("0", _KLR_ThinkingTimeSql(_KLR_AddThinkingTime(-0.0, -0.0)), "no time is never written as a negative zero")
	Named := ""
	for Statement in KLR_UtcOffsetStatements(["events_x"], "CREATE TRIGGER IF NOT EXISTS CREATE TRIGGER IF NOT EXISTS foo")
		Named .= InStr(Statement, "DROP") ? Statement : ""
	AssertEqual("DROP TRIGGER IF EXISTS CREATE;", Named, "a trigger is looked for after the one before it")
}
Test("Reader start: a new store is prepared in one step (reader-start-prepared)", ReaderLedger_Build.Bind(_RQF_Prepared))

_RQF_Unanswered(Home) {
	Snapshot := "", Offset := ""
	StandIns_Run([FSOpenStrict, (*) => 0], () => KLR_ExecLargeFile(7, "ledger", &Offset, &Snapshot))
	AssertEqual("0 {ok:0}", Offset . " " . _WKB_Text(Snapshot), "a ledger that is not read is told as not read")
	Said := ""
	Prepare(This, Name, Types*) {
		NumPut("Ptr", 8, Types[8]), NumPut("Ptr", Types[4], Types[10])
		return 0
	}
	Step(This, Name, Types*) => InStr(Name, "step") ? SQLiteConst.DONE : Prepare(This, Name, Types*)
	StandIns_Run([LoggerError, (Tag, Text, *) => Said .= Text, SQLite_FinalizeStatement, (*) => 0, DllCall, {call: Step}], () => SQLite_ExecReturnCarry(1, "a;"))
	AssertEqual("Metrics SQL parser made no forward progress.", Said, "a parser that stands still is reported")
}
Test("Reader start: a ledger that cannot be read on is told (reader-start-told)", ReaderLedger_Build.Bind(_RQF_Unanswered))
