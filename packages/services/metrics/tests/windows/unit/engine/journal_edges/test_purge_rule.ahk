; tests/unit/metrics/engine/journal_edges/test_purge_rule.ahk

; ==============================================================================
; MODULE: Transactions a Purge Leaves Tests
; DESCRIPTION:
; Which transactions and changes of day stay in a history after a purge: the last one
; written tells how far today.log was read and stays even empty, by its rank in the
; file and never by its place, since the places start from zero again.
; ==============================================================================

#Requires AutoHotkey v2.0

; One transaction that read today.log from a place to another, named in its heading.
_PGRL_Batch(Name, From, To, Time := "09:00:00.000") {
	return "`n-- === ingest batch " . Name . " (offset " . From . " -> " . To . ", 1 entry(ies)) ===`nBEGIN TRANSACTION;`n"
		. _PGRW_Row(1, Time) . "`nCOMMIT;`n"
}
_PGRL_Day(Name) => "`n-- === day rollover " . Name . " ===`n"

; Which names a history still holds after the purge of 10:00 UTC, in their order there.
_PGRL_Names(Text) {
	Left := _PGRW_Left("-- heading`n" . Text), Names := "", At := 1
	while At := RegExMatch(Left, "-- === (?:ingest batch|day rollover) (\S+)|'(alone)'", &Found, At)
		Names .= Found[1] . Found[2] . " ", At += Found.Len[0]
	return Names . (InStr(Left, "09:00:00.000") ? "old text" : "")
}

_PGRL_LastWritten(Home) {
	AssertEqual("second ", _PGRL_Names(_PGRL_Batch("first", 0, 900) . _PGRL_Batch("second", 0, 40)),
		"the last one written, though an older one says a further place")
	AssertEqual("kept last ", _PGRL_Names(_PGRL_Batch("gone", 0, 9) . _PGRL_Batch("kept", 9, 20, "10:30:00.000") . _PGRL_Batch("last", 20, 30)))
	AssertEqual("kept ", _PGRL_Names(_PGRL_Batch("gone", 0, 90) . _PGRL_Batch("kept", 0, 20, "10:30:00.000")), "only the last")
}
Test("Purge of the transactions: the last one written stays, even empty (purge-rule)", JournalHome_Run.Bind(_PGRL_LastWritten))

; A row outside a transaction is judged by its own time, and is no transaction.
_PGRL_Alone(Home) {
	Alone(Time) => _PGRW_Row(7, Time, 60, "alone") . "`n"
	Late := Alone("10:30:00.000"), Old := Alone("09:00:00.000")
	AssertEqual("last alone ", _PGRL_Names(_PGRL_Batch("last", 0, 40) . Late), "in the order of the file")
	AssertEqual("alone last ", _PGRL_Names(_PGRL_Batch("gone", 0, 40) . Late . _PGRL_Batch("last", 40, 50)))
	AssertEqual("last day ", _PGRL_Names(_PGRL_Batch("last", 0, 40) . _PGRL_Day("day") . Old), "no transaction follows this change of day")
	AssertEqual("day last ", _PGRL_Names(_PGRL_Batch("gone", 0, 40) . _PGRL_Day("day") . Old . _PGRL_Batch("last", 0, 5)))
	AssertEqual("alone last ", _PGRL_Names(_PGRL_Day("day") . Late . _PGRL_Batch("gone", 0, 5) . _PGRL_Batch("last", 5, 6)),
		"it goes with the transaction after it, not with the row between them")
}
Test("Purge of the transactions: a row outside one does not stand for it (purge-rule)", JournalHome_Run.Bind(_PGRL_Alone))

; A write that was cut read nothing to its end: the place is the one before it.
_PGRL_Cut(Home) {
	Cut := "`n-- === ingest batch cut (offset 40 -> 90, 1 entry(ies)) ===`nBEGIN TRANSACTION;`n" . _PGRW_Row(2, "09:00:00.000") . "`n"
	AssertEqual("last ", _PGRL_Names(_PGRL_Batch("last", 0, 40) . Cut))
	AssertEqual("last day ", _PGRL_Names(_PGRL_Batch("last", 0, 40) . _PGRL_Day("day") . Cut))
}
Test("Purge of the transactions: a write that was cut tells no place (purge-rule)", JournalHome_Run.Bind(_PGRL_Cut))
