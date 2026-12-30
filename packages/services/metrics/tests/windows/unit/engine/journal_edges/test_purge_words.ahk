; tests/unit/metrics/engine/journal_edges/test_purge_words.ahk

; ==============================================================================
; MODULE: Words of a Purge in a Text Tests
; DESCRIPTION:
; Someone may type the very words the history uses for a purge. Such a text is no
; purge: the one row of the newest purge stays, since it is what tells the other
; computers and an older copy that what comes before it was deleted.
; ==============================================================================

#Requires AutoHotkey v2.0

_PGWD_Typed(Home) {
	Purge := _PGRW_Purge(5, "10:00:00.000") . "`n"
	for Text in ["metrics_purge", "a 'metrics_purge' b", "INSERT OR IGNORE INTO events_system 'metrics_purge'"] {
		Typed := _PGRW_Row(6, "10:00:00.001", 60, Text) . "`n"
		AssertEqual(Purge . Typed, _PGRW_Left(Purge . Typed), "typed after it: " . Text)
		AssertEqual(1, _KL_LedgerPurge_Look(Keystats.data_sql_path).Rows, "it is one purge: " . Text)
		AssertEqual(Typed . Purge, _PGRW_Left(Typed . Purge), "typed before it: " . Text)
	}
}
Test("Purge and its words: a typed « metrics_purge » does not remove the purge (purge-words)", JournalHome_Run.Bind(_PGWD_Typed))

; One time may be written with another letter: the same order is kept everywhere.
_PGWD_Letters(Home) {
	Upper := "2026-01-01 10:00:00.000Z", Lower := "2026-01-01 10:00:00.000z"
	for Pair in [[Upper, Lower], [Lower, Upper]]
		AssertEqual(Lower . "|" . Lower, KL_LedgerPurge_Later(Pair[1] . "|" . Pair[1], Pair[2] . "|" . Pair[2]), "in whichever order")
	FileAppend(_PGRW_Purge(5, "10:00:00.000z") . "`n" . _PGRW_Purge(6, "10:00:00.000Z") . "`n", Keystats.data_sql_path, "UTF-8-RAW")
	Own := _KL_LedgerPurge_Look(Keystats.data_sql_path)
	AssertEqual(Lower . " 1", KL_LedgerPurge_Utc(Own.Instant) . " " . Own.Rows)
	Row := _PGRW_Row(7, "10:00:00.000z")
	AssertEqual(Row, KLLedgerPurgeRows(Upper . "|", Own).Take(Row), "a row that is later stays")
	Rows := KLLedgerPurgeRows(Lower . "|", Own)
	Rows.Take(_PGRW_Purge(6, "10:00:00.000Z"))
	AssertEqual("", Rows.Take("UPDATE events_typing SET text = 'odd';"), "what follows an earlier purge goes")
}
Test("Purge and its words: a time in other letters keeps its order (purge-words)", JournalHome_Run.Bind(_PGWD_Letters))

; The rows of a history purged at 10:00 UTC, which holds no purge itself.
_PGWD_Rows() => KLLedgerPurgeRows("2026-01-01 10:00:00.000|2026-01-01 11:00:00.000", {Instant: "", Rows: 0})

; A change of day is a comment line of the history: the same words in a text are a text.
_PGWD_Day(Home) {
	Row := _PGRW_Row(6, "10:00:00.001", 60, "a`n-- === day rollover b")
	AssertEqual(Row . "`n", _PGRW_Left(Row . "`n"), "alone")
	Whole := "BEGIN TRANSACTION;" . Row . "`nCOMMIT;`n"
	AssertEqual(Whole, _PGRW_Left(Whole), "in a transaction")
	Rows := _PGWD_Rows(), Rows.Take(Row)
	Rows.Take("/*`n-- === day rollover x */" . _PGRW_Row(6, "10:00:00.001"))
	AssertEqual("`n-- === day rollover x */", Rows.End(""), "nothing of the row after it")
}
Test("Purge and its words: a typed change of day is a text (purge-words)", JournalHome_Run.Bind(_PGWD_Day))
