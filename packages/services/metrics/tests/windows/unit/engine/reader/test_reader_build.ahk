; tests/unit/metrics/engine/reader/test_reader_build.ahk

; ==============================================================================
; MODULE: Reader Build Tests
; DESCRIPTION:
; What the dashboard's store holds after a first read, after new keys, after a
; cut or refused tail and after a replaced ledger, in the driver and in a worker.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk

; The counted days of a store: "day app:characters", "none" without a store.
_KBD_Days(Db) {
	return Db ? ReaderLedger_Read(Db, "SELECT app||':'||chars,substr(date,9) FROM agg_app_day ORDER BY date,app;") : "none"
}

_KBD_Batch(Id, Day, App, Text) => ReaderLedger_Batch(Day, ReaderLedger_Typing(Id, Day, App, Text))

; Puts another file in a ledger's place, never the same one written again.
_KBD_Replace(Home, Ledger, Text) {
	FileAppend(Text, Home.Root . "new.sql", "UTF-8-RAW")
	FileMove(Home.Root . "new.sql", Ledger, true)
}

; How many logged lines hold a text.
_KBD_Logged(Home, Text) {
	Count := 0
	for Line in Home.Lines
		Count += InStr(Line, Text, true) ? 1 : 0
	return Count
}





; =============================
; =============================
; ======= 1/ The driver =======
; =============================
; =============================

