; tests/unit/diagnostics/ui/healthcheck/test_diagnostics_snapshot_behaviour.ahk

; ==============================================================================
; MODULE: Diagnostics Snapshot Behaviour Tests
; DESCRIPTION:
; How the synchronous snapshot degrades, reports its budget and selections, and
; loads the shared documents it is checked against.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../fixtures/diagnostics_page_host.ahk





; ===============================
; ===============================
; ======= 1/ The Snapshot =======
; ===============================
; ===============================

_HCPW_Collectors(Page) {
	Timings := []
	AssertEqual("value", _HealthCheck_Collect("alpha", () => "value", "fallback", Timings))
	Refuse() {
		throw Error("fixture collector failure")
	}
	AssertEqual("fallback", _HealthCheck_Collect("beta", Refuse, "fallback", Timings))
	AssertTrue(_HCPW_HasLine(Page.Lines, "WARNING", "'beta' failed, field degraded: fixture collector failure"))
	AssertFalse(_HCPW_HasLine(Page.Lines, "WARNING", "'alpha'"))
	AssertEqual(2, Timings.Length, "a failed collector is timed too")
	AssertEqual("beta", Timings[2]["name"])
	AssertTrue(Timings[1]["ms"] >= 0 && Timings[1]["ms"] < 5000)
	Slow := [Map("name", "a", "ms", 1.24), Map("name", "b", "ms", 30), Map("name", "c", "ms", 7.04), Map("name", "d", "ms", 30)]
	AssertEqual("; slowest: b=30.0 ms, d=30.0 ms, c=7.0 ms", _HealthCheck_SlowestCollectors(Slow, 3), "slowest first, ties in run order")
	AssertEqual(4, Slow.Length, "the caller's timings are untouched")
	AssertEqual("; slowest: b=30.0 ms, d=30.0 ms, c=7.0 ms, a=1.2 ms", _HealthCheck_SlowestCollectors(Slow, 9))
	AssertEqual("", _HealthCheck_SlowestCollectors(Slow, 0))
	AssertEqual("", _HealthCheck_SlowestCollectors([], 3))
}
Test("diagnostics snapshot: a failed collector degrades alone and is timed (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_Collectors))

_HCPW_RunSelections(Page) {
	for Invalid in ["true", 2, -1, 1.0]
		AssertThrows(((Value) => HealthCheck_Run(false, Value)).Bind(Invalid), "the extensive selection is a boolean")
	Quick := HealthCheck_Run(), Full := HealthCheck_Run(true, true)
	AssertFalse(Quick["detailed"] || Quick["extensive"])
	AssertTrue(Full["detailed"] && Full["extensive"])
	AssertEqual("not_run", Quick["probes"]["github_api"]["state"])
	AssertEqual("opt_in_required", Quick["probes"]["github_api"]["reason"])
	AssertEqual("pending", Full["probes"]["github_api"]["state"])
	AssertEqual("pending", Quick["probes"]["configuration"]["state"], "a local probe needs no opt-in")
	Schema := HealthCheck_Config()["schema"]
	Saved := Schema["phase_a_budget_ms"]
	try {
		Schema["phase_a_budget_ms"] := 1000000
		Page.Lines.Length := 0
		HealthCheck_Run()
		AssertFalse(_HCPW_HasLine(Page.Lines, "INFO", "ms budget"), "a collection within its budget says nothing")
		Schema["phase_a_budget_ms"] := -1
		HealthCheck_Run()
		AssertTrue(_HCPW_HasLine(Page.Lines, "INFO", "over the -1 ms budget; slowest: "), "an overrun names its collectors")
	} finally Schema["phase_a_budget_ms"] := Saved
}
Test("diagnostics snapshot: the selections and the budget are reported (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_RunSelections))

_HCPW_RunDegrades(Page) {
	Refuse(*) {
		throw Error("fixture ai failure")
	}
	Snapshot := _HCPW_WithStubs([[_HealthCheck_Ai, Refuse], [_HealthCheck_Hardware, (*) => Map("invented", 1)]], () => HealthCheck_Run())
	AssertEqual(0, Snapshot["sections"]["ai"].Count, "a broken subsystem leaves an empty section")
	AssertTrue(Snapshot["sections"]["system"].Count > 0, "the other sections are still collected")
	AssertTrue(_HCPW_HasLine(Page.Lines, "ERROR", "does not declare: hardware.invented."), "an undeclared field is reported")
	Page.Lines.Length := 0
	HealthCheck_Run()
	AssertFalse(_HCPW_HasLine(Page.Lines, "ERROR", "does not declare"))
}
Test("diagnostics snapshot: one broken subsystem never loses the report (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_RunDegrades))

_HCPW_IssuesAndDeveloper(Page) {
	global _HealthCheckLastError, _HealthCheckWarnCount, _HealthCheckErrCount, LOGGER_MIN_LEVEL
	Saved := [_HealthCheckLastError, _HealthCheckWarnCount, _HealthCheckErrCount, LOGGER_MIN_LEVEL]
	try {
		_HealthCheckLastError := "", _HealthCheckWarnCount := 3, _HealthCheckErrCount := 8
		Recent := (*) => Map("entries", ["line"], "source", "file")
		Issues := _HCPW_WithStubs([[_HealthCheck_RecentIssues, Recent]], () => _HealthCheck_Issues())
		AssertEqual(3, Issues["warn_count"])
		AssertEqual(8, Issues["err_count"])
		AssertEqual("file", Issues["recent_source"])
		AssertEqual("line", Issues["recent"][1])
		AssertFalse(Issues.Has("last_error"), "no error yet is not an empty error")
		_HealthCheckLastError := "boom"
		Refuse(*) {
			throw Error("fixture read failure")
		}
		Issues := _HCPW_WithStubs([[_HealthCheck_RecentIssues, Refuse]], () => _HealthCheck_Issues())
		AssertEqual("boom", Issues["last_error"])
		AssertEqual("unavailable", Issues["recent_source"])
		AssertEqual(0, Issues["recent"].Length)
		LOGGER_MIN_LEVEL := "DEBUG"
		Developer := _HealthCheck_Developer()
		AssertEqual("DEBUG", Developer["log_level"])
		AssertEqual(1, Developer["detailed_log"])
		AssertEqual(LoggerRingBufferSnapshot().Length, Developer["ring_lines"])
		LOGGER_MIN_LEVEL := "ERROR"
		AssertEqual(0, _HealthCheck_Developer()["detailed_log"])
	} finally {
		_HealthCheckLastError := Saved[1], _HealthCheckWarnCount := Saved[2], _HealthCheckErrCount := Saved[3]
		LOGGER_MIN_LEVEL := Saved[4]
	}
}
Test("diagnostics snapshot: issues and the log level come from the session (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_IssuesAndDeveloper))

_HCPW_ModuleContract(Page) {
	Specs := (*) => Map("clipboard", ["CB_Read", "CB_Write"], "ghost", ["CB_Read", "_HCPW_NoSuchFunction"], "value", ["HC_WIDTH"])
	Check := _HCPW_WithStubs([[_HealthCheck_AdapterSpecs, Specs]], () => _HealthCheck_ModuleCheck())
	AssertEqual("clipboard", _HC_Join(Check["ok"], ","))
	AssertEqual("ghost (contract incomplete),value (contract incomplete)", _HC_Join(Check["failed"], ","),
		"a missing function and a name that is not a function both break the contract")
	AssertTrue(_HCPW_HasLine(Page.Lines, "WARNING", "'ghost' missing function '_HCPW_NoSuchFunction'"))
	AssertFalse(_HCPW_HasLine(Page.Lines, "WARNING", "'CB_Read'"))
}
Test("diagnostics snapshot: an incomplete adapter is named (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_ModuleContract))

_HCPW_Applicability(Page) {
	AssertTrue(_HealthCheck_Applies(Map()), "no platform list means every platform")
	AssertTrue(_HealthCheck_Applies(Map("platforms", ["macos", "windows"])))
	AssertFalse(_HealthCheck_Applies(Map("platforms", ["macos"])))
	AssertTrue(_HealthCheck_Applies(Map("platforms", ["macos"]), "macos"))
	AssertFalse(_HealthCheck_HasProbe(Map(), "windows"))
	AssertTrue(_HealthCheck_HasProbe(Map("probe", "github_api"), "windows"))
	AssertTrue(_HealthCheck_HasProbe(Map("probe", Map("windows", "cpu_load")), "windows"))
	AssertFalse(_HealthCheck_HasProbe(Map("probe", Map("linux", "cpu_load")), "windows"))
	AssertEqual(0, _HealthCheck_SortedLines("").Length)
	AssertEqual("B,a,b", _HC_Join(_HealthCheck_SortedLines("b`na`nB`n"), ","), "case-sensitive order, as in the Lua port")
}
Test("diagnostics snapshot: platform and probe rules select the fields (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_Applicability))

_HCPW_JsonValues(Page) {
	global JSON_NULL
	AssertEqual('{"a":[1,"x",null],"b":{},"c":[],"d":"q\"\\"}',
		_HC_ValueToJson(Map("a", [1, "x", JSON_NULL], "b", Map(), "c", [], "d", 'q"\')))
	AssertEqual('"5"', _HC_ValueToJson("5"), "a numeric text stays a text")
	AssertEqual("2.5", _HC_ValueToJson(2.5))
	AssertEqual("", _HC_Join([], ","))
	AssertEqual("a", _HC_Join(["a"], ","))
}
Test("diagnostics snapshot: values keep their type as JSON (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_JsonValues))

_HCPW_Configuration(Page) {
	global _HC_Config, _SharedDir
	SavedConfig := _HC_Config, SavedShared := _SharedDir
	Root := A_Temp . "\hc-config-" . A_ScriptHwnd . "-" . A_TickCount
	try {
		_HC_Config := 0
		Config := HealthCheck_Config()
		AssertTrue(HealthCheck_Config() == Config, "the shared documents are parsed once")
		English := JsonParse(FileRead(_SharedDir . "\core\i18n\data\locales\en.json", "UTF-8"))
		Labels := Config["schema"]["export_strings"], Expected := 0
		for Key in English
			Expected += InStr(Key, "healthcheck.", true) == 1
		AssertTrue(Expected > 0)
		AssertEqual(Expected, Labels.Count, "every diagnostics label, and no other")
		AssertEqual(I18nFillProductNames(English["healthcheck.export.privacy_notice"]), Labels["healthcheck.export.privacy_notice"])
		AssertEqual(Expected, JsonParse(Config["raw_schema"])["export_strings"].Count, "the page receives the same labels")
		AssertTrue(Config["templates"]["templates"].Has("bug"))
		AssertTrue(Config["day_log"]["max_bytes"] > 0)
		AssertEqual(JsonParse(FileRead(_SharedDir . "\updater\data\defaults.json", "UTF-8"))["github"].Count, Config["repository"].Count)
		_HC_Config := 0
		DirCreate(Root . "\diagnostics\data")
		FileAppend('{"schema_version":1}', Root . "\diagnostics\data\schema.json", "UTF-8-RAW")
		FileAppend("{}", Root . "\diagnostics\data\redaction.json", "UTF-8-RAW")
		_SharedDir := Root
		Refused := ""
		try HealthCheck_Config()
		catch ValueError as Err
			Refused := Err.Message
		AssertContains(Refused, "version 2")
		AssertEqual(0, _HC_Config, "a refused schema is never kept")
	} finally {
		_HC_Config := SavedConfig, _SharedDir := SavedShared
		if DirExist(Root)
			DirDelete(Root, true)
	}
}
Test("diagnostics configuration: the shared documents load once and only at version 2 (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_Configuration))
