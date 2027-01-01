; tests/support/metrics/child_cases.ahk

; ==============================================================================
; MODULE: Child Cases Fixture
; DESCRIPTION:
; Runs a script of tests/fixtures/metrics/ in a process of its own and asserts
; every case it reports. Such a script writes "pass name" or "FAIL name: reason"
; for each case to the file it is given, then "end".
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../filesystem_write_lock.ahk

; @param Script {String} The file's path from tests/fixtures/metrics/.
; @param Count {Integer} How many cases it runs.
ChildCases_Run(Script, Count) {
	Report := _FSWL_Path()
	try {
		Code := RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . _DriverDir . "\tests\fixtures\metrics\" . Script . '" "' . Report . '"',
			, "Hide")
		AssertEqual(0, Code, "the process ends by itself" . (FileExist(Report) ? " (its last line: "
			. RegExReplace(RTrim(FileRead(Report, "UTF-8"), "`n"), "s).*`n") . ")" : ""))
		Lines := StrSplit(RTrim(FileRead(Report, "UTF-8"), "`n"), "`n")
		for Line in Lines
			AssertFalse(SubStr(Line, 1, 5) == "FAIL ", Line)
		AssertEqual(Count + 1 . " end", Lines.Length . " " . Lines[Lines.Length], "every case ran")
	} finally {
		if FileExist(Report)
			FileDelete(Report)
	}
}
