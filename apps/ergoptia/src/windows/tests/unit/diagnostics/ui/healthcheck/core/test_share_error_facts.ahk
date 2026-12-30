; tests/unit/diagnostics/ui/healthcheck/core/test_share_error_facts.ahk

; ==============================================================================
; MODULE: Recognized Error Facts And Page Checks
; DESCRIPTION:
; A log line leaves the machine only as a listed code and a bounded number; a
; page check record is retained only when it has the exact shape the schema
; declares and belongs to the report generation on screen.
; ==============================================================================

#Requires AutoHotkey v2.0

; Two synthetic rule families, so each branch is observable on its own.
_HCEF_Schema() {
	return Map("recent_error_facts", Map("owner_prefix", "Owner ", "failure_marker", " failed: ", "rules", [
		Map("code", "watchdog", "prefix", "exit ", "suffix", ")", "field", "exit_code", "minimum", -5, "maximum", 5),
		Map("code", "pong", "prefix", "pong ", "suffix", "", "field", "sequence", "minimum", 1, "maximum", 99999999999),
		Map("code", "ready", "literal", "timeout ready"),
		Map("code", "stall", "message_prefix", "Stall held ", "number_marker", "(exit=", "prefix", "(exit=",
			"suffix", ",", "field", "exit_code", "minimum", 0, "maximum", 9),
		Map("message_prefix", "code=", "codes", ["alpha", "beta_2"])
	]))
}

_HCEF_One(Line) {
	Facts := HealthCheck_RecentErrorFacts([Line], "ring", _HCEF_Schema())
	if !Facts["events"].Length
		return "-"
	Event := Facts["events"][1]
	Text := Event["code"]
	for Key in ["exit_code", "sequence"]
		if Event.Has(Key)
			Text .= " " . Key . "=" . Event[Key]
	return Text
}

_HCEF_Owner(Reason) {
	return "2026 Owner x failed: " . Reason
}

_HCEF_Rules() {
	AssertEqual("watchdog exit_code=-5", _HCEF_One(_HCEF_Owner("exit -5) tail")))
	AssertEqual("watchdog exit_code=5", _HCEF_One(_HCEF_Owner("exit 5)")))
	AssertEqual("-", _HCEF_One(_HCEF_Owner("exit 6)")), "above the maximum")
	AssertEqual("-", _HCEF_One(_HCEF_Owner("exit -6)")), "below the minimum")
	AssertEqual("-", _HCEF_One(_HCEF_Owner("exit 5")), "a missing suffix")
	AssertEqual("-", _HCEF_One(_HCEF_Owner("exit -0)")))
	AssertEqual("-", _HCEF_One(_HCEF_Owner("exit 05)")))
	AssertEqual("-", _HCEF_One(_HCEF_Owner("exit 5x)")))
	AssertEqual("pong sequence=12345678901", _HCEF_One(_HCEF_Owner("pong 12345678901")), "eleven characters")
	AssertEqual("-", _HCEF_One(_HCEF_Owner("pong 123456789012")), "twelve characters")
	AssertEqual("-", _HCEF_One(_HCEF_Owner("pong 0")))
	AssertEqual("ready", _HCEF_One(_HCEF_Owner("timeout ready")))
	AssertEqual("-", _HCEF_One(_HCEF_Owner("timeout ready now")), "a literal is the whole reason")
	AssertEqual("-", _HCEF_One("2026 owner x failed: timeout ready"), "the owner prefix is case-sensitive")
	AssertEqual("-", _HCEF_One("2026 x failed: timeout ready"), "no owner, no reason")
	AssertEqual("-", _HCEF_One("Owner x timeout ready"), "no failure marker")
	AssertEqual("ready", _HCEF_One("Owner  failed: timeout ready`nsecond line"), "only the first line counts")
	AssertEqual("-", _HCEF_One("first`r`nOwner  failed: timeout ready"))
}
Test("diagnostics error facts: listed messages give a code and a bounded number (healthcheck-error-facts)",
	_HCEF_Rules)

