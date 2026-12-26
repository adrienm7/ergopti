; tests/unit/metrics/engine/journal/test_ingest_encryption_retry.ahk

; ==============================================================================
; MODULE: Journal Refusal Retry Integration Tests
; DESCRIPTION: Exercise real journal ingestion without installing input hooks.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/../metrics/engine/journal/ingest.ahk
#Include %A_ScriptDir%/../metrics/engine/journal/rollover.ahk
_KIER_EncryptionRetry(Mode) {
	Names := ["initialized", "_shutting_down", "today_log_path", "today_log_offset",
		"today_log_date", "state_json_path", "data_sql_path", "by_device_dir", "_today_fh",
		"_today_fh_date", "_pending_entries", "next_event_id"]
	Saved := Map()
	for Name in Names
		if Keystats.HasOwnProp(Name)
			Saved[Name] := Keystats.%Name%
	Windows := KLWV.windows
	Root := _FSWL_Path() . "-ingest"
	Db := 0
	StateLock := 0, MarkerLock := 0
	OwnsRoot := false
	OwnsJournal := false
	try {
		AssertFalse(DirExist(Root), "the fixture must own a fresh directory")
		DirCreate(Root)
		OwnsRoot := true
		Keystats.initialized := true
		Keystats._shutting_down := false
		Keystats.today_log_path := Root . "\today.log"
		Keystats.today_log_offset := 0
		Keystats.today_log_date := KL_Today()
		Keystats.state_json_path := Root . "\state.json"
		Keystats.data_sql_path := Root . "\data.sql"
		Keystats.by_device_dir := Root . "\"
		Keystats._today_fh := unset
		OwnsJournal := true
		Keystats._today_fh_date := ""
		Keystats.next_event_id := 20
		KLWV.windows := Map()
		Entry := Map("type", "typing", "_event_id", 10, "timestamp", KL_NowTimestamp(),
			"app", "fixture.exe", "text", "synthetic-private-marker",
			"events", [["x", 120, Map()]])
		Keystats._pending_entries := Mode = "pending" ? [Entry] : []
		FileAppend(Mode = "pending" ? "" : KL_JsonEncode(Entry) . "`n",
			Keystats.today_log_path, "UTF-8-RAW")
		if Mode = "mixed"
			Keystats._pending_entries.Push(Map("type", "shortcut", "_event_id", 11,
				"timestamp", KL_NowTimestamp(), "app", "fixture.exe", "key", "Ctrl+C"))
		FileAppend("-- prior`n", Keystats.data_sql_path, "UTF-8-RAW")
		AssertTrue(KL_SaveState())
		StateBefore := FileRead(Keystats.state_json_path, "UTF-8")
		if Mode = "state" {
			OpenVault_Attach()
			StateLock := FileOpen(Keystats.state_json_path, "r-wd")
		} else {
			; No vault is open: the row goes in in clear, once the marker that claims a
			; sealed ledger is gone
			FileAppend("vault:0123456789abcdef", KL_Mig_MarkerPath(), "UTF-8")
			MarkerLock := FileOpen(KL_Mig_MarkerPath(), "r-wd")
		}
		Refused := KL_IngestOnce(true, true)
		if IsObject(StateLock) {
			StateLock.Close()
			StateLock := 0
		}
		if IsObject(MarkerLock) {
			MarkerLock.Close()
			MarkerLock := 0
		}
		AssertFalse(Refused["ok"], "publication refusal must not acknowledge the consumed journal")
		AssertEqual(0, Keystats.today_log_offset)
		AssertEqual(StateBefore, FileRead(Keystats.state_json_path, "UTF-8"))
		if Mode = "state" {
			AssertEqual("state_failed", Refused["reason"])
			AssertContains(FileRead(Keystats.data_sql_path, "UTF-8"), "INSERT OR IGNORE INTO events_typing",
				"the refusal must occur after the SQL append")
		} else {
			AssertEqual("-- prior`n", FileRead(Keystats.data_sql_path, "UTF-8"),
				"a mixed batch must not partially publish its other row")
		}
		JournalBeforeRetry := FileRead(Keystats.today_log_path, "UTF-8")
		JournalRead := _KL_JournalReadLines(Keystats.today_log_path, 0, 10, KL_JsonDecode)
		AssertEqual(Mode = "mixed" ? 2 : 1, JournalRead["entries"].Length,
			"the synthetic journal must retain every refused event: " . JournalBeforeRetry
			. " (refusal=" . Refused.Get("reason", "") . ", requeued=" . Keystats._pending_entries.Length . ")")
		AssertEqual(0, Keystats._pending_entries.Length,
			"durably journaled rows must not also be requeued")
		Accepted := KL_IngestOnce(true, true)
		AssertTrue(Accepted["ok"])
		AssertEqual(FileGetSize(Keystats.today_log_path), Keystats.today_log_offset)
		AssertEqual(JournalBeforeRetry, FileRead(Keystats.today_log_path, "UTF-8"))
		Sql := FileRead(Keystats.data_sql_path, "UTF-8")
		AssertEqual(Mode = "state", !InStr(Sql, Entry["text"]), "an open vault seals the row, a closed one loses none")
		if Mode != "state"
			AssertEqual("", KL_Mig_ReadMarker(), "nothing claims a sealed ledger any more (vault-always)")
		Db := _WJFM_OpenMemory()
		AssertTrue(KLR_LoadSchema(Db))
		AssertTrue(SQLite_Exec(Db, Sql))
		Rows := SQLite_Query(Db, "SELECT id,text FROM events_typing;")
		AssertEqual(1, Rows.Length)
		AssertEqual(10, Rows[1]["id"], "retry must preserve the original reserved identity")
		AssertEqual(Entry["text"], KL_Enc_Decrypt(Rows[1]["text"]))
		AssertEqual(Mode = "mixed" ? 1 : 0,
			SQLite_Query(Db, "SELECT COUNT(*) AS n FROM events_shortcut;")[1]["n"])
		AssertTrue(KL_IngestOnce(true, true)["ok"])
		AssertEqual(Sql, FileRead(Keystats.data_sql_path, "UTF-8"), "a drained journal must not append again")
	} finally {
		if IsObject(StateLock)
			StateLock.Close()
		if IsObject(MarkerLock)
			MarkerLock.Close()
		if Db
			SQLite_Close(Db)
		if OwnsJournal && Keystats.HasOwnProp("_today_fh") && IsObject(Keystats._today_fh)
			Keystats._today_fh.Close()
		for Name in Names {
			if Saved.Has(Name)
				Keystats.%Name% := Saved[Name]
			else if Keystats.HasOwnProp(Name)
				Keystats.DeleteProp(Name)
		}
		KLWV.windows := Windows
		OpenVault_Detach()
		if OwnsRoot && DirExist(Root)
			DirDelete(Root, true)
	}
}

