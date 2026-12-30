; tests/unit/metrics/engine/reader_edges/test_rebuild_ends.ahk

; ==============================================================================
; MODULE: Reader Rebuild Ends Tests
; DESCRIPTION:
; Where a piece of a large ledger is cut, what a checkpoint holds and gives
; back, and the bounds the rebuild keeps when nothing changes them.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk
#Include %A_ScriptDir%/support/metrics/stand_ins.ahk





; ============================
; ============================
; ======= 1/ One piece =======
; ============================
; ============================

; Reads the piece Text that starts at byte Start, with other bytes right after it
; in memory; its first batch header is at byte First.
; @returns {String} The answer, what was run, and what waits for the piece before.
_RQE_Piece(Text, Start, First, Frontier := "9999-99-99") {
	Count := StrPut(Text, "UTF-8") - 1, Bytes := Buffer(Count + 8, 0), StrPut(Text . "beyond", Bytes, "UTF-8")
	Ledger := Map("path", "one", "frames", [[Start, Start + Count, First]], "frame_cursor", 1, "cursor", Start + Count, "carry", "+",
		"finished", false, "frontier", Frontier)
	State := Map("db", 7, "nul_bytes", 0, "done_boundary", "9999-99-99", "dirty", Map())
	Ran := "nothing"
	Answer := StandIns_Run([_KLR_RebuildReadBytes, (*) => Map("buffer", {Ptr: Bytes.Ptr, Size: Bytes.Size}, "nul_bytes", 0),
		_KLR_RebuildExecute, (Db, Sql) => Ran := Sql], () => _KLR_RebuildStep(State, Ledger))
	return Answer . " ran <" . Ran . "> kept <" . Ledger["carry"] . "> from " . Ledger["cursor"] . " " . Ledger["frontier"] . (Ledger["finished"] ? " done" : "")
}

_RQE_Pieces() {
	Header := "-- === ingest batch 2026-03-04 "
	AssertEqual("1 ran <é1+> kept <> from 0 9999-99-99 done", _RQE_Piece("é1", 0, -1), "the first piece is run whole")
	AssertEqual("1 ran <" . Header . "é+> kept <éà> from 10 2026-03-04", _RQE_Piece("éà" . Header . "é", 10, 14), "what comes before a header waits")
	AssertEqual("1 ran <" . Header . "+> kept <> from 10 2026-03-04", _RQE_Piece(Header, 10, 10), "nothing waits before a header that comes first")
	AssertEqual("0 ran <nothing> kept <éa+> from 10 9999-99-99", _RQE_Piece("éa", 10, -1), "a piece without a header waits whole")
	AssertEqual("0 ran <nothing> kept <éa+> from 10 9999-99-99", _RQE_Piece("éa", 10, 13), "so does one whose header is already read")
	AssertEqual("1 ran <" . Header . "+> kept <> from 10 2026-03-01", _RQE_Piece(Header, 10, 10, "2026-03-01"), "an older day already reached stays")
}
Test("Reader rebuild: a piece is cut at its first batch, to the byte (reader-rebuild-pieces)", _RQE_Pieces)

_RQE_Round() {
	Rolled := 0
	State := Map("db", 7, "done_boundary", "", "ledgers", [], "dirty", Map(), "rounds", 0, "oldest_complete", "", "newest_complete", "")
	StandIns_Run([SQLite_Query, (*) => [], SQLite_Exec, (*) => true, _KLR_RebuildRollUp, (*) => ++Rolled, _KLR_RebuildNotify, (*) => 0],
		() => _KLR_RebuildRound(State, true))
	AssertEqual("0 1", Rolled . " " . State["rounds"], "a round without a complete day counts nothing again")
	State["dirty"] := Map("2026-03-04A", 1, "2026-03-04a", 1), State["done_boundary"] := ""
	StandIns_Run([SQLite_Query, (*) => [], SQLite_Exec, (*) => true, _KLR_RebuildRollUp, (*) => 0, _KLR_RebuildNotify, (*) => 0],
		() => _KLR_RebuildRound(State, true))
	AssertTrue(State["oldest_complete"] == "2026-03-04A" && State["newest_complete"] == "2026-03-04A", "of two days that compare equal the first stays")
	Other := "CREATE TEMP TABLE mine(x);CREATE TEMP TRIGGER mine_too AFTER INSERT ON temp.mine BEGIN SELECT 1; END;"
	Db := ReaderStore_Open()
	try {
		AssertTrue(SQLite_Exec(Db, Other))
		AssertEqual("DROP TABLE IF EXISTS temp.klr_rebuild_displaced;", _KLR_RebuildDropFirstWinsSql(Db), "what the rebuild did not make stays")
	} finally SQLite_Close(Db)
}
Test("Reader rebuild: a round touches only what it must (reader-rebuild-round)", ReaderStore_Run.Bind((*) => _RQE_Round()))





