; tests/unit/diagnostics/engine/test_issue_report_behaviour.ahk

; ==============================================================================
; MODULE: Bug Report Text Behaviour (Windows)
; DESCRIPTION:
; Scalar rendering, key order, nesting, the Markdown fence and table escaping
; of the bug report, with exact expected text.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Snapshot Dump =======
; ================================
; ================================

_IRB_Scalars() {
	AssertEqual("0", _IssueReport_Scalar(0))
	AssertEqual("-3", _IssueReport_Scalar(-3))
	AssertEqual("2", _IssueReport_Scalar(2.0), "an integral float loses its fraction")
	AssertEqual("-1", _IssueReport_Scalar(-1.0))
	AssertEqual("1.25", _IssueReport_Scalar(1.25))
	AssertEqual("2.50", _IssueReport_Scalar(2.5), "two decimals")
	AssertEqual("(empty)", _IssueReport_Scalar(""))
	AssertEqual("0", _IssueReport_Scalar("0"), "the text zero is not empty")
}
Test("bug report: scalars render as in the Lua port", _IRB_Scalars)

_IRB_DumpNesting() {
	Snapshot := Map("b", 1, "a", 2, "_", 3, "B", 4, "m", Map(), "l", [], "n", Map("x", [Map("k", "v"), "w"]),
		"t", "one`r`ntwo`nthree")
	AssertEqual("B: 4`n_: 3`na: 2`nb: 1`nl: (none)`nm: (none)`nn:`n  x:`n    -`n      k: v`n    - w`nt: one`n  two`n  three",
		IssueReport_Dump(Snapshot))
}
Test("bug report: keys sort by code unit and empty containers are named", _IRB_DumpNesting)

_IRB_DumpRefusesNonMap() {
	Refused := false
	try IssueReport_Dump(["a"])
	catch TypeError
		Refused := true
	AssertTrue(Refused)
}
Test("bug report: the dump refuses a non-Map snapshot", _IRB_DumpRefusesNonMap)





; ===========================
; ===========================
; ======= 2/ Markdown =======
; ===========================
; ===========================

_IRB_Fence() {
	Tick := Chr(96)
	Three := Tick . Tick . Tick
	AssertEqual(Three, _IssueReport_Fence("no backtick"))
	AssertEqual(Three, _IssueReport_Fence(Tick . Tick), "two backticks still fit inside three")
	AssertEqual(Three . Tick, _IssueReport_Fence("a " . Three))
	AssertEqual(Three . Three, _IssueReport_Fence(Tick . " x " . Three . Tick . Tick . " y " . Tick),
		"one more than the longest run, wherever it is")
}
Test("bug report: the fence outgrows the longest backtick run", _IRB_Fence)

_IRB_Markdown() {
	Three := Chr(96) . Chr(96) . Chr(96)
	Info := Map("version", "1`r`n`n2", "os", "a|b", "driver", "windows", "generated_utc", "now",
		"warn_count", 2.0, "err_count", 0)
	Expected := "# " . Identifiers.App.DISPLAY_NAME . " diagnostics`n`n| Field | Value |`n| --- | --- |`n| Version | 1 2 |`n| Commit |  |`n"
		. "| OS | a\|b |`n| Driver | windows |`n| Generated (UTC) | now |`n| Warnings / errors this session | 2 / 0 |`n`n"
		. Three . "text`nBODY`n" . Three . "`n"
	AssertEqual(Expected, IssueReport_Markdown(Info, "BODY"))
}
Test("bug report: table cells stay on one line and escape the pipe", _IRB_Markdown)
