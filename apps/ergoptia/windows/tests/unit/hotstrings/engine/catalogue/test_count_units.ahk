; tests/unit/hotstrings/engine/catalogue/test_count_units.ahk

; ==============================================================================
; MODULE: Hotstring Count Unit Replay Tests
; DESCRIPTION: Declared Windows units preserve redaction parity across cold and incremental readers.
; ==============================================================================

#Requires AutoHotkey v2.0

_KLRHU_Row(Device, Id, Day, App, Trigger, Replacement, Net) {
	return "INSERT INTO events_hotstring(device_id,id,ts,date,app,kind,trigger,replacement,h_type,net_saved_chars) VALUES("
		. SQLite_Q(Device) . "," . Id . "," . SQLite_Q(Day . " 10:00:00.000") . "," . SQLite_Q(Day)
		. "," . SQLite_Q(App) . ",'fired'," . SQLite_Q(Trigger) . "," . SQLite_Q(Replacement) . ",'static'," . Net . ");"
}

_KLRHU_Declare(Device) {
	return "INSERT OR IGNORE INTO meta(key,value) VALUES(" . SQLite_Q("hotstring_count_unit:" . Device) . ",'utf16');"
}

_KLRHU_MixedDevices(Db) {
	_KLRDC_EnsureSharedDir()
	AssertTrue(KLR_LoadSchema(Db))
	AssertTrue(KLR_EnsureTypingProjectionTable(Db))
	Trigger := Chr(0x1F600)
	AssertTrue(SQLite_Exec(Db, _KLRHU_Declare("win'Ω")
		. _KLRHU_Row("win'Ω", 1, "2026-01-01", "public", Trigger, "abcd", 2)
		. _KLRHU_Row("win'Ω", 2, "2026-01-01", "masked", "**", "****", 2)
		. _KLRHU_Row("mac", 1, "2026-01-01", "scalar", Trigger, "abcd", 3)))
	AssertTrue(KLR_RebuildAggregates(Db))
	Rows := SQLite_Query(Db, "SELECT app,hs_chars,hs_input_chars FROM agg_app_day ORDER BY app;")
	AssertEqual(3, Rows.Length)
	for Row in Rows {
		AssertEqual(4, Row["hs_chars"], "redaction must not change gross expansion accounting")
		AssertEqual(Row["app"] = "scalar" ? 1 : 2, Row["hs_input_chars"],
			"declared Windows units must not change an unmarked scalar device")
	}
}

; A vault seals the trigger: the counts must be those of the same rows in clear.
_KLRHU_SealedTriggers(Db) {
	_KLRDC_EnsureSharedDir()
	AssertTrue(KLR_LoadSchema(Db))
	AssertTrue(KLR_EnsureTypingProjectionTable(Db))
	_KLT_With((Root) => _KLRHU_SealedTriggersIn(Db))
}
_KLRHU_SealedTriggersIn(Db) {
	KL_Vault_Create(&Reason)
	Trigger := Chr(0x1F600) . "é"
	Seal := (Text) => KL_Enc_Encrypt("any", "1", Text)
	AssertTrue(SQLite_Exec(Db, _KLRHU_Declare("win")
		. _KLRHU_Row("win", 1, "2026-01-01", "windows", Seal(Trigger), Seal("abcdef"), 3)
		. _KLRHU_Row("win", 2, "2026-01-01", "windows", "ab", "abcdef", 4)
		. _KLRHU_Row("mac", 1, "2026-01-01", "mac", Seal(Trigger), Seal("abcdef"), 4)
		. _KLRHU_Row("mac", 2, "2026-01-01", "foreign", KL_VAULT_MARKER . ":unreadable", "x", 5)))
	AssertTrue(KLR_RebuildAggregates(Db))
	Seen := Map()
	for Row in SQLite_Query(Db, "SELECT app,hs_chars,hs_input_chars,hs_triggers FROM agg_app_day;")
		Seen[Row["app"]] := Row["hs_chars"] . "/" . Row["hs_input_chars"] . "/" . Row["hs_triggers"]
	AssertEqual("12/5/2", Seen["windows"], "three UTF-16 units, beside a clear trigger of two")
	AssertEqual("6/2/1", Seen["mac"], "two scalars on a device that declares no unit")
	AssertEqual("5/0/1", Seen["foreign"], "a trigger no key opens keeps its saving")
	AssertEqual(3, SQLite_Query(Db, "SELECT COUNT(*) AS n FROM klr_reader_hotstring_units;")[1]["n"])
}