for Mode in ["disk", "mixed", "pending"]
	Test("Keystats ingestion: marker refusal retry " . Mode . " (ingest-encryption-retry)",
		_KIER_EncryptionRetry.Bind(Mode))

; The harness writes state directly. This tests ingestion's failure transaction,
; not the production atomic rename implementation.
Test("Keystats ingestion: state refusal after SQL append replays exactly once (ingest-state-retry)",
	_KIER_EncryptionRetry.Bind("state"))

_KIER_RequeueOnlyUnwritten() {
	Saved := Keystats._pending_entries
	Logged := Map("id", 1)
	Unwritten := Map("id", 2)
	Newer := Map("id", 3)
	try {
		Keystats._pending_entries := [Newer]
		AssertEqual(1, _KL_IngestRequeueUnwritten([Logged, Unwritten], 1))
		AssertEqual(2, Keystats._pending_entries.Length)
		AssertTrue(Keystats._pending_entries[1] == Unwritten)
		AssertTrue(Keystats._pending_entries[2] == Newer)
		AssertEqual(0, _KL_IngestRequeueUnwritten([Logged], 1))
		AssertEqual(2, Keystats._pending_entries.Length, "journaled entries must not also return to RAM")
		AssertThrows(() => _KL_IngestRequeueUnwritten([Logged], 2),
			"invalid ownership counts must fail before mutation")
		AssertEqual(2, Keystats._pending_entries.Length)
	} finally Keystats._pending_entries := Saved
}
Test("Keystats ingestion: retry restores only unwritten ownership (ingest-encryption-retry)",
	_KIER_RequeueOnlyUnwritten)
