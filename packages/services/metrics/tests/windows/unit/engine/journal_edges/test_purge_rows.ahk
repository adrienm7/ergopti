; tests/unit/metrics/engine/journal_edges/test_purge_rows.ahk

; ==============================================================================
; MODULE: Rows a Purge Leaves Tests
; DESCRIPTION:
; Which rows of a history stay after a purge, what happens to those that arrive while
; the file is written again, and that every reader and the encryption of old rows
; go on from the new file.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/ledger_home.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk





; ========================================
; ========================================
; ======= 1/ The rows of a history =======
; ========================================
; ========================================

; A row stamped at a time of 2026-01-01; Offset is "" for one of an older version, in local time.
_PGRW_Row(Id, Time, Offset := 60, Text := "x") {
	Fields := ["device_id", "own", "id", Id, "ts", "2026-01-01 " . Time, "date", "2026-01-01", "text", Text]
	if Offset !== ""
		Fields.Push("utc_offset_min", Offset)
	return ReaderLedger_Insert("events_typing", Fields*)
}
_PGRW_Purge(Id, Utc) {
	return ReaderLedger_Insert("events_system", "device_id", "own", "id", Id, "ts", "2026-01-01 " . Utc, "date", "2026-01-01",
		"action", "metrics_purge", "metadata_json", '{"utc":"2026-01-01 ' . Utc . '"}', "utc_offset_min", 60)
}

; The history left of a text after the purge of 10:00 UTC, 11:00 here.
_PGRW_Left(Text) {
	Path := Keystats.data_sql_path
	if FSExists(Path)
		FileDelete(Path)
	FileAppend(Text, Path, "UTF-8-RAW")
	_KL_LedgerPurge_Rewrite(Path, KL_LedgerPurge_Instant("2026-01-01 10:00:00.000", "2026-01-01 11:00:00.000"), _KL_LedgerPurge_Look(Path))
	AssertEqual(FileGetSize(Path), Keystats.data_sql_receipt["end"], "the receipt names the new file's end")
	return FileRead(Path, "UTF-8-RAW")
}

_PGRW_Instants(Home) {
	Head := "-- heading`nPRAGMA foreign_keys = OFF;`n", Purge := _PGRW_Purge(5, "10:00:00.000")
	Kept(Rows*) => ReaderLedger_Batch("2026-01-01", Rows*)
	Early := _PGRW_Row(1, "09:59:59.999"), Same := _PGRW_Row(2, "10:00:00.000"), Late := _PGRW_Row(3, "10:00:00.001")
	AssertEqual(Head . Kept(Purge, Late), _PGRW_Left(Head . Kept(Early, Same, Purge, Late)), "up to its instant, that one included")
	AssertEqual(Head . Kept(Late) . Kept(Purge), _PGRW_Left(Head . Kept(Late, Early) . Kept(Same) . Kept(Early, Purge)),
		"by its time, wherever a row stands; a transaction left empty goes whole")
	Before := _PGRW_Row(4, "10:59:59.000", ""), After := _PGRW_Row(6, "11:00:00.001", "")
	AssertEqual(Head . Kept(After), _PGRW_Left(Head . Kept(Before, After)), "a row of an older version is in local time")
	AssertEqual(Head . Kept(Purge), _PGRW_Left(Head . Kept(_PGRW_Purge(4, "09:00:00.000"), Purge)), "an older purge says nothing more")
	Text := _PGRW_Row(7, "10:30:00.000", 60, "a;`nCOMMIT;`n-- it''s 'BEGIN TRANSACTION;")
	AssertEqual(Head . Kept(Text), _PGRW_Left(Head . Kept(Early, Text)), "a text that looks like the history is a text")
	AssertEqual(Head, _PGRW_Left(Head), "a history without a row")
	AssertEqual(Head, _PGRW_Left(Chr(0xFEFF) . Head))
	AssertEqual(0xEF, NumGet(FileRead(Keystats.data_sql_path, "RAW"), 0, "UChar"), "with its mark")
}
Test("Purge of the rows: each row is judged by its own time (purge-rows)", JournalHome_Run.Bind(_PGRW_Instants))