; The most memory an index of Lines short lines keeps for the lines it has not seen the end of.
_RQE_Reserve(Home, Lines) {
	Text := ""
	loop Lines
		Text .= "-- line " . Format("{:03}", A_Index) . "`n"
	KLRRebuild.chunk_bytes := 24
	Path := ReaderHome_Ledger(Home, "pc", Text), Most := 0
	State := _KLR_RebuildNewState(0, [Path])
	Move(This, To, From, Count) {
		if To is Buffer
			Most := Max(Most, To.Size)
		(Func.Prototype.Call)(This, To, From, Count)
	}
	StandIns_Run([FSBufferMove, {call: Move}], () => _KLR_RebuildIndex(State, State["ledgers"][1]))
	return Most
}

_RQE_Reserved(Home) {
	Small := _RQE_Reserve(Home, 20), Large := _RQE_Reserve(Home, 200)
	AssertTrue(Small > 0 && Small <= 96, "a few reads at most are kept: " . Small)
	AssertEqual(Small, Large, "however long the ledger is")
}
Test("Reader rebuild: a long ledger is indexed in little memory (reader-rebuild-reserve)", ReaderLedger_Rebuild.Bind(_RQE_Reserved))





; =================================
; =================================
; ======= 2/ Its checkpoint =======
; =================================
; =================================

_RQE_Snapshot(Size) => Map("ok", true, "size", Size, "volume", 1, "index_high", 2, "index_low", 3, "write_high", 4, "write_low", 5, "tail", "t")

_RQE_State(Home) => Map("db", 7, "md", "md\", "log", "log", "done_boundary", "b", "oldest_complete", "o", "newest_complete", "n", "resumed_bytes", 0,
	"ledgers", [Map("path", "one", "snapshot", _RQE_Snapshot(9), "end", 9, "cursor", 4, "carry", "é", "frontier", "f", "trimmed", false)])

_RQE_Saves(Home) {
	Asked := ""
	Save(Opens) => (Asked := "", StandIns_Run([SQLite_Open, (Path) => (Asked .= "open " . Path, Opens), SQLite_BackupInto, (*) => true, FSDelete, (Path) => Asked .= " delete " . Path,
		SQLite_Exec, (Db, Sql) => (Asked .= " " . SubStr(Sql, InStr(Sql, "INSERT INTO klr_rebuild_ledger")), true), SQLite_Close, (*) => 0, FSAtomicMoveReplace, (*) => true,
		KLR_PrefetchDebug, (*) => 0], () => _KLR_RebuildCheckpoint(_RQE_State(Home))))
	Stage := "\Qmd\cache\rebuild.sqlite.stage.\E\d+\.\d+"
	AssertEqual(0, Save(0))
	AssertTrue(RegExMatch(Asked, "^open (" . Stage . ") delete \1$"), "a stage that cannot be opened is removed: " . Asked)
	AssertEqual(1, Save(8))
	AssertTrue(RegExMatch(Asked, "^open " . Stage . " INSERT INTO klr_rebuild_ledger VALUES \('one',9,6,'f',0,1,2,3,9,4,5,'t'\);COMMIT;$"), "where each ledger stopped: " . Asked)
}
Test("Reader rebuild: a checkpoint says where each ledger stopped (reader-rebuild-saves)", ReaderLedger_Rebuild.Bind(_RQE_Saves))

