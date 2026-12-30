; tests/unit/metrics/engine/journal_edges/test_timestamp_edges.ahk

; ==============================================================================
; MODULE: Timestamp Edge Tests
; DESCRIPTION:
; A row's time is a real one in each of its parts: a part past its end is refused, not
; carried into the next, which would store the row at another moment.
; ==============================================================================

#Requires AutoHotkey v2.0

_KTE_PastTheEnd() {
	AssertEqual(59, KL_TimestampFields("2026-12-31 23:59:59")["min"])
	for Bad in ["2026-13-02 03:04:05", "2026-02-30 03:04:05", "2026-01-02 24:04:05", "2026-01-02 03:60:05",
		"2026-01-02 03:04:61"] {
		AssertEqual(0, KL_TimestampFields(Bad), Bad)
		AssertEqual("", KL_TimestampShift(Bad, 5), Bad)
	}
}
Test("Timestamp edges: a part past its end makes no time (timestamp-edges)", _KTE_PastTheEnd)