; A row nobody can date stays only behind one that is later than the purge.
_PGRW_Undated(Home) {
	Purge := _PGRW_Purge(5, "10:00:00.000"), Late := _PGRW_Row(6, "10:00:00.001")
	Kept(Rows*) => ReaderLedger_Batch("2026-01-01", Rows*)
	for Odd in ["INSERT INTO ngram_words (word) VALUES ('odd');", "INSERT OR IGNORE INTO events_typing (text) VALUES ('odd');",
		"INSERT OR IGNORE INTO events_typing (ts, text) VALUES ('odd');", "UPDATE events_typing SET text = 'odd';"] {
		AssertEqual("`n" . Kept(Purge, Odd), _PGRW_Left(Kept(Odd) . Kept(Odd, Purge, Odd)), Odd)
		AssertEqual(Kept(Purge, Late, Odd) . Kept(Odd), _PGRW_Left(Kept(Purge, Late, Odd) . Kept(Odd)), Odd)
	}
	Cut := "`nBEGIN TRANSACTION;`nINSERT OR IGNORE INTO events_typing (text) VALUES ('od"
	AssertEqual(0, InStr(_PGRW_Left(Kept(_PGRW_Row(1, "09:00:00.000")) . Cut), "od'"), "nor does a write that was cut")
	AssertEqual(Kept(Purge, Late) . Cut, _PGRW_Left(Kept(Purge, Late) . Cut), "unless it came after")
}
Test("Purge of the rows: a row without a date goes with its neighbors (purge-rows)", JournalHome_Run.Bind(_PGRW_Undated))

