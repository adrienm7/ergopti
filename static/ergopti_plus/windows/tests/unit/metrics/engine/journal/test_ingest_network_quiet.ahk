; tests/unit/metrics/engine/journal/test_ingest_network_quiet.ahk

; ==============================================================================
; MODULE: Ingest Tick File Quietness (config-folder-network-latency)
; DESCRIPTION:
; Drives the real KL_IngestOnce over a temporary journal. Once a pass has read
; today.log to its end, an idle tick with nothing pending must not flush, open
; or read any file: the test moves today.log away, so a tick that still reads
; it fails. A newly pending entry must still reach data.sql.
;
; ROOT CAUSE ENCODED:
; The metrics journal lives in the configuration folder, and the ingest timer
; shares the script thread that answers the keyboard hook. Every five seconds
; it flushed and re-read today.log even with nothing new, and a typing burst
; flushed it on every tick: on a Wi-Fi share each of those calls held the
; keystrokes for a server round trip (field report, tester Clem).
; ==============================================================================

#Requires AutoHotkey v2.0




; ===================================================
; ===================================================
; ======= 1/ Harness ================================
; ===================================================
; ===================================================

; Runs Body over a fresh journal directory and restores every Keystats field.
_TINQ_WithJournal(Body) {
	Names := ["initialized", "_shutting_down", "today_log_path", "today_log_offset",
		"today_log_date", "state_json_path", "data_sql_path", "_today_fh",
		"_today_fh_date", "_pending_entries", "next_event_id", "_ingest_drained_mark",
		"_journal_handoff_tick"]
	Saved := Map()
	for Name in Names
		if Keystats.HasOwnProp(Name)
			Saved[Name] := Keystats.%Name%
	Windows := KLWV.windows
	Root := _FSWL_Path() . "-quiet"
	OwnsRoot := false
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
		Keystats._today_fh := unset
		Keystats._today_fh_date := ""
		Keystats._pending_entries := []
		Keystats._ingest_drained_mark := ""
		Keystats._journal_handoff_tick := 0
		Keystats.next_event_id := 20
		KLWV.windows := Map()
		FileAppend("-- prior`n", Keystats.data_sql_path, "UTF-8-RAW")
		Body.Call(Root)
	} finally {
		if Keystats.HasOwnProp("_today_fh") && IsObject(Keystats._today_fh)
			Keystats._today_fh.Close()
		for Name in Names {
			if Saved.Has(Name)
				Keystats.%Name% := Saved[Name]
			else if Keystats.HasOwnProp(Name)
				Keystats.DeleteProp(Name)
		}
		KLWV.windows := Windows
		if OwnsRoot && DirExist(Root)
			DirDelete(Root, true)
	}
}

_TINQ_Entry(Id) {
	return Map("type", "shortcut", "_event_id", Id, "timestamp", KL_NowTimestamp(),
		"app", "fixture.exe", "key", "Ctrl+C")
}




; ===================================================
; ===================================================
; ======= 2/ Idle ticks =============================
; ===================================================
; ===================================================

; Mode "disk": the batch was already in today.log (no writer handle open).
; Mode "pending": the batch came from RAM, so the append handle stays open.
_TINQ_IdleTickTouchesNoFile(Mode, Root) {
	if Mode = "disk"
		FileAppend(KL_JsonEncode(_TINQ_Entry(10)) . "`n", Keystats.today_log_path, "UTF-8-RAW")
	else
		Keystats._pending_entries := [_TINQ_Entry(10)]
	First := KL_IngestOnce(false, true)
	AssertTrue(First["ok"], "the first pass commits the batch")
	AssertTrue(First["eof"], "the first pass reaches the end of today.log")
	Committed := Keystats.today_log_offset
	AssertTrue(Committed > 0, "the batch advanced the journal offset")
	SqlAfterFirst := FileRead(Keystats.data_sql_path, "UTF-8")

	; A file the tick must not touch: any flush, open or read of it now fails.
	FileMove(Keystats.today_log_path, Root . "\today.moved")
	Idle := KL_IngestOnce(false, true)
	AssertTrue(Idle["ok"], "an idle tick over a drained journal succeeds without reading it ("
		. Idle.Get("reason", "") . ")")
	AssertEqual("already_current", Idle.Get("reason", ""), "the idle tick names why it did nothing")
	AssertEqual(Committed, Keystats.today_log_offset, "the idle tick commits nothing")
	AssertEqual(SqlAfterFirst, FileRead(Keystats.data_sql_path, "UTF-8"), "the idle tick appends nothing")
	FileMove(Root . "\today.moved", Keystats.today_log_path)

	; New work is never mistaken for a drained journal.
	Keystats._pending_entries := [_TINQ_Entry(11)]
	AssertFalse(_KL_IngestJournalDrained(), "a pending entry is work")
	Next := KL_IngestOnce(false, true)
	AssertTrue(Next["ok"])
	AssertTrue(Keystats.today_log_offset > Committed, "the new entry reached today.log")
	AssertContains(FileRead(Keystats.data_sql_path, "UTF-8"), "events_shortcut", "and data.sql")
	AssertEqual(0, Keystats._pending_entries.Length)
}

