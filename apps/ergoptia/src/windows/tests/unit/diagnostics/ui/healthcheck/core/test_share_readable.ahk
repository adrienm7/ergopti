; tests/unit/diagnostics/ui/healthcheck/core/test_share_readable.ahk

; ==============================================================================
; MODULE: Readable Diagnostics Report
; DESCRIPTION:
; The English text a user pastes into a bug report: its number and unit
; formats, group order, fenced groups, unknown and empty cases, and the version
; and system the issue form shows.
; ==============================================================================

#Requires AutoHotkey v2.0

; A schema whose English labels are the key itself, so every line is pinned.
_HCRR_Schema(Order) {
	Keys := ["value.yes", "value.no", "value.unknown", "value.none", "export.recent_errors_read",
		"recent_source.ring", "export.recognised_error", "export.recent_errors_unrecognised", "export.detailed_log_off",
		"section.issues", "export.checks", "permission.p1", "section.permissions", "config_file.config",
		"config_state.ok", "section.configuration_files", "export.driver", "export.generated", "export.schema",
		"export.details", "export.extensive", "export.day_log", "export.report", "export.characters",
		"export.items", "export.changed_settings", "section.system", "field.warn_count", "field.os", "field.on",
		"field.size", "field.mac", "field.gone", "section.versions"]
	Strings := Map()
	for Key in Keys
		Strings["healthcheck." . Key] := Key
	return Map("export_strings", Strings, "share_policy", Map("report_order", Order), "sections", [
		Map("id", "issues", "fields", [Map("id", "warn_count", "type", "count")]),
		Map("id", "system", "fields", [Map("id", "os", "type", "text"), Map("id", "on", "type", "bool"),
			Map("id", "size", "type", "bytes"), Map("id", "mac", "platforms", ["macos"]),
			Map("id", "gone", "platforms", ["windows"])]),
		Map("id", "versions", "fields", [])
	])
}

_HCRR_Safe(Extra*) {
	Safe := Map("driver", "windows")
	Loop Extra.Length // 2
		Safe[Extra[A_Index * 2 - 1]] := Extra[A_Index * 2]
	return Safe
}

_HCRR_Text(Order, Safe) {
	return _HCShare_Readable(Safe, _HCRR_Schema(Order))
}

_HCRR_Formats() {
	Schema := _HCRR_Schema([])
	AssertEqual("7", _HCShare_Number(7))
	AssertEqual("7", _HCShare_Number(7.0))
	AssertEqual("0", _HCShare_Number(-0.0), "a zero has no sign")
	AssertEqual("7.5", _HCShare_Number(7.5))
	AssertEqual("7.25", _HCShare_Number(7.254))
	AssertEqual("7.1", _HCShare_Number(7.104))
	AssertEqual("8", _HCShare_Number(7.999))
	AssertEqual("value.yes", _HCShare_FieldText(Schema, 1, "bool"))
	AssertEqual("value.no", _HCShare_FieldText(Schema, 0, "bool"))
	AssertEqual("1 MB", _HCShare_FieldText(Schema, 524288, "bytes"), "half a megabyte rounds up")
	AssertEqual("0 MB", _HCShare_FieldText(Schema, 524287, "bytes"))
	AssertEqual("3 MB", _HCShare_FieldText(Schema, 3 * 1048576, "bytes"))
	AssertEqual("5 %", _HCShare_FieldText(Schema, 5, "percent"))
	AssertEqual("5 s", _HCShare_FieldText(Schema, 5, "seconds"))
	AssertEqual("5 ms", _HCShare_FieldText(Schema, 5, "ms"))
	AssertEqual("5", _HCShare_FieldText(Schema, 5, "count"))
	AssertEqual("abc", _HCShare_FieldText(Schema, "abc", "bytes"), "a text is shown as is")
}
Test("diagnostics report: numbers, sizes, durations and booleans are formatted (healthcheck-report-formats)",
	_HCRR_Formats)

