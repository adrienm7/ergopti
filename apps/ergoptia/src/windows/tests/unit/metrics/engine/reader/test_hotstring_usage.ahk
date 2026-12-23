; tests/unit/metrics/engine/reader/test_hotstring_usage.ahk

; ==============================================================================
; MODULE: Hotstring Usage Tests
; DESCRIPTION: Replays the shared hotstring_usage_vectors.json on the Windows twins
; of the family rule and the usage counter, as both Lua suites do, then counts a
; real database under a real vault, as the detached worker and the driver do.
; ==============================================================================

_KHU_Vectors() {
	return JsonParse(FileRead(A_ScriptDir . "\..\..\_shared\tests\corpus\metrics\hotstring_usage_vectors.json", "UTF-8"))
}

; Opens a trigger as a vault opens its envelopes.
_KHU_Open(Stored, Quiet) {
	AssertTrue(Quiet, "a read of many rows logs no line per unreadable row")
	if InStr(Stored, "broken:") = 1
		return ""
	return InStr(Stored, "sealed:") = 1 ? SubStr(Stored, StrLen("sealed:") + 1) : Stored
}

_KHU_Families() {
	for Vector in _KHU_Vectors()["families"] {
		AssertEqual(Vector["family"], KL_HotstringFamily(Vector["group"]), Vector["group"])
		AssertEqual(Vector["family"], KL_HotstringFamily(Vector["family"]), "a stored family reads as itself")
	}
}
Test("Hotstring usage: every corpus group has its shared family (hotstring-ranking)", _KHU_Families)

_KHU_Counts() {
	for Vector in _KHU_Vectors()["usage"] {
		Counter := KLHotstringUsage(_KHU_Open)
		for Row in Vector["rows"]
			Counter.Add(Row["trigger"], Row["group"], Row.Get("saved", ""))
		Usage := Counter.Result()
		Expected := Vector["expected"]
		AssertEqual(Expected["unreadable"], Usage["unreadable"], Vector["name"])
		AssertEqual(Expected["rows"].Length, Usage["rows"].Length, Vector["name"])
		for Index, Row in Expected["rows"] {
			for Field, Value in Row
				AssertEqual(Value, Usage["rows"][Index][Field], Vector["name"] . ": " . Field)
		}
	}
}
Test("Hotstring usage: every corpus count is the shared one (hotstring-ranking)", _KHU_Counts)

_KHU_Row(Id, Day, App, Kind, Trigger, Group, Saved) {
	return "INSERT INTO events_hotstring(device_id,id,ts,date,app,kind,trigger,replacement,h_type,net_saved_chars) VALUES('dev',"
		. Id . "," . SQLite_Q(Day . " 10:00:00.000") . "," . SQLite_Q(Day) . "," . SQLite_Q(App) . "," . SQLite_Q(Kind)
		. "," . SQLite_Q(Trigger) . ",'x'," . SQLite_Q(Group) . "," . Saved . ");"
}

_KHU_Database(Db, Seal) {
	_KLRDC_EnsureSharedDir()
	AssertTrue(KLR_LoadSchema(Db))
	AssertTrue(SQLite_Exec(Db, _KHU_Row(1, "2026-01-01", "editor", "fired", Seal("tel"), "magickey", 9)
		. _KHU_Row(2, "2026-01-02", "editor", "fired", Seal("tel"), "magickey", 9)
		. _KHU_Row(3, "2026-01-02", "Unknown", "fired", Seal("adr"), "Clients secrets", 20)
		. _KHU_Row(4, "2026-01-02", "browser", "fired", Seal("other"), "magickey", 1)
		. _KHU_Row(5, "2026-01-02", "editor", "suggested", Seal("offered"), "magickey", 1)
		. _KHU_Row(6, "2026-01-03", "editor", "fired", Seal("late"), "magickey", 1)))
}

; Every row of a usage as "trigger/family/uses/saved".
_KHU_Text(Json) {
	Text := ""
	for Row in KL_JsonDecode(Json)["rows"]
		Text .= Row["trigger"] . "/" . Row["family"] . "/" . Row["uses"] . "/" . Row["saved_chars"] . " "
	return Trim(Text)
}

