; tests/unit/shortcuts/engine/workflows/test_effects_shell.ahk

; ==============================================================================
; MODULE: User Workflow Shell Step (Windows)
; DESCRIPTION:
; Drives the shell step of workflows/engine/effects.ahk: real hidden commands
; that only print, exit or wait, the end of a child over capture files the test
; writes, and the cancel of a running one. A step answers once, and its capture
; files never stay behind.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Harness =========================
; ============================================
; ============================================

; A pending step over two capture files holding Out and Err.
_A5S_State(Out := 0, Err := 0) {
	static Count := 0
	Count += 1
	Stem := A_Temp . "\a5_workflow_shell_" . ProcessExist() . "_" . Count
	State := { Answers: [], Out: Stem . ".out", Err: Stem . ".err", Over: false, Handle: 0 }
	State.Done := (Ok, Value) => State.Answers.Push([Ok, Value])
	if Out is String
		FileAppend(Out, State.Out, "UTF-8-RAW")
	if Err is String
		FileAppend(Err, State.Err, "UTF-8-RAW")
	return State
}

_A5S_Gone(State) {
	return !FileExist(State.Out) && !FileExist(State.Err)
}

; The capture files the shell step currently has on disk.
_A5S_Captures() {
	Count := 0
	loop files, A_Temp . "\ergopti_workflow_shell_" . ProcessExist() . "_*"
		Count += 1
	return Count
}

; Starts a real hidden command and waits for its answer.
_A5S_Run(Command, Env := 0) {
	Answers := []
	Cancel := _WorkflowShell(Command, Env is Map ? Env : Map(), 10000, (Ok, Value) => Answers.Push([Ok, Value]))
	_A5S_Wait(() => Answers.Length > 0)
	AssertEqual(1, Answers.Length, "a shell step answers once: " . Command)
	return { Ok: Answers[1][1], Value: Answers[1][2], Cancel: Cancel }
}

; The bound only ends a real hang.
_A5S_Wait(Ready) {
	global TEST_NATIVE_SETTLE_TIMEOUT_MS
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	while !Ready.Call() && A_TickCount < Deadline
		Sleep(10)
	return Ready.Call()
}




; ============================================
; ============================================
; ======= 2/ Real commands ===================
; ============================================
; ============================================

_A5S_Output() {
	Run := _A5S_Run("echo hello")
	AssertEqual(1, Run.Ok)
	AssertEqual("hello", Run.Value, "the output without its final line break")
	AssertTrue(HasMethod(Run.Cancel, "Call"), "a started command can be canceled")
	AssertEqual(0, _A5S_Captures(), "no capture stays behind")
	Run.Cancel.Call()
	Run := _A5S_Run("echo %ERGOPTI_VAR_who%", Map("ERGOPTI_VAR_who", "a5 value"))
	AssertEqual("a5 value", Run.Value, "a variable reaches the command in its environment")
	Run := _A5S_Run("echo one`necho two")
	AssertEqual(1, InStr(Run.Value, "one"), "the lines of a command all run")
	AssertContains(Run.Value, "two")
	AssertFalse(InStr(Run.Value, "`r"), "line breaks are plain")
}
Test("workflow shell: a command's output is the step's value (a5-shell)", _A5S_Output)

_A5S_Failure() {
	global LOGGER_MIN_LEVEL
	Run := 0
	Log := _A5P_Log(() => Run := _A5S_Run("exit 3"))
	AssertEqual(0, Run.Ok)
	AssertEqual("step_failed", Run.Value)
	AssertContains(Log, "shell step exited with code 3")
	AssertEqual(0, _A5S_Captures())
}
Test("workflow shell: a command that fails is a failed step (a5-shell)", _A5S_Failure)

_A5S_Cancel() {
	Answers := []
	Before := A_TickCount
	Cancel := 0
	Log := _A5P_Log(() => Cancel := _WorkflowShell("ping -n 3 127.0.0.1 >nul & echo late", Map(), 10000,
		(Ok, Value) => Answers.Push(Value)))
	AssertContains(Log, "shell step started")
	Cancel.Call()
	Cancel.Call()
	; A longer command started afterwards: by its end the canceled one would be over.
	_A5S_Run("ping -n 5 127.0.0.1 >nul")
	AssertEqual(0, Answers.Length, "a canceled command answers nothing")
	AssertEqual(0, _A5S_Captures(), "and leaves no capture")
}
Test("workflow shell: canceling a running command silences it (a5-shell)", _A5S_Cancel)

_A5S_CannotStart() {
	Saved := EnvGet("USERPROFILE")
	Answers := []
	Cancel := 1
	Log := ""
	try {
		EnvSet("USERPROFILE", "Z:\a5\no\such\folder")
		Log := _A5P_Log(() => Cancel := _WorkflowShell("echo x", Map(), 10000, (Ok, Value) => Answers.Push([Ok, Value])))
	} finally EnvSet("USERPROFILE", Saved)
	AssertEqual(0, Cancel, "nothing to cancel")
	AssertEqual(1, Answers.Length)
	AssertEqual(0, Answers[1][1])
	AssertEqual("step_failed", Answers[1][2], "a command that cannot start is a failed step")
	AssertFalse(InStr(Log, "shell step started"))
}
Test("workflow shell: a command that cannot start is a failed step (a5-shell)", _A5S_CannotStart)




