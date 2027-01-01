; tests/unit/metrics/engine/reader/test_rebuild_checkpoint.ahk

; ==============================================================================
; MODULE: Rebuild Checkpoint Tests
; DESCRIPTION:
; What a rebuild leaves for the worker after it, when that is taken up again,
; and the whole rebuild from its lock to its answer.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk

; A rebuild half way: a store of one app day, one ledger read back to byte 6
; with three more bytes waiting.
_KRC_State(Home, Chars := 5) {
	Ledger := Home.Root . "by_device\pc\data.sql"
	State := _KLR_RebuildNewState(ReaderStore_Open(), [FileExist(Ledger) ? Ledger : ReaderHome_Ledger(Home, "pc", "0123456789")])
	State["md"] := Home.Root, State["log"] := Home.Log
	if Chars {
		AssertTrue(KLR_LoadSchema(State["db"]))
		ReaderStore_Put(State["db"], "agg_app_day", "device_id", "pc", "date", "2026-03-04", "app", "a.exe", "chars", Chars)
	}
	Read := State["ledgers"][1]
	Read["cursor"] := 4, Read["carry"] := "é4", Read["frontier"] := "2026-03-02", Read["trimmed"] := true
	State["done_boundary"] := "2026-03-03", State["oldest_complete"] := "2026-03-04", State["newest_complete"] := "2026-03-05"
	return State
}





; =========================
; =========================
; ======= 1/ Saving =======
; =========================
; =========================

_KRC_Saved(Home) {
	DirCreate(Home.Root . "cache")
	State := _KRC_State(Home), Path := KLR_RebuildCheckpointPath(Home.Root)
	try AssertEqual(1, _KLR_RebuildCheckpoint(State))
	finally SQLite_Close(State["db"])
	AssertEqual("KLR rebuild checkpoint in Nms at 6 byte(s) 0", ReaderHome_Said(Home) . " " . Home.Lines.Length)
	Count := 0
	loop files Path . "*"
		Count += 1
	AssertEqual(1, Count, "no stage is left")
	Db := SQLite_Open(Path, SQLiteConst.OPEN_RO)
	try {
		AssertEqual(5, ReaderHome_Chars(Db))
		Meta := Map()
		for Row in SQLite_Query(Db, "SELECT * FROM klr_rebuild_meta;")
			Meta[Row["key"]] := Row["value"]
		AssertEqual(_WKB_Text(_KLR_RebuildIdentity(State)), _WKB_Text(Meta))
		Row := SQLite_Query(Db, "SELECT * FROM klr_rebuild_ledger;")
		Expected := State["ledgers"][1]["snapshot"].Clone(), Expected.Delete("ok")
		for Field, Value in Map("path", State["ledgers"][1]["path"], "end_offset", 10, "resume_offset", 7, "frontier", "2026-03-02", "trimmed", 1)
			Expected[Field] := Value
		AssertEqual("1 " . _WKB_Text(Expected), Row.Length . " " . _WKB_Text(Row[1]), "bytes only carried are read again")
	} finally SQLite_Close(Db)
	AssertEqual("{cache_format:" . KLR_CACHE_FORMAT_VERSION . " checkpoint_format:" . KLRRebuildConst.CHECKPOINT_FORMAT . " done_boundary:2026-03-03 newest_complete:2026-03-05"
		. " oldest_complete:2026-03-04 walker_timings:" . KL_JsonEncode(KLW_TimingValues()) . "}", _WKB_Text(Meta))
}
Test("Rebuild checkpoint: it keeps the store and where each ledger stopped (rebuild-checkpoint-saved)", ReaderLedger_Rebuild.Bind(_KRC_Saved))

