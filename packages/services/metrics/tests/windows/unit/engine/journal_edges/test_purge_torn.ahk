; tests/unit/metrics/engine/journal_edges/test_purge_torn.ahk

; ==============================================================================
; MODULE: Purge After a Torn Transaction Tests
; DESCRIPTION:
; A crash that cut a write and lost state.json leaves a transaction without its end in
; the history, and the next start writes after it. A purge judges its rows like any
; others, and leaves whole transactions.
; ==============================================================================

#Requires AutoHotkey v2.0

; A transaction whose end was never written, one row for each time.
_PGTO_Torn(Name, Times*) {
	Text := "`n-- === ingest batch " . Name . " (offset 0 -> 9, 1 entry(ies)) ===`nBEGIN TRANSACTION;`n"
	for Time in Times
		Text .= _PGRW_Row(A_Index, Time) . "`n"
	return Text
}

; What is left, in its order: transactions, their rows' times, ends and changes of day.
_PGTO_Left(Text) {
	Left := _PGRW_Left("-- heading`n" . Text), Said := "", At := 1
	while At := RegExMatch(Left, "-- === (?:ingest batch|day rollover) (\S+)|'2026-01-01 (\d\d:\d\d):[^']*'|(COMMIT);", &Found, At)
		Said .= Found[1] . Found[2] . Found[3] . " ", At += Found.Len[0]
	return RTrim(Said)
}

_PGTO_Rows(Home) {
	Late := "10:30:00.000", Old := "09:00:00.000", Next := _PGRL_Batch("next", 9, 20, "10:40:00.000"), Day := _PGRL_Day("day")
	AssertEqual("torn 10:30 COMMIT next 10:40 COMMIT", _PGTO_Left(_PGTO_Torn("torn", Late, Old) . Next), "a transaction follows")
	AssertEqual("torn 10:30 COMMIT day next 10:40 COMMIT", _PGTO_Left(_PGTO_Torn("torn", Late) . Day . Next), "the day changes after it")
	AssertEqual("torn 10:30 COMMIT day", _PGTO_Left(_PGTO_Torn("torn", Late, Old) . Day), "and nothing follows")
	AssertEqual("torn 10:30 COMMIT", _PGTO_Left(_PGTO_Torn("torn", Late, Old)), "it is the last one")
	AssertEqual("next 10:40 COMMIT", _PGTO_Left(_PGTO_Torn("torn", Old) . Next), "nothing of it stays")
}
Test("Purge of a torn transaction: its later rows stay, in a whole one (purge-torn)", JournalHome_Run.Bind(_PGTO_Rows))

; The real writer goes on after a crash that also lost its state.
_PGTO_Restarted(Home) {
	_PGFL_Type("2099-01-01 10:00:00.000", "kept")
	Text := FileRead(Keystats.data_sql_path, "UTF-8"), End := InStr(Text, "COMMIT;", true, -1)
	FileDelete(Keystats.data_sql_path)
	FileAppend(SubStr(Text, 1, End - 1), Keystats.data_sql_path, "UTF-8")
	FSDelete(Keystats.state_json_path)
	Keystats.data_sql_receipt := 0
	AssertFalse(KL_LoadState())
	AssertTrue(KL_AdmitExistingDataSql())
	_PGFL_Type("2099-01-02 10:00:00.000", "next")
	Before := FileRead(Keystats.data_sql_path, "UTF-8")
	StrReplace(Before, "BEGIN TRANSACTION;", , , &Opened), StrReplace(Before, "COMMIT;", , , &Ended)
	AssertEqual("2 1", Opened . " " . Ended, "the start leaves the torn transaction, and writes after it")
	Keystats.ledger_purge := KL_LedgerPurge_Instant("2026-06-01 10:00:00.000", "2026-06-01 10:00:00.000")
	AssertTrue(KL_LedgerPurge_Run())
	AssertEqual(2, _PGFL_Read(Home), "both later rows can be read")
}
Test("Purge of a torn transaction: after a start without its state (purge-torn)",
	JournalHome_Run.Bind(_PGFL_Run.Bind(_PGTO_Restarted)))
