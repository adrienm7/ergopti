; tests/unit/diagnostics/engine/test_crash_report_fields.ahk

; ==============================================================================
; MODULE: Crash Report Fields Tests (Windows)
; DESCRIPTION:
; The default of each shared field, what a built report takes from the error,
; the driver and the machine, and what it says when a source cannot answer.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Defaults =======
; ===========================
; ===========================

_CRF_Defaults() {
	Expected := Map("version", "unknown", "driver", "unknown", "timestamp", "", "module", "",
		"error_msg", "", "stack_trace", "", "os_version", "unknown", "hs_version", "unknown",
		"screen_res", "unknown", "locale", "unknown", "config_dir", "", "script_dir", "",
		"git_hash", "unknown", "commit_source", "unknown", "active_app", "",
		"uptime_sec", "0", "adapters_ok", "", "adapters_failed", "", "session_warnings", "0",
		"session_errors", "0", "log_tail", "")
	Report := JsonParse(_CrashReport_ToJson(Map()))
	AssertEqual(CRASH_REPORT_FIELDS.Length, Report.Count, "every shared field is written")
	for Name, Value in Expected
		AssertEqual(Value, Report[Name], Name)
}
Test("crash report: an unknown field is written with its shared default (crash-report-defaults)", _CRF_Defaults)





; ==========================
; ==========================
; ======= 2/ Sources =======
; ==========================
; ==========================

_CRF_Built() {
	global _ConfigDir
	Err := Error("crf-marker")
	Report := CrashReport_Build(Err)
	AssertEqual("autohotkey", Report["driver"])
	AssertEqual(Err.Stack, Report["stack_trace"])
	AssertEqual(_ConfigDir, Report["config_dir"])
}
Test("crash report: a report names its driver, stack and configuration (crash-report-sources)", _CRF_Built)

_CRF_NoVersion() {
	global BUNDLE_VERSION
	Had := IsSet(BUNDLE_VERSION), Saved := Had ? BUNDLE_VERSION : ""
	try {
		BUNDLE_VERSION := unset
		AssertEqual("unknown", CrashReport_Build(Error("x"))["version"])
	} finally BUNDLE_VERSION := Had ? Saved : unset
}
Test("crash report: a version that cannot be read is unknown (crash-report-version)", _CRF_NoVersion)

_CRF_Broken(*) {
	throw Error("keystats broke")
}
_CRF_NoKeystats() {
	Saved := Keystats.GetOwnPropDesc("initialized")
	try {
		Keystats.DefineProp("initialized", { Get: _CRF_Broken })
		AssertEqual("unknown", CrashReport_Build(Error("x"))["keystats_initialized"])
	} finally Keystats.DefineProp("initialized", Saved)
}
Test("crash report: a module state that cannot be read is unknown (crash-report-keystats)", _CRF_NoKeystats)

_CRF_Processor() {
	Sys := _CrashReport_SysInfo(Map("cpu", "Z80", "cpu_cores", 7))
	AssertEqual("Z80", Sys["cpu_name"], "the healthcheck's processor is reused")
	AssertEqual(7, Sys["cpu_cores"])
}
Test("crash report: the processor already read is reused (crash-report-processor)", _CRF_Processor)

_CRF_Lines() {
	AssertEqual("a`nb`nc", _CrashReport_JoinNewlines(["a", "b", "c"]))
}
Test("crash report: the log tail keeps one line per entry (crash-report-log-lines)", _CRF_Lines)
