; tests/unit/metrics/engine/journal_edges/test_refusal_edges.ahk

; ==============================================================================
; MODULE: Journal Refusal Edge Tests
; DESCRIPTION:
; What the log and the callers are told when a step of the journal is refused, and
; what stays free, complete or unsaid afterwards.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk
#Include %A_ScriptDir%/support/metrics/open_vault.ahk
#Include %A_ScriptDir%/support/metrics/dashboard_home.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk

_RFE_Handoff(Home) {
	Keystats._pending_entries := [JournalHome_Entry(1)]
	Fh := FileOpen(Keystats.today_log_path, "a", "UTF-8-RAW"), Held := 0
	Port := Map("owner", KL_JournalOwner(), "open", () => (Held := A_IsCritical, Fh))
	Critical(30)
	try AssertTrue(_KL_JournalPendingEntries(Port)["ok"])
	finally Critical("Off")
	AssertEqual(0, Held, "the file is written with the keyboard served")
	Answer(Name, Value) {
		Keystats._pending_entries := [JournalHome_Entry(1)]
		Asked := Port.Clone(), Asked["owner"] := KL_JournalOwner(), Asked[Name] := Value
		return _KL_JournalPendingEntries(Asked)["reason"]
	}
	AssertEqual("open_failed", Answer("position", (*) => -1))
	AssertEqual(1, JournalHome_Logged(Home, "Cannot open today.log for durable handoff: Journal position must be a nonnegative byte boundary.."))
	AssertEqual("append_failed", Answer("append", (*) => false))
	AssertEqual(1, JournalHome_Logged(Home, "(rollback=1, error_type=Error, accepted_lines=0, queued_lines=1, native_code=0)"))
	Port["rollback"] := (*) => false
	AssertEqual("journal_repair_pending", Answer("append", (*) => false), "an append that could not be taken back")
	Fh.Close()
}
Test("Journal refusals: a refused handoff says which step and why (refusal-handoff)", JournalHome_Run.Bind(_RFE_Handoff))

_RFE_Exit(Home) {
	global _KL_SQL_APPEND_DEBTS
	Reason := "before", Key := StrLower(Home.Root . "\debt.sql")
	_KL_SQL_APPEND_DEBTS[Key] := {File: 0, Boundary: 0, Repairing: true}
	try AssertFalse(KL_FlushShutdownReady(0, (*) => true, &Reason))
	finally _KL_SQL_APPEND_DEBTS.Delete(Key)
	AssertEqual("sql_append_debt", Reason)
	; Nothing was ever recorded
	Keystats.initialized := false
	for Name in ["buffer_events", "rich_chunks", "_retry_snapshots", "_pending_entries"]
		Keystats.%Name% := []
	Keystats.buffer_text := "", Keystats.session_clicks := Keystats.session_scrolls := Keystats.mouse_distance := 0
	AssertTrue(KL_FlushShutdownReady(0, (*) => true, &Reason))
	AssertEqual("", Reason, "an exit that is ready names no reason")
}
Test("Journal refusals: the exit names what keeps it, and nothing else (refusal-exit)", JournalHome_Run.Bind(_RFE_Exit))

_RFE_Sealing() {
	OpenVault_Attach()
	try AssertEqual("not a row", KL_JournalSealEntry("not a row"))
	finally OpenVault_Detach()
}
Test("Journal refusals: what is no row is sealed as nothing (refusal-sealing)", _RFE_Sealing)

; A row that calls back while it is written, as a timer may come in then.
class _RFE_Row extends Map {
	__Enum(Count) {
		if this.HasOwnProp("Asked")
			this.Asked.Call()
		return super.__Enum(Count)
	}
}

_RFE_DayChange(Home) {
	Answer := () => (Result := KL_DayRollover(), Result["ok"] . " " . Result["reason"])
	; The user is typing at midnight
	Keystats.today_log_date := "2030-01-01", Keystats._pending_entries := [JournalHome_Entry(10)]
	KLHook.last_tick := A_TickCount
	Row := _RFE_Row(), Inside := ""
	for Name, Value in JournalHome_Entry(12)
		Row[Name] := Value
	Row.Asked := () => Inside := KL_DayRollover()["reason"]
	Keystats._pending_entries.Push(Row)
	AssertEqual("1 rotated", Answer(), "keys struck a moment ago do not put it off")
	AssertEqual("already_running", Inside, "and it is not begun twice")
	; Its proof cannot be saved
	Keystats.today_log_date := "2030-01-01", Keystats._pending_entries := [JournalHome_Entry(11)]
	AssertTrue(KL_IngestOnce(true, true)["ok"])
	FileDelete(Keystats.state_json_path), DirCreate(Keystats.state_json_path)
	AssertEqual("0 state_failed", Answer())
	DirDelete(Keystats.state_json_path)
	; A journal this process still holds open is closed first
	Token := _KL_JournalOwnerFor().Acquire()
	try {
		AssertTrue(_KL_RolloverPrepare(Token, "2030-01-02"))
		KL_OpenTodayFh(Token)
		AssertTrue(_KL_RolloverResume(Token))
	} finally _KL_JournalOwnerFor().Release(Token)
	AssertFalse(FileExist(Keystats.today_log_path))
	AssertEqual(0, _KL_RolloverSnapshotMatches(Map("volume", 1), ""), "a place that cannot be read matches nothing")
}
Test("Journal refusals: the change of day ends whatever is open or being typed (refusal-day)", JournalHome_Run.Bind(_RFE_DayChange))

