; tests/unit/metrics/engine/journal_edges/test_purge_files.ahk

; ==============================================================================
; MODULE: Purge of the Files Tests
; DESCRIPTION:
; What a purge leaves on the disk: no byte of what was typed before it in any file of
; the metrics folder, every row typed after it, and work that the next start finishes
; when a stop or a held file kept it from ending.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk
#Include %A_ScriptDir%/support/metrics/journal_home.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk

global _PGFL_WORD := "zqprivatezq"

; Runs Body over the folder of one device whose real writer takes the rows.
_PGFL_Run(Body, Home) {
	global _Stub_AppendLogHook, _Stub_AppendLogAccept, _SharedDir
	Saved := [_Stub_AppendLogHook, _Stub_AppendLogAccept, _SharedDir, KLMaintenance.purge_generation, Keystats.metrics_dir]
	_SharedDir := A_ScriptDir . "\..\..\_shared"
	_PGFL_Device(Home, Keystats.device_id)
	Keystats.metrics_dir := Home.Root . "\"
	KLR_ResetCache()
	_Stub_AppendLogAccept := true
	_Stub_AppendLogHook := (Entry) => (KL_AssignStableEventId(Entry), Keystats._pending_entries.Push(Entry))
	try {
		FileAppend(Chr(0xFEFF) . "-- heading`nPRAGMA foreign_keys = OFF;`n", Keystats.data_sql_path, "UTF-8-RAW")
		Body.Call(Home)
	} finally {
		SetTimer(KL_LedgerPurge_Tick, 0)
		KL_Mig_Cancel()
		KLR_ResetCache()
		_Stub_AppendLogHook := Saved[1], _Stub_AppendLogAccept := Saved[2], _SharedDir := Saved[3]
		KLMaintenance.purge_generation := Saved[4], Keystats.metrics_dir := Saved[5]
	}
}

_PGFL_Device(Home, Id) {
	Folder := Home.Root . "\by_device\" . Id
	DirCreate(Folder)
	Keystats.data_sql_path := Folder . "\data.sql", Keystats.today_log_path := Folder . "\today.log"
	Keystats.state_json_path := Folder . "\state.json"
}

; Stores what was typed at a time.
_PGFL_Type(Timestamp, Text) {
	Keystats._pending_entries.Push(Map("type", "typing", "timestamp", Timestamp, "text", Text, "app", "fixture.exe",
		"events", [[Text, 90, Map()]], "_event_id", Keystats.next_event_id++))
	_PGFL_Store()
}

; The writer takes what waits. The driver stops before the cleaning it may have asked for.
_PGFL_Store() {
	Before := Critical("On")
	try AssertTrue(KL_IngestOnce(true)["ok"], "the writer takes the row")
	finally {
		SetTimer(KL_LedgerPurge_Tick, 0)
		Critical(Before)
	}
}

; The files of the metrics folder that hold a word, by name.
_PGFL_Holding(Home, Word := _PGFL_WORD) {
	Names := ""
	loop files Home.Root . "\*", "FR" {
		Bytes := FileRead(A_LoopFileFullPath, "RAW")
		if InStr(StrGet(Bytes, Bytes.Size, "CP28591"), Word, true)
			Names .= A_LoopFileName . " "
	}
	return Names
}

; What the statistics hold, read again from the files alone.
_PGFL_Read(Home) {
	KLR_ResetCache()
	Db := KLR_BuildDatabase(Home.Root)
	AssertTrue(Db != 0, "the history can be read")
	return SQLite_Query(Db, "SELECT COUNT(*) AS n FROM events_typing;")[1]["n"]
}

