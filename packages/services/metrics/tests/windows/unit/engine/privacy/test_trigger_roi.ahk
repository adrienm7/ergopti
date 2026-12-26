; tests/unit/metrics/engine/privacy/test_trigger_roi.ahk

; ==============================================================================
; MODULE: Trigger ROI Tests
; DESCRIPTION:
; The savings, the candidate words and the unused triggers, run in a process of
; their own (fixtures/metrics/trigger_roi_body.ahk): this one records the calls
; through functions of the same names.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/filesystem_write_lock.ahk

_KLTG_Run() {
	Report := _FSWL_Path()
	Script := _DriverDir . "\tests\fixtures\metrics\trigger_roi_body.ahk"
	try {
		Code := RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . Script . '" "' . Report . '"', , "Hide")
		AssertEqual(0, Code, "the process ends by itself")
		Lines := StrSplit(RTrim(FileRead(Report, "UTF-8"), "`n"), "`n")
		for Line in Lines
			AssertFalse(InStr(Line, "FAIL"), Line)
		AssertEqual("13 end", Lines.Length . " " . Lines[Lines.Length], "every case ran")
	} finally {
		if FileExist(Report)
			FileDelete(Report)
	}
}
Test("Trigger ROI: savings, candidate words and unused triggers (trigger-roi)", _KLTG_Run)