_HCEF_MessagePrefix() {
	AssertEqual("stall exit_code=7", _HCEF_One("x Stall held 3 (exit=7, rest"))
	AssertEqual("-", _HCEF_One("x Stall held 3 (exit=10, rest"))
	AssertEqual("-", _HCEF_One("x Stall held 3 (exit=7"), "the suffix is required")
	AssertEqual("-", _HCEF_One("x Stall held 3"), "the number marker is required")
	AssertEqual("-", _HCEF_One("x stall held (exit=7,"), "the message prefix is case-sensitive")
	AssertEqual("alpha", _HCEF_One("x code=alpha trailing words"))
	AssertEqual("beta_2", _HCEF_One("x code=beta_2"))
	AssertEqual("-", _HCEF_One("x code=gamma"))
	AssertEqual("-", _HCEF_One("x code=alphabet"), "a listed code is a whole token")
	AssertEqual("-", _HCEF_One("x code= alpha"))
	AssertEqual("-", _HCEF_One("x code"))
}
Test("diagnostics error facts: a message prefix or a diagnosis code is matched exactly (healthcheck-error-codes)",
	_HCEF_MessagePrefix)

_HCEF_Census() {
	Entries := ["noise", 5, _HCEF_Owner("timeout ready"), _HCEF_Owner("exit 1)")]
	Facts := HealthCheck_RecentErrorFacts(Entries, "errors_file", _HCEF_Schema())
	AssertEqual(1, Facts["observed"])
	AssertEqual("errors_file", Facts["source"])
	AssertEqual("log_observation_only", Facts["qualification"])
	AssertEqual(4, Facts["examined_entries"])
	AssertEqual(2, Facts["excluded_entries"])
	AssertEqual(3, Facts["events"][1]["entry_index"])
	AssertEqual(4, Facts["events"][2]["entry_index"])
	AssertEqual("ring", HealthCheck_RecentErrorFacts([], "ring", _HCEF_Schema())["source"])
	Unread := HealthCheck_RecentErrorFacts(0, "guess", _HCEF_Schema())
	AssertEqual(0, Unread["observed"])
	AssertEqual("unavailable", Unread["source"])
	AssertEqual(0, Unread["examined_entries"])
	AssertEqual(0, Unread["excluded_entries"])
}
Test("diagnostics error facts: the census counts every entry and its source (healthcheck-error-census)",
	_HCEF_Census)

; A record valid for every check of the schema.
_HCEF_Results() {
	Results := Map()
	for Spec in HealthCheck_Config()["schema"]["diagnostic_checks"]["items"] {
		Row := Map("scope", Spec["scope"])
		if Spec.Has("reason")
			Row["state"] := "not_run", Row["reason"] := Spec["reason"]
		else
			Row["state"] := "ok", Row["ms"] := 3
		Results[Spec["id"]] := Row
	}
	return Results
}

; The answer for one check of the valid record, after Change edited its row.
_HCEF_Judge(Id, Change) {
	Results := _HCEF_Results()
	Change.Call(Results[Id])
	return HealthCheck_PageChecks(Results, HealthCheck_Config()["schema"]) is Map
}

_HCEF_Set(Values*) {
	return (Row) => _HCEF_Apply(Row, Values)
}

_HCEF_Apply(Row, Values) {
	Loop Values.Length // 2
		if Values[A_Index * 2] == "<delete>"
			Row.Delete(Values[A_Index * 2 - 1])
		else
			Row[Values[A_Index * 2 - 1]] := Values[A_Index * 2]
}

