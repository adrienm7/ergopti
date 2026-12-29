; tests/fixtures/onboarding/onboarding_child.ahk

; ==============================================================================
; MODULE: Onboarding Child Runner
; DESCRIPTION:
; Runs one scenario of an onboarding fixture beside a shipped onboarding source,
; in a private process whose machine ports the fixture provides, and returns
; what it wrote.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\support\long_temp.ahk

; @param Production {String} Shipped source, from the driver root.
; @param Fixture {String} File name below fixtures\onboarding\, which runs A_Args[1].
; @param Mode {String} The fixture's scenario.
; @returns {String} Its lines joined by LF, its private folder named <folder>.
OnboardingChildRun(Production, Fixture, Mode) {
	global _DriverDir
	static Serial := 0
	Folder := TestLongTemp() . "\ergopti-onboarding-child-" . A_ScriptHwnd . "-" . A_TickCount . "-" . ++Serial
	DirCreate(Folder)
	try {
		Script := Folder . "\subject.ahk", Output := Folder . "\out.txt"
		FileAppend("#Requires AutoHotkey v2.0`n#NoTrayIcon`n#Warn All, Off`n"
			. "#Include " . _DriverDir . "\" . Production . "`n"
			. "#Include " . _DriverDir . "\tests\fixtures\onboarding\" . Fixture . "`n", Script, "UTF-8")
		EnvSet("ERGOPTI_TEST_SETTLE_MS", TEST_NATIVE_SETTLE_TIMEOUT_MS)
		RunWait(A_ComSpec . ' /c ""' . A_AhkPath . '" /ErrorStdOut=UTF-8 "' . Script . '" ' . Mode
			. ' > "' . Output . '" 2>&1"', , "Hide")
		return StrReplace(RTrim(StrReplace(FileRead(Output, "UTF-8"), "`r", ""), "`n"), Folder, "<folder>")
	} finally DirDelete(Folder, true)
}

; The lines a scenario must write, in order, as OnboardingChildRun returns them.
OnboardingChildLines(Lines) {
	Text := ""
	for Line in Lines
		Text .= (A_Index > 1 ? "`n" : "") . Line
	return Text
}