_KRC_NotSaved(Home) {
	State := _KRC_State(Home)
	try {
		AssertEqual(0, _KLR_RebuildCheckpoint(State), "without its folder nothing is saved")
		AssertContains(Home.Lines[1], "[WARNING] [KLReader] Metrics rebuild checkpoint could not open its stage.")
		DirCreate(Home.Root . "cache")
		SQLite_Exec(State["db"], "CREATE TABLE klr_rebuild_meta(x);")
		AssertEqual(0, _KLR_RebuildCheckpoint(State))
		SQLite_Exec(State["db"], "DROP TABLE klr_rebuild_meta;")
		Path := KLR_RebuildCheckpointPath(Home.Root)
		AssertEqual(1, _KLR_RebuildCheckpoint(State))
		Reader := FileOpen(Path, "r")
		ReaderStore_ForgetLines(Home.Lines)
		try AssertEqual(0, _KLR_RebuildCheckpoint(State), "one being read is not replaced")
		finally Reader.Close()
		AssertEqual(1, Home.Lines.Length)
		AssertContains(Home.Lines[1], "[WARNING] [KLReader] Metrics rebuild checkpoint could not be written; the rebuild continues.")
	} finally SQLite_Close(State["db"])
	Count := 0
	loop files KLR_RebuildCheckpointPath(Home.Root) . ".stage.*"
		Count += 1
	AssertEqual(0, Count, "no stage is left")
}
Test("Rebuild checkpoint: a failed save is told and leaves nothing (rebuild-checkpoint-not-saved)", ReaderLedger_Rebuild.Bind(_KRC_NotSaved))

_KRC_Discarded(Home) {
	KLR_RebuildDiscardCheckpoint(Home.Root)
	DirCreate(Home.Root . "cache")
	Path := KLR_RebuildCheckpointPath(Home.Root)
	FileAppend("x", Path)
	Guard := FSOpenExclusiveGuard(Path)
	try KLR_RebuildDiscardCheckpoint(Home.Root)
	finally FSCloseExclusiveGuard(Guard)
	AssertEqual(1, Home.Lines.Length)
	AssertContains(Home.Lines[1], "[WARNING] [KLReader] Finished metrics rebuild checkpoint could not be deleted.")
	KLR_RebuildDiscardCheckpoint(Home.Root)
	AssertEqual("0 1", FSExists(Path) . " " . Home.Lines.Length)
}
Test("Rebuild checkpoint: a finished rebuild removes it (rebuild-checkpoint-discarded)", ReaderLedger_Rebuild.Bind(_KRC_Discarded))





; ===========================
; ===========================
; ======= 2/ Resuming =======
; ===========================
; ===========================

; Saves a checkpoint, changes it, and tries to take it up in a fresh rebuild.
_KRC_Resume(Home, Sql := "", Changed := 0) {
	Old := _KRC_State(Home)
	try AssertEqual(1, _KLR_RebuildCheckpoint(Old))
	finally SQLite_Close(Old["db"])
	if Sql != ""
		ReaderHome_Alter(KLR_RebuildCheckpointPath(Home.Root), Sql)
	Fresh := _KRC_State(Home, 0)
	Fresh["ledgers"] := _KLR_RebuildNewState(0, [Fresh["ledgers"][1]["path"]])["ledgers"]
	Fresh["done_boundary"] := KLRRebuildConst.NO_DAY_COMPLETE, Fresh["oldest_complete"] := "", Fresh["newest_complete"] := ""
	if Changed
		Changed(Fresh)
	ReaderHome_Said(Home), ReaderStore_ForgetLines(Home.Lines)
	try {
		Resumed := _KLR_RebuildResume(Fresh)
		return {Resumed: Resumed, State: Fresh, Chars: Resumed ? ReaderHome_Chars(Fresh["db"]) : 0, Said: ReaderHome_Said(Home),
			Kept: FSExists(KLR_RebuildCheckpointPath(Home.Root)) ? 1 : 0}
	} finally SQLite_Close(Fresh["db"])
}

