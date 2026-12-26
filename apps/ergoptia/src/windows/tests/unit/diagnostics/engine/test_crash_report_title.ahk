; tests/unit/diagnostics/engine/test_crash_report_title.ahk

; ==============================================================================
; MODULE: Crash Report Window Title Tests
; DESCRIPTION:
; A crash report names the active application and never the window's title,
; whether the report is built in full or as the cheap snapshot.
; ==============================================================================

#Requires AutoHotkey v2.0




_CRTI_NoTitle() {
	Output := A_Temp . "\crash-title-" . A_TickCount . "-" . Random(1000, 9999) . ".txt"
	Script := A_LineFile . "\..\..\..\..\fixtures\crash_title_child.ahk"
	Pid := 0
	try {
		Run(Chr(34) . A_AhkPath . Chr(34) . " /ErrorStdOut " . Chr(34) . Script . Chr(34) . " "
			. Chr(34) . Output . Chr(34), A_Temp, "Hide", &Pid)
		AssertEqual(0, ProcessWaitClose(Pid, TEST_NATIVE_SETTLE_TIMEOUT_MS // 1000), "the child ends")
		AssertEqual("[]editor.exe|[]editor.exe", FileRead(Output, "UTF-8"), "the application, not the title")
	} finally {
		if ProcessExist(Pid)
			ProcessClose(Pid)
		if FileExist(Output)
			FileDelete(Output)
	}
}
Test("crash report: no report names the active window's title (crash-report-no-title)", _CRTI_NoTitle)
