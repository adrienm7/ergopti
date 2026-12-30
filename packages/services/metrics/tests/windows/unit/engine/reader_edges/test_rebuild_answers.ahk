; tests/unit/metrics/engine/reader_edges/test_rebuild_answers.ahk

; ==============================================================================
; MODULE: Reader Rebuild Answers Tests
; DESCRIPTION:
; A large store rebuilt newest day first: what it answers, closes and reports
; when a step refuses, when it shows its progress, and what a checkpoint asks.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk
#Include %A_ScriptDir%/support/metrics/stand_ins.ahk





; ====================================
; ====================================
; ======= 1/ The whole rebuild =======
; ====================================
; ====================================

_RQB_Broken(Text, *) {
	throw Error(Text)
}

; What a call answers with Steps in place, then what is noted and reported.
_RQB_Ask(Home, Call, Steps*) {
	Home.Story := "", ReaderStore_ForgetLines(Home.Lines)
	try Result := _WKB_Text(StandIns_Run(Steps, Call))
	catch Error as Failure
		Result := "throws " . Type(Failure) . " " . Failure.Message
	for Line in ReaderLedger_Said(Home.Lines)
		Home.Story .= " // " . RegExReplace(Line, "^.*\[KLReader\] ")
	return "<" . Result . ">" . Home.Story
}

_RQB_Note(Home, Name, Answer := true) => (Args*) => (Home.Story .= " " . Name . _WKB_Text(Args), Answer)

; Answers the guard: held once Waited says whether another worker had it.
_RQB_Guard(Guard, Waits) => {call: (This, Folder, Log, &Waited) => (Waited := Waits, Guard)}

