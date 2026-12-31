; tests/unit/diagnostics/engine/reports/test_crash_report_machine.ahk

; ==============================================================================
; MODULE: Crash Report Machine Tests (Windows)
; DESCRIPTION:
; The held keys a report lists, an empty folder to prune and the lines of the
; written document.
; ==============================================================================

#Requires AutoHotkey v2.0

; fixtures/platform_child_error_net.ahk
global _CRM_FIXTURE := "error_net.ahk"





; ======================================
; ======================================
; ======= 1/ The Machine's Facts =======
; ======================================
; ======================================

_CRM_HeldAltGr() {
	global _CRM_FIXTURE
	PlatformChildExpect(_CRM_FIXTURE, "held-altgr", "window A", "stuck_modifiers=RAlt", "window A", "stuck_modifiers=RAlt, SC138")
}
Test("crash report: the AltGr key of a Kana-style layout is looked at too (crash-report-altgr)", _CRM_HeldAltGr)

_CRM_NothingPruned(Dir) {
	AssertEqual(0, CrashReport_PruneReports())
	AssertFalse(InStr(_ENR_Logged(), "old crash report(s) past the cap"), "nothing was deleted, nothing is said")
	AssertEqual(0, CrashReport_ExpiredNames([]).Length)
}
Test("crash report: an empty folder has nothing to prune (crash-report-prune-none)", _CRX_InLogs.Bind(_CRM_NothingPruned))





; ============================
; ============================
; ======= 2/ Documents =======
; ============================
; ============================

_CRM_Document() {
	Text := _CrashReport_ToWorkerJson(Map("error_type", "E", "_transport_reports_dir", "R"))
	AssertContains(Text, '"log_tail": "",`n  "error_type": "E",`n  "_transport_reports_dir": "R"`n}')
	AssertEqual("", _CrashReport_JoinParts([]))
	AssertEqual("", _CrashReport_JoinNewlines([]))
}
Test("crash report: the document lists its fields one a line (crash-report-document)", _CRM_Document)
