; tests/unit/settings/engine/test_shortcuts_cache_answers.ahk

; ==============================================================================
; MODULE: Metrics Cache Admission Answers
; DESCRIPTION:
; Which stored rows may change the settings the metrics readers are given.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Rows =========
; =========================
; =========================

_SCA_ForeignRows() {
	Cache := Map(ConfigKey.METRICS, Map())
	Snapshot := { Rows: [{ Section: "layout", Key: "ergopti_base", Value: "yes", Raw: '"yes"' }],
		Source: "" }
	Admitted := _CS_AdmitMetricsCache(Cache, Snapshot, "config.toml")
	AssertEqual(0, Admitted[ConfigKey.METRICS].Count, "an outdated row of another section adds nothing")
}
Test("metrics cache: only metrics rows change the metrics settings", _SCA_ForeignRows)