_KRC_TakenUp(Home) {
	State := _KRC_State(Home, 0)
	try AssertEqual("0 ", _KLR_RebuildResume(State) . " " . ReaderHome_Said(Home), "nothing was left")
	finally SQLite_Close(State["db"])
	DirCreate(Home.Root . "cache")
	Result := _KRC_Resume(Home), State := Result.State, Ledger := State["ledgers"][1]
	AssertEqual("1 5  1", Result.Resumed . " " . Result.Chars . " " . Result.Said . " " . Result.Kept)
	AssertContains(Home.Lines[1], "[INFO] [KLReader] Metrics rebuild resumed from its checkpoint at 3 of 10 byte(s).")
	AssertEqual("10 7  2026-03-02 1 0", Ledger["end"] . " " . Ledger["cursor"] . " " . Ledger["carry"] . " " . Ledger["frontier"] . " " . Ledger["trimmed"] . " " . Ledger["finished"])
	AssertEqual("3 2026-03-03 2026-03-04 2026-03-05", State["resumed_bytes"] . " " . State["done_boundary"] . " " . State["oldest_complete"] . " " . State["newest_complete"])
	Result := _KRC_Resume(Home, "UPDATE klr_rebuild_ledger SET resume_offset=0,trimmed=0;DELETE FROM klr_rebuild_meta WHERE key IN ('done_boundary','oldest_complete','newest_complete');")
	State := Result.State, Ledger := State["ledgers"][1]
	AssertEqual("1 1 0 10 9999-99-99  ", Result.Resumed . " " . Ledger["finished"] . " " . Ledger["trimmed"] . " " . State["resumed_bytes"] . " " . State["done_boundary"] . " "
		. State["oldest_complete"] . " " . State["newest_complete"])
	AssertEqual(1, _KRC_Resume(Home, "UPDATE klr_rebuild_ledger SET resume_offset=10;").Resumed)
	Grew := "UPDATE klr_rebuild_ledger SET size=9,end_offset=9,write_low=write_low+1", Path := State["ledgers"][1]["path"]
	AssertEqual(1, _KRC_Resume(Home, Grew . ",tail=" . SQLite_Q(ReaderHome_Shorter(Path, 9)["tail"]) . ";").Resumed, "a ledger that grew is still the same one")
	AssertEqual(0, _KRC_Resume(Home, Grew . ";").Resumed, "with other bytes where it was read, it is another content")
}
Test("Rebuild checkpoint: the next worker goes on where it stopped (rebuild-checkpoint-resumed)", ReaderLedger_Rebuild.Bind(_KRC_TakenUp))

_KRC_Stale(Home) {
	DirCreate(Home.Root . "cache")
	Ledger := "UPDATE klr_rebuild_ledger SET "
	for Sample in [["UPDATE klr_rebuild_meta SET value='6' WHERE key='checkpoint_format';", "different checkpoint_format"],
		["UPDATE klr_rebuild_meta SET value='' WHERE key='checkpoint_format';", "different checkpoint_format"],
		["UPDATE klr_rebuild_meta SET value='1' WHERE key='cache_format';", "different cache_format"],
		["DELETE FROM klr_rebuild_meta WHERE key='walker_timings';", "different walker_timings"],
		["DELETE FROM klr_rebuild_ledger;", "different ledger set"], [Ledger . "path='other';", "different ledger set"],
		[Ledger . "index_low=index_low+1;", "ledger replaced or rewritten"], [Ledger . "end_offset=11;", "ledger replaced or rewritten"],
		[Ledger . "write_low=write_low+1;", "ledger replaced or rewritten"], [Ledger . "resume_offset=-1;", "ledger replaced or rewritten"],
		[Ledger . "resume_offset=11;", "ledger replaced or rewritten"], ["DROP TABLE klr_rebuild_meta;", "unreadable (Error)"]] {
		Result := _KRC_Resume(Home, Sample[1])
		AssertEqual("0 0 KLR rebuild checkpoint discarded: " . Sample[2], Result.Resumed . " " . Result.Kept . " " . Result.Said, Sample[1])
		AssertEqual(0, Home.Lines.Length)
	}
	Busy := 0
	Lock(State) {
		Busy := FSOpenExclusiveGuard(KLR_RebuildCheckpointPath(Home.Root))
	}
	try Result := _KRC_Resume(Home, , Lock)
	finally FSCloseExclusiveGuard(Busy)
	AssertEqual("0 1 KLR rebuild checkpoint discarded: unreadable", Result.Resumed . " " . Result.Kept . " " . Result.Said)
	AssertContains(Home.Lines[1], "[WARNING] [KLReader] Metrics rebuild checkpoint could not be deleted.")
}
Test("Rebuild checkpoint: one of other ledgers or rules is dropped (rebuild-checkpoint-stale)", ReaderLedger_Rebuild.Bind(_KRC_Stale))





