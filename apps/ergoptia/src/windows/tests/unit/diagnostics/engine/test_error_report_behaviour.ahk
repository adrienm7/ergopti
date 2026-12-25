; tests/unit/diagnostics/engine/test_error_report_behaviour.ahk

; ==============================================================================
; MODULE: Error Report Behaviour (Windows)
; DESCRIPTION:
; The refusals of the error record, the title cut and the optional recent
; section of the error window report.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ The Record Check =======
; ===================================
; ===================================

_ERB_Record() {
	return Map("kind", "error", "module", "Mod", "message", "first`rsecond`nthird", "time", "12:00", "recent", [])
}

_ERB_Identity() {
	return Map("version", "3.1", "commit", "abc", "os", "Win", "driver", "windows", "generated_utc", "g",
		"warn_count", 1, "err_count", 2)
}

_ERB_Refusal(Err, Identity) {
	try ErrorReport_Compose(Err, Identity)
	catch ValueError as E
		return E.Message
	return ""
}

_ERB_Refusals() {
	AssertContains(_ERB_Refusal("x", _ERB_Identity()), "the error must be a Map")
	Err := _ERB_Record()
	Err["kind"] := "warning"
	AssertContains(_ERB_Refusal(Err, _ERB_Identity()), "unknown kind warning")
	Err := _ERB_Record()
	Err.Delete("kind")
	AssertContains(_ERB_Refusal(Err, _ERB_Identity()), "unknown kind")
	for Field in ["module", "message", "time"] {
		Err := _ERB_Record()
		Err.Delete(Field)
		AssertContains(_ERB_Refusal(Err, _ERB_Identity()), Field . " must be a string")
		Err[Field] := 5
		AssertContains(_ERB_Refusal(Err, _ERB_Identity()), Field . " must be a string")
	}
	Err := _ERB_Record()
	Err["recent"] := "none"
	AssertContains(_ERB_Refusal(Err, _ERB_Identity()), "recent must be an Array")
	AssertContains(_ERB_Refusal(_ERB_Record(), "x"), "the identity must be a Map")
}
Test("error report: each invalid field is named in its refusal", _ERB_Refusals)





; ==================================
; ==================================
; ======= 2/ The Composition =======
; ==================================
; ==================================

_ERB_Compose() {
	Three := Chr(96) . Chr(96) . Chr(96)
	Got := ErrorReport_Compose(_ERB_Record(), _ERB_Identity())
	AssertEqual("Mod: first", Got["fields"]["title"], "a bare carriage return ends the title line too")
	AssertEqual("3.1", Got["fields"]["version"])
	AssertEqual("Win", Got["fields"]["os"])
	AssertEqual("windows", Got["fields"]["driver"])
	AssertContains(Got["text"], Three . "text`nerror:`n  kind: error`n  message: first`rsecond")
	AssertFalse(InStr(Got["text"], "recent_issues"), "no recent section without recent lines")
	Err := _ERB_Record()
	Err["recent"] := ["w1"]
	AssertContains(ErrorReport_Compose(Err, _ERB_Identity())["text"], "`nrecent_issues:`n  - w1`n" . Three)
}
Test("error report: the title is the first line and recent lines follow only when present", _ERB_Compose)
