; tests/unit/metrics/engine/journal/test_export_and_purge.ahk

; ==============================================================================
; MODULE: Dashboard Export and Purge Tests
; DESCRIPTION:
; What the dashboard's Purge and Export leave: a purge removes what was typed before
; it from the statistics, once it is itself in the ledger, and a request that cannot
; finish says so and changes nothing.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk
#Include %A_ScriptDir%/support/metrics/child_cases.ahk
#Include %A_ScriptDir%/support/metrics/dashboard_home.ahk
#Include %A_ScriptDir%/support/metrics/stand_ins.ahk

; Runs Body over a metrics folder of one device, whose journal takes the rows.
_KEP_Run(Body, Home) {
	global _Stub_AppendLogRows, _Stub_AppendLogAccept, _Stub_AppendLogHook, _SharedDir
	Saved := [_Stub_AppendLogRows, _Stub_AppendLogAccept, _Stub_AppendLogHook, _SharedDir, KLMaintenance.purge_generation]
	_SharedDir := A_ScriptDir . "\..\..\common"
	Device := Home.Root . "\by_device\" . Keystats.device_id
	DirCreate(Device)
	Keystats.data_sql_path := Device . "\data.sql"
	KLR_ResetCache()
	_Stub_AppendLogRows := [], _Stub_AppendLogAccept := true
	_Stub_AppendLogHook := (Entry) => (KL_AssignStableEventId(Entry), Keystats._pending_entries.Push(Entry))
	try Body.Call(Home)
	finally {
		KLR_ResetCache()
		_Stub_AppendLogRows := Saved[1], _Stub_AppendLogAccept := Saved[2], _Stub_AppendLogHook := Saved[3]
		_SharedDir := Saved[4], KLMaintenance.purge_generation := Saved[5]
	}
}

_KEP_Typed(Id, Timestamp) {
	Entry := JournalHome_Entry(Id)
	Entry["timestamp"] := Timestamp
	return Entry
}

_KEP_Count(Home) {
	Db := KLR_BuildDatabase(Home.Root)
	AssertTrue(Db != 0, "the statistics can be read; the log says: " . ArrayJoin(Home.Lines, " / "))
	return SQLite_Query(Db, "SELECT COUNT(*) AS n FROM events_shortcut;")[1]["n"]
}

_KEP_Purge(Home) {
	Keystats._pending_entries := [_KEP_Typed(10, "2026-01-01 10:00:00.000"), _KEP_Typed(11, "2026-01-02 10:00:00.000")]
	AssertTrue(KL_IngestOnce(true)["ok"])
	AssertEqual(2, _KEP_Count(Home))
	KLR_ResetCache()
	Generation := KL_MetricsPurgeGeneration()
	Result := KL_RunMetricsMaintenance("purge", Home.Root)
	AssertTrue(Result["ok"])
	AssertEqual("", Result["path"])
	AssertEqual(Generation + 2, KL_MetricsPurgeGeneration(), "a read begun before or during it is out of date")
	AssertEqual(0, KLRCache.db, "no image is kept that was not there")
	AssertFalse(KLMaintenance.active)
	AssertEqual(0, _KEP_Count(Home), "nothing typed before it is left")
	AssertEqual(1, JournalHome_Logged(Home, "Metrics purge done."))
	Keystats._pending_entries := [_KEP_Typed(Keystats.next_event_id++, "2099-01-01 10:00:00.000")]
	AssertTrue(KL_IngestOnce(true)["ok"])
	KLR_ResetCache()
	AssertEqual(1, _KEP_Count(Home), "what is typed after it stays")
	Image := KLRCache.db
	AssertTrue(KL_RunMetricsMaintenance("purge", Home.Root)["ok"])
	AssertTrue(Image != 0 && KLRCache.db != 0, "an image that was open stays open")
}
Test("Export and purge: a purge removes what was typed before it (export-and-purge)",
	JournalHome_Run.Bind(_KEP_Run.Bind(_KEP_Purge)))

