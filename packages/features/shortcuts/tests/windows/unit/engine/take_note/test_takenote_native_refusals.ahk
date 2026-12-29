; tests/unit/shortcuts/engine/take_note/test_takenote_native_refusals.ahk

; ==============================================================================
; MODULE: TakeNote Native Refusal Tests
; DESCRIPTION:
; What the native boundary answers when Windows refuses the window list, and the
; shortest delay it asks a timer for. A child script includes the production
; module and stands in for those two Windows calls.
; ==============================================================================

#Requires AutoHotkey v2.0+

; Runs Body after the production module in a child and returns what it wrote.
_TNNF_Run(StandIns, Body) {
	global _DriverDir
	Directory := A_Temp . "\takenote_native_" . A_TickCount . "_" . Random(1000, 999999)
	DirCreate(Directory)
	try {
		Owner := _DriverProductionFileForSymbol("TakeNoteRequest", _DriverDir)
		Script := Directory . "\child.ahk"
		Out := Directory . "\out.txt"
		FileAppend("#Requires AutoHotkey v2.0`n#NoTrayIcon`n#Warn All, Off`n#Include " . Owner . "`n"
			. StandIns . "`n" . Body . "`nExitApp(0)`n", Script, "UTF-8")
		AssertEqual(0, RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . Script . '" "' . Out . '"'),
			"the child ran to its end")
		return FileRead(Out, "UTF-8")
	} finally DirDelete(Directory, true)
}

_TNNF_RefusedWindowList() {
	Answer := _TNNF_Run("WinGetList(*) {`n throw OSError(5)`n}",
		'Found := _TakeNoteNative.FindWindow("Notes.txt")`n'
		. 'FileAppend(Type(Found) . ":" . Found, A_Args[1], "UTF-8-RAW")')
	AssertEqual("Integer:0", Answer, "a refused list names no window")
}
Test("take note native: a refused window list finds no window (takenote-native-refusals)",
	_TNNF_RefusedWindowList)

_TNNF_ShortestDelay() {
	Answer := _TNNF_Run('SetTimer(Callback, Period := 0, *) {`n FileAppend(Period . ";", A_Args[1], "UTF-8-RAW")`n}',
		"for Delay in [0, 1, 50]`n _TakeNoteNative.Schedule((*) => 0, Delay)")
	AssertEqual("-1;-1;-50;", Answer, "a one-shot of at least one millisecond")
}
Test("take note native: a timer is one-shot and waits at least a millisecond (takenote-native-refusals)",
	_TNNF_ShortestDelay)
