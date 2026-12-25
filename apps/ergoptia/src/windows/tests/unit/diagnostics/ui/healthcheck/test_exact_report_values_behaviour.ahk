; tests/unit/diagnostics/ui/healthcheck/test_exact_report_values_behaviour.ahk

; ==============================================================================
; MODULE: Exact Report Values Behaviour Tests (Windows)
; DESCRIPTION:
; A file name, version, digest or date that ends with a line break is not that
; value. PCRE's $ also matches before a final line feed, so the diagnostics'
; rules must match the very end of the value (trailing-newline-2026-12-24): a
; report line may never be opened by a value it was meant to hold.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Exact values =======
; ===============================
; ===============================

_HXV_FileName() {
	Schema := _HCAB_Corpus()["schema"], Rules := Schema["report"]
	AssertTrue(_HCActions_ValidName(Rules["name_prefix"] . "a" . Rules["name_suffix"], Rules))
	AssertFalse(_HCActions_ValidName(Rules["name_prefix"] . "a`n" . Rules["name_suffix"], Rules), "a line break before the suffix")
}
Test("exact report values: a report file name holds no line break (trailing-newline-2026-12-24)", _HXV_FileName)

_HXV_Shared() {
	for Kind, Value in Map("commit", "abc1234", "version", "2.1.0", "hash", "abcdef0", "utc", "2026-12-24T10:00:00Z") {
		AssertEqual(Value, _HCShare_Project(Value, Map("kind", Kind), &Present), Kind)
		_HCShare_Project(Value . "`n", Map("kind", Kind), &Present)
		AssertFalse(Present, "a " . Kind . " with a line break is not shared")
	}
	for Kind, Value in Map("enum", "on", "text", "3", "number", "1.5") {
		AssertTrue(_HCShare_SettingRow(Map("setting", "a.b", "type", Kind, "value", Value)) is Map, Kind)
		AssertEqual(0, _HCShare_SettingRow(Map("setting", "a.b", "type", Kind, "value", Value . "`n")), Kind)
	}
	AssertEqual(0, _HCShare_SettingRow(Map("setting", "a.b`n", "type", "text", "value", "3")), "a setting's name")
}
Test("exact report values: a shared value holds no line break (trailing-newline-2026-12-24)", _HXV_Shared)

_HXV_Reports() {
	AssertEqual("2026-12-24T10-00-00Z", _CrashReport_Stem("2026-12-24T10:00:00Z"))
	AssertThrows(() => _CrashReport_Stem("2026-12-24T10:00:00Z`n"), "a crash report's timestamp is its file name")
	AssertEqual(0, _CrashReport_ParseName("2026-12-24T10-00-00Z.json`n"))
	AssertThrows(() => LogExport_ArchiveName("20261224100000`n"), "an archive's stamp")
	Build := Format("{:040}", 0)
	AssertEqual("", DiagSnapshot_BuildCommit(Build)["error"])
	Assert(DiagSnapshot_BuildCommit(Build . "`n")["error"] != "", "a build stamp is exactly a commit id")
}
Test("exact report values: a report, archive or build name holds no line break (trailing-newline-2026-12-24)", _HXV_Reports)
