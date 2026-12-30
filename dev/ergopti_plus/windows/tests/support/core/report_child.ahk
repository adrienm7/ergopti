; tests/support/core/report_child.ahk

; ==============================================================================
; MODULE: Report Child
; DESCRIPTION:
; Runs a fixture script in a process of its own, with a report file as its first
; argument, and gives back the lines it wrote. For code tried over stand-ins of
; built-in functions, or in a process that has done nothing yet.
; ==============================================================================

#Requires AutoHotkey v2.0

; @param Fixture {String} The script below tests\.
; @param Arguments {String} More arguments, already quoted.
; @returns {Map} Each « label: text » line of the report, by its label.
TestReportOfChild(Fixture, Arguments := "") {
	global _DriverDir, TEST_NATIVE_SETTLE_TIMEOUT_MS
	Path := A_Temp . "\report_child_" . ProcessExist() . "_" . A_TickCount . "_" . Random(100000, 999999) . ".txt"
	Run('"' . A_AhkPath . '" /ErrorStdOut "' . _DriverDir . "\tests\" . Fixture . '" "' . Path . '" ' . Arguments, , "Hide", &ChildPid)
	try {
		if ProcessWaitClose(ChildPid, TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000)
			throw Error("The child " . Fixture . " did not end within its bound.")
		if !FileExist(Path)
			throw Error("The child " . Fixture . " wrote no report.")
		Report := Map()
		for Line in StrSplit(RTrim(FileRead(Path, "UTF-8"), "`n"), "`n") {
			if !RegExMatch(Line, "^(.*?): (.*)$", &Part)
				throw Error("The child " . Fixture . " wrote « " . Line . " ».")
			Report[Part[1]] := Part[2]
		}
		return Report
	} finally {
		if ProcessExist(ChildPid)
			ProcessClose(ChildPid)
		if FileExist(Path)
			FileDelete(Path)
	}
}

; Where two texts part, with what comes before it: a long line is cut in a message, and
; what differs past the cut would never be known.
_ReportFromDifference(Wanted, Got) {
	KEPT_BEFORE := 60
	loop Max(StrLen(Wanted), StrLen(Got))
		if (SubStr(Wanted, A_Index, 1) !== SubStr(Got, A_Index, 1))
			return Max(A_Index - KEPT_BEFORE, 1)
	return 1
}

; Compares a report with the lines expected, one by one, and counts them.
; @param Expected {Array} Label and text by turns.
; @param Report {Map} From TestReportOfChild.
AssertChildReport(Expected, Report) {
	loop Expected.Length // 2 {
		Label := Expected[2 * A_Index - 1]
		Wanted := Expected[2 * A_Index], Got := Report.Get(Label, "(no such line)")
		From := _ReportFromDifference(Wanted, Got)
		AssertEqual(SubStr(Wanted, From), SubStr(Got, From), Label . (From > 1 ? ", from character " . From : ""))
	}
	AssertEqual(Expected.Length // 2, Report.Count, "every line is expected")
}
