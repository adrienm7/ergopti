; tests/unit/diagnostics/engine/reports/test_crash_report_machine.ahk

; ==============================================================================
; MODULE: Crash Report Machine Tests (Windows)
; DESCRIPTION:
; What a built report holds when each source answers and when none does, what a
; save says in the log and in its notice, and the messages of its refusals.
; ==============================================================================

#Requires AutoHotkey v2.0

; fixtures/platform_child_error_net.ahk
global _CRM_FIXTURE := "error_net.ahk"





; ======================================
; ======================================
; ======= 1/ The Machine's Facts =======
; ======================================
; ======================================

_CRM_Screen() {
	return ["dpi=" . A_ScreenDPI, "dpi_scale=" . Round(A_ScreenDPI / 96 * 100),
		"screen_res=" . A_ScreenWidth . "x" . A_ScreenHeight, "locale=" . A_Language, "git_hash=abc", "commit_source=checkout"]
}

; Runs a build scenario and drops the line whose timestamp changes.
_CRM_Build(Scenario, Lines*) {
	global _CRM_FIXTURE
	Expected := ""
	for Line in Lines
		Expected .= Line . "`n"
	Text := RegExReplace(PlatformChildRun(_CRM_FIXTURE, Scenario), "ts=[\dT:-]+Z", "ts=<now>")
	AssertEqual(Expected, Text)
}

_CRM_Joined(Before, After) {
	Lines := Before.Clone()
	Lines.Push(_CRM_Screen()*)
	Lines.Push(After*)
	return Lines
}

_CRM_KnownReport() {
	_CRM_Build("build-known", _CRM_Joined(["window A",
		"done CrashReporter Crash report built (ts=<now>, type=ValueError).", "version=1.2.3", "os_version=Windows 11",
		"os_build=26100", "os_arch=64 bits", "hs_version=" . A_AhkVersion, "cpu_name=Z80", "cpu_cores=7",
		"ram_total_gb=2.8", "ram_free_gb=0.8"],
		["uptime_sec=10000", "active_app=editor.exe", "stuck_modifiers=LShift", "adapters_ok=a, b", "adapters_failed=c",
		"session_warnings=3", "session_errors=4", "keystats_initialized=true", "config_dir=cfg",
		"log_tail=first|second"])*)
}
Test("crash report: a report holds every fact the driver knows (crash-report-known)", _CRM_KnownReport)

_CRM_UnknownReport() {
	_CRM_Build("build-unknown", _CRM_Joined(["com WbemScripting.SWbemLocator",
		"query SELECT Name, NumberOfLogicalProcessors FROM Win32_Processor", "window A",
		"done CrashReporter Crash report built (ts=<now>, type=ValueError).", "version=unknown", "os_version=Windows 11",
		"os_build=26100", "os_arch=64 bits", "hs_version=" . A_AhkVersion, "cpu_name=unknown", "cpu_cores=",
		"ram_total_gb=?", "ram_free_gb=?"],
		["uptime_sec=-1", "active_app=", "stuck_modifiers=none", "adapters_ok=", "adapters_failed=",
		"session_warnings=unknown", "session_errors=unknown", "keystats_initialized=unknown", "config_dir=",
		"log_tail="])*)
}
Test("crash report: a fact that cannot be read is unknown, never made up (crash-report-unknown)", _CRM_UnknownReport)

_CRM_Queried() {
	_CRM_Build("build-queried", "com WbemScripting.SWbemLocator",
		"query SELECT Name, NumberOfLogicalProcessors FROM Win32_Processor", "window A",
		"done CrashReporter Crash report built (ts=<now>, type=ValueError).",
		"cpu_name=Z80", "cpu_cores=2", "ram_total_gb=2.8", "ram_free_gb=0.8")
}
Test("crash report: Windows is asked for a processor the healthcheck lacks (crash-report-queried)", _CRM_Queried)

_CRM_HeldAltGr() {
	global _CRM_FIXTURE
	PlatformChildExpect(_CRM_FIXTURE, "held-altgr", "RAlt", "RAlt, SC138")
}
Test("crash report: the AltGr key of a Kana-style layout is looked at too (crash-report-altgr)", _CRM_HeldAltGr)

