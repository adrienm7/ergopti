; tests/unit/gestures/engine/gesture_child.ahk

; ==============================================================================
; MODULE: Gesture Child Process
; DESCRIPTION:
; Runs one gesture driver file in its own AutoHotkey process, so a test can
; answer for the collaborators that file calls without replacing them in the
; suite's process.
; ==============================================================================

#Requires AutoHotkey v2.0




; Runs a script in its own AutoHotkey process, which includes the driver file
; under test and answers for its collaborators, and returns what it noted.
; @param DriverFile {String} Path below the Windows driver folder, or an absolute one.
; @param Body {Array} Script lines: the script itself, then the doubles.
_GMNU_RunChild(DriverFile, Body) {
	Directory := A_Temp . "\gesture-child-" . A_TickCount . "-" . Random(10000, 99999)
	DirCreate(Directory)
	Script := Directory . "\probe.ahk", Report := Directory . "\report.txt"
	Source := "#Requires AutoHotkey v2.0`n#NoTrayIcon`n#Warn All, Off`n"
		. '#Include "' . (InStr(DriverFile, ":") ? "" : A_ScriptDir . "\..\") . DriverFile . '"' . "`n"
		. "Note(Text) => FileAppend(Text . " . '"``n"' . ", A_Args[1], " . '"UTF-8"' . ")`n"
		. "try {`n"
	Doubles := ""
	InDoubles := false
	for Line in Body {
		if (Line == "; doubles")
			InDoubles := true
		else if InDoubles
			Doubles .= Line . "`n"
		else
			Source .= Line . "`n"
	}
	Source .= "} catch as Err {`n" . 'Note("ERROR " . Err.Message . " line " . Err.Line)' . "`n}`nExitApp(0)`n" . Doubles
	try {
		FileAppend(Source, Script, "UTF-8")
		Quote := Chr(34)
		Code := RunWait(Quote . A_AhkPath . Quote . " /ErrorStdOut=UTF-8 " . Quote . Script . Quote
			. " " . Quote . Report . Quote, Directory, "Hide")
		AssertEqual(0, Code, "the child script must run to its end: " . Script)
		AssertTrue(FileExist(Report) != "", "the child script noted nothing: " . Script)
		return FileRead(Report, "UTF-8")
	} finally DirDelete(Directory, true)
}