_PGFL_NoByte(Home) {
	_PGFL_Type("2026-01-01 10:00:00.000", _PGFL_WORD)
	_PGFL_Type("2099-01-01 10:00:00.000", "later")
	FileAppend("old " . _PGFL_WORD, Keystats.data_sql_path . KL_MIG_STAGING_SUFFIX)
	FileAppend("old " . _PGFL_WORD, Keystats.data_sql_path . KL_MIG_CHECKPOINT_SUFFIX)
	AssertTrue(InStr(_PGFL_Holding(Home), "data.sql") && InStr(_PGFL_Holding(Home), "today.log"), "both files hold what was typed")
	Result := KL_RunMetricsMaintenance("purge", Home.Root)
	AssertEqual("1 ", Result["ok"] . " " . Result["state"])
	AssertEqual("", _PGFL_Holding(Home), "no byte of it is left in any file")
	AssertTrue(InStr(_PGFL_Holding(Home, "later"), "data.sql"), "what is later than the purge stays")
	AssertEqual(1, _PGFL_Read(Home))
	Text := FileRead(Keystats.data_sql_path, "UTF-8")
	AssertEqual(1, InStr(Text, "-- heading`nPRAGMA foreign_keys = OFF;`n"), "the heading stays")
	AssertEqual(1, StrSplit(Text, "'metrics_purge'").Length - 1, "with the purge itself")
	StrReplace(Text, "BEGIN TRANSACTION;", , , &Opened), StrReplace(Text, "COMMIT;", , , &Closed)
	AssertEqual("2 2", Opened . " " . Closed, "in whole transactions")
	_PGFL_Type("2099-01-02 10:00:00.000", "next")
	AssertEqual(2, _PGFL_Read(Home), "and the next rows follow")
}
Test("Purge of the files: no byte of what was typed is left (purge-files)", JournalHome_Run.Bind(_PGFL_Run.Bind(_PGFL_NoByte)))

; A driver starts again on the folder as a stop left it.
_PGFL_Restart() {
	Keystats.today_log_offset := 0, Keystats.data_sql_receipt := 0, Keystats.rollover_pending := 0
	Keystats._pending_entries := [], Keystats._ingest_drained_mark := ""
	AssertTrue(KL_LoadState())
	AssertTrue(KL_AdmitExistingDataSql())
	KL_LedgerPurge_Tick()
}

; Held by another program, a file keeps the purge from ending: said as one that is not
; finished, and finished by the next start.
_PGFL_Held(Home) {
	for Name in ["data.sql", "data.sql" . KL_MIG_STAGING_SUFFIX, "today.log"] {
		_PGFL_Type("2026-01-01 10:00:00.000", _PGFL_WORD)
		if Name = "data.sql" . KL_MIG_STAGING_SUFFIX
			FileAppend(_PGFL_WORD, Keystats.data_sql_path . KL_MIG_STAGING_SUFFIX)
		if IsSet(Held)
			Held := unset
		Held := _PGFL_Reader(RegExReplace(Keystats.data_sql_path, "[^\\]+$") . Name)
		JournalHome_ForgetLines(Home)
		try Result := KL_RunMetricsMaintenance("purge", Home.Root)
		finally Held.Close()
		AssertEqual("0 recorded", Result["ok"] . " " . Result["state"], Name . ": not finished")
		AssertEqual(1, JournalHome_Logged(Home, "The files of a metrics purge could not all be cleaned: "), Name)
		AssertEqual(0, FSExists(Keystats.data_sql_path . KLLedgerPurge.STAGE_SUFFIX), Name . ": nothing is left beside it")
		AssertTrue(_PGFL_Holding(Home) != "")
		AssertEqual(0, _PGFL_Read(Home), Name . ": the statistics no longer show it all the same")
		_PGFL_Restart()
		AssertEqual("", _PGFL_Holding(Home) . Keystats.ledger_purge, Name . ": the next start finishes")
	}
}
; A reader that lets nobody replace or delete the file.
_PGFL_Reader(Path) => FileOpen(Path, "r-d")
Test("Purge of the files: a held file is not called done, and goes at the next start (purge-files)",
	JournalHome_Run.Bind(_PGFL_Run.Bind(_PGFL_Held)))

