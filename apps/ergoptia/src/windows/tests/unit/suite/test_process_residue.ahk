; tests/unit/suite/test_process_residue.ahk

; ==============================================================================
; MODULE: Process Residue Check
; DESCRIPTION:
; A test that keeps a process-wide owner must be red itself, and alone. Without
; that, the tests after it were, and which ones depended on the order: a failure
; that kept the configuration barrier turned twenty others red.
; ==============================================================================

#Requires AutoHotkey v2.0

_TPR_Names(Label, Take, Release) {
	Before := ProcessResidueHeld()
	Owner := Take.Call()
	try Left := _TestResidueLeft(Before, ProcessResidueHeld())
	finally Release.Call(Owner)
	AssertContains(Left, Label, "the check names what is held")
	AssertEqual("", _TestResidueLeft(Before, ProcessResidueHeld()), "and nothing once it is given back: " . Label)
}

_TPR_EveryOwnerIsSeen() {
	Path := A_Temp . "\ergopti_residue_" . A_ScriptHwnd . ".toml"
	_TPR_Names("configuration writer of", () => _ConfigWriteLeaseTryAcquire(Path), _ConfigWriteLeaseRelease)
	_TPR_Names("terminal configuration barrier", () => _ConfigWriteTerminalTryAcquire([Path]), _ConfigWriteTerminalRelease)
	_TPR_Names("after 60000 ms", () => TimerAfter(60, () => 0), TimerCancel)
	_TPR_Names("error window", () => _TPR_ErrorWindow(true), (*) => _TPR_ErrorWindow(false))
}
Test("process residue: every owner the driver keeps for the process is seen (process-residue)", _TPR_EveryOwnerIsSeen)

_TPR_ErrorWindow(Shown) {
	global _ED_Busy
	return _ED_Busy := Shown
}

_TPR_OnlyTheLeaverIsRed() {
	Results := A_Temp . "\ergopti_residue_" . A_ScriptHwnd . "_" . A_TickCount . ".tap"
	Saved := EnvGet("ERGOPTI_AHK_RESULTS_FILE")
	EnvSet("ERGOPTI_AHK_RESULTS_FILE", Results)
	try {
		RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . _DriverDir . '\tests\fixtures\framework_residue_fixture.ahk"', , "Hide")
		Tap := FileRead(Results, "UTF-8")
	} finally {
		EnvSet("ERGOPTI_AHK_RESULTS_FILE", Saved)
		try FileDelete(Results)
	}
	AssertContains(Tap, "`nok 1 - residue fixture gives back")
	AssertContains(Tap, "`nnot ok 2 - residue fixture keeps — Test LEFT process state behind (second owner)")
	AssertContains(Tap, "`nnot ok 3 - residue fixture fails holding — intentional residue fixture failure")
	AssertContains(Tap, "Test LEFT process state behind (third owner)", "a failed test answers for what it kept too")
	AssertContains(Tap, "`nok 4 - residue fixture innocent", "the test after it is not blamed")
}
Test("process residue: the test that keeps an owner is red, and the next is not (process-residue)", _TPR_OnlyTheLeaverIsRed)