_KLRHU_FirstDeclarationRefreshesHistory() {
	_KLRDC_EnsureSharedDir()
	_KLRDC_Reset()
	SavedBatch := KLW.batch
	KLW_ResetBatch()
	try {
		_KLRDC_WriteLedger(_KLRDC_Header()
			. _KLRHU_Row("dev-one", 1, "2026-01-01", "fixture", Chr(0x1F600), "abcd", 2))
		Db := _KLRDC_BuildAsWorker()
		AssertEqual(1, SQLite_Query(Db, "SELECT hs_input_chars FROM agg_app_day;")[1]["hs_input_chars"],
			"an undeclared legacy row must not be guessed from its net saving")
		_KLRDC_AppendLedger(_KLRHU_Declare("dev-one")
			. _KLRHU_Row("dev-one", 2, "2026-01-02", "fixture", "x", "abcd", 3))
		Db := KLR_BuildDatabase(_KLRDC_Root())
		AssertTrue(Db != 0)
		Rows := SQLite_Query(Db, "SELECT date,hs_chars,hs_input_chars FROM agg_app_day ORDER BY date;")
		AssertEqual(2, Rows.Length)
		AssertEqual(2, Rows[1]["hs_input_chars"], "the first declaration must also refresh the historical day")
		AssertEqual(4, Rows[1]["hs_chars"])
		AssertEqual(1, Rows[2]["hs_input_chars"])
		AssertTrue(SQLite_Exec(Db, "CREATE TRIGGER refuse_old_recount BEFORE UPDATE ON agg_app_day "
			. "WHEN OLD.date='2026-01-01' BEGIN SELECT RAISE(ABORT,'unexpected historical recount');END;"))
		_KLRDC_AppendLedger(_KLRHU_Declare("dev-one")
			. _KLRHU_Row("dev-one", 3, "2026-01-03", "fixture", "x", "abcd", 3))
		Db := KLR_BuildDatabase(_KLRDC_Root())
		AssertTrue(Db != 0, "an identical declaration must not repeat the historical recount")
		AssertEqual(3, SQLite_Query(Db, "SELECT COUNT(*) AS n FROM agg_app_day;")[1]["n"])
	} finally {
		_KLRDC_Cleanup()
		KLW.batch := SavedBatch
	}
}

