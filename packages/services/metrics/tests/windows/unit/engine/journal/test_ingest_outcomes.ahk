; tests/unit/metrics/engine/journal/test_ingest_outcomes.ahk

; ==============================================================================
; MODULE: Journal Ingestion Outcome Tests
; DESCRIPTION:
; What one ingestion answers, and what it leaves behind, for each file that can
; refuse: the events stay in memory or in today.log, never in both and never in
; neither, and the place reached in today.log moves only with what was stored.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk

; One refused ingestion: its reason, and nothing consumed.
_KIO_Refused(Reason, Result) {
	AssertFalse(Result["ok"], Reason)
	AssertFalse(Result["eof"], Reason . ": an unread journal is never at its end")
	AssertEqual(Reason, Result["reason"])
}

_KIO_StoredIds(Home) {
	Db := _WJFM_OpenMemory()
	try {
		AssertTrue(KLR_LoadSchema(Db))
		AssertTrue(SQLite_Exec(Db, FileRead(Keystats.data_sql_path, "UTF-8")))
		Ids := ""
		for Row in SQLite_Query(Db, "SELECT id FROM events_shortcut ORDER BY id;")
			Ids .= Row["id"] . " "
		return Trim(Ids)
	} finally SQLite_Close(Db)
}

_KIO_NotAllowedToRun(Home) {
	Entry := JournalHome_Entry(10)
	Keystats._pending_entries := [Entry]
	Keystats.initialized := false
	_KIO_Refused("not_initialized", KL_IngestOnce(true))
	Keystats.initialized := true
	Suspend(true)
	try {
		_KIO_Refused("suspended", KL_IngestOnce(true))
		AssertEqual(1, Keystats._pending_entries.Length)
		AssertFalse(FileExist(Keystats.today_log_path), "a paused driver writes nothing")
		Keystats._shutting_down := true
		AssertTrue(KL_IngestOnce(true)["ok"], "a paused driver that quits still saves what it holds")
	} finally {
		Suspend(false)
		Keystats._shutting_down := false
	}
	AssertEqual("10", _KIO_StoredIds(Home))
	Token := _KL_JournalOwnerFor().Acquire()
	try _KIO_Refused("journal_unavailable", KL_IngestOnce(true))
	finally _KL_JournalOwnerFor().Release(Token)
}
Test("Journal ingestion: a paused or busy driver keeps its events (ingest-outcomes)",
	JournalHome_Run.Bind(_KIO_NotAllowedToRun))

_KIO_UnreadableJournal(Home) {
	Keystats._pending_entries := [JournalHome_Entry(10)]
	Keystats.today_log_offset := 5
	_KIO_Refused("read_failed", KL_IngestOnce(true))
	AssertEqual(5, Keystats.today_log_offset)
	AssertEqual(1, Keystats._pending_entries.Length)
	AssertFalse(FileExist(Keystats.data_sql_path))
	AssertEqual(1, JournalHome_Logged(Home, "Cannot read today.log for ingest"))
}
Test("Journal ingestion: a journal that cannot be read keeps the place reached (ingest-outcomes)",
	JournalHome_Run.Bind(_KIO_UnreadableJournal))

_KIO_LockedJournal(Home) {
	Entry := JournalHome_Entry(11)
	FileAppend(KL_JsonEncode(JournalHome_Entry(10)) . "`n", Keystats.today_log_path, "UTF-8-RAW")
	Keystats._pending_entries := [Entry]
	Lock := FileOpen(Keystats.today_log_path, "r-w")
	try _KIO_Refused("today_log_open_failed", KL_IngestOnce(true))
	finally Lock.Close()
	AssertEqual(1, Keystats._pending_entries.Length)
	AssertTrue(Keystats._pending_entries[1] == Entry, "the event stays in memory: it is nowhere else")
	AssertEqual(0, Keystats.today_log_offset)
	AssertEqual(1, JournalHome_Logged(Home, "1 pending entry(ies) re-queued"))
	Result := KL_IngestOnce(true)
	AssertTrue(Result["ok"])
	AssertEqual("10 11", _KIO_StoredIds(Home), "both events are stored once")
}
Test("Journal ingestion: a journal that cannot be opened keeps the event in memory (ingest-outcomes)",
	JournalHome_Run.Bind(_KIO_LockedJournal))

_KIO_RefusedLedger(Home) {
	DirCreate(Keystats.data_sql_path)
	Keystats._pending_entries := [JournalHome_Entry(10), JournalHome_Entry(11)]
	_KIO_Refused("sql_failed", KL_IngestOnce(true))
	AssertEqual(0, Keystats._pending_entries.Length, "today.log holds them now")
	AssertEqual(0, Keystats.today_log_offset, "and they are still to be stored")
	AssertEqual(1, JournalHome_Logged(Home, "0 unwritten pending entry(ies) re-queued"))
	DirDelete(Keystats.data_sql_path)
	Result := KL_IngestOnce(true)
	AssertTrue(Result["ok"])
	AssertTrue(Result["eof"])
	AssertEqual(FileGetSize(Keystats.today_log_path), Result["committed_offset"])
	AssertEqual("10 11", _KIO_StoredIds(Home))
}
Test("Journal ingestion: a ledger that refuses loses and doubles nothing (ingest-outcomes)",
	JournalHome_Run.Bind(_KIO_RefusedLedger))