; The cases every driver replays.
_PGRW_Vectors(Home) {
	Cases := JsonParse(FileRead(A_ScriptDir . "\..\..\_shared\tests\corpus\keystats\purge_rewrite_vectors.json", "UTF-8"))["cases"]
	AssertTrue(Cases.Length >= 19)
	for Case_ in Cases {
		Asked := "", Text := "", Path := Keystats.data_sql_path
		for Purge in Case_["purges"]
			Asked := KL_LedgerPurge_Later(Asked, KL_LedgerPurge_Instant(Purge["utc"],
				Purge.Has("utc_offset_min") ? KL_TimestampShift(Purge["ts"], Purge["utc_offset_min"]) : Purge["ts"]))
		for Item in Case_["items"]
			Text .= _PGRW_Item(A_Index, Item, Case_["linux"])
		if FSExists(Path)
			FileDelete(Path)
		FileAppend("-- heading`n" . Text, Path, "UTF-8-RAW")
		if Asked != ""
			_KL_LedgerPurge_Rewrite(Path, Asked, _KL_LedgerPurge_Look(Path))
		else {
			; Without a purge the cleaning looks at the file and leaves it as it is
			Keystats.ledger_purge := KLLedgerPurge.UNKNOWN
			AssertTrue(KL_LedgerPurge_Run(), Case_["name"])
		}
		Left := FileRead(Path, "UTF-8"), Expected := "", Actual := ""
		for Stays in Case_["stays"] {
			Index := A_Index, Item := Case_["items"][Index]
			Expected .= (Stays is Map ? Stays["batch"] : Stays) ? 1 : 0
			Actual .= InStr(Left, "item-" . Index . " ") ? 1 : 0
			for Entry in Stays is Map ? Stays["entries"] : []
				Expected .= Entry ? 1 : 0, Actual .= InStr(Left, "item-" . Index . "." . A_Index . " ") ? 1 : 0
		}
		AssertEqual(Expected, Actual, Case_["name"])
	}
}
; One item of a case as the history holds it, its number in it.
_PGRW_Item(Index, Item, Linux) {
	if Item.Has("rollover")
		return "`n-- === day rollover item-" . Index . " ===`n"
	if !Item.Has("batch")
		return _PGRW_Entry(Index, Item, Linux) . "`n"
	Text := "`n-- === ingest batch item-" . Index . " (offset " . Item["batch"]["from"] . " -> " . Item["batch"]["to"]
		. ", 1 entry(ies)) ===`nBEGIN TRANSACTION;`n"
	for Entry in Item["entries"]
		Text .= _PGRW_Entry(Index . "." . A_Index, Entry, Linux) . "`n"
	return Text . "COMMIT;`n"
}
_PGRW_Entry(Number, Entry, Linux) {
	Name := "item-" . Number . " "
	if Entry.Has("unparsable")
		return "INSERT INTO nobody_knows VALUES ('" . Name . "');"
	if Entry.Has("tombstone")
		return ReaderLedger_Insert("events_system", "ts", Entry["tombstone"]["ts"], "action", "metrics_purge", "app", Name,
			"metadata_json", '{"utc":"' . Entry["tombstone"]["utc"] . '"}')
	; A row of Linux is in UTC, which a row of this driver says with its offset
	Fields := ["ts", Entry["ts"], "text", Name]
	if Linux || Entry.Has("utc_offset_min")
		Fields.Push("utc_offset_min", Entry.Get("utc_offset_min", 0))
	return ReaderLedger_Insert("events_typing", Fields*)
}
; today.log starts from zero each day: the newest place is the one of the newest day.
_PGRW_Places(Home) {
	Batch(From, To, Name) => "`n-- === ingest batch " . Name . " (offset " . From . " -> " . To . ", 1 entry(ies)) ===`nBEGIN TRANSACTION;`n"
		. _PGRW_Row(1, "09:00:00.000") . "`nCOMMIT;`n"
	Day := "`n-- === day rollover 2025-12-31 -> 2026-01-01 ===`n"
	Kept := _PGRW_Left(Batch(0, 900, "first") . Day . Batch(0, 40, "second") . Batch(40, 40, "third"))
	AssertEqual("0 0 1 0", InStr(Kept, "first") . " " . InStr(Kept, "second") . " " . (InStr(Kept, "third") > 0) . " " . InStr(Kept, "INSERT"),
		"not the furthest of an older day; the last of two that say the same")
	Kept := _PGRW_Left(Batch(0, 40, "first") . Day . Batch(0, 40, "second"))
	AssertEqual("0 1 1", InStr(Kept, "first") . " " . (InStr(Kept, "second") > 0) . " " . (InStr(Kept, "day rollover") > 0), "the same place of two days")
	Kept := _PGRW_Left(Batch(0, 900, "first") . Day)
	AssertTrue(InStr(Kept, "-- === day rollover 2025-12-31 -> 2026-01-01 ===`n") > 0, "a day that has just begun is still said")
}
Test("Purge of the rows: the newest place of the journal stays (purge-rows)", JournalHome_Run.Bind(_PGRW_Places))

Test("Purge of the rows: the cases every driver replays (purge-rows)", JournalHome_Run.Bind(_PGRW_Vectors))

_PGRW_SetAside(Home) {
	Path := Keystats.today_log_path, Asked := KL_LedgerPurge_Instant("2026-01-01 10:00:00.000", "2026-01-01 11:00:00.000")
	At(Time) => '{"type":"typing","timestamp":"2026-01-01 ' . Time . '"}'
	Left(Lines*) {
		if FSExists(Path . ".sealed")
			FileDelete(Path . ".sealed")
		_KL_SetAside_Write(Path, Lines)
		KL_SetAside_Purge(Path, Asked)
		return FSExists(Path . ".sealed") ? StrReplace(FileRead(Path . ".sealed", "UTF-8"), "`n", " ") : "none"
	}
	Old := At("11:00:00.000"), New := At("11:00:00.001")
	KL_SetAside_Purge(Path, Asked)
	AssertEqual("none", Left(Old, "odd"), "no row stays: the file goes")
	AssertEqual("none", Left("odd"), "a row nobody can date, alone")
	AssertEqual(New . " odd ", Left("odd", Old, "odd", New, "odd"), "it stays only behind a later row")
	AssertEqual(New . " odd " . New . " odd ", Left(New, "odd", Old, "odd", New, "odd"), "a later row never goes")
	AssertEqual(New . " odd " . New . " ", Left(New, "odd", New))
}
Test("Purge of the rows: the rows set aside follow the same rule (purge-rows)", JournalHome_Run.Bind(_PGRW_SetAside))





