; tests/unit/metrics/engine/reader_edges/test_manifest_answers.ahk

; ==============================================================================
; MODULE: Manifest Largest Values Tests
; DESCRIPTION:
; The largest burst and session of an application over several rows of a day:
; the largest stays, as it was first read, and what is no number changes nothing.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk
#Include %A_ScriptDir%/support/metrics/stand_ins.ahk





; ==============================
; ==============================
; ======= 1/ The largest =======
; ==============================
; ==============================

; The cell a sum makes of rows of one application's day, each given by the values
; of Fields; every other field of Zero is 0.
_RQM_Cell(Sum, Zero, Rows) {
	Read := []
	for Values in Rows {
		Row := Map("date", "2026-03-04", "app", "a.exe")
		for Name in Zero
			Row[Name] := 0
		for Name, Value in Values
			Row[Name] := Value
		Read.Push(Row)
	}
	Manifest := Map()
	StandIns_Run([KLR_ProjectionQuery, (*) => Read], () => Sum(7, Manifest, ""))
	return Manifest["2026-03-04"]["a.exe"]
}

_RQM_Shown(Cell, Fields*) {
	Text := ""
	for Name in Fields
		Text .= Type(Cell[Name]) . " " . Cell[Name] . " "
	return Text
}

_RQM_Largest(Home) {
	Bursts := ["count_total", "max_cpm", "max_chars", "inter_count", "inter_sum", "inter_sumsq", "source_rows", "length_buckets_json"]
	Burst(Rows*) => _RQM_Shown(_RQM_Cell(KLR__SumBurst, Bursts, Rows), "burst_max_cpm", "burst_max_chars")
	AssertEqual("Integer 5 Integer 6 ", Burst(Map("max_cpm", 5, "max_chars", 6, "length_buckets_json", ""),
		Map("max_cpm", 5.0, "max_chars", 6.0, "length_buckets_json", ""), Map("max_cpm", 3, "max_chars", 2, "length_buckets_json", "")), "the largest burst")
	Sessions := ["count_total", "longest_ms", "longest_chars", "total_active_ms", "durations_json"]
	Session(Rows*) => _RQM_Shown(_RQM_Cell(KLR__SumSession, Sessions, Rows), "session_longest_ms", "session_longest_chars")
	AssertEqual("Integer 7 Integer 8 ", Session(Map("longest_ms", 7, "longest_chars", 8, "durations_json", ""),
		Map("longest_ms", 7.0, "longest_chars", 8.0, "durations_json", ""), Map("longest_ms", "z", "longest_chars", "z", "durations_json", ""),
		Map("longest_ms", 2, "longest_chars", 3, "durations_json", "")), "the longest session")
	ReaderStore_ForgetLines(Home.Lines)
	Session(Map("durations_json", "{}"))
	Said := ReaderLedger_Said(Home.Lines)
	AssertEqual(1, Said.Length)
	AssertTrue(InStr(Said[1], "Invalid session durations JSON shape ignored; expected an array."), Said[1])
}
Test("Manifest answers: the largest burst and session of a day stay (manifest-answers-largest)", ReaderLedger_Build.Bind(_RQM_Largest))