; Rebuilds one ledger read in Reads steps; Steps replace those that go through.
_RQB_Rebuild(Home, Reads, Steps*) {
	Left := Reads
	Read(State, Ledger) => (Home.Story .= " read", Ledger["finished"] := --Left <= 0, true)
	return _RQB_Ask(Home, () => KLR_BuildColdSegmented("md\", "log", ["one"]), _KLR_RebuildAcquire, _RQB_Guard(3, false), KLR_OpenCandidate, () => 77,
		KLR_LedgerSnapshot, (*) => Map("ok", true, "size", 9), _KLR_RebuildResume, (*) => false, KLR_LoadSchema, (*) => true, KLR_LoadPurgeSchema, (*) => true,
		KLR_EnsureTypingProjectionTable, (*) => true, _KLR_RebuildInstallFirstWins, (*) => true, _KLR_RebuildDropFirstWinsSql, (*) => "drop",
		_KLR_RebuildStep, Read, _KLR_RebuildRound, (State, Final) => (State["rounds"] += 1, Home.Story .= " round" . Final),
		_KLR_RebuildCheckpoint, (*) => Home.Story .= " checkpoint", _KLR_RebuildNotify, (State, Final, After := true) => Home.Story .= " progress" . Final . After,
		SQLite_Exec, (Db, Sql) => (Home.Story .= " " . Sql, true), KLW_ResetBatch, () => Home.Story .= " forget",
		KLR_PrefetchDebug, (Log, Text) => Home.Story .= " [" . Text . "]", FSExists, (*) => false,
		SQLite_Close, (Db) => Home.Story .= " close" . Db, FSCloseExclusiveGuard, (Guard) => Home.Story .= " release" . Guard, Steps*)
}

_RQB_Stops(Home) {
	Done := "<{checkpoint:md\cache\rebuild.sqlite db:77 ok:1 sizes:{one:9} snapshots:{one:{ok:1 size:9}}}>", Nothing := "<{db:0 ok:0 sizes:{}}>"
	Begun := " // Newest-first metrics rebuild of 9 byte(s) in 1 ledger(s), 0 byte(s) resumed.", Ended := " // Newest-first metrics rebuild finished in "
	Failed := " // Newest-first metrics rebuild failed: ", Kept := ". Dashboard retains its last-good data."
	AssertEqual(Done . " read round0 round1 drop forget [KLR newest-first rebuild in 0ms] release3" . Begun . "" . Ended . "0 ms.", _RQB_Rebuild(Home, 1), "whole")
	AssertEqual(Nothing, _RQB_Rebuild(Home, 1, _KLR_RebuildAcquire, _RQB_Guard(0, false)), "held")
	AssertEqual("<{db:0 ok:0 peer_published:1 sizes:{}}> release3", _RQB_Rebuild(Home, 1, _KLR_RebuildAcquire, _RQB_Guard(3, true), FSExists, (Path) => Path = "md\cache\reader.sqlite"), "peer")
	AssertEqual(Done . " read round0 round1 drop forget [KLR newest-first rebuild in 0ms] release3" . Begun . "" . Ended . "0 ms.", _RQB_Rebuild(Home, 1, _KLR_RebuildAcquire, _RQB_Guard(3, true)), "peer gone")
	AssertEqual(Done . " read round0 round1 drop forget [KLR newest-first rebuild in 0ms] release3" . Begun . "" . Ended . "0 ms.", _RQB_Rebuild(Home, 1, FSExists, (*) => true), "image")
	AssertEqual(Nothing . " release3 // Newest-first metrics rebuild could not open its private database.", _RQB_Rebuild(Home, 1, KLR_OpenCandidate, () => 0), "closed")
	AssertEqual(Nothing . " close77 release3" . Failed . "a ledger identity could not be observed" . Kept, _RQB_Rebuild(Home, 1, KLR_LedgerSnapshot, (*) => Map()), "snapshot")
	AssertEqual(Nothing . " close77 release3" . Failed . "schema.sql missing or invalid" . Kept, _RQB_Rebuild(Home, 1, KLR_LoadSchema, (*) => false), "schema")
	AssertEqual(Done . " read round0 round1 drop forget [KLR newest-first rebuild in 0ms] release3" . Begun . "" . Ended . "0 ms.", _RQB_Rebuild(Home, 1, _KLR_RebuildResume, (*) => true, KLR_LoadSchema, (*) => false), "resumed")
	AssertEqual(Nothing . " close77 release3" . Failed . "the resumed checkpoint could not take the current purge schema" . Kept, _RQB_Rebuild(Home, 1, _KLR_RebuildResume, (*) => true, KLR_LoadPurgeSchema, (*) => false), "purge")
	AssertEqual(Done . " read round0 round1 drop forget [KLR newest-first rebuild in 0ms] release3" . Begun . "" . Ended . "0 ms.", _RQB_Rebuild(Home, 1, KLR_LoadPurgeSchema, (*) => false), "purge fresh")
	AssertEqual(Nothing . " close77 release3" . Failed . "temporary rebuild storage could not be prepared" . Kept, _RQB_Rebuild(Home, 1, KLR_EnsureTypingProjectionTable, (*) => false), "typing")
	AssertEqual(Nothing . " close77 release3" . Failed . "temporary rebuild storage could not be prepared" . Kept, _RQB_Rebuild(Home, 1, _KLR_RebuildInstallFirstWins, (*) => false), "first")
	AssertEqual(Nothing . " read round0 round1 close77 release3" . Begun . "" . Failed . "temporary first-wins triggers could not be removed" . Kept, _RQB_Rebuild(Home, 1, SQLite_Exec, (*) => false), "drop")
	AssertEqual(Nothing . " close77 release3" . Begun . "" . Failed . "Error" . Kept, _RQB_Rebuild(Home, 1, _KLR_RebuildStep, _RQB_Broken.Bind("secret")), "broken")
	Holes(State, Ledger) => (State["nul_bytes"] += 4, Ledger["finished"] := true)
	AssertEqual(Done . " round0 round1 drop forget [KLR newest-first rebuild in 0ms] release3" . Begun . " // Metrics ledgers contain 4 NUL byte(s) from interrupted appends; the holes were skipped." . Ended . "0 ms.", _RQB_Rebuild(Home, 1, _KLR_RebuildStep, Holes), "holes")
}
Test("Reader rebuild: one that stops closes its store and says why (reader-rebuild-stops)", ReaderLedger_Rebuild.Bind(_RQB_Stops))

_RQB_Paced(Home) {
	Done := "<{checkpoint:md\cache\rebuild.sqlite db:77 ok:1 sizes:{one:9} snapshots:{one:{ok:1 size:9}}}>", Nothing := "<{db:0 ok:0 sizes:{}}>"
	Begun := " // Newest-first metrics rebuild of 9 byte(s) in 1 ledger(s), 0 byte(s) resumed.", Ended := " // Newest-first metrics rebuild finished in "
	Failed := " // Newest-first metrics rebuild failed: ", Kept := ". Dashboard retains its last-good data."
	Now := 1000
	KLRRebuild.now_fn := () => Now
	KLRRebuild.round_interval_ms := 100, KLRRebuild.checkpoint_interval_ms := 250
	; Four reads of 50 ms, then four of 100.
	Reads := 0
	Read(State, Ledger) => (Home.Story .= " read", Now += ++Reads > 4 ? 100 : 50, Ledger["finished"] := Reads = 8, true)
	AssertEqual(Done . " read round0 read progress00 read round0 read progress00 read round0 checkpoint read round0 read round0 read round0 checkpoint round1 drop forget [KLR newest-first rebuild in 600ms] release3" . Begun . "" . Ended . "600 ms.", _RQB_Rebuild(Home, 1, _KLR_RebuildStep, Read), "paced")
	Now := 1000, Reads := 0, KLRRebuild.stop_after_rounds := 2
	AssertEqual(Nothing . " read round0 read progress00 read round0 close77 release3" . Begun . "" . Failed . "stopped by the test seam" . Kept, _RQB_Rebuild(Home, 1, _KLR_RebuildStep, Read), "stopped")
	KLRRebuild.stop_after_rounds := 0, Reads := 0
	Skipped := 0
	AssertEqual(Done . " read read round0 round1 drop forget [KLR newest-first rebuild in 0ms] release3" . Begun . "" . Ended . "0 ms.", _RQB_Rebuild(Home, 1, _KLR_RebuildStep, (State, Ledger) => (Home.Story .= " read", Ledger["finished"] := ++Skipped = 2, Skipped = 2)), "carried")
}
Test("Reader rebuild: it shows its progress and keeps its place at its own pace (reader-rebuild-paced)", ReaderLedger_Rebuild.Bind(_RQB_Paced))





; ==================================
; ==================================
; ======= 2/ Its own steps =========
; ==================================
; ==================================

_RQB_Steps(Home) {
	Refused := "<throws KLRRebuildRefusal "
	Days := ["d1", "d2"]
	Roll(Steps*) => _RQB_Ask(Home, () => _KLR_RebuildRollUp(7, Days), KLR_PrepareTypingProjection, (Steps.Length ? Steps[1] : 0) = "typing" ? (*) => false : _RQB_Note(Home, "typing"),
		KLR_ClearAggregates, (Args*) => (Home.Story .= " clear" . _WKB_Text(Args), Steps[1] != "clear"), KLR_RebuildAggregates, (Args*) => (Home.Story .= " count" . _WKB_Text(Args), Steps[1] != "count"),
		KLR_RebuildWalkerAggregates, (Args*) => (Home.Story .= " walk" . _WKB_Text(Args), Steps[1] = "walk" ? -1 : 0), SQLite_Exec, (Db, Sql) => (Home.Story .= " forget", Steps[1] != "forget"))
	global KLRReplayDiagnosticFn, KLRLastReplayFailure
	Diagnostic := KLRReplayDiagnosticFn
	try {
		KLRReplayDiagnosticFn := (Failure) => Home.Story .= " asked" . _WKB_Text(Failure)
		KLRLastReplayFailure := Map()
		AssertEqual("<> typing[7 [d1 d2] 1] clear[7 [d1 d2]] count[7 [d1 d2]] walk[7 1 [d1 d2]] forget", Roll("none"), "roll")
		AssertEqual(Refused . "typing projection failed>", Roll("typing"), "roll")
		AssertEqual(Refused . "aggregate rollup failed> typing[7 [d1 d2] 1] clear[7 [d1 d2]]", Roll("clear"), "roll")
		AssertEqual(Refused . "aggregate rollup failed> typing[7 [d1 d2] 1] clear[7 [d1 d2]] count[7 [d1 d2]]", Roll("count"), "roll")
		AssertEqual(Refused . "walker replay failed> typing[7 [d1 d2] 1] clear[7 [d1 d2]] count[7 [d1 d2]] walk[7 1 [d1 d2]]", Roll("walk"), "roll")
		AssertEqual(Refused . "replayed typing payloads could not be released> typing[7 [d1 d2] 1] clear[7 [d1 d2]] count[7 [d1 d2]] walk[7 1 [d1 d2]] forget", Roll("forget"), "roll")
		KLRLastReplayFailure := Map("sweep", "x")
		AssertEqual(Refused . "walker replay failed> typing[7 [d1 d2] 1] clear[7 [d1 d2]] count[7 [d1 d2]] walk[7 1 [d1 d2]] asked{sweep:x}", Roll("walk"), "roll")
	} finally KLRReplayDiagnosticFn := Diagnostic, KLRLastReplayFailure := Map()

	Run(Seen, Stop, Result, Idle) => _RQB_Ask(Home, () => _KLR_RebuildExecute(7, "sql"), _KLR_RebuildSeenTables, (*) => Seen,
		SQLite_Exec, (Db, Sql) => (Home.Story .= " {" . Sql . "}", Sql != Stop), SQLite_ExecReturnCarry, (*) => Result, SQLite_IsAutocommit, (*) => Idle)
	Done := Map("ok", true)
	AssertEqual("<> {DELETE FROM temp.a;DELETE FROM temp.b;}", Run(["a", "b"], "", Done, true), "run")
	AssertEqual(Refused . "per-span first-copy ownership could not be reset>", Run([], "", Done, true), "run none")
	AssertEqual(Refused . "per-span first-copy ownership could not be reset> {DELETE FROM temp.a;}", Run(["a"], "DELETE FROM temp.a;", Done, true), "run reset")
	AssertEqual(Refused . "a ledger batch was rejected by SQLite> {DELETE FROM temp.a;}", Run(["a"], "", Map(), true), "run refused")
	AssertEqual("<> {DELETE FROM temp.a;} {rest}", Run(["a"], "", Map("ok", true, "carry", "rest"), true), "run rest")
	AssertEqual(Refused . "a ledger segment ended inside a statement> {DELETE FROM temp.a;} {rest}", Run(["a"], "rest", Map("ok", true, "carry", "rest"), true), "run rest refused")
	AssertEqual(Refused . "a ledger segment ended inside a transaction> {DELETE FROM temp.a;} {ROLLBACK;}", Run(["a"], "", Done, false), "run open")

	Snapshot(Size, Written := 1, Volume := 1) => Map("ok", true, "size", Size, "volume", Volume, "index_high", 1, "index_low", 1, "write_high", Written, "write_low", 1)
	Ledger := Map("path", "one", "snapshot", Snapshot(9), "end", 8)
	Bytes(Read, Continues := true) => _RQB_Ask(Home, () => _KLR_RebuildReadBytes(Ledger, 2, 3) = Read,
		KLR_LedgerContinues, (Path, Consumed) => Continues && Path = "one" && Consumed = Ledger["snapshot"], FSReadRange, (Args*) => (Home.Story .= _WKB_Text(Args), Read))
	AssertEqual("<1>[one 2 3 1]", Bytes(Map("ok", true, "snapshot", Snapshot(9))), "bytes")
	AssertEqual(Refused . "a ledger range could not be read>[one 2 3 1]", Bytes(Map("ok", false)), "bytes refused")
	AssertEqual(Refused . "a ledger was replaced or rewritten during the rebuild>[one 2 3 1]", Bytes(Map("ok", true, "snapshot", Snapshot(9, 1, 2))), "bytes other")
	AssertEqual(Refused . "a ledger was replaced or rewritten during the rebuild>[one 2 3 1]", Bytes(Map("ok", true, "snapshot", Snapshot(9, 2))), "bytes rewritten")
	AssertEqual("<1>[one 2 3 1]", Bytes(Map("ok", true, "snapshot", Snapshot(10, 2))), "bytes grown")
	AssertEqual(Refused . "a ledger was replaced or rewritten during the rebuild>[one 2 3 1]", Bytes(Map("ok", true, "snapshot", Snapshot(10, 2)), false), "bytes grown over others")
	AssertEqual("<1>[one 2 3 1]", Bytes(Map("ok", true, "snapshot", Snapshot(8, 2))), "bytes still")
	AssertEqual(Refused . "a ledger was replaced or rewritten during the rebuild>[one 2 3 1]", Bytes(Map("ok", true, "snapshot", Snapshot(7, 2))), "bytes shrunk")
}
Test("Reader rebuild: each step refuses what it cannot trust (reader-rebuild-steps)", ReaderLedger_Rebuild.Bind(_RQB_Steps))

_RQB_Reports(Home) {
	State := Map("ledgers", [Map("end", 9, "cursor", 4), Map("end", 5, "cursor", 5)], "resumed_bytes", 2, "rounds", 3, "run_start", 400,
		"oldest_complete", "o", "newest_complete", "n", "db", 7)
	Seen := ""
	KLRRebuild.observer := (Info) => Seen .= _WKB_Text(Info)
	_KLR_RebuildNotify(State, true)
	AssertEqual("{db:7 done_bytes:5 elapsed_ms:600 final:1 newest_complete:n oldest_complete:o round:3 run_bytes:3 total_bytes:14}", Seen, "how far it is")
	Seen := "", _KLR_RebuildNotify(State, false, false)
	AssertEqual("{done_bytes:5 elapsed_ms:600 final:0 newest_complete:n oldest_complete:o round:3 run_bytes:3 total_bytes:14}", Seen, "how far it is")
	Waits := 0
	Lock(This, Path, &Contended) => (Home.Story .= " lock " . Path, Contended := Waits > 0, Waits-- > 0 ? 0 : 5)
	Acquire() {
		Guard := _KLR_RebuildAcquire(Home.Root, "log", &Waited)
		return Guard . " " . (IsSet(Waited) ? Waited : "unset")
	}
	Said := (Log, Text) => Home.Story .= " [" . Text . "]"
	Pace := KLRRebuildConst.PEER_POLL_MS
	try {
		KLRRebuildConst.PEER_POLL_MS := 1
		Name(Text) => StrReplace(Text, Home.Root, "<home>\")
		DirCreate(Home.Root . "cache"), FileAppend("", Home.Root . "cache\rebuild.sqlite.stage.1.2")
		AssertEqual("<5 0> lock <home>\cache\rebuild.lock", Name(_RQB_Ask(Home, Acquire, FSOpenExclusiveGuard, {call: Lock}, KLR_PrefetchDebug, Said)), "lock")
		AssertEqual("", FileExist(Home.Root . "cache\rebuild.sqlite.stage.1.2"), "what a killed worker left is removed")
		Waits := 2
		AssertEqual("<5 1> lock <home>\cache\rebuild.lock [KLR rebuild waits for a peer worker] lock <home>\cache\rebuild.lock lock <home>\cache\rebuild.lock", Name(_RQB_Ask(Home, Acquire, FSOpenExclusiveGuard, {call: Lock}, KLR_PrefetchDebug, Said)), "lock wait")
		AssertEqual("<0 0> // Metrics rebuild ownership was refused without a competing peer.", _RQB_Ask(Home, Acquire, FSOpenExclusiveGuard, {call: (This, Path, &Contended) => (Contended := false, 0)}), "lock refused")
		AssertEqual("<0 unset> // Metrics cache directory could not be created: no folder", _RQB_Ask(Home, Acquire, DirCreate, _RQB_Broken.Bind("no folder")), "lock folder")
	} finally KLRRebuildConst.PEER_POLL_MS := Pace
	Discard(Exists, Deletes) => _RQB_Ask(Home, () => (KLR_RebuildDiscardCheckpoint("md\"), 1), FSExists, (Path) => Exists, FSDelete, (Path) => (Home.Story .= " delete " . Path, Deletes))
	AssertEqual("<1> delete md\cache\rebuild.sqlite", Discard(true, true), "discard")
	AssertEqual("<1>", Discard(false, false), "discard none")
	AssertEqual("<1> delete md\cache\rebuild.sqlite // Finished metrics rebuild checkpoint could not be deleted.", Discard(true, false), "discard refused")
}
Test("Reader rebuild: one worker at a time, and it says how far it is (reader-rebuild-reports)", ReaderLedger_Rebuild.Bind(_RQB_Reports))