; ======================================
; ======================================
; ======= 2/ While it is written =======
; ======================================
; ======================================

; Runs Body with Act called before each change of a file.
_PGRW_Gated(Act, Body) {
	Saved := FSWriteGate.Fn
	FSWriteGate.Fn := Act
	try return Body()
	finally FSWriteGate.Fn := Saved
}

_PGRW_Meanwhile(Home) {
	_PGFL_Type("2026-01-01 10:00:00.000", _PGFL_WORD)
	Answers := ""
	Act(Path) {
		if Path != Keystats.data_sql_path || !KLLedgerPurge.active
			return
		Keystats._pending_entries.Push(Map("type", "typing", "timestamp", "2099-01-01 10:00:00.000", "text", "meanwhile",
			"app", "fixture.exe", "events", [], "_event_id", Keystats.next_event_id++))
		Answers .= KL_IngestOnce(true)["reason"] . " " . KL_LedgerPurge_Run() . " "
	}
	AssertTrue(_PGRW_Gated(Act, () => KL_RunMetricsMaintenance("purge", Home.Root))["ok"])
	AssertEqual("journal_unavailable 0 ", Answers, "one writer at a time")
	AssertTrue(KL_IngestOnce(true)["ok"])
	AssertEqual(1, _PGFL_Read(Home), "a row typed while the file was written again is kept")
	AssertEqual("", _PGFL_Holding(Home))
}
Test("Purge of the rows: a row typed meanwhile is not lost (purge-rows)",
	JournalHome_Run.Bind(_PGFL_Run.Bind(_PGRW_Meanwhile)))

; The work stops before its first change, then before its second, and so on to the end.
_PGRW_EachStep(Home) {
	Steps := 0
	loop {
		_PGFL_Type("2026-01-01 10:00:00.000", _PGFL_WORD)
		_PGFL_Type("2099-01-01 10:00:00.000", "later")
		Before := _PGFL_Read(Home), Turn := A_Index, Changes := 0
		Keystats.ledger_purge := KL_LedgerPurge_Instant("2026-06-01 10:00:00.000", "2026-06-01 10:00:00.000")
		AssertTrue(KL_SaveState())
		Act(Path) {
			if (Changes += 1) = Turn
				throw Error("stopped")
		}
		Done := _PGRW_Gated(Act, KL_LedgerPurge_Run)
		if !Done
			AssertTrue(Keystats.ledger_purge != "", "step " . Turn . " stays to be done")
		_PGFL_Restart()
		AssertEqual("", _PGFL_Holding(Home) . Keystats.ledger_purge, "stopped at step " . Turn)
		AssertEqual(Turn, _PGFL_Read(Home), "no later row is lost, or read twice, at step " . Turn)
		if Done
			break
		Steps += 1
	}
	AssertTrue(Steps >= 3, "the work was stopped " . Steps . " times")
}
Test("Purge of the rows: a stop at any step is finished by the next start (purge-rows)",
	JournalHome_Run.Bind(_PGFL_Run.Bind(_PGRW_EachStep)))





; ==============================
; ==============================
; ======= 3/ Who goes on =======
; ==============================
; ==============================

