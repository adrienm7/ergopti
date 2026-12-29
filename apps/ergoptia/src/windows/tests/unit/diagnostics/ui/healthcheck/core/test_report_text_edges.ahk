; tests/unit/diagnostics/ui/healthcheck/core/test_report_text_edges.ahk

; ==============================================================================
; MODULE: Report Text Edge Tests
; DESCRIPTION:
; What the readable report says when a fact is missing, the labels it refuses to
; make up, and the version and system the issue form shows.
; ==============================================================================

#Requires AutoHotkey v2.0

_HRTE_Sorted() {
	AssertEqual("Zed|mutated|", _CWL_Join(_HCShare_SortedKeys(Map("mutated", 1, "Zed", 2))))
	AssertEqual(0, _HCShare_SortedKeys(Map()).Length)
	AssertEqual("100", _HCShare_Number(100.0))
	AssertEqual("-2.5", _HCShare_Number(-2.5))
}
Test("report text: keys are sorted and numbers short (report-text-numbers)", _HRTE_Sorted)

_HRTE_Labels() {
	Message := "English export label unavailable: k"
	for Schema in [Map(), Map("export_strings", 5), Map("export_strings", Map()),
			Map("export_strings", Map("k", 5)), Map("export_strings", Map("k", ""))]
		AssertEqual(Message, _LXO_Message(_HCShare_English.Bind(Schema, "k")), "schema " . A_Index)
	AssertEqual("v", _HCShare_English(Map("export_strings", Map("k", "v")), "k"))
}
Test("report text: a missing English label stops the report (report-text-label)", _HRTE_Labels)

_HRTE_Read(Safe) {
	Safe["driver"] := "windows"
	return _HCShare_Readable(Safe, HealthCheck_Config()["schema"])
}
_HRTE_Absent() {
	Strings := HealthCheck_Config()["schema"]["export_strings"]
	Issues(Recent) => _HRTE_Read(Map("sections", Map("issues", Map("recent_error_facts", Recent))))
	Read := Strings["healthcheck.export.recent_errors_read"] . ": "
	AssertContains(Issues(Map("examined_entries", 4, "excluded_entries", 2)),
		Read . Strings["healthcheck.value.unknown"] . "`n", "an observation that is not stated is unknown")
	Unrecognized := Strings["healthcheck.export.recent_errors_unrecognised"]
	AssertFalse(InStr(Issues(Map("examined_entries", 4, "excluded_entries", 2)), Unrecognized))
	Observed := Issues(Map("examined_entries", 4, "observed", true, "source", "ring"))
	AssertContains(Observed, Read . "4 (")
	AssertFalse(InStr(Observed, Unrecognized), "a count that is not stated is not told")
	Checks := _HRTE_Read(Map("probes", Map("p", Map()), "page_check_observations", Map("results", Map("q", Map()))))
	AssertContains(Checks, "`np: `npage.q: `n", "a state that is not stated stays blank")
}
Test("report text: a fact that is not stated is not made up (report-text-absent)", _HRTE_Absent)

_HRTE_Order() {
	Schema := HealthCheck_Config()["schema"].Clone()
	Schema["share_policy"] := Schema["share_policy"].Clone()
	Schema["share_policy"]["report_order"] := ["elsewhere"]
	AssertEqual("report_order names an unknown section: elsewhere",
		_LXO_Message(_HCShare_Readable.Bind(Map("driver", "windows"), Schema)))
}
Test("report text: an unknown section in the order is named (report-text-order)", _HRTE_Order)

_HRTE_Form() {
	AssertEqual("Windows (version unknown) (KDE)",
		_HCShare_FormOs(Map("driver", "windows", "sections", Map("system", Map("desktop", "KDE")))))
	AssertEqual("Windows (version unknown)", _HCShare_FormOs(Map("driver", "windows")))
	AssertEqual("unknown", _HCShare_FormVersion(Map(), 0))
	AssertEqual("dev source", _HCShare_FormVersion(Map(), Map("sections", Map("versions", Map("commit", "abc (git)")))))
}
Test("report text: the issue form names what is known (report-text-form)", _HRTE_Form)
