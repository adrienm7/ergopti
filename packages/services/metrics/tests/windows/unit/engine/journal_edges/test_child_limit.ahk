; tests/unit/metrics/engine/journal_edges/test_child_limit.ahk

; ==============================================================================
; MODULE: Limit of a Journal Child Tests
; DESCRIPTION:
; The cases of tests/fixtures/metrics/journal/ run in a process of their own, which
; ends itself when a change made it endless. A slow computer is no such change: a
; purge that was still going on was ended there, and its test failed.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Journal child: a slow one is let end by itself (journal-child-limit)",
	ChildCases_Run.Bind("journal\child_limit_body.ahk", 3))

; Runs the child as Mode says and asserts how it ended and what it said last.
_JCHL_Ends(Mode, Code, Said) {
	Report := _FSWL_Path()
	try {
		AssertEqual(Code, RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . _DriverDir
			. '\tests\fixtures\metrics\journal\child_limit_body.ahk" "' . Report . '" ' . Mode, , "Hide"))
		AssertEqual(Said, FileExist(Report) ? RegExReplace(FileRead(Report, "UTF-8"), "\[.*\]\s*$") : "")
	} finally {
		if FileExist(Report)
			FileDelete(Report)
	}
}
Test("Journal child: an endless one is ended (journal-child-limit)", () => _JCHL_Ends("endless", 3, ""))
; A window about the error held the whole suite: nobody closes it, and no timer runs under it.
Test("Journal child: an error of a timer is said and ends it (journal-child-limit)",
	() => _JCHL_Ends("broken", 4, "FAIL unhandled: from a timer: expected <1>, got <2>  "))