; A dashboard that read the history before goes on with the new file, even once it has
; grown past the place it had read to.
_PGRW_OpenReader(Home) {
	_PGFL_Type("2026-01-01 10:00:00.000", _PGFL_WORD)
	Count(Db) => SQLite_Query(Db, "SELECT COUNT(*) AS n FROM events_typing;")[1]["n"]
	for Grown in [false, true] {
		_PGFL_Type("2026-01-01 11:00:00.000", _PGFL_WORD), _PGFL_Type("2099-01-01 10:00:00.000", "later")
		KLR_ResetCache()
		AssertTrue(Count(KLR_BuildDatabase(Home.Root)) > A_Index)
		Size := FileGetSize(Keystats.data_sql_path), Receipt := Keystats.data_sql_receipt
		Keystats.ledger_purge := KL_LedgerPurge_Instant("2026-06-01 10:00:00.000", "2026-06-01 10:00:00.000")
		AssertTrue(KL_LedgerPurge_Run())
		AssertTrue(FileGetSize(Keystats.data_sql_path) < Size, "the file is shorter")
		Expected := A_Index
		if Grown
			while FileGetSize(Keystats.data_sql_path) <= Size
				_PGFL_Type("2099-01-02 10:00:00.000", "grown"), Expected += 1
		AssertEqual(Expected, Count(KLR_BuildDatabase(Home.Root)), "each row once")
		if Grown {
			Text := FileRead(Keystats.data_sql_path, "UTF-8")
			AssertEqual(0, KL_DataSqlRepairTail(Keystats.data_sql_path, Receipt), "the place known before means nothing in the new file")
			AssertEqual(Text, FileRead(Keystats.data_sql_path, "UTF-8"))
		}
	}
}
Test("Purge of the rows: an open dashboard goes on from the new file (purge-rows)",
	JournalHome_Run.Bind(_PGFL_Run.Bind(_PGRW_OpenReader)))

; An encryption of old rows that was under way starts again over the new file.
_PGRW_Encryption(Vault) {
	JournalHome_Run(_PGRW_EncryptionIn.Bind(Vault))
}
_PGRW_EncryptionIn(Vault, Home) {
	global KL_MIG_STATEMENTS_PER_SLICE
	Keystats.data_sql_path := Vault.Ledger, Keystats.today_log_path := Keystats.by_device_dir . "today.log"
	Keystats.state_json_path := Keystats.by_device_dir . "state.json"
	OpenVault_Detach()
	FileAppend("-- heading`n", Vault.Ledger, "UTF-8-RAW")
	_PGFL_Type("2026-01-01 10:00:00.000", _PGFL_WORD), _PGFL_Type("2099-01-01 10:00:00.000", "laterword")
	OpenVault_Attach()
	KL_MIG_STATEMENTS_PER_SLICE := 3
	AssertTrue(KL_Mig_Start(false) && KL_Mig_Slice(), "an encryption is under way")
	LedgerHome_TakeTimers(Vault)
	Keystats.ledger_purge := KL_LedgerPurge_Instant("2026-06-01 10:00:00.000", "2026-06-01 10:00:00.000")
	AssertTrue(KL_LedgerPurge_Run())
	AssertEqual("00", FSExists(Vault.Stage) . FSExists(Vault.Point), "its copy of the old text is gone")
	AssertTrue(InStr(LedgerHome_TakeTimers(Vault), "KL_Mig_SyncToPosture -1"), "it is asked for again")
	AssertTrue(InStr(FileRead(Vault.Ledger, "UTF-8"), "laterword"), "the row that stays is still in clear")
	AssertTrue(KL_Mig_SyncToPosture())
	LedgerHome_Drain()
	Text := FileRead(Vault.Ledger, "UTF-8")
	AssertEqual("0 0", InStr(Text, "laterword") . " " . InStr(Text, _PGFL_WORD), "and then sealed")
	AssertTrue(InStr(Text, "INSERT OR IGNORE INTO events_typing"))
}
Test("Purge of the rows: an encryption that was canceled starts again (purge-rows)", LedgerHome_Run.Bind(_PGRW_Encryption))
