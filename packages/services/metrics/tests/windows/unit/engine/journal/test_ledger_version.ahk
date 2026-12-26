; tests/unit/metrics/engine/journal/test_ledger_version.ahk

; ==============================================================================
; MODULE: Ledger Version Tests
; DESCRIPTION:
; The version a metrics ledger states and the ones this app refuses, as
; _shared/tests/lua/metrics/ledger_version_contract.lua pins them for macOS and
; Linux; then a real store where one device runs a newer app. Its ledger used to
; fail the replay, and the dashboards of every device with it.
; ==============================================================================

#Requires AutoHotkey v2.0

_KLV_Header(Version) {
	return "-- ergopti metrics — device dev-two — schema_version " . Version . "`n"
}

_KLV_ReadsTheHeader() {
	AssertEqual(12, KL_LedgerVersionOf(_KLV_Header(12)))
	AssertEqual(12, KL_LedgerVersionOf(Chr(0xFEFF) . StrReplace(_KLV_Header(12), "`n", "`r`n")))
	AssertEqual(1, KL_LedgerVersionOf(""))
	AssertEqual(1, KL_LedgerVersionOf("PRAGMA foreign_keys = OFF;`n"))
	AssertEqual(1, KL_LedgerVersionOf("PRAGMA foreign_keys = OFF;`n" . _KLV_Header(12)),
		"a typed text that looks like a header is on another line")
}
Test("ledger version: the header is read with a mark, a CR or no version (ledger-version-read)", _KLV_ReadsTheHeader)

_KLV_NewerSibling() {
	_KLRDC_EnsureSharedDir()
	_KLRDC_Reset()
	try {
		_KLRDC_WriteLedger(_KLRDC_Header() . _KLRDC_TypingBatch(1,
			"2026-01-01 10:00:00.000", "2026-01-01", "fixture.exe", ["a", "b"]))
		Sibling := _KLRDC_Root() . "by_device\dev-two\data.sql"
		DirCreate(_KLRDC_Root() . "by_device\dev-two")
		Rows := "`nBEGIN TRANSACTION;`nINSERT OR IGNORE INTO events_later (device_id, id) VALUES ('dev-two', 1);`nCOMMIT;`n"
		FileAppend(_KLV_Header(LEDGER_VERSION + 1) . Rows, Sibling, "UTF-8-RAW")
		Before := FileRead(Sibling, "UTF-8-RAW")
		Db := KLR_BuildDatabase(_KLRDC_Root())
		AssertTrue(Db != 0, "one newer device must not empty the dashboards of the others")
		AssertEqual(2, SQLite_Query(Db, "SELECT chars FROM agg_app_day;")[1]["chars"])
		AssertEqual(1, KLR_ListLedgerPaths(_KLRDC_Root()).Length)
		AssertEqual(Before, FileRead(Sibling, "UTF-8-RAW"))
		; The same device once this app reads its version.
		FSDelete(Sibling)
		FileAppend(_KLV_Header(LEDGER_VERSION) . StrReplace(_KLRDC_TypingBatch(2,
			"2026-01-01 11:00:00.000", "2026-01-01", "fixture.exe", ["c"]), "dev-one", "dev-two"), Sibling, "UTF-8-RAW")
		AssertEqual(2, SQLite_Query(KLR_BuildDatabase(_KLRDC_Root()),
			"SELECT COUNT(*) AS n FROM events_typing;")[1]["n"])
	} finally _KLRDC_Cleanup()
}
Test("ledger version: a newer sibling is left out and the others still show (ledger-version-foreign)",
	_KLRDC_CheckTeardown.Bind(_KLV_NewerSibling))

_KLV_NewerLocal() {
	_KLRDC_EnsureSharedDir()
	_KLRDC_Reset()
	Saved := Map()
	for Name in ["data_sql_path", "data_sql_receipt"]
		if Keystats.HasOwnProp(Name)
			Saved[Name] := Keystats.%Name%
	try {
		_KLRDC_WriteLedger(_KLV_Header(LEDGER_VERSION + 1))
		Keystats.data_sql_path := _KLRDC_LedgerPath()
		Keystats.data_sql_receipt := 0
		AssertFalse(KL_AdmitExistingDataSql(), "rows of an older version must not follow newer ones")
		AssertEqual(_KLV_Header(LEDGER_VERSION + 1), FileRead(_KLRDC_LedgerPath(), "UTF-8-RAW"))
		_KLRDC_WriteLedger(_KLV_Header(LEDGER_VERSION))
		AssertTrue(KL_AdmitExistingDataSql())
	} finally {
		for Name, Value in Saved
			Keystats.%Name% := Value
		_KLRDC_Cleanup()
	}
}
Test("ledger version: this device's newer ledger is not extended (ledger-version-local)",
	_KLRDC_CheckTeardown.Bind(_KLV_NewerLocal))
