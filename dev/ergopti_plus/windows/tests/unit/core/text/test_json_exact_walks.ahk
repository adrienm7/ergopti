; tests/unit/core/text/test_json_exact_walks.ahk

; ==============================================================================
; MODULE: JSON Without Its Shortcuts
; DESCRIPTION:
; The readers of JSON take most values by one native match, and walk the rest
; exactly. Whatever the match does not take, or gives up on, must be read the
; same: same values, same places, same refusals, same counts.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\core\report_child.ahk

_JsonExact_SameReport() {
	Expected := []
	for Label, Told in TestReportOfChild("fixtures\core\text\json_reading_body.ahk")
		Expected.Push(Label, Told)
	AssertTrue(Expected.Length > 400, "the report holds every document")
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\text\json_exact_body.ahk"))
}
Test("json: every text is read the same when the native matches give up (json-exact)", _JsonExact_SameReport)