for Mode in ["disk", "pending"]
	Test("Keystats ingestion: an idle tick over a drained journal touches no file, " . Mode
		. " (config-folder-network-latency)",
		_TINQ_WithJournal.Bind(_TINQ_IdleTickTouchesNoFile.Bind(Mode)))

_TINQ_RolloverIsNotDrained(Root) {
	FileAppend(KL_JsonEncode(_TINQ_Entry(10)) . "`n", Keystats.today_log_path, "UTF-8-RAW")
	AssertTrue(KL_IngestOnce(false, true)["ok"])
	AssertTrue(_KL_IngestJournalDrained(), "the committed journal is drained")
	Keystats.today_log_date := "1999-01-01"
	AssertFalse(_KL_IngestJournalDrained(), "another journal date is a different file")
}
Test("Keystats ingestion: a drained mark never covers another journal day (config-folder-network-latency)",
	_TINQ_WithJournal.Bind(_TINQ_RolloverIsNotDrained))




; ===================================================
; ===================================================
; ======= 3/ Typing handoff debounce ================
; ===================================================
; ===================================================

_TINQ_TypingHandoffIsDebounced() {
	Saved := Keystats._journal_handoff_tick
	try {
		Interval := TimingsGet("keystats", "typing_journal_interval_ms")
		AssertTrue(Interval >= 10000, "a burst flushes at most every ten seconds")
		Keystats._journal_handoff_tick := 0
		AssertTrue(_KL_TypingJournalDue(5000), "the first burst journals at once")
		Keystats._journal_handoff_tick := 100000
		AssertFalse(_KL_TypingJournalDue(100000 + Interval - 1), "a recent handoff defers the next")
		AssertTrue(_KL_TypingJournalDue(100000 + Interval), "the interval bounds the RAM-only window")
	} finally Keystats._journal_handoff_tick := Saved
}
Test("Keystats ingestion: a typing burst's durable handoff is debounced (config-folder-network-latency)",
	_TINQ_TypingHandoffIsDebounced)

; The typing branch is unreachable headless (KLHook is not loaded), so its order
; is read from the source: the debounce precedes the flushing handoff, and the
; drained check precedes the reader.
_TINQ_IngestOrder() {
	Body := _StripFullLineComments(_DriverFuncBody("KL_IngestOnce"))
	Assert(Body != "", "KL_IngestOnce must exist")
	DueAt := InStr(Body, "_KL_TypingJournalDue(A_TickCount)")
	HandoffAt := InStr(Body, "_KL_JournalPendingEntries(0, Scope.Token)")
	DrainedAt := InStr(Body, "_KL_IngestJournalDrained()")
	ReadAt := InStr(Body, "KL_ReadNewTodayLog(Scope.Token)")
	Assert(DueAt > 0 && HandoffAt > DueAt, "the typing handoff must be debounced before it flushes today.log")
	Assert(DrainedAt > HandoffAt && ReadAt > DrainedAt,
		"an idle tick must check for a drained journal before flushing and reading today.log")
}
Test("Keystats ingestion: debounce and drained checks precede file work (config-folder-network-latency)",
	_TINQ_IngestOrder)
