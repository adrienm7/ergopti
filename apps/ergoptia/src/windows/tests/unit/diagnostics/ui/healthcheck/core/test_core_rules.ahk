; tests/unit/diagnostics/ui/healthcheck/core/test_core_rules.ahk

; ==============================================================================
; MODULE: Diagnostics Snapshot Rules
; DESCRIPTION:
; Which fields apply to a driver, the drift report against the schema, the
; pending probes, the JSON the page receives, the counters and the guards of
; the window session.
; ==============================================================================

#Requires AutoHotkey v2.0

_HCCR2_Applies() {
	AssertTrue(_HealthCheck_Applies(Map()))
	AssertTrue(_HealthCheck_Applies(Map("platforms", ["linux", "windows"])))
	AssertFalse(_HealthCheck_Applies(Map("platforms", ["linux"])))
	AssertTrue(_HealthCheck_Applies(Map("platforms", ["linux"]), "linux"))
	AssertFalse(_HealthCheck_HasProbe(Map(), "windows"))
	AssertTrue(_HealthCheck_HasProbe(Map("probe", "p"), "windows"))
	AssertTrue(_HealthCheck_HasProbe(Map("probe", Map("windows", "p")), "windows"))
	AssertFalse(_HealthCheck_HasProbe(Map("probe", Map("macos", "p")), "windows"))
	AssertEqual(0, _HealthCheck_SortedLines("`n").Length)
	AssertEqual("B,a,b", _HC_Join(_HealthCheck_SortedLines("`nb`nB`na`n"), ","))
	Schema := Map("probes", Map("loc", Map("local", true), "net", Map(), "mac", Map("platforms", ["macos"])))
	Quick := _HealthCheck_PendingProbes(Schema, false)
	AssertEqual(2, Quick.Count)
	AssertEqual("pending", Quick["loc"]["state"])
	AssertEqual("not_run", Quick["net"]["state"])
	AssertEqual("opt_in_required", Quick["net"]["reason"])
	AssertEqual("pending", _HealthCheck_PendingProbes(Schema)["net"]["state"])
}
Test("diagnostics snapshot: platform scope and pending probes (healthcheck-core-applies)", _HCCR2_Applies)

_HCCR2_Drift() {
	Schema := Map("sections", [
		Map("id", "sum", "kind", "summary"),
		Map("id", "a", "fields", [Map("id", "f"), Map("id", "opt", "opt_in", true), Map("id", "probed", "probe", "x"),
			Map("id", "mac", "platforms", ["macos"]), Map("id", "need")]),
		Map("id", "items", "kind", "items"),
		Map("id", "gone"),
		Map("id", "linux_only", "platforms", ["linux"])])
	Report := HealthCheck_CheckFields(Map("driver", "windows", "sections", Map("a", Map("f", 1, "mac", 2, "zz", 3),
		"items", Map("whatever", 1), "linux_only", Map())), Schema)
	AssertEqual("a.mac,a.zz,linux_only", _HC_Join(Report["undeclared"], ","))
	AssertEqual("a.need,gone", _HC_Join(Report["missing"], ","))
	Empty := HealthCheck_CheckFields(Map("driver", "windows", "sections", Map("a", "text")), Schema)
	AssertEqual(0, Empty["undeclared"].Length)
	AssertEqual("gone,items", _HC_Join(Empty["missing"], ","))
}
Test("diagnostics snapshot: undeclared and missing fields are reported (healthcheck-core-drift)", _HCCR2_Drift)

_HCCR2_Collect() {
	Timings := []
	AssertEqual(5, _HealthCheck_Collect("ok", () => 5, 9, Timings))
	AssertEqual(9, _HealthCheck_Collect("bad", () => _HCC_Raise(), 9, Timings))
	AssertEqual("ok,bad", Timings[1]["name"] . "," . Timings[2]["name"])
	AssertTrue(Timings[1]["ms"] >= 0 && Timings[1]["ms"] < 1000)
	List := [Map("name", "a", "ms", 1), Map("name", "b", "ms", 3.26), Map("name", "c", "ms", 2)]
	AssertEqual("; slowest: b=3.3 ms, c=2.0 ms", _HealthCheck_SlowestCollectors(List, 2))
	AssertEqual("; slowest: b=3.3 ms, c=2.0 ms, a=1.0 ms", _HealthCheck_SlowestCollectors(List, 5))
	AssertEqual(3, List.Length, "the timings are not consumed")
	AssertEqual("", _HealthCheck_SlowestCollectors(List, 0))
	AssertEqual("", _HealthCheck_SlowestCollectors([], 3))
	Before := _HealthCheck_NowMs()
	Sleep(50)  ; host-bound: the clock under test is read across a real wait
	Spent := _HealthCheck_NowMs() - Before
	AssertTrue(Spent >= 30 && Spent < 2000, "milliseconds: " . Spent)
}
Test("diagnostics snapshot: a failing collector degrades and the slowest are named (healthcheck-core-collect)",
	_HCCR2_Collect)

