; tests/support/platform_child.ahk

; ==============================================================================
; MODULE: Platform Adapter Child Runner
; DESCRIPTION:
; Runs one scenario of a fixture named fixtures/platform_child_* in a fresh
; AutoHotkey process and returns the lines it wrote. A platform adapter calls
; the OS through built-in functions, which only a script of its own may replace
; with recorders: the message handlers, hotkeys and timers it registers then
; end with that process, and the suite keeps the real built-ins.
; ==============================================================================

#Requires AutoHotkey v2.0

; @param Fixture {String} The part of a fixtures file name after "platform_child_".
; @param Scenario {String} The fixture's scenario.
; @returns {String} The lines the child wrote, without its closing "done".
PlatformChildRun(Fixture, Scenario) {
	Script := A_LineFile . "\..\..\fixtures\platform_child_" . Fixture
	Output := A_Temp . "\platform-child-" . DllCall("GetCurrentProcessId") . "-" . A_TickCount . "-" . Random(1000, 9999) . ".txt"
	Quote := Chr(34), Pid := 0
	try {
		Run(Quote . A_AhkPath . Quote . " /ErrorStdOut " . Quote . Script . Quote . " "
			. Quote . Output . Quote . " " . Scenario, A_Temp, "Hide", &Pid)
		if ProcessWaitClose(Pid, TEST_NATIVE_SETTLE_TIMEOUT_MS // 1000) {
			ProcessClose(Pid)
			throw Error("The child scenario " . Scenario . " did not end in time.")
		}
		Text := FileExist(Output) ? FileRead(Output, "UTF-8") : ""
	} finally {
		if FileExist(Output)
			FileDelete(Output)
	}
	if SubStr(Text, -5) != "done`n"
		throw Error("The child scenario " . Scenario . " did not finish: <" . Text . ">")
	return SubStr(Text, 1, -5)
}

; Compares a scenario's lines with the expected ones, in order.
PlatformChildExpect(Fixture, Scenario, Lines*) {
	Expected := ""
	for Line in Lines
		Expected .= Line . "`n"
	AssertEqual(Expected, PlatformChildRun(Fixture, Scenario), Fixture . " " . Scenario)
}