_RQE_Resumes(Home) {
	State := _RQE_State(Home), Meta := []
	for Key, Value in _KLR_RebuildIdentity(State)
		Meta.Push(Map("key", Key, "value", Value))
	Row := _RQE_Snapshot(9)
	Row["path"] := "one", Row["end_offset"] := 7, Row["resume_offset"] := 3, Row["frontier"] := "g", Row["trimmed"] := 1
	Said := ""
	Resume(Copies) => StandIns_Run([FSExists, (*) => true, SQLite_Open, (*) => 8, SQLite_Close, (*) => 0, SQLite_BackupInto, (*) => Copies, FSDelete, (*) => true,
		SQLite_Query, (Db, Sql) => InStr(Sql, "klr_rebuild_meta") ? Meta : [Row], KLR_PrefetchDebug, (Log, Text) => Said .= Text], () => _KLR_RebuildResume(State))
	AssertEqual("0 KLR rebuild checkpoint discarded: page copy failed", Resume(false) . " " . Said, "one that cannot be copied")
	Ledger := State["ledgers"][1]
	AssertEqual("9 4 é", Ledger["end"] . " " . Ledger["cursor"] . " " . Ledger["carry"], "changes nothing")
	Ledger["snapshot"]["size"] := 10
	Grown(Continues) => StandIns_Run([KLR_LedgerContinues, (Path, Consumed) => Continues && Path = "one" && Consumed = Row], () => Resume(true))
	Said := "", AssertEqual("0 KLR rebuild checkpoint discarded: ledger replaced or rewritten", Grown(false) . " " . Said, "one whose ledger grew over other bytes")
	AssertEqual("9 4 é", Ledger["end"] . " " . Ledger["cursor"] . " " . Ledger["carry"], "changes nothing either")
	AssertEqual(1, Grown(true), "one whose ledger only grew")
	AssertEqual("7 3 <> g 1 0 4", Ledger["end"] . " " . Ledger["cursor"] . " <" . Ledger["carry"] . "> " . Ledger["frontier"] . " " . Ledger["trimmed"] . " "
		. Ledger["finished"] . " " . State["resumed_bytes"], "a rebuild goes on from where it stopped, with nothing waiting")
}
Test("Reader rebuild: a checkpoint gives back where it stopped (reader-rebuild-resumes)", ReaderLedger_Rebuild.Bind(_RQE_Resumes))





; =============================
; =============================
; ======= 3/ Its bounds =======
; =============================
; =============================

_RQE_Bounds() {
	MiB := 1024 * 1024
	AssertEqual(4 * MiB . " " . 64 * MiB . " " . 256 * MiB . " " . 32 * MiB, KLRRebuildConst.CHUNK_BYTES . " " . KLRRebuildConst.MAX_CARRY_CHARS . " "
		. KLRRebuildConst.MAX_FRAME_BYTES . " " . KLRRebuildConst.MIN_LEDGER_BYTES, "what it reads, lets wait, and starts from")
	AssertEqual("8", KLRRebuildConst.CHECKPOINT_FORMAT, "a checkpoint of another format is not read")
	AssertEqual("0 0 0 0", KLRRebuild.stop_after_rounds . " " . KLRRebuild.observer . " " . KLRRebuild.index_observer . " " . KLRRebuild.now_fn, "nothing watches or stops it")
}
Test("Reader rebuild: its bounds when nothing changes them (reader-rebuild-bounds)", _RQE_Bounds)

_RQE_Starts(Home) {
	KLRRebuild.min_ledger_bytes := 10, KLRCache.disposable := true
	Path := ReaderHome_Ledger(Home, "pc", "123456789")
	AssertEqual(0, KLR_RebuildIsSegmented([Path]), "one byte short")
	FileAppend("0", Path, "UTF-8-RAW")
	AssertEqual(1, KLR_RebuildIsSegmented([Path]), "large enough")
	Waits := 1, Slept := ""
	Lock(This, Path, &Contended) => (Contended := true, Waits-- > 0 ? 0 : 5)
	AssertEqual(5, StandIns_Run([FSOpenExclusiveGuard, {call: Lock}, Sleep, (Delay) => Slept .= Delay . " ", KLR_PrefetchDebug, (*) => 0],
		() => _KLR_RebuildAcquire(Home.Root, "log", &Waited)))
	AssertEqual("1000 ", Slept, "another worker is waited for a second at a time")
}
Test("Reader rebuild: when it starts, and how it waits (reader-rebuild-starts)", ReaderLedger_Build.Bind(_RQE_Starts))
