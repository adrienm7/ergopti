; tests/unit/metrics/engine/journal_edges/test_purge_steps.ahk

; ==============================================================================
; MODULE: Steps of a Purge Tests
; DESCRIPTION:
; The small answers a purge is built on: which instant is asked for, whether
; today.log holds a purge nobody stored, and what of a history is written, line by
; line. The steps that touch the disk are run in children where each can fail.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk
#Include %A_ScriptDir%/support/metrics/journal_home.ahk

Test("Purge steps: the cleaning, in its order and when a step fails (purge-steps)", ChildCases_Run.Bind("journal\purge_steps_body.ahk", 15))
Test("Purge steps: what is done once another device's purge was read (purge-steps)", ChildCases_Run.Bind("journal\purge_receipts_body.ahk", 4))





; ====================================
; ====================================
; ======= 1/ What is asked for =======
; ====================================
; ====================================

_PGST_Instants(Home) {
	Old := "2026-01-01 10:00:00.000|2026-01-01 23:00:00.000", New := "2026-01-02 10:00:00.000|2026-01-02 09:00:00.000"
	AssertEqual("2026-01-01 10:00:00.000", KL_LedgerPurge_Utc(Old), "the first time is the UTC one")
	AssertEqual("", KL_LedgerPurge_Utc(""))
	for Pair in [[Old, New], [New, Old], [New, ""], ["", New]]
		AssertEqual(New, KL_LedgerPurge_Later(Pair*), "the later one, in whichever order")
	AssertEqual("2026-01-02|2026-01-05", KL_LedgerPurge_Later("2026-01-01|2026-01-05", "2026-01-02|2026-01-04"), "each time apart")
	for Said, Kept in Map("", "", "?", "?", Old, Old, "?" . Old, "?" . Old, "odd", "?", "a|b|c", "?", "|b", "?", "a|", "?")
		AssertEqual(Kept, KL_LedgerPurge_Load(Map("ledger_purge", Said)), "a state that says <" . Said . ">")
	AssertEqual("?", KL_LedgerPurge_Load(Map("ledger_purge", 5)))
	AssertEqual("?", KL_LedgerPurge_Load(Map()))
}
Test("Purge steps: the later of two instants, and what a state may say (purge-steps)", JournalHome_Run.Bind(_PGST_Instants))

_PGST_AskFor(Home) {
	Stone := KL_MetricsTombstone("2026-01-02 10:00:00.000")
	Typing := Map("type", "typing", "action", KLMaintenance.TOMBSTONE_ACTION, "timestamp", "2026-01-03 10:00:00.000")
	Lock := Map("type", "system_event", "action", "lock", "timestamp", "2026-01-03 10:00:00.000")
	AssertEqual("0", KL_LedgerPurge_AskFor([Typing, Lock]) . Keystats.ledger_purge, "neither is a purge")
	AssertEqual(true, KL_LedgerPurge_AskFor([Typing, Stone, Lock]))
	AssertEqual(1, InStr(Keystats.ledger_purge, "2026-01-0") , "one is asked for")
	AssertEqual("2026-01-02 10:00:00.000", StrSplit(Keystats.ledger_purge, "|")[2])
}
Test("Purge steps: only a purge among the stored rows asks for the files (purge-steps)", JournalHome_Run.Bind(_PGST_AskFor))





; ===============================
; ===============================
; ======= 2/ What is left =======
; ===============================
; ===============================