; The page that asks for a purge, or for an export, is told how it ended.
_KEP_Asked(Home) {
	Told := [], Page := {}
	Page.DefineProp("PostWebMessageAsString", {Call: (This, Text) => Told.Push(Text)})
	KLWV.windows["typing"] := Map("epoch", 1, "webview", Page, "metrics_dir", Home.Root)
	Ask(Kind, Id) => KLWV_OnWebMessage("typing", 1, Page, {TryGetWebMessageAsString: (*) => '{"action":"metrics_' . Kind . '","maintenance_id":' . Id . "}"})
	Ask("purge", 5), Dashboard_LetTimersRun()
	AssertEqual(1, JournalHome_Logged(Home, "Metrics purge done."))
	AssertEqual('{"type":"metrics_maintenance","maintenance_id":5,"ok":true,"state":"","path":""}', Told[Told.Length], "the answer comes last")
	AssertEqual(1, KLWV_RunMaintenance("typing", 1, "purge", 6, Home.Root), "the page heard it")
}
Test("Export and purge: the page that asked is answered (purge-answered)",
	JournalHome_Run.Bind(_KEP_Run.Bind(_KEP_Asked)))

; Words typed since the last write, and a word begun, reach the journal after the purge
; itself: they are older than it all the same.
_KEP_PurgeUnwritten(Home) {
	global _Stub_AppendLogHook
	Typed(Timestamp) => Map("type", "typing", "_event_id", Keystats.next_event_id++, "timestamp", Timestamp, "text", "secret",
		"app", "fixture.exe", "events", [["s", 90, Map()], ["e", 90, Map()]])
	Before := KL_NowTimestamp(), Push := _Stub_AppendLogHook, At := ""
	_Stub_AppendLogHook := (Entry) => (Push.Call(Entry), At := Entry["timestamp"], Keystats._pending_entries.Push(Typed(Before), Typed(At)))
	Kept() {
		Db := KLR_BuildDatabase(Home.Root)
		return SQLite_Query(Db, "SELECT COUNT(*) AS n FROM events_typing;")[1]["n"] . " "
			. SQLite_Query(Db, "SELECT COUNT(*) AS n FROM ngram_bigrams;")[1]["n"]
	}
	AssertTrue(KL_RunMetricsMaintenance("purge", Home.Root)["ok"])
	AssertEqual("0 0", Kept(), "neither the row nor what is counted from it")
	Keystats._pending_entries := [Typed(Before)]
	AssertTrue(KL_IngestOnce(true)["ok"])
	KLR_ResetCache()
	AssertEqual("0 0", Kept(), "nor when it is written later still")
	Keystats._pending_entries := [Typed("2099-01-01 10:00:00.000")]
	AssertTrue(KL_IngestOnce(true)["ok"])
	KLR_ResetCache()
	AssertEqual("1 1", Kept(), "what is typed after it counts")
}
Test("Export and purge: words not written yet do not come back (purge-unwritten)",
	JournalHome_Run.Bind(_KEP_Run.Bind(_KEP_PurgeUnwritten)))

; The temporary folder holds typed words too: what the dashboards saved, and what a
; driver that was killed left.
_KEP_PurgeLeavesNoCopy(Home) {
	Snapshot := KLPF_PrefetchPath("typing", Home.Root), Apps := KLPF_PrefetchPath("apps", Home.Root)
	Dead := A_Temp . "\ergopti_studio_ngrams.stage.4294967295.00000000-0000-0000-0000-0000000000AB.1.json"
	Other := KLPF_PrefetchPath("typing", Home.Root . "other")
	Copies := [Snapshot, Apps, Snapshot . ".partial", Apps . ".partial", KLPF_RebuildProgressPath(Home.Root), Dead,
		KLR_StudioSnapshotPath(Home.Root), KLR_CachePath(Home.Root)]
	for Path in [KLR_StudioSnapshotPath(Home.Root), KLR_CachePath(Home.Root)]
		DirCreate(RegExReplace(Path, "\\[^\\]+$"))
	Left := ""
	try {
		for Path in Copies
			FileAppend("typed words", Path)
		FileAppend("another history", Other)
		AssertTrue(KL_RunMetricsMaintenance("purge", Home.Root)["ok"])
		for Path in Copies
			Left .= FSExists(Path)
		AssertEqual("00000000", Left, "no copy of what was typed is left")
		AssertEqual(1, FSExists(Other), "another history keeps its own")
	} finally {
		for Path in Copies
			FSDelete(Path)
		FSDelete(Other)
	}
}
Test("Export and purge: a purge leaves no copy in the temporary folder (purge-leaves-no-copy)",
	JournalHome_Run.Bind(_KEP_Run.Bind(_KEP_PurgeLeavesNoCopy)))