; ====================================
; ====================================
; ======= 3/ The whole rebuild =======
; ====================================
; ====================================

; Three days of one device, one keystroke more each day.
_KRC_ThreeDays(Home) {
	Text := "PRAGMA foreign_keys = OFF;`n"
	for Day in ["2026-03-02", "2026-03-03", "2026-03-04"]
		Text .= ReaderLedger_Batch(Day, ReaderLedger_Typing(A_Index, Day, "a.exe", SubStr("abc", 1, A_Index)))
	return ReaderHome_Ledger(Home, "pc", Text)
}

_KRC_Whole(Home) {
	Path := _KRC_ThreeDays(Home), Size := FileGetSize(Path)
	KLRCache.disposable := true, KLRRebuild.chunk_bytes := 400, KLRRebuild.round_interval_ms := 0
	KLW.batch := Map("stale", 1)
	Rounds := ""
	KLRRebuild.observer := (Info) => Rounds .= (Info.Has("db") ? "round" : "read") . Info["final"] . " "
	Result := KLR_BuildColdSegmented(Home.Root, Home.Log, [Path])
	try {
		AssertEqual("02:1|03:2|04:3", ReaderLedger_Read(Result["db"], "SELECT substr(date,9)||':'||chars FROM agg_app_day ORDER BY date;"))
		AssertEqual("0", ReaderLedger_Read(Result["db"], "SELECT COUNT(*) FROM sqlite_temp_master WHERE name LIKE 'klr_rebuild%';"))
	} finally SQLite_Close(Result.Delete("db"))
	AssertEqual("{checkpoint:" . KLR_RebuildCheckpointPath(Home.Root) . " ok:1 sizes:{" . Path . ":" . Size . "} snapshots:{" . Path . ":" . _WKB_Text(KLR_LedgerSnapshot(Path)) . "}}", _WKB_Text(Result))
	AssertTrue(RegExMatch(Rounds, "^(round0 )+round1 $"), "every executed read is counted at once: " . Rounds)
	AssertFalse(KLW.batch.Has("stale"), "the live batch holds the same events")
	AssertContains(Home.Lines[1], "[START] [KLReader] Newest-first metrics rebuild of " . Size . " byte(s) in 1 ledger(s), 0 byte(s) resumed.")
	AssertContains(Home.Lines[Home.Lines.Length], "[SUCCESS] [KLReader] Newest-first metrics rebuild finished in 0 ms.")
	AssertEqual("KLR newest-first rebuild in Nms", ReaderHome_Said(Home))
	Guard := FSOpenExclusiveGuard(KLR_RebuildLockPath(Home.Root))
	AssertTrue(FSCloseExclusiveGuard(Guard), "the rebuild gives its lock back")
}
Test("Rebuild: a whole store is counted newest day first (rebuild-whole)", ReaderLedger_Rebuild.Bind(_KRC_Whole))

_KRC_Cadence(Home) {
	Path := _KRC_ThreeDays(Home)
	KLRCache.disposable := true, KLRRebuild.chunk_bytes := 400
	Run(Round, Checkpoint, Step) {
		Clock := 1000, Rounds := "", Saves := 0
		KLRRebuild.round_interval_ms := Round, KLRRebuild.checkpoint_interval_ms := Checkpoint
		KLRRebuild.now_fn := () => Clock += Step
		KLRRebuild.observer := (Info) => Rounds .= Info.Has("db") ? "R" : "r"
		Result := KLR_BuildColdSegmented(Home.Root, Home.Log, [Path])
		SQLite_Close(Result["db"])
		StrReplace(ReaderHome_Said(Home), "KLR rebuild checkpoint in", "", , &Saves)
		KLR_RebuildDiscardCheckpoint(Home.Root)
		return RegExReplace(Rounds, "(.)\1+", "$1") . " " . (Saves ? "saved" : "never")
	}
	AssertEqual("RrR never", Run(1000000, 1000000, 0), "between two rounds only the progress moves")
	AssertEqual("R saved", Run(0, 0, 1))
	AssertEqual("R never", Run(0, 1000000, 1))
}
Test("Rebuild: rounds and checkpoints keep their own pace (rebuild-cadence)", ReaderLedger_Rebuild.Bind(_KRC_Cadence))

