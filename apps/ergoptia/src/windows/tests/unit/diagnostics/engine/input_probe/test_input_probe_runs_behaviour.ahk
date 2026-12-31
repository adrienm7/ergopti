; tests/unit/diagnostics/engine/input_probe/test_input_probe_runs_behaviour.ahk

; ==============================================================================
; MODULE: Input Probe Runs Tests
; DESCRIPTION:
; Drives both Debug checks end to end (admission, target window, repetitions,
; hook phases, clipboard custody, skip and pause, dialogs) in one child process
; whose every native boundary is a recording double, built from the real module
; read at run time. See fixtures/input_probe_runs_body.ahk.
; ==============================================================================





; ============================
; ============================
; ======= 1/ Child run =======
; ============================
; ============================

_IPRB_CaseNames() {
	static Names := ["admission", "refused_runs", "open_target", "open_target_refused",
		"send_complete", "send_default_reps", "send_fail", "send_clipboard_refused", "send_no_window",
		"send_focus_lost", "send_lost_in_warmup", "send_skipped", "skipped_while_opening", "send_paused",
		"rep_timing", "rep_deadline", "rep_refused", "rep_rival", "rep_parent",
		"hook_complete", "hook_inconclusive", "hook_abort_each_phase", "hook_no_window",
		"hook_removal_refused", "hook_proc", "hook_inject",
		"command_declined", "command_aborted", "command_skipped", "command_results", "console_open"]
	return Names
}

; The doubles and the cases; the last one calls the entry point.
_IPRB_FixtureIncludes() {
	global _DriverDir
	Includes := ""
	for Name in ["input_probe_runs_doubles.ahk", "input_probe_runs_send_cases.ahk", "input_probe_runs_body.ahk"]
		Includes .= "#Include " . _DriverDir . "\tests\fixtures\" . Name . "`n"
	return Includes
}

; The real module and console adapter without their includes, and with the one
; window construction pointed at the recording window.
_IPRB_ChildSource() {
	global _DriverDir
	Probe := FSReadStrict(_DriverProductionFileForSymbol("InputProbe_RunHookOrder"))
	Probe := RegExReplace(Probe, "m)^#Include\s+\.\./\S+\R", "", &Stripped)
	AssertEqual(3, Stripped, "every include of the probe is replaced by the child's doubles")
	Probe := StrReplace(Probe, 'Window := Gui(', 'Window := _H_NewGui(', true, &Windows)
	AssertEqual(1, Windows, "the probe builds exactly one window")
	Console := FSReadStrict(_DriverProductionFileForSymbol("ConsoleWindow_ReadRatios"))
	SplitPath(_DriverProductionFileForSymbol("ConsoleWindow_ReadRatios"), , &ConsoleDir)
	Adapter := FSReadStrict(ConsoleDir . "\..\adapters\console_window.ahk")
	Adapter := RegExReplace(Adapter, "m)^#Include\s+%A_LineFile%\S+\R", "")
	return "#Requires AutoHotkey v2.0`n#SingleInstance Off`n#NoTrayIcon`n#Warn All, Off`n"
		. "#Include " . _DriverDir . "\_generated\config_keys.ahk`n"
		. "#Include " . _DriverProductionFileForSymbol("TestProgress_Text") . "`n"
		. StrReplace(Probe, Chr(0xFEFF)) . "`n" . StrReplace(Adapter, Chr(0xFEFF)) . "`n"
		. _IPRB_FixtureIncludes()
}

_IPRB_Complete(State, Code, Output, ErrorText) {
	State.Calls += 1
	State.Code := Code
	State.Output := Output
	State.ErrorText := ErrorText
}

; Runs every case once; later tests read the same transcript, or the same
; failure: a child that never settles must not be started again by each case.
_IPRB_Transcript() {
	static Transcript := "", Failed := 0
	if IsObject(Failed)
		throw Failed
	if (Transcript != "")
		return Transcript
	try
		Transcript := _IPRB_RunChild()
	catch Any as Failure {
		Failed := Failure
		throw Failure
	}
	return Transcript
}

_IPRB_RunChild() {
	Directory := A_Temp . "\input_probe_runs_" . A_ScriptHwnd . "_" . A_TickCount
	FSCreateDirectoryExclusiveStrict(Directory)
	State := {Calls: 0, Code: -1, Output: "", ErrorText: ""}
	Handle := 0
	Names := ""
	for Name in _IPRB_CaseNames()
		Names .= (Names == "" ? "" : ",") . Name
	try {
		Script := Directory . "\subject.ahk"
		FileAppend(_IPRB_ChildSource(), Script, "UTF-8")
		Handle := ShellRunner_SpawnTreeOwned(A_AhkPath, ["/ErrorStdOut=UTF-8", Script, Names],
			_IPRB_Complete.Bind(State))
		AssertTrue(Handle.start(), "the probe child must start")
		Started := A_TickCount
		while State.Calls == 0 && TickElapsed(Started) < 180000 {
			_SR_TreePoll()
			Sleep(20) ; host-bound: poll interval while the child process runs
		}
		AssertEqual(1, State.Calls, "the probe child must settle")
		AssertEqual(0, State.Code, "the probe child must run: " . State.Output . State.ErrorText)
	} finally {
		if IsObject(Handle)
			Handle.terminate()
		DirDelete(Directory, true)
	}
	return "`n" . StrReplace(State.Output, "`r")
}

_IPRB_Case(Name) {
	Transcript := _IPRB_Transcript()
	Line := RegExMatch(Transcript, "m)^(?:PASS|FAIL) " . Name . "(?: ::.*)?$", &Found) ? Found[0] : "no result line: " . Transcript
	AssertEqual("PASS " . Name, Line, "input probe case " . Name)
}

for _IPRB_Name in _IPRB_CaseNames()
	Test("Input probe run: " . StrReplace(_IPRB_Name, "_", " ") . " (input-probe-runs-behaviour)",
		_IPRB_Case.Bind(_IPRB_Name))