_KBD_Driver(Home) {
	Bare := RTrim(Home.Root, "\")
	Ledger := ReaderHome_Ledger(Home, "pc", _KBD_Batch(1, "2026-03-04", "a.exe", "ab"))
	Db := KLR_BuildDatabase(Bare)
	AssertEqual("a.exe:2 04", _KBD_Days(Db), "with or without its last separator")
	AssertEqual("1 0 " . FileGetSize(Ledger), (Db = KLRCache.db) . " " . FSExists(KLR_CachePath(Home.Root)) . " " . KLRCache.last_sizes[Ledger], "the driver publishes no image")
	AssertEqual("a", ReaderLedger_Read(Db, "SELECT token FROM ngram_chars WHERE token='a';"), "the first read counts the sequences too")
	KLW_PushNgram("ngram_chars", "2026-03-04", "a.exe", "z", 5, false, "none")
	AssertEqual(Db, KLR_BuildDatabase(Home.Root), "without news the store stays")
	AssertEqual("1", ReaderLedger_Read(Db, "SELECT SUM(c) FROM ngram_chars WHERE token='z';"), "the keys being typed join it")
	KLR_BuildDatabase(Home.Root)
	AssertEqual("1", ReaderLedger_Read(Db, "SELECT SUM(c) FROM ngram_chars WHERE token='z';"), "once")
	FileAppend(_KBD_Batch(2, "2026-03-04", "a.exe", "c") . _KBD_Batch(3, "2026-03-05", "b.exe", "d"), Ledger, "UTF-8-RAW")
	KLW_PushNgram("ngram_chars", "2026-03-05", "b.exe", "y", 5, false, "none")
	New := KLR_BuildDatabase(Home.Root)
	AssertEqual("a.exe:3 04|b.exe:1 05", _KBD_Days(New))
	AssertEqual("1 1", ReaderLedger_Read(New, "SELECT SUM(c) FROM ngram_chars WHERE token='y';") . " " . (New = KLRCache.db))
	AssertEqual(FileGetSize(Ledger) . _WKB_Text(KLR_LedgerSnapshot(Ledger)), KLRCache.last_sizes[Ledger] . _WKB_Text(KLRCache.ledger_snapshots[Ledger]))
	AssertEqual(0, _KBD_Logged(Home, "[ERROR]"))
	KLRCache.readonly := true
	AssertEqual("Error: Read-only metrics image cannot change to resident ownership.", ReaderLedger_Refusal(() => KLR_BuildDatabase(Home.Root)))
}
Test("Reader build: the driver adds the new keys to its store (build-driver)", ReaderLedger_Build.Bind(_KBD_Driver))

_KBD_CutTail(Home) {
	Ledger := ReaderHome_Ledger(Home, "pc", _KBD_Batch(1, "2026-03-04", "a.exe", "ab"))
	Db := KLR_BuildDatabase(Home.Root), Read := KLRCache.last_sizes[Ledger]
	Whole := _KBD_Batch(2, "2026-03-04", "a.exe", "c")
	FileAppend(SubStr(Whole, 1, 80), Ledger, "UTF-8-RAW")
	loop 2 {
		AssertEqual("1 a.exe:2 04", (KLR_BuildDatabase(Home.Root) = Db) . " " . _KBD_Days(Db), "a cut tail changes nothing")
		AssertEqual(Read . " " . Read + 80, KLRCache.last_sizes[Ledger] . " " . KLRCache.pending_snapshots[Ledger]["end_offset"])
	}
	StrReplace(ReaderHome_Said(Home), "writer boundary incomplete", "", , &Tries)
	AssertEqual(1, Tries, "the same cut tail is tried once")
	FileAppend(SubStr(Whole, 81), Ledger, "UTF-8-RAW")
	AssertEqual("a.exe:3 04 0", _KBD_Days(KLR_BuildDatabase(Home.Root)) . " " . KLRCache.pending_snapshots.Count, "its end brings it once")
	Db := KLRCache.db
	FileAppend("INSERT INTO none VALUES(1);", Ledger)
	AssertEqual("1 1", (KLR_BuildDatabase(Home.Root) = Db) . " " . KLRCache.pending_snapshots.Count, "a wrong tail waits for its repair")
	_KBD_Replace(Home, Ledger, _KBD_Batch(9, "2026-03-07", "n.exe", "xyz"))
	AssertEqual("n.exe:3 07", _KBD_Days(KLR_BuildDatabase(Home.Root)), "another ledger is another store")
}
Test("Reader build: a cut tail waits, a replaced ledger starts again (build-cut-tail)", ReaderLedger_Build.Bind(_KBD_CutTail))

_KBD_DriverRefusals(Home) {
	Ledger := ReaderHome_Ledger(Home, "pc", _KBD_Batch(1, "2026-03-04", "a.exe", "ab"))
	Db := KLR_BuildDatabase(Home.Root)
	Stop := "TRIGGER stop BEFORE INSERT ON agg_app_day BEGIN SELECT RAISE(ABORT,'no'); END;"
	SQLite_Exec(Db, "CREATE " . Stop)
	AssertEqual(Db, KLR_BuildDatabase(Home.Root))
	AssertEqual(1, _KBD_Logged(Home, "[ERROR] [KLReader] Resident aggregate refresh failed; no refreshed projection was published."))
	FileAppend(_KBD_Batch(2, "2026-03-05", "a.exe", "c"), Ledger, "UTF-8-RAW")
	AssertEqual("1 a.exe:2 04", (KLR_BuildDatabase(Home.Root) = Db) . " " . _KBD_Days(Db), "a refused refresh keeps the last good store")
	AssertEqual(1, _KBD_Logged(Home, "[ERROR] [KLReader] Aggregate refresh failed; retaining the last-good dashboard projection."))
	SQLite_Exec(Db, "DROP TRIGGER stop;CREATE TRIGGER stop BEFORE INSERT ON klr_reader_typing_counts BEGIN SELECT RAISE(ABORT,'no'); END;")
	AssertEqual(Db, KLR_BuildDatabase(Home.Root))
	AssertEqual(1, _KBD_Logged(Home, "[ERROR] [KLReader] Typing projection preparation failed; retaining the last-good dashboard projection."))
	SQLite_Exec(Db, "DROP TRIGGER stop;CREATE TRIGGER stop BEFORE INSERT ON ngram_chars BEGIN SELECT RAISE(ABORT,'no'); END;")
	KLW_PushNgram("ngram_chars", "2026-03-04", "a.exe", "z", 5, false, "none")
	AssertContains(ReaderLedger_Refusal(() => KLR_BuildDatabase(Home.Root)), "Error: Live walker drain write failed: ")
	AssertEqual("1 1", (KLRCache.db = Db) . " " . KLW.batch["ngram"]["ngram_chars"].Count, "the keys being typed are kept for the next try")
	SQLite_Exec(Db, "DROP TRIGGER stop;")
	AssertEqual("a.exe:2 04|a.exe:1 05", _KBD_Days(KLR_BuildDatabase(Home.Root)), "the next try has everything")
}
Test("Reader build: a refused refresh keeps the last good store (build-driver-refusals)", ReaderLedger_Build.Bind(_KBD_DriverRefusals))





; ===========================
; ===========================
; ======= 2/ A worker =======
; ===========================
; ===========================

; A build as a new worker starts it.
_KBD_Worker(Home) {
	KLR_ResetCache()
	KLRCache.disposable := true
	return KLR_BuildDatabase(Home.Root)
}

_KBD_WorkerRuns(Home) {
	Ledger := ReaderHome_Ledger(Home, "pc", _KBD_Batch(1, "2026-03-04", "a.exe", "ab") . _KBD_Batch(2, "2026-03-05", "a.exe", "c"))
	KLRRebuild.min_ledger_bytes := 1000000
	Db := _KBD_Worker(Home)
	AssertEqual("a.exe:2 04|a.exe:1 05 1 0", _KBD_Days(Db) . " " . FSExists(KLR_CachePath(Home.Root)) . " " . KLRCache.readonly, "the first worker leaves an image")
	Db := _KBD_Worker(Home)
	AssertEqual("a.exe:2 04|a.exe:1 05 1", _KBD_Days(Db) . " " . KLRCache.readonly)
	AssertEqual(Db, KLR_BuildDatabase(Home.Root), "without news the next one only reads it")
	FileAppend(_KBD_Batch(3, "2026-03-05", "a.exe", "de") . _KBD_Batch(4, "2026-03-06", "b.exe", "f"), Ledger, "UTF-8-RAW")
	Db := KLR_BuildDatabase(Home.Root)
	AssertEqual("a.exe:2 04|a.exe:3 05|b.exe:1 06 0", _KBD_Days(Db) . " " . KLRCache.readonly)
	AssertEqual("3|1", ReaderLedger_Read(Db, "SELECT SUM(c) FROM ngram_chars WHERE date>'2026-03-04' GROUP BY date;"), "the sequences of a changed day are counted again")
	AssertEqual("0", ReaderLedger_Read(Db, "SELECT COUNT(*) FROM sqlite_temp_master WHERE name LIKE 'klr_replay%';"))
	AssertEqual("a.exe:2 04|a.exe:3 05|b.exe:1 06", _KBD_Days(_KBD_Worker(Home)), "every next worker finds them")
	Said := ReaderHome_Said(Home)
	for Expected in ["KLR refresh scope: 2 day(s)", "KLR scoped aggregates in Nms", "KLR scoped walker replay in Nms", "KLR ledgers loaded=1 in Nms", "KLR typing projection in Nms",
		"KLR aggregates rebuilt in Nms", "KLR walker replay=2 in Nms", "KLR schema OK", "KLR opening its database (worker=1)", "KLR incremental: "]
		AssertContains(Said, Expected)
	AssertEqual(0, _KBD_Logged(Home, "[ERROR]"))
}
Test("Reader build: a worker starts from the last one's image (build-worker)", ReaderLedger_Build.Bind(_KBD_WorkerRuns))

_KBD_WorkerRefusals(Home) {
	Ledger := ReaderHome_Ledger(Home, "pc", _KBD_Batch(1, "2026-03-04", "a.exe", "ab"))
	KLRRebuild.min_ledger_bytes := 1000000
	_KBD_Worker(Home)
	Size := FileGetSize(Ledger)
	FileAppend("INSERT INTO none VALUES(1);", Ledger)
	Image := _WKB_Text(KLR_LedgerSnapshot(KLR_CachePath(Home.Root)))
	AssertEqual("0 0", _KBD_Worker(Home) . " " . KLRCache.db, "a worker shows no half refresh")
	AssertEqual(Image, _WKB_Text(KLR_LedgerSnapshot(KLR_CachePath(Home.Root))), "and leaves the image as it was")
	KLR_ResetCache(), FileDelete(KLR_CachePath(Home.Root))
	AssertEqual(0, _KBD_Worker(Home))
	AssertEqual(1, _KBD_Logged(Home, "[ERROR] [KLReader] Metrics DB build failed while loading a device ledger. Dashboard retains its last-good data."))
	AssertEqual(0, FSExists(KLR_CachePath(Home.Root)))
	Text := FileRead(Ledger, "UTF-8-RAW")
	FileDelete(Ledger), FileAppend(SubStr(Text, 1, -27), Ledger, "UTF-8-RAW")
	AssertEqual("a.exe:2 04 " . Size, _KBD_Days(_KBD_Worker(Home)) . " " . KLRCache.last_sizes[Ledger])
	KLRCache.saved_at := A_Now
	_KBD_Replace(Home, Ledger, _KBD_Batch(1, "2026-03-07", "n.exe", "xyz"))
	AssertEqual("n.exe:3 07", _KBD_Days(KLR_BuildDatabase(Home.Root)), "a replaced ledger starts again")
	KLR_ResetCache()
	KLRCache.disposable := true
	AssertEqual("1 n.exe:3 07", KLR_CacheAttach(Home.Root, "") . " " . _KBD_Days(KLRCache.db), "and its image is saved at once")
}
Test("Reader build: a worker's failure leaves the image to the next one (build-worker-refusals)", ReaderLedger_Build.Bind(_KBD_WorkerRefusals))





; =================================
; =================================
; ======= 3/ The first read =======
; =================================
; =================================

; Builds a store at once from one ledger text; the failure seen by a listener.
_KBD_Cold(Home, Text) {
	global KLRReplayDiagnosticFn
	Saved := KLRReplayDiagnosticFn, Heard := []
	Ledger := ReaderHome_Ledger(Home, "pc", Text)
	ReaderStore_ForgetLines(Home.Lines), ReaderHome_Said(Home)
	try {
		KLRReplayDiagnosticFn := (Failure) => Heard.Push(Failure["sweep"] . ":" . Failure["row_id"])
		Result := KLR_BuildColdCandidate(Home.Root, Home.Log)
	} finally KLRReplayDiagnosticFn := Saved
	FileDelete(Ledger)
	if Result["ok"]
		SQLite_Close(Result["db"])
	else
		AssertEqual("0 0", Result["db"] . " " . Result["sizes"].Count)
	return Result["ok"] . " " . (Result.Has("failure") ? Result["failure"]["sweep"] : "-") . " " . _WKB_Text(Heard)
}

_KBD_ColdRefusals(Home) {
	global _SharedDir
	Good := _KBD_Batch(1, "2026-03-04", "a.exe", "ab")
	AssertEqual("1 - []", _KBD_Cold(Home, Good))
	AssertEqual("1 - []", _KBD_Cold(Home, ""))
	AssertEqual("0 - []", _KBD_Cold(Home, Good . "BEGIN;"))
	Bad := ReaderLedger_Insert("events_typing", ReaderLedger_TypingFields("pc", 7, "2026-03-04", "a.exe", '[["a",-5],["b","x"]]')*)
	AssertEqual("0 typing-projection [typing-projection:7]", _KBD_Cold(Home, Good . Bad))
	AssertEqual(1, _KBD_Logged(Home, "[ERROR] [KLReader] Metrics DB build failed while preparing typing projections. Dashboard retains its last-good data."))
	AssertContains(ReaderHome_Said(Home), "KLR typing projection FAILED")
	AssertEqual("0 - []", _KBD_Cold(Home, Good . "INSERT INTO meta (key,value) VALUES ('hotstring_count_unit:pc','other');"))
	AssertEqual(1, _KBD_Logged(Home, "[ERROR] [KLReader] Metrics DB aggregate rebuild failed. Dashboard retains its last-good data."))
	AssertContains(ReaderHome_Said(Home), "KLR aggregate rebuild FAILED")
	Bad := ReaderLedger_Insert("events_system", "device_id", "pc", "id", 8, "ts", "2026-03-04 10:00:00", "date", "2026-03-04", "action", "wake", "metadata_json", '{"duration_ms":"x"}')
	AssertEqual("0 system [system:unknown]", _KBD_Cold(Home, Good . Bad))
	AssertEqual("0 - []", _KBD_Cold(Home, Good . "CREATE TRIGGER stop BEFORE DELETE ON agg_app_day BEGIN SELECT RAISE(ABORT,'no'); END;INSERT INTO agg_app_day(device_id,date,app) VALUES('a','b','c');"))
	Saved := _SharedDir
	try {
		_SharedDir := Home.Root . "none"
		AssertEqual("0 - []", _KBD_Cold(Home, Good))
	} finally _SharedDir := Saved
	AssertEqual(1, _KBD_Logged(Home, "[ERROR] [KLReader] Metrics DB build failed — schema.sql missing or invalid. Dashboard shows no data."))
	DirCreate(Home.Root . "by_device\broken\data.sql")
	AssertEqual("{db:0 ok:0 sizes:{}}", _WKB_Text(KLR_BuildColdCandidate(Home.Root, Home.Log)))
	AssertEqual(1, _KBD_Logged(Home, "[ERROR] [KLReader] Metrics ledger discovery failed: "))
}
Test("Reader build: a first read that fails names its step (build-cold-refusals)", ReaderLedger_Build.Bind(_KBD_ColdRefusals))

_KBD_ColdLive(Home) {
	Count(Text) {
		KLW_ResetBatch()
		KLW_PushNgram("ngram_chars", "2026-03-04", "a.exe", "z", 5, false, "none")
		Ledger := ReaderHome_Ledger(Home, "pc", Text)
		Result := KLR_BuildColdCandidate(Home.Root, Home.Log)
		FileDelete(Ledger)
		try return ReaderLedger_Read(Result["db"], "SELECT COALESCE(SUM(c),0) FROM ngram_chars WHERE token='z';") . " " . KLW.batch["ngram"]["ngram_chars"].Count
		finally SQLite_Close(Result["db"])
	}
	AssertEqual("1 0", Count(_KBD_Batch(1, "2026-03-04", "a.exe", "z")), "the ledger already holds the keys being typed")
	AssertEqual("1 0", Count(""), "an empty ledger does not")
}
Test("Reader build: the keys being typed are counted once (build-cold-live)", ReaderLedger_Build.Bind(_KBD_ColdLive))