; The durations are written out: a name or an expectation taken from the constant
; would follow any change of it.
_KRC_Durations(Home) {
	Path := _KRC_ThreeDays(Home)
	KLRCache.disposable := true, KLRRebuild.chunk_bytes := 400
	; The clock gains Delta at the reading numbered At: the 4th closes the first
	; round, the 7th decides whether the next read starts another one.
	Run(At, Delta) {
		Readings := 0, Rounds := "", Saves := 0
		KLRRebuild.now_fn := () => ++Readings < At ? 1000 : 1000 + Delta
		KLRRebuild.observer := (Info) => Rounds .= Info.Has("db") ? "R" : "r"
		Result := KLR_BuildColdSegmented(Home.Root, Home.Log, [Path])
		SQLite_Close(Result["db"])
		StrReplace(ReaderHome_Said(Home), "KLR rebuild checkpoint in", "", , &Saves)
		KLR_RebuildDiscardCheckpoint(Home.Root)
		return SubStr(Rounds, 1, 2) . " " . Saves
	}
	AssertEqual("Rr 0", Run(7, 14999), "the dashboard waits fifteen seconds for its next days")
	AssertEqual("RR 0", Run(7, 15000), "then shows them")
	AssertEqual("Rr 0", Run(4, 59999), "the work done is not stored before a minute")
	AssertEqual("Rr 1", Run(4, 60000), "then it is")
}
Test("Rebuild: new days show every fifteen seconds and are stored every minute (rebuild-durations)", ReaderLedger_Rebuild.Bind(_KRC_Durations))

_KRC_Stopped(Home) {
	Path := _KRC_ThreeDays(Home)
	KLRCache.disposable := true, KLRRebuild.chunk_bytes := 400, KLRRebuild.round_interval_ms := 0, KLRRebuild.checkpoint_interval_ms := 0
	KLRRebuild.stop_after_rounds := 1
	Failed := "{db:0 ok:0 sizes:{}}"
	AssertEqual(Failed, _WKB_Text(KLR_BuildColdSegmented(Home.Root, Home.Log, [Path])))
	AssertContains(Home.Lines[Home.Lines.Length], "[ERROR] [KLReader] Newest-first metrics rebuild failed: stopped by the test seam. Dashboard retains its last-good data.")
	FileAppend("x", KLR_RebuildCheckpointPath(Home.Root) . ".stage.1.1")
	KLRRebuild.stop_after_rounds := 0
	ReaderStore_ForgetLines(Home.Lines)
	Result := KLR_BuildColdSegmented(Home.Root, Home.Log, [Path])
	try AssertEqual("6", ReaderLedger_Read(Result["db"], "SELECT SUM(chars) FROM agg_app_day;"), "the next worker counts every day once")
	finally SQLite_Close(Result["db"])
	AssertContains(Home.Lines[1], "Metrics rebuild resumed from its checkpoint at ")
	AssertFalse(RegExMatch(Home.Lines[2], " 0 byte\(s\) resumed"), "it goes on: " . Home.Lines[2])
	AssertFalse(FileExist(KLR_RebuildCheckpointPath(Home.Root) . ".stage.1.1"), "a dead writer's stage goes")
	FileDelete(Path), FileAppend(ReaderLedger_Batch("2026-03-02", "INSERT INTO none VALUES(1);"), Path)
	AssertEqual(Failed, _WKB_Text(KLR_BuildColdSegmented(Home.Root, Home.Log, [Path])))
	AssertContains(Home.Lines[Home.Lines.Length], "rebuild failed: a ledger batch was rejected by SQLite. Dashboard")
	KLRRebuild.now_fn := 5
	AssertEqual("TypeError: The rebuild clock must be callable or the native default.", ReaderLedger_Refusal(() => KLR_BuildColdSegmented(Home.Root, Home.Log, [Path])))
}
Test("Rebuild: a stopped one is told, and the next goes on (rebuild-stopped)", ReaderLedger_Rebuild.Bind(_KRC_Stopped))