_HCRR_Helpers() {
	AssertEqual("", _HCShare_Facts(Map(), ["a"]))
	AssertEqual(" (a=1.5, b=x)", _HCShare_Facts(Map("a", 1.5, "b", "x", "c", 1), ["a", "b", "missing"]))
	AssertTrue(_HCShare_Lists(["a", "b"], "b"))
	AssertFalse(_HCShare_Lists(["a"], "c"))
	Out := []
	_HCShare_Group(Out, "T", [])
	AssertEqual(0, Out.Length, "an empty group has no heading")
	_HCShare_Group(Out, "T", ["l"])
	AssertEqual("## T|l|", _HC_Join(Out, "|"))
	Out := []
	_HCShare_Group(Out, "T", ["l"], true)
	AssertEqual("## T|" . Chr(96) . Chr(96) . Chr(96) . "|l|" . Chr(96) . Chr(96) . Chr(96) . "|", _HC_Join(Out, "|"))
	AssertEqual("Windows", _HCShare_OsName("windows"))
	AssertEqual("macOS", _HCShare_OsName("macos"))
	AssertEqual("Linux", _HCShare_OsName("linux"))
	AssertEqual("beos", _HCShare_OsName("beos"))
	Keys := _HCShare_SortedKeys(Map("b", 1, "B", 1, "a", 1))
	AssertEqual("B,a,b", _HC_Join(Keys, ","), "sorted by code unit")
	AssertEqual(0, _HCShare_SortedKeys(Map()).Length)
	for Bad in [Map(), Map("export_strings", "x"), Map("export_strings", Map("k", "")),
		Map("export_strings", Map("k", 1))]
		AssertThrows(_HCShare_English.Bind(Bad, "k"))
	AssertEqual("v", _HCShare_English(Map("export_strings", Map("k", "v")), "k"))
}
Test("diagnostics report: facts, groups, names and labels (healthcheck-report-helpers)", _HCRR_Helpers)

_HCRR_Sections() {
	System := Map("os", "Win", "on", 1, "size", 1048576, "mac", "m", "gone", ["x"], "undeclared", "u")
	Text := _HCRR_Text(["system", "versions"], _HCRR_Safe("sections", Map("system", System)))
	AssertEqual("## section.system`nfield.os: Win`nfield.on: value.yes`nfield.size: 1 MB`n", Text)
	AssertEqual("", _HCRR_Text(["versions"], _HCRR_Safe()), "an absent section has no group")
	System["os"] := Map(), System.Delete("on"), System.Delete("size"), System["gone"] := "g"
	AssertEqual("## section.system`nfield.gone: g`n",
		_HCRR_Text(["system"], _HCRR_Safe("sections", Map("system", System))))
	AssertThrows(() => _HCRR_Text(["invented"], _HCRR_Safe()))
}
Test("diagnostics report: a section lists its own driver's scalar fields (healthcheck-report-sections)",
	_HCRR_Sections)

_HCRR_Issues() {
	Facts := Map("observed", 1, "source", "ring", "examined_entries", 3, "excluded_entries", 2, "events",
		[Map("entry_index", 1, "code", "pong", "sequence", 4, "held_ms", 2)])
	Safe := _HCRR_Safe("sections", Map("issues", Map("warn_count", 2, "recent_error_facts", Facts),
		"developer", Map("detailed_log", 0)))
	AssertEqual("## section.issues`nfield.warn_count: 2`n"
		. "export.recent_errors_read: 3 (recent_source.ring)`n"
		. "export.recognised_error: pong (held_ms=2, sequence=4)`n"
		. "export.recent_errors_unrecognised: 2`n"
		. "export.detailed_log_off`n", _HCRR_Text(["issues"], Safe))
	Facts["observed"] := 0, Facts["events"] := []
	Safe["sections"]["developer"]["detailed_log"] := 1
	AssertEqual("## section.issues`nfield.warn_count: 2`nexport.recent_errors_read: value.unknown`n",
		_HCRR_Text(["issues"], Safe), "an unread source is no count and names nothing unrecognized")
	Facts["observed"] := 1, Facts["excluded_entries"] := 0, Facts["examined_entries"] := 0
	Safe["sections"].Delete("developer")
	AssertEqual("## section.issues`nfield.warn_count: 2`nexport.recent_errors_read: 0 (recent_source.ring)`n",
		_HCRR_Text(["issues"], Safe))
	Safe["sections"]["issues"].Delete("recent_error_facts")
	AssertEqual("## section.issues`nfield.warn_count: 2`n", _HCRR_Text(["issues"], Safe))
}
Test("diagnostics report: recent errors, recognized codes and the DEBUG hint (healthcheck-report-issues)",
	_HCRR_Issues)

