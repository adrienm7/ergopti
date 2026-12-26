; tests/unit/metrics/engine/journal_edges/test_unit_edges.ahk

; ==============================================================================
; MODULE: Expansion Length Unit Edge Tests
; DESCRIPTION:
; The declared unit of a computer's expansion lengths: what is no declaration, the
; sealed triggers measured by batch, and a recount or a replay that is refused.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk
#Include %A_ScriptDir%/support/metrics/open_vault.ahk
#Include %A_ScriptDir%/support/metrics/refusal.ahk

_KUE_Row(Device, Id, Trigger, Day := "2026-01-01") {
	return "INSERT INTO events_hotstring(device_id,id,ts,date,app,kind,trigger,replacement,h_type,net_saved_chars) VALUES('"
		. Device . "'," . Id . ",'" . Day . " 10:00:00.000','" . Day . "','" . Device . "','fired'," . SQLite_Q(Trigger)
		. ",'r','static',1);"
}

_KUE_Declare(Device, Unit := "utf16") {
	return "INSERT INTO meta(key,value) VALUES('hotstring_count_unit:" . Device . "','" . Unit . "');"
}

; An open store holding these rows.
_KUE_Run(Body, Home) {
	global _SharedDir
	Saved := _SharedDir, _SharedDir := A_ScriptDir . "\..\..\_shared"
	Db := SQLite_Open(":memory:")
	try {
		AssertTrue(KLR_LoadSchema(Db) && KLR_EnsureTypingProjectionTable(Db))
		Body.Call(Db, Home)
	} finally {
		SQLite_Close(Db)
		_SharedDir := Saved
	}
}

_KUE_Counts(Db) {
	Text := ""
	for Row in SQLite_Query(Db, "SELECT app,hs_input_chars AS n,hs_triggers AS t FROM agg_app_day ORDER BY app;")
		Text .= Row["app"] . " " . Row["n"] . "/" . Row["t"] . " "
	return RTrim(Text)
}

_KUE_Declarations(Db, *) {
	AssertEqual(0, KLHotstringUnits.Read(Db).Count)
	AssertTrue(SQLite_Exec(Db, _KUE_Declare("Pc") . _KUE_Declare("pC")))
	Units := KLHotstringUnits.Read(Db)
	AssertEqual("2 utf16 utf16 0", Units.Count . " " . Units["Pc"] . " " . Units["pC"] . " " . Units.Has("pc"),
		"two computers may differ by case only")
	for Declared in [["", "utf16"], ["other", "scalars"], ["other", "UTF16"]] {
		AssertTrue(SQLite_Exec(Db, _KUE_Declare(Declared*)))
		AssertRefused("KLHotstringUnitError", "Unsupported", KLHotstringUnits.Read.Bind(KLHotstringUnits, Db))
		AssertTrue(SQLite_Exec(Db, "DELETE FROM meta WHERE key='hotstring_count_unit:" . Declared[1] . "';"))
	}
}
Test("Expansion units: a computer without a name or with another unit is refused (unit-edges)",
	JournalHome_Run.Bind(_KUE_Run.Bind(_KUE_Declarations)))

_KUE_Sealed(Db, *) {
	Marker := KL_VAULT_MARKER
	AssertTrue(SQLite_Exec(Db, _KUE_Row("clear", 1, Marker . "x")))
	AssertTrue(KLR_RebuildHotstringCounts(Db))
	AssertEqual("clear " . StrLen(Marker) + 1 . "/1", _KUE_Counts(Db), "a typed text that starts as the mark is a text")
	OpenVault_Attach()
	try {
		Rows := "", Trigger := KL_Enc_Encrypt("abc")
		loop 501
			Rows .= _KUE_Row("sealed", A_Index, Trigger)
		AssertTrue(SQLite_Exec(Db, "BEGIN;" . Rows . "COMMIT;"))
		AssertTrue(KLR_RebuildHotstringCounts(Db, , "sealed"))
	} finally OpenVault_Detach()
	AssertEqual("clear " . StrLen(Marker) + 1 . "/1 sealed 1503/501", _KUE_Counts(Db), "more rows than one batch")
}
Test("Expansion units: every sealed trigger is measured, a typed mark is not one (unit-edges)",
	JournalHome_Run.Bind(_KUE_Run.Bind(_KUE_Sealed)))

