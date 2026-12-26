; tests/unit/diagnostics/ui/healthcheck/core/test_actions_bounds.ahk

; ==============================================================================
; MODULE: Page Action Limits
; DESCRIPTION:
; The limits the shared vectors do not reach: UTF-8 byte budgets, file names,
; flags, applicable path ids and the export sequence of a page message.
; ==============================================================================

#Requires AutoHotkey v2.0

_HCAB_Report() {
	return Map("name_prefix", "r-", "name_suffix", ".md", "name_max_length", 10)
}

_HCAB_Texts() {
	AssertTrue(_HCActions_BoundedText("abc", 3))
	AssertFalse(_HCActions_BoundedText("abcd", 3))
	AssertTrue(_HCActions_BoundedText(Chr(0xE9), 2))
	AssertFalse(_HCActions_BoundedText(Chr(0xE9), 1), "the budget counts bytes")
	AssertFalse(_HCActions_BoundedText("", 3))
	AssertFalse(_HCActions_BoundedText(3, 3))
	Report := _HCAB_Report()
	AssertTrue(_HCActions_ValidName("r-a.md", Report))
	AssertTrue(_HCActions_ValidName("r-abcde.md", Report), "exactly the maximum")
	AssertFalse(_HCActions_ValidName("r-abcdef.md", Report))
	AssertFalse(_HCActions_ValidName("r-.md", Report), "a name needs a body")
	for Bad in ["R-a.md", "r-a.MD", "x-a.md", "r-a.txt", "r-a/b.md", "r-a b.md"]
		AssertFalse(_HCActions_ValidName(Bad, Report), Bad)
	AssertTrue(_HCActions_ValidName("r-A.0_-.md", Report))
	AssertFalse(_HCActions_ValidName(5, Report))
	AssertEqual(0, _HCActions_Flag(Map(), "k"))
	AssertEqual(1, _HCActions_Flag(Map("k", 1), "k"))
	AssertEqual(0, _HCActions_Flag(Map("k", 0), "k"))
	for Bad in [2, -1, "1", 1.0]
		AssertEqual(-1, _HCActions_Flag(Map("k", Bad), "k"), String(Bad))
	AssertEqual("why", _HCActions_Refuse("why")["reason"])
}
Test("diagnostics actions: text, name and flag limits (healthcheck-action-limits)", _HCAB_Texts)

_HCAB_PathIds() {
	Schema := Map("sections", [
		Map("fields", [Map("id", "a", "type", "path"), Map("id", "t", "type", "text"),
			Map("id", "w", "type", "path", "platforms", ["windows", "linux"]),
			Map("id", "m", "type", "path", "platforms", ["macos"])]),
		Map("id", "nofields")])
	Ids := _HCActions_PathIds(Schema, "windows")
	AssertEqual(2, Ids.Count)
	AssertTrue(Ids.Has("a") && Ids.Has("w"))
	AssertTrue(_HCActions_PathIds(Schema, "macos").Has("m"))
	AssertEqual(0, _HCActions_PathIds(Map(), "windows").Count)
}
Test("diagnostics actions: only the driver's path fields are openable (healthcheck-action-paths)", _HCAB_PathIds)

_HCAB_Ask(Message, Driver := "windows") {
	Schema := HealthCheck_Config()["schema"]
	Result := HealthCheck_ValidateAction(Message, Map("schema", Schema,
		"templates", HealthCheck_Config()["templates"], "driver", Driver))
	return Result.Has("reason") ? Result["reason"] : "ok"
}

_HCAB_Export(Extra*) {
	Message := Map("action", "export_snapshot", "export_sequence", 1)
	Loop Extra.Length // 2
		Message[Extra[A_Index * 2 - 1]] := Extra[A_Index * 2]
	return _HCAB_Ask(Message)
}

_HCAB_Checks() {
	Results := Map()
	for Spec in HealthCheck_Config()["schema"]["diagnostic_checks"]["items"] {
		Row := Map("scope", Spec["scope"])
		if Spec.Has("reason")
			Row["state"] := "not_run", Row["reason"] := Spec["reason"]
		else
			Row["state"] := "ok", Row["ms"] := 1
		Results[Spec["id"]] := Row
	}
	return Results
}

_HCAB_Sequence() {
	Max := HealthCheck_Config()["schema"]["report"]["export_sequence_max"]
	AssertEqual("ok", _HCAB_Export("export_sequence", Max))
	for Bad in [0, -1, Max + 1, "1", 1.5]
		AssertEqual("bad_export_sequence", _HCAB_Export("export_sequence", Bad), String(Bad))
	AssertEqual("bad_day_log", _HCAB_Export("day_log", 2))
	AssertEqual("bad_page_checks", _HCAB_Export("page_checks", Map()))
	Checks := _HCAB_Checks()
	Identity(At, Revision) => _HCAB_Export("page_checks", Checks, "generated_at", At, "snapshot_revision", Revision)
	Forty := "1234567890123456789012345678901234567890"
	AssertEqual("ok", Identity(Forty, 1))
	AssertEqual("ok", Identity("t", Max))
	AssertEqual("bad_snapshot_identity", Identity(Forty . "1", 1))
	AssertEqual("bad_snapshot_identity", Identity("", 1))
	for Bad in [0, -1, Max + 1, "1"]
		AssertEqual("bad_snapshot_identity", Identity("t", Bad), String(Bad))
}
Test("diagnostics actions: the export sequence and report identity are bounded (healthcheck-action-export)",
	_HCAB_Sequence)

_HCAB_Shapes() {
	for Action in ["collect_windows", "collection_cancel", "collection_guided", "collection_skip", "collection_open"] {
		AssertEqual("ok", _HCAB_Ask(Map("action", Action)), Action)
		AssertEqual("unknown_action", _HCAB_Ask(Map("action", Action), "linux"), Action)
		AssertEqual("unknown_action", _HCAB_Ask(Map("action", Action, "x", 1)), Action)
	}
	AssertEqual("unknown_action", _HCAB_Ask(Map("action", "Copy", "text", "a")), "names are case-sensitive")
	AssertEqual("unknown_action", _HCAB_Ask(Map()))
	AssertEqual("unknown_action", _HCAB_Ask(Map("action", 3)))
	AssertEqual("not_a_message", _HCAB_Ask("copy"))
	AssertEqual("ok", _HCAB_Ask(Map("action", "day_log", "enabled", 0)))
	AssertEqual("bad_enabled", _HCAB_Ask(Map("action", "day_log", "enabled", 2)))
	AssertEqual("bad_enabled", _HCAB_Ask(Map("action", "day_log", "enabled", 1, "x", 1)))
	AssertEqual("bad_detailed", _HCAB_Ask(Map("action", "refresh", "detailed", 2)))
	AssertEqual("bad_extensive", _HCAB_Ask(Map("action", "refresh", "extensive", "1")))
	Refresh := HealthCheck_ValidateAction(Map("action", "refresh", "detailed", 1),
		Map("schema", HealthCheck_Config()["schema"], "driver", "windows"))["action"]
	AssertEqual(1, Refresh["detailed"])
	AssertEqual(0, Refresh["extensive"])
}
Test("diagnostics actions: each message has its exact shape (healthcheck-action-shapes)", _HCAB_Shapes)