_KRC_Holes(Home) {
	Path := _KRC_ThreeDays(Home)
	File := FileOpen(Path, "a"), File.RawWrite(Buffer(3, 0)), File.Close()
	FileAppend(ReaderLedger_Batch("2026-03-05", ReaderLedger_Typing(9, "2026-03-05", "a.exe", "z")), Path, "UTF-8-RAW")
	Result := KLR_BuildColdSegmented(Home.Root, Home.Log, [Path])
	try AssertEqual("7", ReaderLedger_Read(Result["db"], "SELECT SUM(chars) FROM agg_app_day;"))
	finally SQLite_Close(Result["db"])
	Found := 0
	for Line in Home.Lines
		Found += InStr(Line, "[WARNING] [KLReader] Metrics ledgers contain 3 NUL byte(s) from interrupted appends; the holes were skipped.") ? 1 : 0
	AssertEqual(1, Found)
}
Test("Rebuild: the holes of interrupted writes are skipped and told (rebuild-holes)", ReaderLedger_Rebuild.Bind(_KRC_Holes))

_KRC_Lock(Home) {
	Guard := _KLR_RebuildAcquire(Home.Root, Home.Log, &Waited)
	AssertTrue(Guard && FSCloseExclusiveGuard(Guard))
	AssertEqual("0 0", Waited . " " . Home.Lines.Length)
	FileDelete(KLR_RebuildLockPath(Home.Root)), DirCreate(KLR_RebuildLockPath(Home.Root))
	AssertEqual("0 0", _KLR_RebuildAcquire(Home.Root, Home.Log, &Waited) . " " . Waited)
	AssertContains(Home.Lines[1], "[ERROR] [KLReader] Metrics rebuild ownership was refused without a competing peer.")
	AssertEqual("{db:0 ok:0 sizes:{}}", _WKB_Text(KLR_BuildColdSegmented(Home.Root, Home.Log, [])))
	DirCreate(Home.Root . "other"), FileAppend("a file", Home.Root . "other\cache")
	AssertEqual(0, _KLR_RebuildAcquire(Home.Root . "other\", Home.Log, &Waited))
	AssertContains(Home.Lines[Home.Lines.Length], "[ERROR] [KLReader] Metrics cache directory could not be created: ")
}
Test("Rebuild: it needs its lock (rebuild-lock)", ReaderLedger_Rebuild.Bind(_KRC_Lock))

_KRC_Choice(Home) {
	Path := _KRC_ThreeDays(Home)
	KLRCache.disposable := true
	for Least, Newest in Map(0, true, 1000000, false) {
		KLRRebuild.min_ledger_bytes := Least
		Result := KLR_BuildColdCandidateAuto(Home.Root, Home.Log)
		try AssertEqual("6 " . Newest, ReaderLedger_Read(Result["db"], "SELECT SUM(chars) FROM agg_app_day;") . " " . Result.Has("checkpoint"), "both ways count the same")
		finally SQLite_Close(Result["db"])
	}
	FileDelete(Path), DirCreate(Path)
	AssertEqual("{db:0 ok:0 sizes:{}}", _WKB_Text(KLR_BuildColdCandidateAuto(Home.Root, Home.Log)), "a refused listing is the ordinary build's to tell")
	AssertContains(Home.Lines[Home.Lines.Length], "[ERROR] [KLReader] Metrics ledger discovery failed: ")
}
Test("Rebuild: a large store is counted in rounds, a small one at once (rebuild-choice)", ReaderLedger_Rebuild.Bind(_KRC_Choice))