; A copy that another program holds does not make the purge a failure.
_KEP_PurgeHeldCopy(Home) {
	Path := KLPF_PrefetchPath("apps", Home.Root), Debts := _KLPF_CLEANUP_DEBTS.Clone()
	FileAppend("typed words", Path)
	Guard := FSOpenExclusiveGuard(Path)
	try {
		Result := KL_RunMetricsMaintenance("purge", Home.Root)
		AssertEqual("1 held", Result["ok"] . " " . Result["state"], "done, with a copy still in use")
		AssertTrue(_KLPF_CLEANUP_DEBTS.Has(Path), "it is tried again later")
	} finally FSCloseExclusiveGuard(Guard)
	KLPF_RetryPrivateStageCleanup()
	AssertEqual("0 " . Debts.Count, FSExists(Path) . " " . _KLPF_CLEANUP_DEBTS.Count, "and goes then")
}
Test("Export and purge: a copy someone holds is removed later (purge-held-copy)",
	JournalHome_Run.Bind(_KEP_Run.Bind(_KEP_PurgeHeldCopy)))

; Runs Cleaning when the ledger has just been opened to be read.
_KEP_WhileRead(Home, Cleaning) {
	Ran := false
	Opened(Path, Flags, Encoding*) {
		File := FileOpen(Path, Flags, Encoding*)
		if Path = Keystats.data_sql_path && Flags != "r-w" && !Ran
			Ran := true, Cleaning.Call()
		return File
	}
	Count := StandIns_Run([FSOpenStrict, Opened], _KEP_Count.Bind(Home))
	AssertTrue(Ran, "the ledger was open")
	return Count
}

; The cleaning of data.sql runs on its own a moment after a purge, while a dashboard may
; be reading it: the history was lost when that reader closed it.
_KEP_CleanedWhileRead(Home) {
	Keystats._pending_entries := [_KEP_Typed(10, "2026-01-01 10:00:00.000"), _KEP_Typed(11, "2099-01-01 10:00:00.000")]
	AssertTrue(KL_IngestOnce(true)["ok"])
	KL_LedgerPurge_Ask("2026-01-02 10:00:00.000|2026-01-02 10:00:00.000")
	Read := _KEP_WhileRead(Home, KL_LedgerPurge_Run)
	AssertTrue(FSExists(Keystats.data_sql_path), "the history is still there")
	AssertTrue(Read == 1 || Read == 2, "and what was being read is whole: " . Read)
	KLR_ResetCache()
	AssertTrue(KL_LedgerPurge_Run(), "a refused cleaning is done once the reader is gone")
	AssertEqual(1, _KEP_Count(Home), "what is later than the purge stays")
}
Test("Export and purge: a history read while it is cleaned is not lost (purge-cleaned-while-read)",
	JournalHome_Run.Bind(_KEP_Run.Bind(_KEP_CleanedWhileRead)))