_RFE_Ledger(Home) {
	Path := Keystats.data_sql_path
	KL_AppendDataSqlDurable(Path, "SELECT 1;")
	Flushes := 0
	AssertEqual(0, KL_DataSqlRepairTail(Path, KL_DataSqlAckReceipt(Path), (*) => (Flushes += 1, true)))
	AssertEqual(0, Flushes, "a whole ledger is not cut")
	; A newer app's ledger is said once, and again once it had become readable
	Newer := Home.Root . "\newer.sql", Text := (Version) => "-- ergopti metrics — device d — schema_version " . Version . "`n"
	Write(Version) => FileOpen(Newer, "w", "UTF-8-RAW").Write(Text(Version))
	Said := () => JournalHome_Logged(Home, "it is left alone until the app is updated")
	AssertFalse(KL_LedgerIsNewer(Newer), "none is there")
	Write(LEDGER_VERSION + 1)
	AssertTrue(KL_LedgerIsNewer(Newer))
	; The log keeps a line that repeats the one before it to itself
	LoggerInfo("Keystats", "Another line.")
	AssertEqual("1 1", KL_LedgerIsNewer(Newer) . " " . Said())
	Write(LEDGER_VERSION)
	AssertFalse(KL_LedgerIsNewer(Newer))
	Write(LEDGER_VERSION + 1)
	LoggerInfo("Keystats", "Another line.")
	AssertEqual("1 2", KL_LedgerIsNewer(Newer) . " " . Said())
}
Test("Journal refusals: a ledger is cut or named only when it must be (refusal-ledger)", JournalHome_Run.Bind(_RFE_Ledger))





; =================================
; =================================
; ======= 2/ Foreign purges =======
; =================================
; =================================

; What is found when "done" holds one list and "read" another.
_RFE_Found(Home, Done, Read) {
	KLPF_WriteAtomic(KLPF_PurgeListPath(Home.Root, "done"), Done), KLPF_WriteAtomic(KLPF_PurgeListPath(Home.Root, "read"), Read)
	return KL_FinishForeignPurges(Home.Root)
}

_RFE_Lines(Home) {
	Device := Keystats.device_id, Keystats.device_id := "me"
	try {
		for Row in [["other 30`n", "other 3`n", 1], ["another 4`n", "other 4`n", 1], ["OTHER 5`n", "other 5`n", 1], ["other 6`n", "other 6`n", 0],
			["", "meow 7`n", 1], ["", "ME 8`n", 1], ["", "me 9`n", 0], ["", "", 0], ["", "other 10`nme 11`n", 1]]
			AssertEqual(Row[3], _RFE_Found(Home, Row[1], Row[2]), "case " . A_Index)
		AssertEqual("other 10`nme 11`n", FileRead(KLPF_PurgeListPath(Home.Root, "done"), "UTF-8"))
		ReaderStore_ForgetLines(Home.Lines)
		_RFE_Found(Home, "", "other 12`n")
		AssertEqual("1 0", _RFE_Said(Home, "A metrics purge asked on another device was read") . " " . _RFE_Said(Home, "could not be written down"))
		KLPF_WriteAtomic(KLPF_PurgeListPath(Home.Root, "read"), "other 13`n")
		Held := FileOpen(KLPF_PurgeListPath(Home.Root, "done"), "r-d")
		try AssertEqual(1, KL_FinishForeignPurges(Home.Root))
		finally Held.Close()
		AssertEqual(1, _RFE_Said(Home, "The purges that are dealt with could not be written down"))
	} finally {
		Keystats.device_id := Device
		for Kind in ["read", "done"]
			FSDelete(KLPF_PurgeListPath(Home.Root, Kind))
	}
}
_RFE_Said(Home, Text) {
	Count := 0
	for Line in Home.Lines
		Count += InStr(Line, Text) ? 1 : 0
	return Count
}
Test("Foreign purges: each device and row is told from its neighbors (foreign-purge-lines)", Dashboard_Run.Bind(Dashboard_MetricsOn.Bind(_RFE_Lines)))

_RFE_Order() {
	Db := SQLite_Open(":memory:")
	try {
		AssertTrue(SQLite_Exec(Db, "CREATE TABLE events_system(device_id TEXT, id INTEGER, action TEXT, ts TEXT, utc_offset_min INTEGER, metadata_json TEXT);"
			. ReaderLedger_Insert("events_system", "device_id", "b", "id", 2, "action", "metrics_purge", "ts", "2026-01-01 23:30:00",
				"utc_offset_min", 60, "metadata_json", '{"utc":"2026-01-01 23:30:00"}')
			. ReaderLedger_Insert("events_system", "device_id", "a", "id", 10, "action", "metrics_purge", "ts", "2026-01-03 10:00:00",
				"metadata_json", '{"utc":"2026-01-03 09:00:00"}')
			. ReaderLedger_Insert("events_system", "device_id", "a", "id", 9, "action", "metrics_purge", "ts", "2026-01-02 10:00:00", "metadata_json", "{}")
			. ReaderLedger_Insert("events_system", "device_id", "a", "id", 1, "action", "lock", "ts", "2026-01-01 10:00:00")))
		AssertEqual("a 9 2026-01-02 10:00:00|2026-01-02 10:00:00`na 10 2026-01-03 09:00:00|2026-01-03 10:00:00`n"
			. "b 2 2026-01-01 23:30:00|2026-01-02 00:30:00`n", KLPF_PurgesOf(Db), "one order, whatever the ledgers' own, each with its two times")
	} finally SQLite_Close(Db)
}
Test("Foreign purges: the list of a store does not depend on what was read first (foreign-purge-order)", _RFE_Order)
