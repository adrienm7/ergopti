; tests/unit/metrics/engine/journal/test_row_cuts.ahk

; ==============================================================================
; MODULE: Ledger Row Cut Tests
; DESCRIPTION:
; Where one typing row ends and the next starts, on both sides of each limit, and
; what the detached row holds: a keystroke or a click is in exactly one row.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk

_KRC_Reset() {
	Keystats.buffer_events := [], Keystats.buffer_text := "", Keystats.rich_chunks := []
	Keystats._retry_snapshots := [], Keystats.row_opened_at := "", Keystats.row_activity_tick := 0
	Keystats.session_clicks := 0, Keystats.session_scrolls := 0, Keystats.mouse_distance := 0
	Keystats.last_time := 0, Keystats.last_flush_time := 0
	Keystats.session_app := "editor.exe", Keystats.session_title := "Letter", Keystats.session_url := "u"
	Keystats.session_field_role := "edit", Keystats.session_layout := "layout"
}

_KRC_Push(Token, GapMs, At) {
	KL_LedgerRowBeforePush(GapMs, At)
	Keystats.buffer_events.Push([Token, GapMs, Map()])
	Keystats.buffer_text .= Token
	KL_LedgerRowAfterPush(Token, 1234)
}

_KRC_FullRow(Home) {
	_KRC_Reset()
	At := "2026-12-21 10:00:00.000"
	loop LEDGER_ROW_MAX_EVENTS - 1
		_KRC_Push("a", 10, At)
	AssertEqual(0, Keystats._retry_snapshots.Length, "a row one key short of full stays open")
	AssertEqual(1234, Keystats.row_activity_tick, "the open row knows when its last key came")
	_KRC_Push("b", 10, At)
	AssertEqual(1, Keystats._retry_snapshots.Length, "the last key a row can hold closes it")
	Row := Keystats._retry_snapshots[1]
	AssertEqual(LEDGER_ROW_MAX_EVENTS, Row.Events.Length)
	AssertEqual("b", Row.Events[-1][1])
	AssertEqual(0, Keystats.buffer_events.Length, "no key is in two rows")
	AssertEqual("", Keystats.buffer_text)
}
Test("Ledger rows: a full row closes on its last key (row-cuts)", JournalHome_Run.Bind(_KRC_FullRow))

_KRC_Silence(Home) {
	Day := "2026-12-21 10:00:00.000"
	AssertFalse(KL_LedgerRowCutsBefore(1, LEDGER_ROW_IDLE_CUT_MS - 1, Day, Day))
	AssertTrue(KL_LedgerRowCutsBefore(1, LEDGER_ROW_IDLE_CUT_MS, Day, Day))
	AssertFalse(KL_LedgerRowCutsBefore(0, LEDGER_ROW_IDLE_CUT_MS, Day, "2026-12-22 00:00:00.000"),
		"nothing is open: nothing to cut")
	AssertFalse(KL_LedgerRowCutsBefore(1, "", Day, "2026-12-21 23:59:59.999"), "an unknown delay cuts nothing")
	AssertTrue(KL_LedgerRowCutsBefore(1, 0, Day, "2026-12-22 10:00:00.000"))
	AssertTrue(KL_LedgerRowCutsBefore(1, 0, Day, "2027-12-21 10:00:00.000"), "the same day of another year is another day")
	AssertFalse(KL_LedgerRowCutsBefore(1, 0), "keys without a date are cut by their delay alone")
	AssertTrue(KL_LedgerRowCutsBefore(1, LEDGER_ROW_IDLE_CUT_MS))
	AssertFalse(KL_LedgerRowIsIdle(LEDGER_ROW_IDLE_CUT_MS - 1))
	AssertTrue(KL_LedgerRowIsIdle(LEDGER_ROW_IDLE_CUT_MS))
	AssertFalse(KL_LedgerRowIsIdle(""), "an unknown idle time closes nothing")
}
Test("Ledger rows: a silence cuts from its limit on (row-cuts)", JournalHome_Run.Bind(_KRC_Silence))

_KRC_Segments(Home) {
	Key := (Token, Context := "c", At := "") => Map("token", Token, "gap_ms", 5, "context", Context, "at", At)
	Keys := [Key("a", "c", "2026-01-01 10:00:00"), Key("b"), Key("c", "C", "2026-01-01 10:00:02")]
	Keys[2]["at"] := "2026-01-01 10:00:01"
	Sizes := KL_LedgerRowSegment(Keys, &Dates)
	AssertEqual(2, Sizes.Length, "contexts that differ by case are two rows")
	AssertEqual(2, Sizes[1])
	AssertEqual(1, Sizes[2])
	AssertEqual(2, Dates.Length)
	AssertEqual("2026-01-01 10:00:00", Dates[1])
	AssertEqual("2026-01-01 10:00:02", Dates[2])
	Full := []
	loop LEDGER_ROW_MAX_EVENTS + 1
		Full.Push(Key("a"))
	Sizes := KL_LedgerRowSegment(Full)
	AssertEqual(2, Sizes.Length)
	AssertEqual(LEDGER_ROW_MAX_EVENTS, Sizes[1])
	AssertEqual(1, Sizes[2])
	AssertEqual(0, KL_LedgerRowSegment([]).Length, "no key, no row")
	AssertEqual(1, KL_LedgerRowSegment([Key("[ENTER]")]).Length, "a closed row is not counted again")
}
Test("Ledger rows: a sequence is cut on its context and its size (row-cuts)", JournalHome_Run.Bind(_KRC_Segments))

