; tests/fixtures/platform_child_common.ahk

; ==============================================================================
; MODULE: Platform Child Prelude
; DESCRIPTION:
; The line writer and failure report every platform child fixture shares. A
; fixture is run by PlatformChildRun with the output file and the scenario.
; ==============================================================================

#Requires AutoHotkey v2.0
#Warn All, Off
#NoTrayIcon
#SingleInstance Off

global CHILD_OUT := A_Args[1]
global CHILD_SCENARIO := A_Args[2]
OnError(_ChildFail)
OnExit(_ChildSweep)

; A scenario's scratch files are named after its output, which the parent reads.
_ChildSweep(*) {
	global CHILD_OUT
	; Told apart by its name: the full path spells a short folder (RUNNER~1) in full,
	; and the output was then swept with the scratch files.
	SplitPath(CHILD_OUT, &OutputName)
	loop files, CHILD_OUT . "*", "FD" {
		if (A_LoopFileName = OutputName)
			continue
		if InStr(A_LoopFileAttrib, "D") {
			try DirDelete(A_LoopFileFullPath, true)
		} else {
			try FileDelete(A_LoopFileFullPath)
		}
	}
}

; Writes one line the parent compares.
Out(Text) {
	global CHILD_OUT
	FileAppend(Text . "`n", CHILD_OUT, "UTF-8-RAW")
}

; Runs the fixture's scenario function, then ends the process.
ChildMain(Scenarios) {
	global CHILD_SCENARIO
	Scenarios[CHILD_SCENARIO].Call()
	Out("done")
	ExitApp(0)
}

_ChildFail(Err, *) {
	Out("ERROR " . Type(Err) . ": " . Err.Message . " at " . RegExReplace(Err.File, ".*\\") . ":" . Err.Line . " " . Err.Extra)
	ExitApp(3)
}