_KLRHU_RecountFailurePreservesImage() {
	_KLRDC_EnsureSharedDir()
	_KLRDC_Reset()
	SavedBatch := KLW.batch
	KLW_ResetBatch()
	Stored := 0
	try {
		Base := _KLRDC_Header() . _KLRHU_Row("dev-one", 1, "2026-01-01", "fixture", Chr(0x1F600), "abcd", 2)
		_KLRDC_WriteLedger(Base)
		_KLRDC_BuildAsWorker()
		Offset := KLRCache.last_sizes[_KLRDC_LedgerPath()]
		Tail := _KLRHU_Declare("dev-one") . _KLRHU_Row("dev-one", 2, "2026-01-02", "fixture", "x", "abcd", 3)
		Fault := "CREATE TRIGGER refuse_unit_recount BEFORE UPDATE ON agg_app_day "
			. "WHEN OLD.date='2026-01-01' BEGIN SELECT RAISE(ABORT,'synthetic unit recount refusal');END;"
		_KLRDC_AppendLedger(Fault . Tail)
		AssertEqual(0, KLR_BuildDatabase(_KLRDC_Root()), "a failed private recount must not publish")
		AssertEqual(0, KLRCache.db)
		Stored := SQLite_Open(KLR_CachePath(_KLRDC_Root()), SQLiteConst.OPEN_RO)
		AssertTrue(Stored != 0)
		AssertEqual(Offset, SQLite_Query(Stored, "SELECT end_offset FROM klr_cache_ledger;")[1]["end_offset"])
		AssertEqual(1, SQLite_Query(Stored, "SELECT COUNT(*) AS n FROM events_hotstring;")[1]["n"])
		AssertEqual(1, SQLite_Query(Stored, "SELECT hs_input_chars FROM agg_app_day;")[1]["hs_input_chars"])
		AssertEqual(0, KLHotstringUnits.Read(Stored).Count, "the failed declaration must not escape into the disk image")
		SQLite_Close(Stored)
		Stored := 0
		_KLRDC_WriteLedger(Base . Tail)
		Db := _KLRDC_BuildAsWorker()
		AssertEqual(2, SQLite_Query(Db, "SELECT hs_input_chars FROM agg_app_day WHERE date='2026-01-01';")[1]["hs_input_chars"],
			"a repaired source must recover the historical units")
	} finally {
		SQLite_Close(Stored)
		_KLRDC_Cleanup()
		KLW.batch := SavedBatch
	}
}

_KLRHU_RecountRetryWithoutLedgerChange() {
	_KLRDC_EnsureSharedDir()
	_KLRDC_Reset()
	SavedBatch := KLW.batch
	KLW_ResetBatch()
	try {
		_KLRDC_WriteLedger(_KLRDC_Header()
			. _KLRHU_Row("dev-one", 1, "2026-01-01", "fixture", Chr(0x1F600), "abcd", 2))
		Db := KLR_BuildDatabase(_KLRDC_Root())
		AssertTrue(Db != 0)
		AssertFalse(KLRCache.disposable)
		Offset := KLRCache.last_sizes[_KLRDC_LedgerPath()]
		AssertTrue(SQLite_Exec(Db, "CREATE TRIGGER refuse_unit_recount BEFORE UPDATE ON agg_app_day "
			. "BEGIN SELECT RAISE(ABORT,'synthetic private recount refusal');END;"))
		_KLRDC_AppendLedger(_KLRHU_Declare("dev-one")
			. _KLRHU_Row("dev-one", 2, "2026-01-02", "fixture", "x", "abcd", 3))
		Snapshot := KLR_LedgerSnapshot(_KLRDC_LedgerPath())
		AssertEqual(Db, KLR_BuildDatabase(_KLRDC_Root()), "failed recount must retain the resident snapshot")
		AssertEqual(Offset, KLRCache.last_sizes[_KLRDC_LedgerPath()])
		AssertEqual(1, SQLite_Query(Db, "SELECT COUNT(*) AS n FROM events_hotstring;")[1]["n"])
		AssertTrue(SQLite_Exec(Db, "DROP TRIGGER refuse_unit_recount;"))
		Db := KLR_BuildDatabase(_KLRDC_Root())
		AssertTrue(KLR_LedgerSnapshotIsSame(Snapshot, KLR_LedgerSnapshot(_KLRDC_LedgerPath())),
			"recovery must not depend on another ledger write")
		AssertEqual(2, SQLite_Query(Db, "SELECT COUNT(*) AS n FROM events_hotstring;")[1]["n"],
			"a recovered internal recount must retry the unchanged valid tail")
		AssertEqual(Snapshot["size"], KLRCache.last_sizes[_KLRDC_LedgerPath()])
		AssertEqual(2, SQLite_Query(Db, "SELECT hs_input_chars FROM agg_app_day WHERE date='2026-01-01';")[1]["hs_input_chars"])
	} finally {
		_KLRDC_Cleanup()
		KLW.batch := SavedBatch
	}
}

Test("hotstring units: recovered recount retries an unchanged ledger (hotstring-recount-retry)",
	_KLRDC_CheckTeardown.Bind(_KLRHU_RecountRetryWithoutLedgerChange))