_KRC_SnapshotHoldsTheRow(Home) {
	_KRC_Reset()
	AssertFalse(_KL_LedgerRowQueueOpen(), "no row is open")
	AssertEqual(0, Keystats._retry_snapshots.Length)
	AssertEqual(100, Keystats.next_event_id, "an empty row takes no identity")
	Events := [["a", 70, Map()], ["b", 90, Map()]], Rich := [Map("t", "ab")]
	Keystats.buffer_events := Events, Keystats.buffer_text := "ab", Keystats.rich_chunks := Rich
	Keystats.session_clicks := 2, Keystats.session_scrolls := 3, Keystats.mouse_distance := 40
	Keystats.last_time := 555, Keystats.last_flush_time := 444, Keystats.row_activity_tick := 9
	Keystats.row_opened_at := "2026-12-21 10:00:00.000"
	Row := _KL_DetachBufferSnapshot()
	Expected := Map("EventId", 100, "OpenedAt", "2026-12-21 10:00:00.000", "Text", "ab", "Clicks", 2, "Scrolls", 3,
		"Distance", 40, "LastTime", 555, "LastFlushTime", 444, "Pause", 70, "App", "editor.exe", "Title", "Letter",
		"Url", "u", "FieldRole", "edit", "Layout", "layout")
	for Name, Value in Expected
		AssertEqual(Value, Row.%Name%, Name)
	AssertTrue(Row.Events == Events && Row.RichChunks == Rich)
	for Name in ["session_clicks", "session_scrolls", "mouse_distance", "last_time", "row_activity_tick"]
		AssertEqual(0, Keystats.%Name%, Name . " is counted once")
	AssertEqual("", Keystats.buffer_text)
	AssertEqual("", Keystats.row_opened_at)
	AssertEqual(0, Keystats.buffer_events.Length + Keystats.rich_chunks.Length)
	AssertEqual(0, _KL_DetachBufferSnapshot(), "the same row cannot be taken twice")
}
Test("Ledger rows: a detached row holds everything once (row-cuts)", JournalHome_Run.Bind(_KRC_SnapshotHoldsTheRow))

_KRC_RowIsDatedOnce(Home) {
	_KRC_Reset()
	KL_LedgerRowBeforePush(100, "2026-12-21 10:00:00.000")
	Keystats.buffer_events := [["a", 70, Map()]]
	KL_LedgerRowBeforePush(100, "2026-12-21 10:00:01.000")
	AssertEqual("2026-12-21 10:00:00.000", Keystats.row_opened_at, "a row keeps the time of its first key")
}
Test("Ledger rows: a row is dated by its first key (row-cuts)", JournalHome_Run.Bind(_KRC_RowIsDatedOnce))

_KRC_PointerRows(Home) {
	for Name, Field in Map("session_clicks", "Clicks", "session_scrolls", "Scrolls", "mouse_distance", "Distance") {
		_KRC_Reset()
		Keystats.%Name% := 1
		Before := KL_NowTimestamp()
		Row := _KL_DetachBufferSnapshot()
		AssertTrue(IsObject(Row), Name . " alone is a row")
		AssertEqual(1, Row.%Field%)
		AssertEqual(0, Row.Pause, "no key, no pause")
		AssertTrue(StrCompare(Row.OpenedAt, Before) >= 0 && StrLen(Row.OpenedAt) = StrLen(Before),
			"a row without a key is dated when it is taken")
	}
	_KRC_Reset()
	Keystats.buffer_events := [["a", 70, Map()]]
	AssertEqual(70, _KL_DetachBufferSnapshot().Pause, "the pause before a single key")
}
Test("Ledger rows: a click, a scroll or a move alone is a row (row-cuts)", JournalHome_Run.Bind(_KRC_PointerRows))

_KRC_CallerKeepsItsCritical(Home) {
	_KRC_Reset()
	Previous := Critical(37)
	try {
		_KL_LedgerRowQueueOpen()
		AssertEqual(37, A_IsCritical)
		Keystats.session_clicks := 1
		AssertTrue(_KL_LedgerRowQueueOpen())
		AssertEqual(37, A_IsCritical)
		Critical("Off")
		Keystats.session_clicks := 1
		_KL_LedgerRowQueueOpen()
		AssertEqual(0, A_IsCritical, "keys are not held up after the row is queued")
	} finally Critical(Previous)
}
Test("Ledger rows: closing a row leaves the caller's Critical alone (row-cuts)",
	JournalHome_Run.Bind(_KRC_CallerKeepsItsCritical))
