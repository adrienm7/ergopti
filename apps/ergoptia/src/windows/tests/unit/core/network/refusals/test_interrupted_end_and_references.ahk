; tests/unit/core/network/refusals/test_interrupted_end_and_references.ahk

; ==============================================================================
; MODULE: An Interrupted End And Windows' References
; DESCRIPTION:
; An owner that gives its request up between two steps of the request's end, and a
; Wi-Fi reading over a Windows that refuses a reference to a variable without a
; value, as AutoHotkey's own DllCall does.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

_IntEnd_Request() {
	Kept := "warning Deferring curl artifact cleanup until the temporary file lock is released."
	Oversize := "error Curl response headers exceeded the {1}-byte ceiling; response was rejected. "
	Expected := ["never interrupted", "aborted 0 completed 1 status 0 publications 1 log " . Oversize . Kept]
	; Given up at any step before its answer is read, the request reads nothing and says nothing of it.
	for Step in [1, 2, 3]
		Expected.Push("interrupted at " . Step, "aborted 1 completed 1 status 0 publications 0 log " . Kept)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\network\http_client_interrupted_end_body.ahk"))
}
Test("request end: a request given up between two steps of its end reads no answer (request-interrupted-end)", _IntEnd_Request)

_IntEnd_References() {
	AssertChildReport(["connected", "connected 60", "read again", "connected 60"],
		TestReportOfChild("fixtures\core\network\network_info_references_body.ahk"))
}
Test("network readings: Windows is given only variables that hold a value (network-references)", _IntEnd_References)