_HCCR2_Json() {
	global JSON_NULL
	AssertEqual("null", _HC_ValueToJson(JSON_NULL))
	AssertEqual('"a\"b"', _HC_ValueToJson('a"b'))
	AssertEqual("3", _HC_ValueToJson(3))
	AssertEqual("[1,[],{}]", _HC_ValueToJson([1, [], Map()]))
	AssertEqual('{"a":1,"b":"x"}', _HC_ValueToJson(Map("a", 1, "b", "x")))
	AssertEqual("abc", _HC_Join(["a", "b", "c"], ""))
	AssertEqual("", _HC_Join([], ","))
	AssertEqual('"a"', _HC_JsStr("a"))
}
Test("diagnostics snapshot: the JSON the page receives (healthcheck-core-json)", _HCCR2_Json)

_HCCR2_Counters() {
	global _HealthCheckWarnCount, _HealthCheckErrCount, _HealthCheckLastError
	Saved := [_HealthCheckWarnCount, _HealthCheckErrCount, _HealthCheckLastError]
	try {
		_HealthCheckWarnCount := 4, _HealthCheckErrCount := 7, _HealthCheckLastError := ""
		Issues := _HealthCheck_Issues()
		AssertEqual(4, Issues["warn_count"])
		AssertEqual(7, Issues["err_count"])
		AssertFalse(Issues.Has("last_error"))
		AssertTrue(Issues["recent_source"] == "ring" || Issues["recent_source"] == "errors_file")
		AssertTrue(Issues["recent"] is Array)
		HealthCheck_RecordError("boom")
		HealthCheck_RecordWarn()
		AssertEqual(8, _HealthCheckErrCount)
		AssertEqual(5, _HealthCheckWarnCount)
		AssertEqual("boom", _HealthCheck_Issues()["last_error"])
	} finally {
		_HealthCheckWarnCount := Saved[1], _HealthCheckErrCount := Saved[2], _HealthCheckLastError := Saved[3]
	}
}
Test("diagnostics snapshot: warnings, errors and the last error (healthcheck-core-counters)", _HCCR2_Counters)

_HCCR2_Developer() {
	Specs := _HealthCheck_AdapterSpecs()
	AssertEqual(16, Specs.Count)
	Check := _HealthCheck_ModuleCheck()
	AssertEqual(Specs.Count, Check["ok"].Length + Check["failed"].Length)
	for Id, Functions in Specs {
		Complete := true
		for Name in Functions
			Complete := Complete && IsSet(%Name%) && (%Name%) is Func
		Listed := Complete ? Check["ok"] : Check["failed"]
		Expected := Complete ? Id : Id . " (contract incomplete)"
		Found := false
		for Entry in Listed
			Found := Found || Entry == Expected
		AssertTrue(Found, Id)
	}
	Developer := _HealthCheck_Developer()
	AssertEqual(0, Developer["modules_disabled"].Length)
	AssertEqual(LoggerRingBufferSnapshot().Length, Developer["ring_lines"])
	AssertEqual(LoggerIsDetailed(LOGGER_MIN_LEVEL) ? 1 : 0, Developer["detailed_log"])
}
Test("diagnostics snapshot: the developer section checks every adapter (healthcheck-core-developer)",
	_HCCR2_Developer)

_HCCR2_Ready() {
	global _DriverReady, _DriverBootPhase, _DriverIsDetachedWorker
	Had := [IsSet(_DriverReady), IsSet(_DriverBootPhase), IsSet(_DriverIsDetachedWorker)]
	Saved := [Had[1] ? _DriverReady : 0, Had[2] ? _DriverBootPhase : "", Had[3] ? _DriverIsDetachedWorker : 0]
	try {
		_DriverReady := true, _DriverBootPhase := "ready", _DriverIsDetachedWorker := false
		AssertTrue(_HealthCheck_WindowControlReady())
		_DriverReady := false
		AssertFalse(_HealthCheck_WindowControlReady())
		_DriverReady := true, _DriverBootPhase := "boot"
		AssertFalse(_HealthCheck_WindowControlReady())
		_DriverBootPhase := "ready", _DriverIsDetachedWorker := true
		AssertFalse(_HealthCheck_WindowControlReady())
	} finally {
		_DriverReady := Saved[1], _DriverBootPhase := Saved[2], _DriverIsDetachedWorker := Saved[3]
	}
}
Test("diagnostics window control: ready only for the running driver (healthcheck-core-ready)", _HCCR2_Ready)