_KHU_SealedStage(Db) {
	_KLT_With((Root) => _KHU_SealedStageIn(Db))
}
_KHU_SealedStageIn(Db) {
	KL_Vault_Create(&Reason)
	_KHU_Database(Db, (Text) => KL_Enc_Encrypt("dev", "1", Text))
	Stage := KLR_BuildHotstringUsageJson(Db, "2026-01-01", "2026-01-02", ["editor"])
	for Trigger in ["tel", "adr", "other", "offered", "late"]
		AssertFalse(InStr(Stage, '"' . Trigger . '"'), "the stage names no hotstring in clear: " . Trigger)
	AssertEqual("tel/magickey/2/18 adr/personal/1/20", _KHU_Text(KLR_OpenHotstringUsage(Stage)),
		"the range, the applications and the fired rows alone, the user's own group unnamed")
}
Test("Hotstring usage: the worker's stage is sealed and the driver opens it (hotstring-ranking)",
	_SQLRD_WithDatabase.Bind(_KHU_SealedStage))

_KHU_LockedVault(Db) {
	_KLT_With((Root) => _KHU_LockedVaultIn(Db))
}
_KHU_LockedVaultIn(Db) {
	global KL_VAULT_State
	KL_Vault_Create(&Reason)
	_KHU_Database(Db, (Text) => KL_Enc_Encrypt("dev", "1", Text))
	AssertTrue(SQLite_Exec(Db, _KHU_Row(7, "2026-01-01", "editor", "fired", "clear", "magickey", 2)))
	_KL_Vault_Lock("test")
	Usage := KL_JsonDecode(KLR_OpenHotstringUsage(KLR_BuildHotstringUsageJson(Db, "", "", ["editor"])))
	AssertEqual(4, Usage["unreadable"], "the sealed uses are counted, not ranked")
	AssertEqual(1, Usage["locked"])
	AssertEqual(1, Usage["rows"].Length)
	AssertEqual("clear", Usage["rows"][1]["trigger"], "a row stored before the vault still reads")
}
Test("Hotstring usage: a locked vault counts what it cannot open (hotstring-ranking)",
	_SQLRD_WithDatabase.Bind(_KHU_LockedVault))

_KHU_Pages(Db) {
	_KLRDC_EnsureSharedDir()
	AssertTrue(KLR_LoadSchema(Db))
	PageRows := TimingsGet("keystats", "hotstring_usage_page_rows")
	AssertTrue(SQLite_Exec(Db, "WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<" . (2 * PageRows + 1)
		. ") INSERT INTO events_hotstring(device_id,id,ts,date,app,kind,trigger,replacement,h_type,net_saved_chars)"
		. " SELECT 'dev',i,'2026-01-01 10:00:00.000','2026-01-01','editor','fired','ok','x','rolls',1 FROM n;"))
	AssertEqual("ok/rolls/" . (2 * PageRows + 1) . "/" . (2 * PageRows + 1),
		_KHU_Text(KLR_BuildHotstringUsageJson(Db, "", "", ["editor"])))
}
Test("Hotstring usage: every page of a long history is counted once (hotstring-ranking)",
	_SQLRD_WithDatabase.Bind(_KHU_Pages))

; The stored family names no group the user made, on every hotstring event.
_KHU_StoredFamily() {
	global _Stub_AppendLogRows
	_HFLP_WithRecordingSink(() => KL_LogHotstring("tel", "0102", "star", "", "Clients secrets"))
	AssertEqual("personal", _HFLP_OnlyRow()["h_type"], "a group the user made is stored as their own")
	_HFLP_WithRecordingSink(() => KL_LogHotstring("tel", "0102", "star", "", "distancesreduction"))
	AssertEqual("distances_reduction", _HFLP_OnlyRow()["h_type"], "the category wins over the star tag")
	_HFLP_WithRecordingSink(() => KL_LogHotstring("tel", "0102", "star"))
	AssertEqual("unknown", _HFLP_OnlyRow()["h_type"])
}
Test("Hotstring usage: a fired row stores its family, never a chosen name (hotstring-ranking)", _KHU_StoredFamily)
