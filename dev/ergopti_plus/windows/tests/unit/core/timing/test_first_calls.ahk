; tests/unit/core/timing/test_first_calls.ahk

; ==============================================================================
; MODULE: Timings Before The Boot
; DESCRIPTION:
; What the timing registry and the reload measure answer in a process that has
; loaded nothing yet (first_calls_body.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\core\report_child.ahk

; Before anything was loaded.
_TimingFirst_Answers() {
	return ["no shared folder", "_shared/core/timing/data/constants.toml is missing or empty: \core\timing\data\constants.toml",
		"reload while the boot runs", "-1"]
}

_TimingFirst_All() {
	Expected := _TimingFirst_Answers()
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\events\first_calls_body.ahk"))
}
Test("timings: before the boot no folder is guessed and no reload is measured (timings-first-calls)", _TimingFirst_All)