_KIO_UnusableEvent(Home) {
	Bad := JournalHome_Entry(10)
	Bad["timestamp"] := "yesterday"
	Keystats._pending_entries := [Bad]
	_KIO_Refused("sql_conversion_failed", KL_IngestOnce(true))
	AssertEqual(0, Keystats._pending_entries.Length)
	AssertEqual(0, Keystats.today_log_offset)
	AssertFalse(FileExist(Keystats.data_sql_path))
	AssertEqual(1, JournalHome_Logged(Home, "SQL conversion failed (ValueError)"))
	AssertEqual(0, JournalHome_Logged(Home, "yesterday"), "the log does not repeat what the event held")
}
Test("Journal ingestion: an event that has no row is reported without its content (ingest-outcomes)",
	JournalHome_Run.Bind(_KIO_UnusableEvent))

; Each way to move the place reached must be undone when it cannot be saved.
_KIO_RefusedState(Home) {
	Contents := Map("event", KL_JsonEncode(JournalHome_Entry(10)), "nothing", "not json",
		"unheard", '{"type":"unheard_of","_event_id":3,"timestamp":"' . KL_NowTimestamp() . '"}')
	for Name, Line in Contents {
		if FileExist(Keystats.today_log_path)
			FileDelete(Keystats.today_log_path)
		FileAppend(Line . "`n", Keystats.today_log_path, "UTF-8-RAW")
		Keystats.today_log_offset := 0, Keystats.data_sql_receipt := 0
		DirCreate(Keystats.state_json_path)
		_KIO_Refused("state_failed", KL_IngestOnce(true))
		AssertEqual(0, Keystats.today_log_offset, Name)
		AssertEqual(0, Keystats.data_sql_receipt, Name)
		DirDelete(Keystats.state_json_path)
		Result := KL_IngestOnce(true)
		AssertTrue(Result["ok"] && Result["eof"], Name)
		AssertEqual(FileGetSize(Keystats.today_log_path), Keystats.today_log_offset, Name)
		AssertEqual(Keystats.today_log_offset, Result["committed_offset"], Name)
		Saved := KL_JsonDecode(FileRead(Keystats.state_json_path, "UTF-8"))
		AssertEqual(Keystats.today_log_offset, Saved["today_log_offset"], Name)
		FileDelete(Keystats.state_json_path)
	}
	AssertEqual("10", _KIO_StoredIds(Home), "a batch written twice is stored once")
	AssertTrue(JournalHome_Logged(Home, "will retry next tick") > 0)
}
Test("Journal ingestion: a place that cannot be saved is not reached (ingest-outcomes)",
	JournalHome_Run.Bind(_KIO_RefusedState))

_KIO_TypingFirst(Home) {
	Now := A_TickCount
	KLHook.last_tick := Now
	Keystats._pending_entries := [JournalHome_Entry(10)]
	Result := KL_IngestOnce()
	AssertTrue(Result["ok"])
	AssertFalse(Result["eof"])
	AssertEqual("typing", Result["reason"])
	AssertEqual(1, Result["journaled"], "typing reaches the disk before it stops")
	AssertTrue(Keystats._journal_handoff_tick >= Now)
	AssertFalse(FileExist(Keystats.data_sql_path), "the heavy work waits for a pause")
	Keystats._pending_entries := [JournalHome_Entry(11)]
	Result := KL_IngestOnce()
	AssertTrue(Result["ok"])
	AssertFalse(Result["eof"])
	AssertEqual("typing_debounced", Result["reason"])
	AssertEqual(0, Result["journaled"])
	AssertEqual(1, Keystats._pending_entries.Length)
	Keystats._journal_handoff_tick := 0
	Lock := FileOpen(Keystats.today_log_path, "r")
	KL_CloseTodayFh()
	Fence := FileOpen(Keystats.today_log_path, "r-w")
	try _KIO_Refused("open_failed", KL_IngestOnce())
	finally Fence.Close(), Lock.Close()
	AssertEqual(1, Keystats._pending_entries.Length)
	AssertTrue(KL_IngestOnce(true)["ok"], "a forced pass does not wait for the pause")
	AssertEqual("10 11", _KIO_StoredIds(Home))
}
Test("Journal ingestion: while the user types, events only reach today.log (ingest-outcomes)",
	JournalHome_Run.Bind(_KIO_TypingFirst))

_KIO_PauseEndsTheWait(Home) {
	Keystats._pending_entries := [JournalHome_Entry(10)]
	KLHook.last_tick := A_TickCount - KeystatsConst.INGEST_IDLE_MS
	AssertTrue(KL_IngestOnce()["eof"], "a pause of the limit lets the work run")
	AssertEqual("10", _KIO_StoredIds(Home))
	Keystats._pending_entries := [JournalHome_Entry(11)]
	KLHook.last_tick := A_TickCount
	Keystats._shutting_down := true
	AssertTrue(KL_IngestOnce()["eof"], "there is no later pass once the driver quits")
	AssertEqual("10 11", _KIO_StoredIds(Home))
}
Test("Journal ingestion: a pause or an exit stores what waited (ingest-outcomes)",
	JournalHome_Run.Bind(_KIO_PauseEndsTheWait))