; ============================================
; ============================================
; ======= 3/ The end of a child ==============
; ============================================
; ============================================

_A5S_Done() {
	State := _A5S_State("a`r`nb`r`n`r`n", "noise")
	AssertEqual(1, _WorkflowShellDone(State, 0, "extra"))
	AssertEqual(1, State.Answers.Length)
	AssertEqual(1, State.Answers[1][1])
	AssertEqual("a`nb", State.Answers[1][2], "line breaks are normalized, the trailing ones dropped")
	AssertTrue(_A5S_Gone(State), "both captures are removed")
	AssertEqual(1, _WorkflowShellDone(State, 0), "a second end is ignored")
	AssertEqual(1, _WorkflowShellDone(State, 5))
	_WorkflowShellSettle(State, false, "step_failed")
	AssertEqual(1, State.Answers.Length, "a step answers once")
}
Test("workflow shell: the end of a child answers once with its output (a5-shell)", _A5S_Done)

_A5S_Refusals() {
	for Code in [1, "none"] {
		State := _A5S_State("out", "err")
		Log := Code == "none" ? _A5P_Log(() => _WorkflowShellDone(State)) : _A5P_Log(() => _WorkflowShellDone(State, 1))
		AssertEqual(1, State.Answers.Length)
		AssertEqual(0, State.Answers[1][1])
		AssertEqual("step_failed", State.Answers[1][2])
		AssertContains(Log, "exited with code " . (Code == "none" ? "?" : "1"))
		AssertTrue(_A5S_Gone(State))
	}
	Limit := TimingsGet("limits", "user_action_output_bytes")
	Full := ""
	loop Limit
		Full .= "a"
	State := _A5S_State(Full)
	_WorkflowShellDone(State, 0)
	AssertEqual(1, State.Answers[1][1], "an output at the bound is kept")
	AssertEqual(Limit, StrLen(State.Answers[1][2]))
	State := _A5S_State(Full . "a")
	Log := _A5P_Log(() => _WorkflowShellDone(State, 0))
	AssertEqual(0, State.Answers[1][1], "one byte more is refused")
	AssertEqual("step_failed", State.Answers[1][2])
	AssertContains(Log, "too large or not UTF-8")
	State := _A5S_State()
	Bytes := Buffer(2, 0xFF)
	FileOpen(State.Out, "w", "UTF-8-RAW").RawWrite(Bytes)
	_WorkflowShellDone(State, 0)
	AssertEqual(0, State.Answers[1][1], "an output that is not UTF-8 is refused")
}
Test("workflow shell: a failed child and an unreadable output are failed steps (a5-shell)", _A5S_Refusals)

_A5S_CancelState() {
	State := _A5S_State("o", "e")
	Stopped := []
	State.Handle := { terminate: (*) => Stopped.Push(1) }
	_WorkflowShellCancel(State)
	_WorkflowShellCancel(State)
	AssertEqual(1, Stopped.Length, "the child is killed once")
	AssertEqual(1, State.Over)
	AssertTrue(_A5S_Gone(State), "its captures are removed")
	_WorkflowShellDone(State, 0)
	AssertEqual(0, State.Answers.Length, "its late end is ignored")
	State := _A5S_State("o", "e")
	State.Handle := { terminate: (*) => _A5S_Raise() }
	Log := _A5P_Log(() => _WorkflowShellCancel(State))
	AssertContains(Log, "could not be stopped (Error)")
	AssertTrue(_A5S_Gone(State), "a child that refuses to die still loses its captures")
}
_A5S_Raise() {
	throw Error("cannot terminate")
}
Test("workflow shell: cancel kills the child and removes its captures (a5-shell)", _A5S_CancelState)

; A capture another program still holds cannot be removed: the log says so.
_A5S_HeldCapture() {
	_A5S_HoldOne(_WorkflowShellCancel)
	_A5S_HoldOne(_A5S_Settle)
}
_A5S_Settle(State) {
	_WorkflowShellSettle(State, true, "v")
}
_A5S_HoldOne(End) {
	; A read-only capture cannot be deleted.
	State := _A5S_State("o", "e")
	State.Handle := { terminate: (*) => 0 }
	FileSetAttrib("+R", State.Out)
	Log := _A5S_EndLog(End, State)
	FileSetAttrib("-R", State.Out)
	FileDelete(State.Out)
	AssertContains(Log, "A capture of a workflow shell step could not be deleted.")
	AssertFalse(FileExist(State.Err), "the other one is removed")
	Fresh := _A5S_State("o", "e")
	Fresh.Handle := { terminate: (*) => 0 }
	AssertFalse(InStr(_A5S_EndLog(End, Fresh), "could not be deleted"), "removed captures warn of nothing")
}
_A5S_EndLog(End, State) {
	return _A5P_Log(() => End.Call(State))
}
Test("workflow shell: a capture that cannot be removed is reported (a5-shell)", _A5S_HeldCapture)