_HCRR_Checks() {
	Fence := Chr(96) . Chr(96) . Chr(96)
	Safe := _HCRR_Safe("probes", Map("b", Map("state", "ok", "cleanup", "settled", "ms", 5),
		"a", Map("state", "error", "cleanup", "pending", "detail", "d", "native_status", 2)),
		"page_check_observations", Map("results", Map("z", Map("state", "not_run", "reason", "r"),
		"c", Map("state", "ok", "ms", 1))), "retired_probes", [1, 2])
	AssertEqual("## export.checks`n" . Fence . "`n"
		. "a: error (detail=d, cleanup=pending, native_status=2)`n"
		. "b: ok (ms=5)`n"
		. "page.c: ok (ms=1)`n"
		. "page.z: not_run (reason=r)`n"
		. "retired_runs: 2`n" . Fence . "`n", _HCRR_Text(["checks"], Safe))
	AssertEqual("", _HCRR_Text(["checks"], _HCRR_Safe("retired_probes", [])))
	Items := [Map("id", "p1", "state", "granted")]
	AssertEqual("## section.permissions`npermission.p1: granted`n",
		_HCRR_Text(["permissions"], _HCRR_Safe("sections", Map("permissions", Map("items", Items)))))
	Files := [Map("id", "config", "state", "ok")]
	AssertEqual("## section.configuration_files`nconfig_file.config: config_state.ok`n",
		_HCRR_Text(["configuration_files"], _HCRR_Safe("sections", Map("configuration_files", Map("items", Files)))))
}
Test("diagnostics report: probes, page checks, permissions and files (healthcheck-report-checks)", _HCRR_Checks)

_HCRR_Header() {
	Safe := _HCRR_Safe("generated_at", "G", "schema_version", 2, "detailed", 1, "extensive", 0,
		"day_log_attachment", Map("included", 1, "bytes", 10, "lines", 2))
	AssertEqual("## export.report`nexport.driver: Windows`nexport.generated: G`nexport.schema: 2`n"
		. "export.details: value.yes`nexport.extensive: value.no`n"
		. "export.day_log: value.yes (bytes=10, lines=2)`n", _HCRR_Text(["report"], Safe))
	AssertEqual("## export.report`nexport.driver: Linux`n",
		_HCRR_Text(["report"], Map("driver", "linux", "day_log_attachment", Map("bytes", 1))))
}
Test("diagnostics report: the header names what the report holds (healthcheck-report-header)", _HCRR_Header)

_HCRR_Configuration() {
	Fence := Chr(96) . Chr(96) . Chr(96)
	Rows := [Map("setting", "a", "type", "text", "value", "4"), Map("setting", "b", "type", "list", "value", "2"),
		Map("setting", "c", "type", "boolean", "value", "true")]
	Safe := _HCRR_Safe("sections", Map("configuration", Map("items", Rows)),
		"probes", Map("configuration", Map("state", "ok")))
	AssertEqual("## export.changed_settings`n" . Fence . "`na = 4 export.characters`nb = 2 export.items`nc = true`n"
		. Fence . "`n", _HCRR_Text(["configuration"], Safe))
	Safe["probes"]["configuration"]["state"] := "pending"
	AssertEqual("## export.changed_settings`nvalue.unknown`n`n## export.report`nexport.driver: Windows`n",
		_HCRR_Text(["configuration", "report"], Safe), "a pending collection never claims no change")
	AssertEqual("## export.changed_settings`nvalue.none`n`n## export.report`nexport.driver: Windows`n",
		_HCRR_Text(["configuration", "report"], _HCRR_Safe()))
}
Test("diagnostics report: changed settings are listed, unknown or none (healthcheck-report-configuration)",
	_HCRR_Configuration)