; A reader that lets nobody delete the ledger refuses the cleaning, which says why.
_KEP_CleanedWhileHeld(Home) {
	Keystats._pending_entries := [_KEP_Typed(10, "2026-01-01 10:00:00.000"), _KEP_Typed(11, "2099-01-01 10:00:00.000")]
	AssertTrue(KL_IngestOnce(true)["ok"])
	Ledger := Keystats.data_sql_path, Stage := Ledger . KLLedgerPurge.STAGE_SUFFIX, Before := FileRead(Ledger, "RAW")
	KL_LedgerPurge_Ask("2026-01-02 10:00:00.000|2026-01-02 10:00:00.000")
	Reader := FileOpen(Ledger, "r-d")
	try AssertFalse(KL_LedgerPurge_Run())
	finally Reader.Close()
	AssertTrue(FSHoldsBytes(Ledger, Before), "the history is as it was")
	AssertFalse(FSExists(Stage), "it is not left twice on the disk")
	AssertEqual(1, JournalHome_Logged(Home, "the history file is held by another program (Win32 "), "the log names the error of Windows")
	; Lost by whatever else than this move, the history is still in the prepared file
	Lose(Source, Destination, &Code) {
		FileDelete(Destination)
		return Code := 0
	}
	StandIns_Run([FSAtomicMoveReplace, {call: (This, Source, Destination, &Code) => Lose(Source, Destination, &Code)}],
		() => AssertFalse(KL_LedgerPurge_Run()))
	AssertContains(FileRead(Stage, "UTF-8"), "2099-01-01", "the prepared file is kept when it is all that is left")
	FileMove(Stage, Ledger)
}
Test("Export and purge: a cleaning that is refused keeps the history and says why (purge-cleaned-while-held)",
	JournalHome_Run.Bind(_KEP_Run.Bind(_KEP_CleanedWhileHeld)))

; Windows may let the move through while the ledger is read: the read then starts again,
; over the new file. Once: a drive that gives a file no lasting identity would never end.
_KEP_ReplacedWhileRead(Home) {
	Ledger := Keystats.data_sql_path
	Keystats._pending_entries := [_KEP_Typed(10, "2026-01-01 10:00:00.000")]
	AssertTrue(KL_IngestOnce(true)["ok"])
	Old := FileRead(Ledger, "UTF-8")
	Keystats._pending_entries := [_KEP_Typed(11, "2026-01-02 10:00:00.000")]
	AssertTrue(KL_IngestOnce(true)["ok"])
	Replace() => (FileMove(Ledger, Ledger . ".old"), FileAppend(Old, Ledger, "UTF-8"))
	AssertEqual(1, _KEP_WhileRead(Home, Replace), "the statistics of the new file")
	KLR_ResetCache()
	Refused := StandIns_Run([KLR_LedgerFileIsSame, (*) => false], KLR_BuildDatabase.Bind(Home.Root))
	AssertEqual(0, Refused, "a file that is never the same is refused")
}
Test("Export and purge: a history replaced while it is read is read again (purge-replaced-while-read)",
	JournalHome_Run.Bind(_KEP_Run.Bind(_KEP_ReplacedWhileRead)))

; A purge the writer cannot store yet is not a failure: the next pass that stores its
; row applies it, and removes what was saved in between.
_KEP_AppliedLater(Home) {
	Keystats._pending_entries := [_KEP_Typed(10, "2026-01-01 10:00:00.000")]
	AssertTrue(KL_IngestOnce(true)["ok"])
	Ledger := Keystats.data_sql_path, Snapshot := KLPF_PrefetchPath("typing", Home.Root), Dir := Keystats.metrics_dir
	Keystats.metrics_dir := Home.Root, Keystats.data_sql_path := Home.Root . "\missing\data.sql"
	try {
		Result := KL_RunMetricsMaintenance("purge", Home.Root)
		AssertEqual("0 recorded", Result["ok"] . " " . Result["state"])
		FileAppend("typed words", Snapshot)
		Keystats.data_sql_path := Ledger
		AssertTrue(KL_IngestOnce(true)["ok"])
		AssertEqual(0, FSExists(Snapshot), "no copy is left")
		KLR_ResetCache()
		AssertEqual(0, _KEP_Count(Home), "what was typed before it is gone")
		AssertEqual(1, JournalHome_Logged(Home, "A metrics purge that waited in the journal is applied."))
	} finally {
		Keystats.metrics_dir := Dir, Keystats.data_sql_path := Ledger
		FSDelete(Snapshot)
	}
}
Test("Export and purge: a purge that could not be stored applies later (purge-applied-later)",
	JournalHome_Run.Bind(_KEP_Run.Bind(_KEP_AppliedLater)))

