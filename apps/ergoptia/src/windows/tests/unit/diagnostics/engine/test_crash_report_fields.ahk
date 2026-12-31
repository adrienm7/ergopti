; tests/unit/diagnostics/engine/test_crash_report_fields.ahk

; ==============================================================================
; MODULE: Crash Report Fields Tests (Windows)
; DESCRIPTION:
; The default of each shared field, and what a report says when a source of the
; driver cannot answer.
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
	Report := JsonParse(_CrashReport_ToWorkerJson(Map()))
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

_CRF_Broken(*) {
	throw Error("keystats broke")
}
_CRF_NoKeystats() {
	Saved := Keystats.GetOwnPropDesc("initialized")
	try {
		Keystats.DefineProp("initialized", { Get: _CRF_Broken })
		AssertEqual("unknown", _CrashReport_CheapSnapshot(Error("x"))["keystats_initialized"])
	} finally Keystats.DefineProp("initialized", Saved)
}
Test("crash report: a module state that cannot be read is unknown (crash-report-keystats)", _CRF_NoKeystats)

_CRF_Lines() {
	AssertEqual("a`nb`nc", _CrashReport_JoinNewlines(["a", "b", "c"]))
}
Test("crash report: the log tail keeps one line per entry (crash-report-log-lines)", _CRF_Lines)