_CRM_BareBody() {
	Report := CrashReport_Build(Error("m"))
	for Name in ["os_version", "os_build", "os_arch", "hs_version", "ahk_bitness", "cpu_name", "cpu_cores",
			"ram_total_gb", "ram_free_gb", "screen_res", "dpi", "dpi_scale", "locale", "git_hash"]
		AssertEqual("", Report[Name], Name)
	AssertEqual("unknown", Report["commit_source"])
}
Test("crash report: a fact missing from the machine's answers stays blank (crash-report-bare)",
	_LXO_With.Bind(_CrashReport_SysInfo, (*) => Map(), _CRM_BareBody))

_CRM_NoStack() {
	Err := ValueError("m")
	Err.DefineProp("Stack", { Get: _CRF_Broken })
	AssertEqual("", CrashReport_Build(Err)["stack_trace"])
}
Test("crash report: a stack that cannot be read stays blank (crash-report-no-stack)", _CRM_NoStack)





; =========================
; =========================
; ======= 2/ Saving =======
; =========================
; =========================

_CRM_Save() {
	global _CRM_FIXTURE
	Name := "<reports>2026-01-02T03-04-05Z.json"
	PlatformChildExpect(_CRM_FIXTURE, "save", "start CrashReporter Saving crash report…",
		"start CrashReporter Saving crash report to disk…", "success CrashReporter Crash report saved: " . Name . ".",
		"success CrashReporter Crash report saved at '" . Name . "'.",
		"notice " . Name . " level=info title=[crash.report.saved_title]", "1",
		"start CrashReporter Saving crash report…", "start CrashReporter Saving crash report to disk…",
		"error CrashReporter Write failed for '" . Name . "': durable crash report write was refused.",
		"warn CrashReporter Crash report could not be saved.",
		"notice [crash.report.save_failed] level=warning title=[crash.report.saved_title]", "0")
}
Test("crash report: a save and its failure are each logged and announced (crash-report-save-log)", _CRM_Save)

_CRM_NothingPruned(Dir) {
	AssertEqual(0, CrashReport_PruneReports())
	AssertFalse(InStr(_ENR_Logged(), "old crash report(s) past the cap"), "nothing was deleted, nothing is said")
	AssertEqual(0, CrashReport_ExpiredNames([]).Length)
}
Test("crash report: an empty folder has nothing to prune (crash-report-prune-none)", _CRX_InLogs.Bind(_CRM_NothingPruned))





; ============================
; ============================
; ======= 3/ Documents =======
; ============================
; ============================

_CRM_Refusals() {
	AssertEqual("A crash report timestamp is YYYY-MM-DDTHH:MM:SSZ, got 'yesterday'.",
		_LXO_Message(_CrashReport_Stem.Bind("yesterday")))
	AssertEqual("A processor instance has no logical processor count.",
		_LXO_Message(_CrashReport_ProcessorInfo.Bind([{ Name: "c", NumberOfLogicalProcessors: 0 }])))
	AssertEqual("No processor instance was returned.", _LXO_Message(_CrashReport_ProcessorInfo.Bind([])))
}
Test("crash report: a refused value is named (crash-report-refusals)", _CRM_Refusals)

_CRM_Document() {
	Fields := _CrashReport_CanonicalFields()
	AssertEqual("version", Fields[1])
	AssertEqual("log_tail", Fields[22])
	AssertEqual("error_type", Fields[23])
	Text := _CrashReport_ToWorkerJson(Map("error_type", "E", "_transport_reports_dir", "R"))
	AssertContains(Text, '"log_tail": "",`n  "error_type": "E",`n  "_transport_reports_dir": "R"`n}')
	AssertEqual("", _CrashReport_JoinParts([]))
	AssertEqual("", _CrashReport_JoinNewlines([]))
}
Test("crash report: the document lists its fields one a line (crash-report-document)", _CRM_Document)
