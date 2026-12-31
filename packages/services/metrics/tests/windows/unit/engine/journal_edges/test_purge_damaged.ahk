; tests/unit/metrics/engine/journal_edges/test_purge_damaged.ahk

; ==============================================================================
; MODULE: Damaged Purge Row Tests
; DESCRIPTION:
; A disk or a sync can damage the row that says when a history was deleted. It then tells
; no time: it stays or goes with its neighbors, and the cleaning of the file goes on.
; ==============================================================================

#Requires AutoHotkey v2.0

; The purge row of 10:00 UTC with other values in these columns.
_PGDM_Purge(Ts, Metadata, Offset := 60) {
	return ReaderLedger_Insert("events_system", "device_id", "own", "id", 5, "ts", Ts, "date", "2026-01-01",
		"action", "metrics_purge", "metadata_json", Metadata, "utc_offset_min", Offset)
}

_PGDM_Untimed(Home) {
	Early := _PGRW_Row(1, "09:00:00.000") . "`n", Late := _PGRW_Row(6, "10:00:00.001") . "`n"
	for Damaged in [_PGDM_Purge("2026-13-45 10:00:00.000", "{}"), _PGDM_Purge("2026-01-01 25:00:00.000", "{"),
		_PGDM_Purge("torn", '{"utc":"torn"}'), _PGDM_Purge("2026-02-30 10:00:00.000", '{"utc":{}}'),
		_PGDM_Purge("", "[1]"), _PGDM_Purge("", "7"), _PGDM_Purge("", "null")] {
		Damaged .= "`n"
		AssertEqual(Late . Damaged, _PGRW_Left(Late . Damaged), "row " . A_Index . " stays after what stays")
		AssertEqual(Late, LTrim(_PGRW_Left(Early . Damaged . Late), "`n"), "row " . A_Index . " goes with what goes")
		AssertEqual(0, _KL_LedgerPurge_Look(Keystats.data_sql_path).Rows, "row " . A_Index . " is no purge to keep")
	}
}
Test("Purge of a damaged row: without a time, it goes with its neighbors (purge-damaged)", JournalHome_Run.Bind(_PGDM_Untimed))

; One of its two times is whole: that one counts.
_PGDM_HalfRead(Home) {
	Whole := "2026-01-01 10:00:00.000"
	Look(Row) {
		_PGRW_Left(Row . "`n")
		return _KL_LedgerPurge_Look(Keystats.data_sql_path).Instant
	}
	AssertEqual(Whole . "|", Look(_PGDM_Purge("2026-13-45 10:00:00.000", '{"utc":"' . Whole . '"}')), "the UTC one")
	for Metadata in ["{", "[1]", "7", "null", '{"utc":[]}', '{"utc":"2026-99-01 10:00:00.000"}']
		AssertEqual(Whole . "|2026-01-01 11:00:00.000", Look(_PGDM_Purge(Whole, Metadata)), "its own: " . Metadata)
	for Offset in [99999999999999, -99999999999999]
		AssertEqual(Whole . "|", Look(_PGDM_Purge(Whole, "{}", Offset)), "no computer is " . Offset . " minutes away")
}
Test("Purge of a damaged row: the time that can be read counts (purge-damaged)", JournalHome_Run.Bind(_PGDM_HalfRead))

_PGDM_Shift() {
	for Ts in ["2026-13-01 10:00:00", "2026-02-30 10:00:00.5", "2026-01-01 24:00:00", "torn", ""]
		AssertEqual("", KL_TimestampShift(Ts, 60), "<" . Ts . "> is no time")
	AssertEqual("", KL_TimestampShift("2026-01-01 10:00:00", 99999999999999), "there is no such day")
	AssertEqual("2026-03-01 00:30:00.250", KL_TimestampShift("2026-02-28 23:30:00.250", 60))
	AssertEqual("2024-02-29 00:30:00.250", KL_TimestampShift("2024-02-28 23:30:00.250", 60))
}
Test("Purge of a damaged row: a time that does not exist is not moved (purge-damaged)", _PGDM_Shift)

; The list of purges a dashboard worker writes: one damaged row must not stop the others.
_PGDM_List(Home) {
	Db := SQLite_Open(":memory:"), Whole := '{"utc":"2026-01-01 10:00:00"}'
	try {
		AssertTrue(SQLite_Exec(Db, "CREATE TABLE events_system (device_id, id, ts, utc_offset_min, action, metadata_json);"
			. "INSERT INTO events_system VALUES ('a', 1, '2026-13-45 10:00:00', 60, 'metrics_purge', '{}'),"
			. "('b', 2, '2026-01-01 10:00:00', 60, 'metrics_purge', '" . Whole . "');"))
		AssertContains(KLPF_PurgesOf(Db), "b 2 2026-01-01 10:00:00|2026-01-01 11:00:00`n")
	} finally SQLite_Close(Db)
}
Test("Purge of a damaged row: the other purges are still listed (purge-damaged)", JournalHome_Run.Bind(_PGDM_List))
