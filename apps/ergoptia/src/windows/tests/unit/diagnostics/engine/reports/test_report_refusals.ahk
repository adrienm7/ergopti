; tests/unit/diagnostics/engine/reports/test_report_refusals.ahk

; ==============================================================================
; MODULE: Report Refusal Tests (Windows)
; DESCRIPTION:
; The whole message of each refusal of the error policy, the bug report and the
; error report: it is what a crash log shows of a wrong file or record.
; ==============================================================================

#Requires AutoHotkey v2.0

_RRF_Refused(Kind, Message, Fn) {
	try Fn.Call()
	catch as Err {
		AssertEqual(Kind, Type(Err))
		AssertEqual(Message, Err.Message)
		return
	}
	throw Error("not refused: " . Message)
}

_RRF_Policy() {
	_RRF_Refused("ValueError", "error_policy: the policy must be a Map.", ErrorPolicy_Validate.Bind([]))
	for Key, Message in Map("signature_separator", "must be a non-empty string.",
			"max_dialogs", "must be a whole number of at least 1.", "window_sec", "must be a positive number.",
			"present_delay_ms", "must be a whole number of at least 0.") {
		Policy := _EPB_Policy()
		Policy.Delete(Key)
		_RRF_Refused("ValueError", "error_policy: " . Key . " " . Message, ErrorPolicy_Validate.Bind(Policy))
	}
}
Test("error policy: a refused file names its field and the rule (error-policy-refusals)", _RRF_Policy)

_RRF_Snapshot() {
	_RRF_Refused("TypeError", "issue_report: the snapshot must be a Map.", IssueReport_Dump.Bind(["a"]))
}
Test("bug report: a snapshot that is no map is named (issue-report-refusal)", _RRF_Snapshot)

_RRF_Record(Message, Change) {
	Err := _ERB_Record()
	Change.Call(Err)
	_RRF_Refused("ValueError", Message, ErrorReport_Compose.Bind(Err, _ERB_Identity()))
}
_RRF_Records() {
	_RRF_Refused("ValueError", "error_report: the error must be a Map.", ErrorReport_Compose.Bind("x", _ERB_Identity()))
	_RRF_Record("error_report: unknown kind warning.", (Err) => Err["kind"] := "warning")
	_RRF_Record("error_report: unknown kind .", (Err) => Err.Delete("kind"))
	for Field in ["module", "message", "time"]
		_RRF_Record("error_report: " . Field . " must be a string.", _RRF_Drop.Bind(Field))
	_RRF_Record("error_report: recent must be an Array.", _RRF_Drop.Bind("recent"))
	_RRF_Refused("ValueError", "error_report: the identity must be a Map.",
		ErrorReport_Compose.Bind(_ERB_Record(), "x"))
}
_RRF_Drop(Field, Err) {
	Err.Delete(Field)
}
Test("error report: a refused record names its field (error-report-refusals)", _RRF_Records)
