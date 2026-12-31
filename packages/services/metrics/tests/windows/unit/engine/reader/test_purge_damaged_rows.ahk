; tests/unit/metrics/engine/reader/test_purge_damaged_rows.ahk

; ==============================================================================
; MODULE: Damaged Purge Rows In The Store Tests
; DESCRIPTION:
; One letter in the time of a purge row sorts after every date, and once erased the
; whole history from the store. Windows' own SQLite replays the shared vectors
; through the triggers the three systems share.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk

_PGDS_Shortcut(Db, Id, Ts, Offset*) {
	Fields := ["device_id", "own", "id", Id, "ts", Ts, "date", SubStr(Ts, 1, 10), "app", "a.exe", "key", "k"]
	if Offset.Length
		Fields.Push("utc_offset_min", Offset[1])
	SQLite_Exec(Db, ReaderLedger_Insert("events_shortcut", Fields*))
}

; What the store holds of the rows on each side of a purge: 1 and 3 up to its instant, 2 and 4 later.
_PGDS_Rows(Db, Instant) {
	_PGDS_Shortcut(Db, 1, Instant["utc"], 60), _PGDS_Shortcut(Db, 2, SubStr(Instant["utc"], 1, 19) . ".9", 60)
	_PGDS_Shortcut(Db, 3, Instant["local"]), _PGDS_Shortcut(Db, 4, SubStr(Instant["local"], 1, 19) . ".9")
}

_PGDS_Purge(Db, Case_) {
	Fields := ["device_id", "own", "id", 9, "ts", Case_["ts"], "date", "2026-12-26", "action", "metrics_purge"]
	for Name in ["metadata_json", "utc_offset_min"]
		if Case_.Has(Name) && (Case_[Name] is String && Case_[Name] != "" || Case_[Name] is Number)
			Fields.Push(Name, Case_[Name])
	AssertTrue(SQLite_Exec(Db, ReaderLedger_Insert("events_system", Fields*)), "the store takes the row: " . Case_["name"])
}

_PGDS_Vectors(Db, Lines) {
	Cases := JsonParse(FileRead(A_ScriptDir . "\..\..\_shared\tests\corpus\keystats\purge_damaged_vectors.json", "UTF-8"))["cases"]
	AssertTrue(Cases.Length >= 35, "the shared vectors were not read")
	ReaderLedger_Device(Db, "own", "windows")
	Left() => ReaderLedger_Read(Db, "SELECT id FROM events_shortcut ORDER BY id;")
	for Case_ in Cases {
		Told := Case_.Has("instant") && Case_["instant"] is Map
		Instant := Told ? Case_["instant"] : Map("utc", "2026-12-26 10:00:00.000", "local", "2026-12-26 11:00:00.000")
		Expected := Told ? "2|4" : "1|2|3|4"
		_PGDS_Rows(Db, Instant), _PGDS_Purge(Db, Case_)
		AssertEqual(Expected, Left(), Case_["name"])
		SQLite_Exec(Db, "DELETE FROM events_shortcut;")
		_PGDS_Rows(Db, Instant)
		AssertEqual(Expected, Left(), "a replay after it: " . Case_["name"])
		SQLite_Exec(Db, "DELETE FROM events_shortcut;DELETE FROM events_system;")
	}
}
Test("Purge of a damaged row: the store erases what the shared vectors say (purge-damaged-store)", ReaderStore_Run.Bind(_PGDS_Vectors))
