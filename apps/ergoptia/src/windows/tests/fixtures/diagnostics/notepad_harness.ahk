; tests/fixtures/diagnostics/notepad_harness.ahk

; ==============================================================================
; MODULE: Notepad Diagnostic Harness
; DESCRIPTION:
; Included, by a generated wrapper, just before the diagnostic itself,
; notepad-callers.ahk, the way notepad-callers.ps1 includes the driver before it.
; Its first argument names what to exercise; it prints one line per case.
; The « main » mode returns so that the diagnostic's own entry point runs.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\notepad_fake_editor.ahk
#Include %A_LineFile%\..\notepad_fake_driver.ahk
#Include %A_LineFile%\..\notepad_harness_cases.ahk
#Include %A_LineFile%\..\notepad_harness_edges.ahk

Say(Line) => FileAppend(Line . "`n", "*", "UTF-8-RAW")

HarnessUncaught(Failure, Mode) {
	Say("UNCAUGHT " . Type(Failure) . ": " . Failure.Message)
	ExitApp(9)
}
OnError(HarnessUncaught)

HarnessStart() {
	global Fault
	if !IsSet(_OWNED_NOTEPAD_DIAGNOSTIC_RUNNER) || !_OWNED_NOTEPAD_DIAGNOSTIC_RUNNER
		return
	if !HostGivesForeground() {
		Say("no-foreground")
		ExitApp(3)
	}
	switch A_Args[1] {
		case "probe": ProbeCases()
		case "port": PortCases()
		case "wait-debt": WaitDebtCase()
		case "caller": CallerCases()
		case "edges": EdgeCases()
		case "fatal":
			try throw ValueError("broken on purpose")
			catch as Failure
				CallerFatal(Failure, "Return")
		case "main":
			HarnessMain(A_Args[2])
			return
	}
	ExitApp(0)
}
HarnessStart()

; A host that keeps a child process off the foreground cannot run these cases.
; The trial window stays until the process ends. When it was destroyed here, the desktop
; took the foreground in its place, and on a busy host did so only after the fake editor
; had been activated: the diagnostic then rightly said that its window was refused.
HostGivesForeground() {
	static Window := Gui("+AlwaysOnTop", "foreground trial")
	Window.Show("w100 h50")
	WinActivate("ahk_id " . Window.Hwnd)
	return WinWaitActive("ahk_id " . Window.Hwnd, , 2) != 0 ; host-bound: a child without the framework asks once
}