; The driver that goes on tries again by itself.
_PGFL_TriedAgain(Home) {
	global _TimingsCache
	Times := _TimingsCache["keystats"], Wait := Times["ledger_purge_retry_ms"], Times["ledger_purge_retry_ms"] := 20
	try {
		_PGFL_Type("2026-01-01 10:00:00.000", _PGFL_WORD)
		Held := _PGFL_Reader(Keystats.data_sql_path)
		try AssertFalse(KL_RunMetricsMaintenance("purge", Home.Root)["ok"])
		finally Held.Close()
		loop 200
			if Keystats.ledger_purge != ""
				Sleep(10)
		AssertEqual("", _PGFL_Holding(Home) . Keystats.ledger_purge)
	} finally Times["ledger_purge_retry_ms"] := Wait
}
Test("Purge of the files: a held file is tried again (purge-files)", JournalHome_Run.Bind(_PGFL_Run.Bind(_PGFL_TriedAgain)))

; A stop right after the purge was stored: nothing but its row and the state were written.
_PGFL_Stopped(Home) {
	_PGFL_Type("2026-01-01 10:00:00.000", _PGFL_WORD)
	KL_AppendLog(KL_MetricsTombstone(KL_NowTimestamp()))
	_PGFL_Store()
	AssertTrue(InStr(FileRead(Keystats.state_json_path, "UTF-8"), '"ledger_purge":"2'), "the state says what is left to do")
	_PGFL_Type("2099-01-01 10:00:00.000", "later")
	_PGFL_Restart()
	AssertEqual("", _PGFL_Holding(Home) . Keystats.ledger_purge)
	AssertEqual(1, _PGFL_Read(Home))
	AssertEqual(1, JournalHome_Logged(Home, "The history file no longer holds what the purge deleted."))
	; The new file was in place, and the stop came before the state was saved
	Done := FileRead(Keystats.data_sql_path, "UTF-8")
	State := KL_JsonDecode(FileRead(Keystats.state_json_path, "UTF-8"))
	State["ledger_purge"] := KL_LedgerPurge_Instant("2026-06-01 10:00:00.000", "2026-06-01 10:00:00.000")
	State["data_sql_receipt"]["index_low"] += 1, State["data_sql_receipt"]["end"] := 40
	KL_WriteAtomic(Keystats.state_json_path, KL_JsonEncode(State))
	_PGFL_Restart()
	AssertEqual(Done, FileRead(Keystats.data_sql_path, "UTF-8"), "doing it again changes nothing, and cuts nothing")
}
Test("Purge of the files: a stop in the middle is finished by the next start (purge-files)",
	JournalHome_Run.Bind(_PGFL_Run.Bind(_PGFL_Stopped)))

; A purge of an older version left its text in the file, and its state does not say so.
_PGFL_Former(Home) {
	_PGFL_Type("2026-01-01 10:00:00.000", _PGFL_WORD . " 'metrics_purge' INSERT OR IGNORE INTO events_system ")
	KL_AppendLog(KL_MetricsTombstone("2026-01-02 10:00:00.000"))
	KL_AppendLog(KL_MetricsTombstone("2026-01-03 10:00:00.000"))
	_PGFL_Type("2026-01-02 11:00:00.000", _PGFL_WORD)
	_PGFL_Type("2026-01-04 10:00:00.000", "later")
	State := KL_JsonDecode(FileRead(Keystats.state_json_path, "UTF-8"))
	State.Delete("ledger_purge")
	KL_WriteAtomic(Keystats.state_json_path, KL_JsonEncode(State))
	_PGFL_Restart()
	AssertEqual("", _PGFL_Holding(Home) . Keystats.ledger_purge, "it is looked for once")
	AssertEqual(1, _PGFL_Read(Home), "up to the newest one")
	Before := FileGetTime(Keystats.data_sql_path), Size := FileGetSize(Keystats.data_sql_path)
	JournalHome_ForgetLines(Home)
	_PGFL_Restart()
	AssertEqual("0 " . Size, Home.Lines.Length . " " . FileGetSize(Keystats.data_sql_path), "and not again")
}
Test("Purge of the files: a purge of an older version is finished too (purge-files)",
	JournalHome_Run.Bind(_PGFL_Run.Bind(_PGFL_Former)))