_HCRR_FormVersion() {
	Snapshot(Version, Commit) => Map("sections", Map("versions", Map("ergopti_version", Version, "commit", Commit)))
	Safe(Values*) => Map("sections", Map("versions", Map(Values*)))
	AssertEqual("9.9", _HCShare_FormVersion(Safe("ergopti_version", "9.9"), 0))
	AssertEqual("dev source abc1234", _HCShare_FormVersion(Safe("commit", "abc1234"), Snapshot("local", "x")))
	AssertEqual("dev source abc1234", _HCShare_FormVersion(Safe("commit", "abc1234"), Snapshot("", "abc1234 (git)")))
	AssertEqual("dev source", _HCShare_FormVersion(Safe(), Snapshot("local", "")))
	AssertEqual("unknown", _HCShare_FormVersion(Safe("commit", "abc1234"), Snapshot("", "abc1234 (build)")))
	AssertEqual("unknown", _HCShare_FormVersion(Safe(), Snapshot("", "(git) later")))
	AssertEqual("unknown", _HCShare_FormVersion(Safe(), "x"))
	AssertEqual("unknown", _HCShare_FormVersion(Safe(), Map("sections", "x")))
}
Test("diagnostics report: the form version names a source run by its commit (healthcheck-form-version)",
	_HCRR_FormVersion)

_HCRR_FormOs() {
	Safe(System, Hardware := Map()) => Map("driver", "linux", "sections", Map("system", System, "hardware", Hardware))
	AssertEqual("Ubuntu (gnome, Wayland, x86_64)", _HCShare_FormOs(Safe(Map("os", "Ubuntu", "desktop", "gnome",
		"display_server", "wayland"), Map("arch", "x86_64"))))
	AssertEqual("Ubuntu (X11)", _HCShare_FormOs(Safe(Map("os", "Ubuntu", "display_server", "x11"),
		Map("arch", "unknown"))))
	AssertEqual("Ubuntu", _HCShare_FormOs(Safe(Map("os", "Ubuntu", "display_server", "unknown"))))
	AssertEqual("Linux (version unknown)", _HCShare_FormOs(Safe(Map())))
}
Test("diagnostics report: the form system lists desktop, session and architecture (healthcheck-form-os)",
	_HCRR_FormOs)

_HCRR_Document() {
	Schema := HealthCheck_Config()["schema"]
	Snapshot := Map("schema_version", 2, "driver", "windows", "generated_at", "2026-01-02T03:04:05Z",
		"sections", Map("versions", Map("ergopti_version", "3.1.0", "commit", "abcdef1 (git)")))
	Document := HealthCheck_ShareDocument(Snapshot, Schema)
	AssertEqual(Schema["report"]["name_prefix"] . "windows-2026-01-02T03_04_05Z" . Schema["report"]["name_suffix"],
		Document["name"])
	AssertContains(Document["summary"], "`nDriver: windows`nVersion: 3.1.0`nCommit: abcdef1`nDriver suites: NOT_RUN")
	Snapshot.Delete("generated_at"), Snapshot["sections"] := Map()
	Bare := HealthCheck_ShareDocument(Snapshot, Schema)
	AssertEqual(Schema["report"]["name_prefix"] . "windows-unknown" . Schema["report"]["name_suffix"], Bare["name"])
	AssertContains(Bare["summary"], "`nVersion: unknown`nCommit: unknown`n")
	AssertEqual(Schema["export_strings"][Schema["share_policy"]["truncated_note_key"]], Bare["notes"]["diagnostics"])
	AssertEqual(Schema["export_strings"][Schema["share_policy"]["full_report_cut_note_key"]],
		Bare["notes"]["full_report"])
	AssertContains(Bare["text"], Bare["fields"]["diagnostics"] . "`n" . Chr(96) . Chr(96) . Chr(96) . "json`n{")
	AssertEqual("`n" . Chr(96) . Chr(96) . Chr(96) . "`n", SubStr(Bare["text"], -5))
}
Test("diagnostics report: the document's name, summary and notes (healthcheck-report-document)", _HCRR_Document)