_KUE_Refused(Db, *) {
	Sealed := KL_VAULT_MARKER . ":x"
	AssertTrue(SQLite_Exec(Db, _KUE_Row("one", 1, Sealed) . _KUE_Row("two", 1, "ab") . "PRAGMA query_only=ON;"))
	AssertEqual(0, _KLR_MeasureSealedTriggers(Db, ""), "a store that takes no table")
	AssertEqual(0, KLR_RebuildHotstringCounts(Db))
	AssertTrue(SQLite_Exec(Db, "PRAGMA query_only=OFF;"))
	AssertTrue(_KLR_MeasureSealedTriggers(Db, " AND 0"))
	AssertTrue(SQLite_Exec(Db, "CREATE TRIGGER no_measure BEFORE INSERT ON klr_reader_hotstring_units BEGIN SELECT RAISE(ABORT,'no');END;"))
	AssertEqual(0, _KLR_MeasureSealedTriggers(Db, ""))
	AssertTrue(KLR_RebuildHotstringCounts(Db, , "two"), "another computer's rows are not this one's")
	AssertEqual("two 2/1", _KUE_Counts(Db))
}
Test("Expansion units: a measure that cannot be kept refuses the recount (unit-edges)",
	JournalHome_Run.Bind(_KUE_Run.Bind(_KUE_Refused)))

; What a replay of this text answers, "ok incomplete retry".
_KUE_Replay(Db, Sql) {
	Result := KLR_ApplyIncrementalWithCountUnits(Db, Map("ledger", Map("sql", Sql, "end_offset", 1)), "")
	return Result["ok"] . " " . Result["incomplete"] . " " . Result.Get("retry", "-")
}

_KUE_Replays(Db, Home) {
	AssertEqual("1 0 -", _KUE_Replay(Db, _KUE_Row("pc", 1, Chr(0x1F600))))
	AssertTrue(KLR_RebuildHotstringCounts(Db))
	AssertEqual("pc 1/1", _KUE_Counts(Db))
	AssertTrue(SQLite_Exec(Db, "CREATE TRIGGER no_recount BEFORE UPDATE ON agg_app_day BEGIN SELECT RAISE(ABORT,'no');END;"))
	AssertEqual("0 1 -", _KUE_Replay(Db, "BEGIN;" . _KUE_Declare("pc") . "INSERT INTO "), "a text still being written")
	AssertTrue(SQLite_Exec(Db, "ROLLBACK;"))
	JournalHome_ForgetLines(Home)
	AssertEqual("0 0 1", _KUE_Replay(Db, _KUE_Declare("pc")), "a recount that fails is tried again")
	AssertEqual(1, JournalHome_Logged(Home, "replay failed: Historical hotstring unit recount failed."))
	AssertTrue(SQLite_Exec(Db, "DROP TRIGGER no_recount;DELETE FROM meta WHERE key LIKE 'hotstring_count_unit:%';"))
	AssertEqual("1 0 -", _KUE_Replay(Db, _KUE_Declare("pc")))
	AssertEqual("pc 2/1", _KUE_Counts(Db))
	AssertEqual("0 0 0", _KUE_Replay(Db, "DELETE FROM meta WHERE key='hotstring_count_unit:pc';"),
		"a declaration taken back is a damaged ledger, not a passing trouble")
	AssertEqual(1, JournalHome_Logged(Home, "replay failed: Hotstring count unit declaration changed after consumption."))
}
Test("Expansion units: a replay that is refused says whether to try again (unit-edges)",
	JournalHome_Run.Bind(_KUE_Run.Bind(_KUE_Replays)))
