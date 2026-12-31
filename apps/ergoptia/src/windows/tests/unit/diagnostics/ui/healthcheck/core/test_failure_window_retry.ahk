; tests/unit/diagnostics/ui/healthcheck/core/test_failure_window_retry.ahk

; ==============================================================================
; MODULE: Diagnostics Failure Window Retry Tests
; DESCRIPTION:
; The retry of the window that says a probe of the network failed.
; ==============================================================================

#Requires AutoHotkey v2.0

_HCFR_Pressed(Page) {
	global _HC_ProbeRun
	Result := Map("state", "error"), Restarted := [], Answers := []
	Page.Session["snapshot"]["probes"]["github_api"] := Result
	_HC_ProbeRun := { Cancelled: false, Requests: [] }
	Restart(Epoch) {
		Restarted.Push(Epoch)
		_HC_ProbeRun := { Cancelled: false, Requests: [] }
	}
	Present(Report, Owner, Current, Retry, Args*) {
		Answers.Push(Retry.Call(), Retry.Call())
		return true
	}
	try _HCPW_WithStubs([[_HC_RestartProbes, Restart]], () => _MTF_Scope(
		(*) => _HC_ShowManagedFailure(61, "github_api", Result, _MTF_Report(), Present)))
	finally _HC_ProbeRun := 0
	AssertEqual("61", _HC_Join(Restarted, ","), "the probes of the page start again, once")
	AssertEqual("1,0", _HC_Join(Answers, ","), "a second press finds them running")
}
Test("diagnostics page: retrying from the failure window starts the probes again (page-failure-retry)",
	_HCPW_Page.Bind(_HCFR_Pressed))