_HCEF_PageShapes() {
	Good := HealthCheck_PageChecks(_HCEF_Results(), HealthCheck_Config()["schema"])
	AssertEqual("installed_page_reported", Good["source"])
	AssertEqual("unqualified", Good["qualification"])
	AssertEqual(5, Good["results"].Count)
	AssertEqual(3, Good["results"]["redaction"]["ms"])
	AssertFalse(_HCEF_Judge("driver_suites", _HCEF_Set("ms", 3)), "a check the page never runs has no duration")
	AssertTrue(_HCEF_Judge("redaction", _HCEF_Set("state", "error")))
	AssertTrue(_HCEF_Judge("redaction", _HCEF_Set("state", "error", "reason", "invalid_diagnostic_model")))
	AssertFalse(_HCEF_Judge("redaction", _HCEF_Set("reason", "not_embedded")), "an ok check has no other reason")
	AssertFalse(_HCEF_Judge("redaction", _HCEF_Set("ms", "<delete>")), "a finished check has a duration")
	AssertTrue(_HCEF_Judge("redaction", _HCEF_Set("state", "cancelled", "ms", "<delete>")))
	AssertFalse(_HCEF_Judge("redaction", _HCEF_Set("state", "cancelled")), "a canceled check has no duration")
	AssertFalse(_HCEF_Judge("redaction", _HCEF_Set("state", "cancelled", "ms", "<delete>",
		"reason", "opt_in_required")))
	AssertTrue(_HCEF_Judge("redaction", _HCEF_Set("state", "not_run", "ms", "<delete>",
		"reason", "opt_in_required")))
	AssertFalse(_HCEF_Judge("redaction", _HCEF_Set("state", "not_run", "ms", "<delete>")))
	AssertFalse(_HCEF_Judge("redaction", _HCEF_Set("state", "not_run", "reason", "opt_in_required")))
	AssertFalse(_HCEF_Judge("redaction", _HCEF_Set("scope", "isolated-suite")))
	AssertFalse(_HCEF_Judge("redaction", _HCEF_Set("state", "<delete>")))
	AssertFalse(_HCEF_Judge("redaction", _HCEF_Set("extra", 1)))
	AssertFalse(_HCEF_Judge("redaction", _HCEF_Set("ms", "3")), "a refused leaf refuses the record")
}
Test("diagnostics page checks: a finished, canceled or unrun row has its exact shape (healthcheck-page-shapes)",
	_HCEF_PageShapes)

_HCEF_PageIsolatedAndCensus() {
	Schema := HealthCheck_Config()["schema"]
	AssertTrue(_HCEF_Judge("driver_suites", _HCEF_Set("state", "not_run")))
	AssertFalse(_HCEF_Judge("driver_suites", _HCEF_Set("state", "ok", "ms", 1, "reason", "<delete>")))
	AssertFalse(_HCEF_Judge("driver_suites", _HCEF_Set("reason", "isolated_environment_required")))
	AssertFalse(_HCEF_Judge("driver_suites", _HCEF_Set("ms", 1)))
	Missing := _HCEF_Results()
	Missing.Delete("redaction")
	AssertFalse(HealthCheck_PageChecks(Missing, Schema))
	Extra := _HCEF_Results()
	Extra["invented"] := Map("scope", "x", "state", "ok", "ms", 1)
	AssertFalse(HealthCheck_PageChecks(Extra, Schema))
	AssertFalse(HealthCheck_PageChecks("x", Schema))
	; Even a schema that would share a duration takes none from a check that never ran.
	Wider := JsonParse(HealthCheck_Config()["raw_schema"])
	Shared := Wider["share_policy"]["projection"]["fields"]["page_check_observations"]["fields"]["results"]["fields"]
	Shared["driver_suites"]["fields"]["ms"] := Map("kind", "integer", "minimum", 0)
	Timed := _HCEF_Results()
	AssertTrue(HealthCheck_PageChecks(Timed, Wider) is Map)
	Timed["driver_suites"]["ms"] := 1
	AssertFalse(HealthCheck_PageChecks(Timed, Wider))
}
Test("diagnostics page checks: isolated suites stay unrun and no check is added or missing (healthcheck-page-census)",
	_HCEF_PageIsolatedAndCensus)

_HCEF_Capture() {
	Snapshot := Map("generated_at", "t1", "export_revision", 4)
	AssertTrue(HealthCheck_CapturePageChecks(Snapshot, Map()))
	AssertFalse(Snapshot.Has("page_check_observations"))
	Action := Map("page_check_observations", "obs", "generated_at", "t2", "snapshot_revision", 4)
	AssertFalse(HealthCheck_CapturePageChecks(Snapshot, Action), "another generation")
	Action["generated_at"] := "t1", Action["snapshot_revision"] := 3
	AssertFalse(HealthCheck_CapturePageChecks(Snapshot, Action), "another revision")
	AssertFalse(Snapshot.Has("page_check_observations"))
	Action["snapshot_revision"] := 4
	AssertTrue(HealthCheck_CapturePageChecks(Snapshot, Action))
	AssertEqual("obs", Snapshot["page_check_observations"])
	Bare := Map("generated_at", "t1")
	Action["snapshot_revision"] := 0
	AssertTrue(HealthCheck_CapturePageChecks(Bare, Action), "a snapshot without revision is revision 0")
}
Test("diagnostics page checks: observations attach only to their own report (healthcheck-page-capture)",
	_HCEF_Capture)
