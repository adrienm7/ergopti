; tests/unit/metrics/engine/reader/test_rebuild_steps.ahk

; ==============================================================================
; MODULE: Rebuild Step Tests
; DESCRIPTION:
; Which stores are rebuilt newest day first, which ledger is read next, and what
; one backward read executes, carries over and marks for another count.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk





; ============================
; ============================
; ======= 1/ Admission =======
; ============================
; ============================

_KRS_Clock(Home) {
	AssertEqual(1000, _KLR_RebuildNow())
	KLRRebuild.now_fn := 0
	Before := A_TickCount, Now := _KLR_RebuildNow()
	AssertTrue(Now >= Before && Now <= A_TickCount, "without a seam it is the system's clock")
	for Seam in ["", 1, 0.0, {}]
		AssertEqual("TypeError: The rebuild clock must be callable or the native default.", ReaderLedger_Refusal(_KRS_WithClock.Bind(Seam)))
	AssertEqual("D:\m\cache\rebuild.sqlite D:\m\cache\rebuild.lock", KLR_RebuildCheckpointPath("D:\m\") . " " . KLR_RebuildLockPath("D:\m\"))
}
_KRS_WithClock(Seam) {
	KLRRebuild.now_fn := Seam
	return _KLR_RebuildNow()
}
Test("Rebuild: its clock is the system's unless a test gives one (rebuild-clock)", ReaderLedger_Rebuild.Bind(_KRS_Clock))

_KRS_Eligible(Home) {
	First := ReaderHome_Ledger(Home, "pc", "0123456789"), Second := ReaderHome_Ledger(Home, "mac", "01234")
	KLRRebuild.min_ledger_bytes := 15
	AssertEqual(0, KLR_RebuildIsSegmented([First, Second]), "the driver never rebuilds in rounds")
	KLRCache.disposable := true
	AssertEqual("1 0 0", KLR_RebuildIsSegmented([First, Second]) . " " . KLR_RebuildIsSegmented([First]) . " " . KLR_RebuildIsSegmented([]))
	AssertEqual(0, KLR_RebuildIsSegmented([First, Second, Home.Root . "none"]), "a size that cannot be read decides nothing")
	KLRRebuild.min_ledger_bytes := 0
	AssertEqual(0, KLR_RebuildIsSegmented([]), "nothing to read, nothing to rebuild")
}
Test("Rebuild: only a worker with a large store rebuilds in rounds (rebuild-eligible)", ReaderLedger_Rebuild.Bind(_KRS_Eligible))

_KRS_NewState(Home) {
	First := ReaderHome_Ledger(Home, "pc", "0123456789"), Empty := ReaderHome_Ledger(Home, "mac", "")
	State := _KLR_RebuildNewState(7, [First, Empty])
	Ledgers := State.Delete("ledgers")
	AssertEqual("{db:7 dirty:{} done_boundary:9999-99-99 newest_complete: nul_bytes:0 oldest_complete: resumed_bytes:0 rounds:0 run_start:1000 total_bytes:10}",
		_WKB_Text(State))
	AssertEqual("{carry: cursor:10 end:10 finished:0 frontier:9999-99-99 path:" . First . " snapshot:" . _WKB_Text(KLR_LedgerSnapshot(First)) . " trimmed:0}", _WKB_Text(Ledgers[1]))
	AssertEqual("0 1", Ledgers[2]["cursor"] . " " . Ledgers[2]["finished"], "an empty ledger is already read")
	AssertEqual("KLRRebuildRefusal: a ledger identity could not be observed", ReaderLedger_Refusal(() => _KLR_RebuildNewState(7, [First, Home.Root . "none"])))
}
Test("Rebuild: it starts at the end of every ledger (rebuild-new-state)", ReaderLedger_Rebuild.Bind(_KRS_NewState))

_KRS_Order() {
	Ledger(Name, Frontier, Finished := false, End := 100, Cursor := 40) =>
		Map("path", Name, "frontier", Frontier, "finished", Finished, "end", End, "cursor", Cursor)
	Pick(Ledgers*) {
		State := Map("ledgers", Ledgers)
		Next := _KLR_RebuildNextLedger(State)
		return (IsObject(Next) ? Next["path"] : Next) . " " . _KLR_RebuildBoundary(State) . " " . _KLR_RebuildTotalBytes(State) . " " . _KLR_RebuildDoneBytes(State)
	}
	AssertEqual("0  0 0", Pick())
	AssertEqual("0  100 60", Pick(Ledger("a", "2026-03-04", true)), "a finished store has no limit left")
	AssertEqual("b 2026-03-05 110 65", Pick(Ledger("a", "2026-03-04"), Ledger("b", "2026-03-05", false, 10, 5)), "the ledger that read least far back is next")
	AssertEqual("a 2026-03-05 200 120", Pick(Ledger("a", "2026-03-05"), Ledger("b", "2026-03-04")))
	AssertEqual("a 2026-03-04 200 120", Pick(Ledger("a", "2026-03-04"), Ledger("b", "2026-03-04")), "the first of two equal ones")
	AssertEqual("b 2026-03-04 200 120", Pick(Ledger("a", "2026-03-09", true), Ledger("b", "2026-03-04")))
}
Test("Rebuild: the ledger that hides the newest day is read next (rebuild-order)", _KRS_Order)





; =================================
; =================================
; ======= 2/ Backward reads =======
; =================================
; =================================

; A state over the one ledger, ready to execute into a private store.
_KRS_Open(Home, Text) {
	Path := ReaderHome_Ledger(Home, "pc", Text)
	Db := ReaderStore_Open()
	AssertTrue(KLR_LoadSchema(Db) && KLR_EnsureTypingProjectionTable(Db) && _KLR_RebuildInstallFirstWins(Db))
	return _KLR_RebuildNewState(Db, [Path])
}

_KRS_Steps(Home) {
	Header := "PRAGMA foreign_keys = OFF;`n"
	First := ReaderLedger_Batch("2026-03-02", ReaderLedger_Typing(1, "2026-03-02", "a.exe", "é"))
	Second := ReaderLedger_Batch("2026-03-04", ReaderLedger_Typing(2, "2026-03-03", "a.exe", "b"), ReaderLedger_Typing(3, "2026-03-04", "a.exe", "c"))
	State := _KRS_Open(Home, Header . First . Second)
	Db := State["db"], Ledger := State["ledgers"][1]
	try {
		KLRRebuild.chunk_bytes := StrPut(Header . First, "UTF-8") - 1
		State["done_boundary"] := "2026-03-03"
		Bytes(Text) => StrPut(Text, "UTF-8") - 1
		Seen := ""
		while !Ledger["finished"] {
			Executed := _KLR_RebuildStep(State, Ledger)
			Seen .= Executed . ":" . Ledger["cursor"] + Bytes(Ledger["carry"]) . ":" . Ledger["frontier"] . ":" . ReaderLedger_Read(Db, "SELECT id FROM events_typing ORDER BY id;") . " "
			AssertTrue(A_Index < 9, "each read goes further back")
		}
		AssertTrue(InStr(Seen, "1:" . Bytes(Header . First) + 1 . ":2026-03-04:2|3 "), "the newest batch is executed first, whole: " . Seen)
		AssertEqual("1:0:2026-03-04:1|2|3 ", SubStr(Seen, -StrLen("1:0:2026-03-04:1|2|3 ")))
		AssertEqual("{2026-03-04:1}", _WKB_Text(State["dirty"]), "a day already counted is counted again")
		AssertEqual(0, _KLR_RebuildStep(State, Ledger), "a finished ledger executes nothing")
	} finally SQLite_Close(Db)
}
Test("Rebuild: each backward read executes whole batches, newest first (rebuild-steps)", ReaderLedger_Rebuild.Bind(_KRS_Steps))

; One frame of a ledger that needs no batch header to be read.
_KRS_Frame(State, Frames, Cursor, FrameCursor) {
	Ledger := State["ledgers"][1]
	Ledger["frames"] := Frames, Ledger["cursor"] := Cursor, Ledger["frame_cursor"] := FrameCursor
	return Ledger
}

_KRS_Carry(Home) {
	Text := "CREATE TABLE one(x);`n-- === ingest batch 2026-03-02 ===`nCREATE TABLE two(x);`nCREATE TABLE three(x);`n"
	State := _KRS_Open(Home, Text)
	Db := State["db"]
	Tables() => ReaderLedger_Read(Db, "SELECT name FROM sqlite_master WHERE name IN ('one','two','three') ORDER BY name;")
	try {
		Ledger := _KRS_Frame(State, [[0, 40, -1], [40, 77, -1], [77, 100, -1]], 100, 3)
		AssertEqual("0 77 CREATE TABLE three(x);`n 0 2", _KLR_RebuildStep(State, Ledger) . " " . Ledger["cursor"] . " " . Ledger["carry"] . " " . Ledger["finished"] . " " . Ledger["frame_cursor"],
			"text without its header waits for the older read")
		AssertEqual(0, _KLR_RebuildStep(State, Ledger))
		AssertEqual(SubStr(Text, 41), Ledger["carry"], "what waits is kept in file order")
		AssertEqual("1 0  1 one|three|two 2026-03-02", _KLR_RebuildStep(State, Ledger) . " " . Ledger["cursor"] . " " . Ledger["carry"] . " " . Ledger["finished"] . " " . Tables() . " 2026-03-02")
		SQLite_Exec(Db, "DROP TABLE one;DROP TABLE two;DROP TABLE three;")
		Ledger["finished"] := false, Ledger["frontier"] := "2026-03-09"
		_KRS_Frame(State, [[0, 21, -1], [21, 100, 21]], 100, 2)
		AssertEqual("1 21  0 three|two 2026-03-02", _KLR_RebuildStep(State, Ledger) . " " . Ledger["cursor"] . " " . Ledger["carry"] . " " . Ledger["finished"] . " " . Tables() . " " . Ledger["frontier"],
			"a header at the start of a read leaves nothing to carry")
		SQLite_Exec(Db, "DROP TABLE two;DROP TABLE three;")
		_KRS_Frame(State, [[0, 1, -1], [1, 100, 21]], 100, 2)
		AssertEqual("1 1 REATE TABLE one(x);`n three|two", _KLR_RebuildStep(State, Ledger) . " " . Ledger["cursor"] . " " . Ledger["carry"] . " " . Tables(), "what stands before it is carried")
		AssertEqual("2026-03-02", Ledger["frontier"])
		Ledger["frontier"] := "2026-03-01", Ledger["carry"] := ""
		SQLite_Exec(Db, "DROP TABLE two;DROP TABLE three;")
		_KRS_Frame(State, [[0, 1, -1], [1, 100, 21]], 100, 2)
		_KLR_RebuildStep(State, Ledger)
		AssertEqual("2026-03-01", Ledger["frontier"], "a later batch never moves the limit forward")
	} finally SQLite_Close(Db)
}
Test("Rebuild: what stands before the first header is carried to the older read (rebuild-carry)", ReaderLedger_Rebuild.Bind(_KRS_Carry))

_KRS_ResumedFrame(Home) {
	Text := "-- === ingest batch 2026-03-02 ===`nCREATE TABLE one(x);`n-- === ingest batch 2026-03-04 ===`nCREATE TABLE two(x);`n"
	State := _KRS_Open(Home, Text)
	Db := State["db"], Saved := KLRRebuildConst.MAX_CARRY_CHARS
	try {
		Ledger := _KRS_Frame(State, [[0, 56, 0], [56, 112, 56], [112, 112, -1]], 56, 3)
		AssertEqual("1 0 one", _KLR_RebuildStep(State, Ledger) . " " . Ledger["frame_cursor"] . " "
			. ReaderLedger_Read(Db, "SELECT name FROM sqlite_master WHERE name IN ('one','two');"), "a resumed replay skips what it already executed")
		Ledger["finished"] := false
		_KRS_Frame(State, [[56, 112, 56]], 56, 1)
		AssertEqual("KLRRebuildRefusal: the replay cursor has no indexed source frame", ReaderLedger_Refusal(() => _KLR_RebuildStep(State, Ledger)))
		_KRS_Frame(State, [[56, 112, 90]], 80, 1)
		Ledger["carry"] := ""
		KLRRebuildConst.MAX_CARRY_CHARS := 24
		AssertEqual("0 24", _KLR_RebuildStep(State, Ledger) . " " . StrLen(Ledger["carry"]), "a header past the resume point is no header of this read")
		_KRS_Frame(State, [[56, 112, -1]], 81, 1)
		Ledger["carry"] := ""
		AssertEqual("KLRRebuildRefusal: a ledger holds no batch boundary within 24 characters", ReaderLedger_Refusal(() => _KLR_RebuildStep(State, Ledger)))
	} finally {
		KLRRebuildConst.MAX_CARRY_CHARS := Saved
		SQLite_Close(Db)
	}
}
Test("Rebuild: a resumed replay starts inside its frame (rebuild-resumed-frame)", ReaderLedger_Rebuild.Bind(_KRS_ResumedFrame))

_KRS_Reads(Home) {
	Path := ReaderHome_Ledger(Home, "pc", "ab" . Chr(1) . "defghij")
	File := FileOpen(Path, "rw"), File.Pos := 2, File.RawWrite(Buffer(1, 0)), File.Close()
	State := _KLR_RebuildNewState(0, [Path]), Ledger := State["ledgers"][1]
	Read := _KLR_RebuildReadBytes(Ledger, 1, 4)
	AssertEqual("b def 1", StrGet(Read["buffer"], 4, "UTF-8") . "f " . Read["nul_bytes"], "a hole of an interrupted write reads as blanks")
	Refused(Changes, Start := 0, Count := 1) {
		Other := Ledger.Clone()
		for Field, Value in Changes
			if Field = "end"
				Other["end"] := Value
			else
				Other["snapshot"] := Other["snapshot"].Clone(), Other["snapshot"][Field] := Value
		return ReaderLedger_Refusal(() => _KLR_RebuildReadBytes(Other, Start, Count))
	}
	Replaced := "KLRRebuildRefusal: a ledger was replaced or rewritten during the rebuild"
	AssertEqual("", Refused(Map()))
	AssertEqual("KLRRebuildRefusal: a ledger range could not be read", Refused(Map(), 8, 5))
	for Changes in [Map("index_low", 1), Map("end", 11), Map("write_low", 1)]
		AssertEqual(Replaced, Refused(Changes), "changed: " . _WKB_Text(Changes))
	AssertEqual("", Refused(ReaderHome_Shorter(Path, 9)), "a ledger that grew is still the same one")
	AssertEqual(Replaced, Refused(Map("write_low", 1, "size", 9)), "with other bytes where it was read, it is another content")
	Db := ReaderStore_Open()
	try {
		KLR_LoadSchema(Db), KLR_EnsureTypingProjectionTable(Db), _KLR_RebuildInstallFirstWins(Db)
		State["db"] := Db
		FileDelete(Path)
		File := FileOpen(Path, "w"), File.RawWrite(Buffer(5, 0)), File.Close()
		State["ledgers"] := _KLR_RebuildNewState(Db, [Path])["ledgers"]
		_KRS_Frame(State, [[0, 5, -1]], 5, 1)
		State["nul_bytes"] := 2
		AssertEqual("1 7", _KLR_RebuildStep(State, State["ledgers"][1]) . " " . State["nul_bytes"], "every hole is counted")
	} finally SQLite_Close(Db)
}
Test("Rebuild: every read checks the ledger is still the one it started from (rebuild-reads)", ReaderLedger_Rebuild.Bind(_KRS_Reads))