_KLRHU_WriterRoundTrip(Db) {
	_KLRDC_EnsureSharedDir()
	AssertTrue(KLR_LoadSchema(Db))
	AssertTrue(KLR_EnsureTypingProjectionTable(Db))
	SavedDevice := Keystats._device_id_lit
	SavedDeviceId := Keystats.device_id
	try {
		Keystats.device_id := "writer'Ω"
		Keystats._device_id_lit := SQLite_Q(Keystats.device_id)
		Expected := Map()
		Vectors := ["ascii", "éà", "e" . Chr(0x301), Chr(0x10000), Chr(0x40000),
			Chr(0x80000), Chr(0xC0000), Chr(0x10FFFF), Chr(0x1F600) . "x"]
		for Index, Trigger in Vectors {
			Replacement := Trigger . "abcd"
			Entry := Map("timestamp", "2026-01-01 10:00:00.000", "app", "app" . Index,
				"trigger", Trigger, "replacement", Replacement,
				"net_saved_chars", StrLen(Replacement) - StrLen(Trigger))
			Sql := KL_BuildInsertHotstring(Entry, Index, "fired")
			AssertTrue(SQLite_Exec(Db, Sql), "new writer output must replay on the existing canonical schema")
			AssertTrue(SQLite_Exec(Db, Sql), "the declaration and event must remain idempotent")
			Expected[Entry["app"]] := [StrLen(Trigger), StrLen(Replacement)]
		}
		AssertEqual("utf16", SQLite_Query(Db, "SELECT value FROM meta WHERE key="
			. SQLite_Q("hotstring_count_unit:writer'Ω") . ";")[1]["value"])
		AssertTrue(KLR_RebuildAggregates(Db))
		Rows := SQLite_Query(Db, "SELECT app,hs_chars,hs_input_chars,hs_triggers FROM agg_app_day;")
		AssertEqual(Expected.Count, Rows.Length)
		for Row in Rows {
			AssertEqual(Expected[Row["app"]][1], Row["hs_input_chars"])
			AssertEqual(Expected[Row["app"]][2], Row["hs_chars"])
			AssertEqual(1, Row["hs_triggers"])
		}
	} finally {
		Keystats._device_id_lit := SavedDevice
		Keystats.device_id := SavedDeviceId
	}
}

_KLRHU_UnsupportedDeclaration(Db, Unit) {
	_KLRDC_EnsureSharedDir()
	AssertTrue(KLR_LoadSchema(Db))
	AssertTrue(KLR_EnsureTypingProjectionTable(Db))
	AssertTrue(SQLite_Exec(Db, "INSERT INTO meta(key,value) VALUES('hotstring_count_unit:device'," . SQLite_Q(Unit) . ");"))
	AssertFalse(KLR_RebuildAggregates(Db), "unknown declared units must fail before publishing guessed metrics")
}

Test("hotstring units: marked Windows and unmarked scalar devices coexist (hotstring-count-units)",
	_SQLRD_WithDatabase.Bind(_KLRHU_MixedDevices))
Test("hotstring units: triggers a vault sealed count as the same triggers in clear (vault-history)",
	_SQLRD_WithDatabase.Bind(_KLRHU_SealedTriggers))
Test("hotstring units: first declaration refreshes historical days (hotstring-count-units)",
	_KLRDC_CheckTeardown.Bind(_KLRHU_FirstDeclarationRefreshesHistory))
Test("hotstring units: writer receipts preserve native Unicode counts (hotstring-count-units)",
	_SQLRD_WithDatabase.Bind(_KLRHU_WriterRoundTrip))
Test("hotstring units: failed recount preserves the durable image (hotstring-count-units)",
	_KLRDC_CheckTeardown.Bind(_KLRHU_RecountFailurePreservesImage))
for Unit in ["unsupported", "UTF16"]
	Test("hotstring units: unsupported declaration " . Unit . " refuses aggregation (hotstring-count-units)",
		_SQLRD_WithDatabase.Bind(_KLRHU_UnsupportedDeclaration.Bind(, Unit)))