_PGFL_NeverPurged(Home) {
	_PGFL_Type("2026-01-01 10:00:00.000", "'metrics_purge' typed by hand")
	Keystats.ledger_purge := KLLedgerPurge.UNKNOWN
	Text := FileRead(Keystats.data_sql_path, "UTF-8"), Log := FileRead(Keystats.today_log_path, "UTF-8")
	KL_LedgerPurge_Tick()
	AssertEqual("", Keystats.ledger_purge)
	AssertTrue(Text == FileRead(Keystats.data_sql_path, "UTF-8") && Log == FileRead(Keystats.today_log_path, "UTF-8"),
		"a history nobody purged is left as it is")
	AssertEqual(0, Home.Lines.Length)
}
Test("Purge of the files: a history nobody purged is not touched (purge-files)",
	JournalHome_Run.Bind(_PGFL_Run.Bind(_PGFL_NeverPurged)))

; A purge of another computer: its file is its own to clean, ours is ours.
_PGFL_Sibling(Home) {
	Device := Keystats.device_id, Own := Keystats.data_sql_path
	_PGFL_Type("2026-01-01 10:00:00.000", _PGFL_WORD)
	_PGFL_Type("2099-01-01 10:00:00.000", "later")
	Other := Home.Root . "\by_device\dev-two"
	DirCreate(Other)
	FileAppend("-- heading`n" . ReaderLedger_Batch("2026-01-02", ReaderLedger_Insert("events_system", "device_id", "dev-two", "id", 3,
		"ts", "2026-01-02 10:00:00.000", "date", "2026-01-02", "action", "metrics_purge",
		"metadata_json", '{"utc":"2026-01-02 10:00:00.000"}', "utc_offset_min", 120)), Other . "\data.sql", "UTF-8-RAW")
	Theirs := FileRead(Other . "\data.sql", "UTF-8")
	KLR_ResetCache()
	Read := KLPF_PurgesOf(KLR_BuildDatabase(Home.Root))
	AssertEqual("dev-two 3 2026-01-02 10:00:00.000|2026-01-02 12:00:00.000`n", Read)
	KLR_ResetCache()
	Lists := [KLPF_PurgeListPath(Home.Root, "read"), KLPF_PurgeListPath(Home.Root, "done")]
	try {
		KLPF_WriteAtomic(Lists[1], Read)
		Before := Critical("On")
		try AssertTrue(KL_FinishForeignPurges(Home.Root))
		finally SetTimer(KL_LedgerPurge_Tick, 0), Critical(Before)
		AssertTrue(InStr(FileRead(Keystats.state_json_path, "UTF-8"), "2026-01-02 12:00:00.000"), "a stop from here on forgets nothing")
		_PGFL_Restart()
		AssertEqual("", _PGFL_Holding(Home), "this computer's file no longer holds it")
		AssertEqual(Theirs, FileRead(Other . "\data.sql", "UTF-8"), "the other one's file is not ours to write")
		AssertEqual(1, _PGFL_Read(Home))
	} finally {
		for Path in Lists
			FSDelete(Path)
	}
}
Test("Purge of the files: another computer's purge cleans this one's file (purge-files)",
	JournalHome_Run.Bind(_PGFL_Run.Bind(_PGFL_Sibling)))

Test("Purge of the files: with the metrics off too (purge-files)", ChildCases_Run.Bind("journal\purge_while_off_body.ahk", 4))