_KEP_Refusals(Home) {
	global _Stub_AppendLogAccept, _Stub_AppendLogHook
	Generation := KL_MetricsPurgeGeneration()
	for Kind in ["", "empty", "Purges"]
		AssertFalse(KL_RunMetricsMaintenance(Kind, Home.Root)["ok"], Kind)
	KLMaintenance.active := true
	try {
		AssertFalse(KL_RunMetricsMaintenance("purge", Home.Root)["ok"], "one request at a time")
		AssertTrue(KLMaintenance.active, "the first one goes on")
	} finally KLMaintenance.active := false
	AssertEqual(Generation, KL_MetricsPurgeGeneration())
	AssertEqual(0, Home.Lines.Length)
	Hook := _Stub_AppendLogHook
	_Stub_AppendLogAccept := false, _Stub_AppendLogHook := 0
	_KEP_Refused(Home, "purge", "the journal refused the tombstone")
	_Stub_AppendLogAccept := true
	_KEP_Refused(Home, "purge", "the tombstone is not in the replayed ledger", "Metrics purge not finished: ")
	_Stub_AppendLogHook := Hook
	DirDelete(Home.Root . "\by_device", true)
	FileAppend("x", Home.Root . "\by_device")
	_KEP_Refused(Home, "purge", "the writer did not settle", "Metrics purge not finished: ")
	_KEP_Refused(Home, "export", "the writer did not settle")
	AssertTrue(JournalHome_Logged(Home, "Metrics writer did not settle: sql_failed.") > 0)
}
_KEP_Refused(Home, Kind, Reason, Said := "") {
	JournalHome_ForgetLines(Home)
	Generation := KL_MetricsPurgeGeneration()
	Result := KL_RunMetricsMaintenance(Kind, Home.Root)
	AssertFalse(Result["ok"], Reason)
	AssertEqual("", Result["path"])
	AssertEqual(1, JournalHome_Logged(Home, (Said != "" ? Said : "Metrics " . Kind . " refused; the store is unchanged: ") . Reason))
	AssertFalse(KLMaintenance.active, "the next request can run")
	AssertEqual(Generation + (Kind = "purge" ? 2 : 0), KL_MetricsPurgeGeneration())
}
Test("Export and purge: a request that cannot finish says so (export-and-purge)",
	JournalHome_Run.Bind(_KEP_Run.Bind(_KEP_Refusals)))

_KEP_Settles(Home) {
	Blank := ""
	loop KeystatsConst.INGEST_BATCH_LINES
		Blank .= "`n"
	FileAppend(Blank . Blank . "`n", Keystats.today_log_path, "UTF-8-RAW")
	AssertTrue(KL_SettleMetricsWriter(), "a journal of several passes is read to its end")
	AssertEqual(FileGetSize(Keystats.today_log_path), Keystats.today_log_offset)
	FileAppend('{"type":"shortcut"', Keystats.today_log_path, "UTF-8-RAW")
	AssertFalse(KL_SettleMetricsWriter(), "a line that never ends")
	AssertEqual(1, JournalHome_Logged(Home, "Metrics writer still had journal rows after 64 ingest passes."))
}
Test("Export and purge: the writer reads its journal to the end first (export-and-purge)",
	JournalHome_Run.Bind(_KEP_Run.Bind(_KEP_Settles)))

_KEP_Export(Home) {
	Keystats._pending_entries := [_KEP_Typed(10, "2026-01-01 10:00:00.000")]
	Result := KL_RunMetricsMaintenance("export", Home.Root)
	if !Result["ok"] {
		AssertEqual(1, JournalHome_Logged(Home, "the Downloads folder does not exist"), "the one reason a host may have")
		return
	}
	try {
		AssertTrue(FileExist(Result["path"]) != "")
		Copy := SQLite_Open(Result["path"], SQLiteConst.OPEN_RO)
		try AssertEqual(1, SQLite_Query(Copy, "SELECT COUNT(*) AS n FROM events_shortcut;")[1]["n"])
		finally SQLite_Close(Copy)
		AssertEqual(1, JournalHome_Logged(Home, "Metrics export done."))
	} finally FileDelete(Result["path"])
}
Test("Export and purge: an export is a copy that opens (export-and-purge)",
	JournalHome_Run.Bind(_KEP_Run.Bind(_KEP_Export)))

Test("Export and purge: each step, and what is said when one refuses (export-and-purge)",
	ChildCases_Run.Bind("journal\maintenance_steps_body.ahk", 12))
