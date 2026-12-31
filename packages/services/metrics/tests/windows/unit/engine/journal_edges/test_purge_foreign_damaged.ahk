; tests/unit/metrics/engine/journal_edges/test_purge_foreign_damaged.ahk

; ==============================================================================
; MODULE: Damaged Purge of Another Device Tests
; DESCRIPTION:
; The time of a purge asked on another device limits what this computer removes from its
; own history. A letter sorts after every date: a damaged time removed the whole history.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk

; Runs Body over a store that holds these purges, each « id, ts, offset, metadata » in SQL.
_PGFD_Listed(Rows*) {
	Db := SQLite_Open(":memory:"), Values := ""
	for Row in Rows
		Values .= (A_Index > 1 ? "," : "") . "('b'," . Row . ",'metrics_purge')"
	try {
		AssertTrue(SQLite_Exec(Db, "CREATE TABLE events_system (device_id, id, ts, utc_offset_min, metadata_json, action);"
			. "INSERT INTO events_system VALUES " . Values . ";"))
		return KLPF_PurgesOf(Db)
	} finally SQLite_Close(Db)
}

_PGFD_List(Home) {
	Whole := "2026-01-01 10:00:00.000", Told := Whole . "|2026-01-01 11:00:00.000`n"
	for Metadata in ["'{" . '"utc":"2026-01-' . "'", "'{'", "''", "NULL", "'7'", "'{" . '"utc":"zzz"' . "}'"]
		AssertEqual("b 1 " . Told, _PGFD_Listed("1,'" . Whole . "',60," . Metadata), "its own time counts: " . Metadata)
	Good := "2,'" . Whole . "',60,'{" . '"utc":"' . Whole . '"' . "}'"
	for Damaged in ["1,'zzz',60,'{" . '"utc":"zzz"' . "}'", "1,'zzz',NULL,'{'", "1,'2026-02-30 10:00:00.000',60,NULL"]
		AssertEqual("b 2 " . Told, _PGFD_Listed(Damaged, Good), "a purge that tells no time is none: " . Damaged)
	AssertEqual("b 1 " . Whole . "|`n", _PGFD_Listed("1,'zzz',NULL,'{" . '"utc":"' . Whole . '"' . "}'"), "nor does its local time count")
}
Test("Damaged foreign purge: only a time that exists is listed (purge-foreign-damaged)", JournalHome_Run.Bind(_PGFD_List))

; What is left of three rows once this request was cleaned: two in UTC, one of an older version.
_PGFD_Left(Instant) {
	Keystats.ledger_purge := "", Path := Keystats.data_sql_path
	Text := _PGRW_Row(1, "09:00:00.000") . "`n" . _PGRW_Row(2, "12:00:00.000") . "`n" . _PGRW_Row(3, "12:00:00.000", "") . "`n"
	if FSExists(Path)
		FileDelete(Path)
	FileAppend(Text, Path, "UTF-8-RAW")
	KL_LedgerPurge_Ask(Instant)
	if Keystats.ledger_purge != ""
		_KL_LedgerPurge_Rewrite(Path, Keystats.ledger_purge, _KL_LedgerPurge_Look(Path))
	Left := ""
	for Id in [1, 2, 3]
		Left .= InStr(FileRead(Path, "UTF-8-RAW"), "VALUES ('own', " . Id . ",") ? Id : ""
	return Left
}

_PGFD_Files(Home) {
	Whole := "2026-01-01 10:00:00.000", Here := "2026-01-01 11:00:00.000"
	AssertEqual("23", _PGFD_Left(Whole . "|" . Here), "what is later than a purge stays")
	; A list an earlier version wrote still holds them
	for Damaged in ["zzz|zzz", "zzz|" . Here, "|", "2026-13-45 10:00:00.000|" . Here]
		AssertEqual("123", _PGFD_Left(Damaged), "no time, nothing goes: " . Damaged)
	AssertEqual("23", _PGFD_Left(Whole . "|zzz"), "a damaged local time removes no row held in local time")
}
Test("Damaged foreign purge: this computer's history is not removed (purge-foreign-damaged)", JournalHome_Run.Bind(_PGFD_Files))

_PGFD_Waiting(Home) {
	Whole := "2026-01-01 10:00:00.000|2026-01-01 11:00:00.000"
	for Mark in ["", "?"] {
		AssertEqual(Mark . Whole, KL_LedgerPurge_Load(Map("ledger_purge", Mark . Whole)))
		for Damaged in ["zzz|zzz", "2026-01-01 10:00:00.000|zzz", "zzz|2026-01-01 11:00:00.000"]
			AssertEqual("?", KL_LedgerPurge_Load(Map("ledger_purge", Mark . Damaged)), "what waited since an earlier version: " . Mark . Damaged)
		; A purge whose local time is damaged waits too: a stop does not forget it
		Keystats.ledger_purge := Mark
		KL_LedgerPurge_Ask("2026-01-01 10:00:00.000|zzz")
		AssertEqual(Mark . "2026-01-01 10:00:00.000|", KL_LedgerPurge_Load(Map("ledger_purge", Keystats.ledger_purge)), "after a stop")
	}
	AssertEqual("?", KL_LedgerPurge_Load(Map("ledger_purge", Map("utc", Whole))), "what is no text is unknown")
}
Test("Damaged foreign purge: a request kept from an earlier version is checked (purge-foreign-damaged)", JournalHome_Run.Bind(_PGFD_Waiting))

_PGFD_OwnRow(Home) {
	Row(Ts, Extra*) => _KL_Mig_ParseRow(ReaderLedger_Insert("events_system", "ts", Ts, "action", "metrics_purge",
		"metadata_json", '{"utc":"2026-01-01 10:00:00.000"}', Extra*), false)
	AssertEqual("2026-01-01 10:00:00.000|", _KL_LedgerPurge_OfRow(Row("zzz")), "an older version stamped it with a damaged time")
	AssertEqual("2026-01-01 10:00:00.000|", _KL_LedgerPurge_OfRow(Row("zzz", "utc_offset_min", 60)))
}
Test("Damaged foreign purge: nor does this computer's own row remove more (purge-foreign-damaged)", JournalHome_Run.Bind(_PGFD_OwnRow))