_PGST_Unread(Home) {
	Path := Keystats.today_log_path, Stone := '{"type":"system_event","action":"metrics_purge"}' . "`n"
	Unread(Text, Offset := 0) {
		if FSExists(Path)
			FileDelete(Path)
		FileAppend(Text, Path, "UTF-8-RAW")
		return _KL_LedgerPurge_IsUnread(Path, Offset)
	}
	AssertEqual(false, _KL_LedgerPurge_IsUnread(Path, 0), "no journal")
	AssertEqual(true, Unread(Stone), "from its first row")
	AssertEqual(true, Unread("é" . Stone, 2), "from a place in it, counted in bytes")
	AssertEqual(true, Unread(Chr(0) . Chr(0) . Stone), "behind a hole a power cut left")
	AssertEqual(true, Unread('"metrics_purge"'), "from the middle of a row")
	for Text in ['{"text":"a metrics_purge"}', '{"text":"metrics_purge b"}', '{"text":"METRICS_PURGE"}', '{"action":"METRICS_PURGE"}', "x", ""]
		AssertEqual(false, Unread(Text), "no purge in <" . Text . ">")
	AssertEqual(false, Unread(Stone, StrLen(Stone)), "read to its end")
	AssertEqual(false, Unread(Stone, StrLen(Stone) + 5), "read further than its end: another day's journal")
	AssertEqual(false, Unread(Stone, -3), "a place that cannot be")
	AssertEqual(false, Unread(Stone, "0"), "a place that is no number")
	Held := FileOpen(Path, "r-rwd")
	try {
		AssertEqual(false, _KL_LedgerPurge_IsUnread(Path, StrLen(Stone)), "nothing is left to read in a held one")
		AssertThrows(_KL_LedgerPurge_IsUnread.Bind(Path, StrLen(Stone) - 1), "what is left cannot be read")
	} finally Held.Close()
}
Test("Purge steps: a purge today.log holds and nobody stored (purge-steps)", JournalHome_Run.Bind(_PGST_Unread))

_PGST_Waits(Home) {
	Device := Home.Root . "\by_device\own", Lists := [KLPF_PurgeListPath(Home.Root, "read"), KLPF_PurgeListPath(Home.Root, "done")]
	Waits() => KL_LedgerPurge_WaitsWhileOff(Device, Home.Root)
	Write(Name, Text) {
		if FSExists(Device . "\" . Name)
			FileDelete(Device . "\" . Name)
		FileAppend(Text, Device . "\" . Name, "UTF-8-RAW")
	}
	DirCreate(Device)
	try {
		Write("state.json", '{"ledger_purge":"2026-01-01|2026-01-01"}')
		AssertEqual(false, Waits(), "a device without a history")
		Write("data.sql", "-- heading`n")
		AssertEqual(true, Waits(), "its state asks for it")
		for State in ["", "[1]", "odd"] {
			Write("state.json", State)
			AssertEqual(true, Waits(), "a state that says nothing: <" . State . ">")
		}
		Row := '{"action":"metrics_purge"}'
		Write("state.json", '{"ledger_purge":""}'), Write("today.log", Row)
		AssertEqual(true, Waits(), "a journal nobody read")
		Write("today.log", SubStr(Row, 11))
		AssertEqual(true, Waits(), "counted from its first letter")
		Write("today.log", Row), Write("state.json", '{"ledger_purge":"","today_log_offset":' . StrLen(Row) . '}')
		AssertEqual(false, Waits(), "a journal read to its end")
		KLPF_WriteAtomic(Lists[1], "own 7 2026-01-01|2026-01-01`n")
		AssertEqual(false, Waits(), "its own purge is no other device's")
		KLPF_WriteAtomic(Lists[1], "own 7 2026-01-01|2026-01-01`nother 3 2026-01-01|2026-01-01`n")
		AssertEqual(true, Waits(), "another device's waits")
	} finally {
		for Path in Lists
			FSDelete(Path)
	}
}
Test("Purge steps: what makes a device's files wait with the metrics off (purge-steps)", JournalHome_Run.Bind(_PGST_Waits))





; =======================================
; =======================================
; ======= 3/ The rows, one by one =======
; =======================================
; =======================================

_PGST_OfRow(Home) {
	Read(Metadata, Table := "events_system", Extra*) => _KL_Mig_ParseRow(ReaderLedger_Insert(Table, "ts", "2026-01-01 09:00:00.000",
		"action", "metrics_purge", "metadata_json", Metadata, Extra*), false)
	Utc := '{"utc":"2026-01-01 08:00:00.000"}'
	AssertEqual("2026-01-01 08:00:00.000|2026-01-01 11:00:00.000", _KL_LedgerPurge_OfRow(Read(Utc, , "utc_offset_min", 120)))
	AssertEqual("2026-01-01 08:00:00.000|2026-01-01 09:00:00.000", _KL_LedgerPurge_OfRow(Read(Utc)), "an older version: ts is local")
	AssertEqual("2026-01-01 09:00:00.000|2026-01-01 09:00:00.000", _KL_LedgerPurge_OfRow(Read("{}")), "no UTC time beside it")
	AssertEqual("", _KL_LedgerPurge_OfRow(Read(Utc, "events_typing")), "a row of another table")
	AssertEqual("", _KL_LedgerPurge_OfRow(0) . _KL_LedgerPurge_OfRow(-1), "no row at all")
	Row := Read(Utc)
	AssertEqual("", _KL_LedgerPurge_Field(Row, "nowhere") . _KL_LedgerPurge_Text(Row, "nowhere"), "a column it does not name")
	AssertEqual("'metrics_purge'", _KL_LedgerPurge_Field(Row, "action"))
}
Test("Purge steps: the instant a row of the history says (purge-steps)", JournalHome_Run.Bind(_PGST_OfRow))

; The rows of a history purged at 10:00 UTC, which holds no purge itself.
_PGST_Rows() => KLLedgerPurgeRows("2026-01-01 10:00:00.000|2026-01-01 11:00:00.000", {Instant: "", Rows: 0})

_PGST_LineByLine(Home) {
	Late := _PGRW_Row(1, "10:30:00.000"), Old := _PGRW_Row(2, "09:00:00.000")
	Day(Name) => "-- === day rollover " . Name . " ==="
	Rows := _PGST_Rows()
	AssertEqual(Late, Rows.Take(Late), "what stays is written at once")
	AssertEqual("", Rows.Take(Old))
	Rows := _PGST_Rows()
	AssertEqual("`n" . Late, Rows.Take(Day("a") . "`n" . Late), "the change of day before a row waits for its transaction")
	AssertEqual("`n" . Day("a"), Rows.End(""), "and stays when none follows")
	Rows := _PGST_Rows()
	AssertEqual("`n`n`n" . Late, Rows.Take("`n" . Day("a") . "`n" . Day("b") . "`n" . Late))
	AssertEqual("`n" . Day("a") . "`n" . Day("b"), Rows.End(""), "one line each")
	Rows := _PGST_Rows()
	AssertEqual("", Rows.Take("BEGIN;") . Rows.Take(Late))
	AssertEqual("BEGIN;" . Late . "`nCOMMIT;`n" . Late, Rows.Take(Day("a") . "`n" . Late), "a change of day closes a torn transaction")
	Rows := _PGST_Rows(), Place := "-- === ingest batch x (offset 0 -> 9, 1 entry(ies)) ===`nBEGIN;"
	AssertEqual("", Rows.Take(Place) . Rows.Take(Old) . Rows.Take("`nCOMMIT;"))
	AssertEqual("", Rows.Take(Late), "behind an emptied transaction, it waits")
	AssertEqual(Place . "`nCOMMIT;" . Late, Rows.End(""))
}
Test("Purge steps: what is written, statement by statement (purge-steps)", JournalHome_Run.Bind(_PGST_LineByLine))

_PGST_Headings(Home) {
	Old := _PGRW_Row(2, "09:00:00.000"), Head := "-- heading`nPRAGMA foreign_keys = OFF;`n"
	AssertEqual(Head, _PGRW_Left(Head . "BEGIN;`n" . Old . "`nCOMMIT;`n"), "an emptied transaction that tells no place goes whole")
	AssertEqual(Head . "COMMIT;`n", _PGRW_Left(Head . "COMMIT;`n"), "what stands before the first row is the heading")
	Rows := _PGST_Rows()
	AssertEqual("PRAGMA a;", Rows.Take("PRAGMA a;") . Rows.Take(Old) . Rows.Take("PRAGMA b;"), "what follows a row that goes, goes with it")
	Left := _PGRW_Left(Head . "BEGIN;`nINSERT OR IGNORE INTO events_typing (text) VALUES ('" . _PGFL_WORD)
	AssertEqual(0, InStr(Left, _PGFL_WORD), "nor does a write that was cut before its first row ended stay")
}
Test("Purge steps: the heading, and a write that was cut at once (purge-steps)", JournalHome_Run.Bind(_PGST_Headings))
