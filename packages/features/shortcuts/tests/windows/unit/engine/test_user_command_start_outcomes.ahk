; tests/unit/shortcuts/engine/test_user_command_start_outcomes.ahk

; ==============================================================================
; MODULE: User Command Start and Stop (Windows)
; DESCRIPTION:
; What a run_command binding answers when it starts, is busy, cannot start or is
; withdrawn at each point of its start, how it is polled and how a stop is
; acknowledged. The process is a recording double: nothing is launched.
; ==============================================================================

#Requires AutoHotkey v2.0

; A private command owner: recording process, timers, ports and captures.
class _A4Cmd {
	static W := 0
}

_A4CmdWorld() {
	return {Spawns: [], Timers: [], Notices: [], Copied: [], Typed: [], Terminals: [], Deleted: [],
		Terminations: 0, Starts: 0, StartResult: 1, Receipt: 1, DuringStart: 0, DuringSpawn: 0,
		TerminalResult: true, Records: 0}
}

_A4CmdHandle() {
	return {start: _A4CmdStart, terminate: _A4CmdTerminate}
}

_A4CmdStart(*) {
	World := _A4Cmd.W
	World.Starts += 1
	if World.DuringStart
		World.DuringStart.Call()
	return World.StartResult
}

_A4CmdTerminate(*) {
	World := _A4Cmd.W
	World.Terminations += 1
	return World.Receipt
}

_A4CmdSpawn(Args*) {
	World := _A4Cmd.W
	World.Spawns.Push(Args)
	if World.DuringSpawn
		World.DuringSpawn.Call()
	return _A4CmdHandle()
}

; Runs Body(World, Entries) with every outward effect recorded.
_A4CmdCase(Body) {
	global _UserCommandEntries, _UserActionPorts, GestureActionParameters
	Saved := {Entries: _UserCommandEntries, Ports: _UserActionPorts, Parameters: GestureActionParameters}
	_A4Cmd.W := World := _A4CmdWorld()
	try {
		_UserCommandEntries := Map()
		_UserActionPorts := Map(
			"notify", (Text) => World.Notices.Push(Text),
			"copy", (Text) => (World.Copied.Push(Text), true),
			"type", (Text) => (World.Typed.Push(Text), true),
			"open_terminal", (Line) => (World.Terminals.Push(Line), World.TerminalResult),
			"shell_open", (*) => false)
		GestureActionParameters := Map()
		World.Records := _A4Logs()
		_A4Stub(ShellRunner_SpawnTreeOwnedCommand, _A4CmdSpawn)
		_A4Stub(TimerSetCallback, (Callback, Period) => (World.Timers.Push([Callback, Period]), "armed"))
		_A4Stub(FSDelete, (Path) => (World.Deleted.Push(Path), true))
		Body.Call(World)
	} finally {
		_A4Unstub()
		_UserCommandEntries := Saved.Entries, _UserActionPorts := Saved.Ports
		GestureActionParameters := Saved.Parameters
		_A4Cmd.W := 0
	}
}

_A4CmdBind(Binding, Command, Mode := "hidden", Output := "none") {
	global GestureActionParameters
	GestureActionParameters[GestureActionParameterKey(Binding, "run_command")] :=
		UserActionSpellCommand(Command, Mode, Output)
}

_A4CmdStarts(World) {
	global _UserCommandEntries, _UserCommandCounter
	_A4CmdBind("a4", "echo one`necho two", "hidden", "copy")
	Before := _UserCommandCounter, Started := A_TickCount
	AssertTrue(UserActions_RunCommand("a4") == true)
	Entry := _UserCommandEntries["a4"]
	Stem := A_Temp . "\ergopti_user_command_" . ProcessExist() . "_" . (Before + 1)
	AssertEqual(Stem . ".out", Entry["out"])
	AssertEqual(Stem . ".err", Entry["err"])
	AssertEqual("copy", Entry["output"])
	AssertEqual("a4", Entry["binding"])
	AssertTrue(Entry["started"] >= Started && Entry["started"] <= A_TickCount)
	AssertEqual("", Entry["stop_cause"])
	AssertFalse(Entry["finished"])
	AssertFalse(Entry["acquiring"])
	AssertFalse(Entry["completion_seen"])
	AssertTrue(Entry["start_attempted"])
	Args := World.Spawns[1]
	AssertEqual(A_WinDir . "\System32\cmd.exe", Args[1])
	AssertEqual(EnvGet("USERPROFILE"), Args[4])
	AssertEqual(0, Args[8])
	AssertEqual(false, Args[9])
	AssertEqual(true, Args[10])
	AssertEqual(1, World.Starts)
	AssertEqual(1, World.Timers.Length)
	AssertEqual(-TimingsGet("gestures", "aux_shell_cleanup_retry_ms"), World.Timers[1][2])
	AssertTrue(World.Timers[1][1] == Entry["poll"])
	AssertContains(_A4LogText(World.Records), "start UserActions Running the command")
	AssertTrue(UserActions_RunCommand("a4") == false, "a running command is not started twice")
	AssertTrue(_UserCommandEntries["a4"] == Entry, "and keeps its entry")
	AssertEqual(1, World.Spawns.Length)
	AssertContains(_A4LogText(World.Records), "warn UserActions The command of binding 'a4' is still running")
}
Test("user command: a press starts one captured command (user-command-start)", _A4CmdCase.Bind(_A4CmdStarts))

_A4CmdEnvironmentAndLine(World) {
	Given := []
	_A4Stub(ShellRunner_BuildEnvironment, (Overrides) => (Given.Push(Overrides), "block"))
	_A4CmdBind("a4", "a`nb")
	UserActions_RunCommand("a4")
	AssertEqual(3, Given[1].Count)
	AssertEqual("a & b", Given[1]["ERGOPTI_USER_COMMAND"])
	AssertContains(Given[1]["ERGOPTI_USER_COMMAND_OUT"], ".out")
	AssertContains(Given[1]["ERGOPTI_USER_COMMAND_ERR"], ".err")
	AssertEqual("block", World.Spawns[1][3])
	Shell := A_WinDir . "\System32\cmd.exe"
	CodePage := '"' . A_WinDir . '\System32\chcp.com"'
	Line := '"' . Shell . '" /d /v:on /s /c "' . CodePage . ' 65001 >nul & >"!ERGOPTI_USER_COMMAND_OUT!" 2>"'
		. '!ERGOPTI_USER_COMMAND_ERR!" "' . Shell . '" /d /s /c "!ERGOPTI_USER_COMMAND!""'
	AssertEqual(Line, World.Spawns[1][2], "the text of a command never meets the outer shell's parser")
	Done := []
	Handle := UserActionHiddenShell("other", (Code) => Done.Push(Code))
	AssertTrue(HasMethod(Handle.start))
	Args := World.Spawns[2]
	AssertEqual(Shell, Args[1])
	AssertEqual(Line, Args[2])
	AssertEqual("other", Args[3])
	AssertEqual(EnvGet("USERPROFILE"), Args[4])
	Args[5].Call(4)
	AssertEqual(4, Done[1])
	AssertEqual(0, Args[8])
	AssertEqual(false, Args[9])
	AssertEqual(true, Args[10])
}
Test("user command: the shell receives the command by private variables (user-command-start)",
	_A4CmdCase.Bind(_A4CmdEnvironmentAndLine))

_A4CmdTerminal(World) {
	_A4CmdBind("a4", "a`nb", "terminal")
	AssertTrue(UserActions_RunCommand("a4") == true)
	AssertEqual("a & b", World.Terminals[1])
	AssertEqual(0, World.Spawns.Length)
	AssertContains(_A4LogText(World.Records), "start UserActions Opening a console window")
	AssertContains(_A4LogText(World.Records), "success UserActions The console window")
	World.TerminalResult := false
	AssertTrue(UserActions_RunCommand("a4") == false)
	AssertContains(_A4LogText(World.Records), "error UserActions The console window of a run_command binding could not open.")
	AssertEqual(t("user_actions.terminal_unavailable"), World.Notices[1])
	World.TerminalResult := true
	_A4CmdBind("", "c", "terminal")
	AssertTrue(UserActions_RunCommand() == true, "a run without a binding reads its own value")
	World.Terminals.Pop()
	AssertTrue(UserActions_RunCommand("unbound") == false)
	AssertContains(_A4LogText(World.Records), "warn UserActions run_command ignored for binding 'unbound'")
	AssertEqual(2, World.Terminals.Length)
}
Test("user command: a terminal command opens a console window (user-command-start)",
	_A4CmdCase.Bind(_A4CmdTerminal))

; Ports that withdraw every command when one of them is looked up.
class _A4StoppingPorts extends Map {
	Stops := ""
	__Item[Name] {
		get {
			if Name == this.Stops
				UserActions_StopCommands()
			return super[Name]
		}
	}
}

_A4CmdWithdrawn(World) {
	global _UserActionPorts
	Ports := _A4StoppingPorts()
	for Name, Port in _UserActionPorts
		Ports[Name] := Port
	_UserActionPorts := Ports
	_A4CmdBind("a4", "a", "terminal")
	Ports.Stops := "open_terminal"
	AssertTrue(UserActions_RunCommand("a4") == false)
	AssertEqual(0, World.Terminals.Length, "a withdrawn request opens no window")
	Ports.Stops := ""
	Ports["open_terminal"] := (*) => (UserActions_StopCommands(), false)
	AssertTrue(UserActions_RunCommand("a4") == false)
	AssertEqual(0, World.Notices.Length)
	AssertFalse(InStr(_A4LogText(World.Records), "could not open"), "a withdrawn refusal says nothing")
	Ports["open_terminal"] := (*) => false
	_A4Stub(LoggerError, (*) => UserActions_StopCommands())
	AssertTrue(UserActions_RunCommand("a4") == false)
	AssertEqual(0, World.Notices.Length, "a request withdrawn while it was logged is not notified")
}
Test("user command: a withdrawn terminal request stays silent (user-command-start)",
	_A4CmdCase.Bind(_A4CmdWithdrawn))

_A4CmdWithdrawnBeforeValue(World) {
	_A4CmdBind("a4", "a", "terminal")
	_A4Stub(GestureGetActionParameter, (*) => (UserActions_StopCommands(),
		UserActionSpellCommand("a", "terminal", "none")))
	AssertTrue(UserActions_RunCommand("a4") == false)
	AssertEqual(0, World.Terminals.Length)
	AssertEqual("", _A4LogText(World.Records))
	Reads := []
	_A4Stub(GestureGetActionParameter, (*) => (Reads.Push(1), ""))
	Suspend(true)
	try {
		AssertTrue(UserActions_RunCommand("a4") == false, "a paused driver runs nothing")
	} finally Suspend(false)
	AssertEqual(0, Reads.Length, "and reads nothing")
}
Test("user command: a paused or withdrawn press does nothing (user-command-start)",
	_A4CmdCase.Bind(_A4CmdWithdrawnBeforeValue))

_A4CmdStartFails(World) {
	global _UserCommandEntries, _UserCommandGeneration
	for Result in [0, 2, "yes"] {
		World.StartResult := Result
		AssertTrue(_UserCommandStart("a4", "line", "none", _UserCommandGeneration) == false, "start answered " . Result)
		AssertEqual(0, _UserCommandEntries.Count, "a command that did not start is released")
	}
	AssertEqual(3, World.Terminations)
	AssertContains(_A4LogText(World.Records), "error UserActions The command of a run_command binding did not start.")
	AssertEqual(0, World.Notices.Length)
	Logged := World.Records.Length
	AssertTrue(_UserCommandStart("a4", "line", "none", _UserCommandGeneration - 1) == false)
	AssertEqual(3, World.Spawns.Length, "a stale request launches nothing")
	AssertEqual(Logged, World.Records.Length, "and says nothing")
	_A4Stub(ShellRunner_SpawnTreeOwnedCommand, (*) => _A4Raise("secret command text"))
	AssertTrue(_UserCommandStart("a4", "line", "none", _UserCommandGeneration) == false)
	AssertContains(_A4LogText(World.Records),
		"error UserActions The command of a run_command binding could not start (Error).")
	AssertFalse(InStr(_A4LogText(World.Records), "secret"), "the failure's text may quote the command")
	AssertEqual(0, _UserCommandEntries.Count)
	AssertEqual(0, World.Deleted.Length - 6, "a command never attempted deletes no capture")
}
Test("user command: a command that cannot start is released and logged (user-command-start)",
	_A4CmdCase.Bind(_A4CmdStartFails))

; Withdraws the command at one point of its start.
_A4CmdWithdrawnAt(Point, World) {
	global _UserCommandEntries, _UserCommandGeneration
	Stop := (*) => UserActions_StopCommands()
	if Point == "log"
		_A4Stub(LoggerStart, Stop)
	else if Point == "environment"
		_A4Stub(_UserCommandEnvironment, (*) => (UserActions_StopCommands(), "block"))
	else if Point == "spawn"
		World.DuringSpawn := Stop
	else
		World.DuringStart := Stop
	Built := []
	if Point == "log"
		_A4Stub(_UserCommandEnvironment, (*) => (Built.Push(1), "block"))
	AssertTrue(_UserCommandStart("a4", "line", "none", _UserCommandGeneration) == false, Point)
	AssertEqual(0, _UserCommandEntries.Count, Point . " leaves nothing behind")
	AssertEqual((Point == "spawn" || Point == "start") ? 1 : 0, World.Spawns.Length, Point . " spawns")
	AssertEqual(Point == "start" ? 1 : 0, World.Starts, Point . " starts")
	AssertEqual(Point == "start" ? 2 : (Point == "spawn" ? 1 : 0), World.Terminations, Point . " terminates")
	AssertEqual(Point == "start" ? 2 : 0, World.Deleted.Length, Point . " deletes its own captures")
	AssertEqual(0, World.Timers.Length, Point)
	AssertFalse(InStr(_A4LogText(World.Records), "did not start"), Point)
	AssertEqual(0, Built.Length, "a withdrawn command builds nothing")
}
for _A4Point in ["log", "environment", "spawn", "start"]
	Test("user command: withdrawn during its " . _A4Point . " (user-command-start)",
		_A4CmdCase.Bind(_A4CmdWithdrawnAt.Bind(_A4Point)))

_A4CmdRaisesAfterWithdrawal(World) {
	global _UserCommandGeneration
	_A4Stub(ShellRunner_SpawnTreeOwnedCommand, (*) => (UserActions_StopCommands(), _A4Raise("late")))
	AssertTrue(_UserCommandStart("a4", "line", "none", _UserCommandGeneration) == false)
	AssertFalse(InStr(_A4LogText(World.Records), "could not start"), "a withdrawn command's failure is moot")
}
Test("user command: a failure after a withdrawal is not reported (user-command-start)",
	_A4CmdCase.Bind(_A4CmdRaisesAfterWithdrawal))

_A4CmdFinishInStart(Withdraw) {
	global _UserCommandEntries
	_UserCommandDone(_UserCommandEntries["a4"], 0)
	if Withdraw
		UserActions_StopCommands()
}

_A4CmdCompletesDuringStart(World) {
	global _UserCommandEntries, _UserCommandGeneration
	for Result, Answer in Map(1, true, 0, false, 2, false, "1x", false) {
		World.StartResult := Result
		World.DuringStart := _A4CmdFinishInStart.Bind(false)
		AssertTrue(_UserCommandStart("a4", "line", "none", _UserCommandGeneration) == Answer,
			"completed during a start that answered " . Result)
		AssertEqual(0, _UserCommandEntries.Count)
	}
	World.StartResult := 1
	World.DuringStart := _A4CmdFinishInStart.Bind(true)
	AssertTrue(_UserCommandStart("a4", "line", "none", _UserCommandGeneration) == false, "then withdrawn")
	AssertEqual(0, World.Timers.Length)
}
Test("user command: a command may end before its start returns (user-command-start)",
	_A4CmdCase.Bind(_A4CmdCompletesDuringStart))

; Acts on the command at its fourth ownership check, which follows the start.
_A4CmdEndsAtLastCheck(Act, World, Result) {
	global _UserCommandEntries, _UserCommandGeneration
	_UserCommandEntries := Map()
	World.StartResult := Result
	State := {Checks: 0}
	_A4Stub(_UserCommandCurrent, _A4CmdOwnership.Bind(State, Act))
	Answer := _UserCommandStart("a4", "line", "none", _UserCommandGeneration)
	_UserCommandCurrent.DeleteProp("Call")
	_A4S.Stubs.Pop()
	return Answer
}

_A4CmdOwnership(State, Act, Entry) {
	State.Checks += 1
	if State.Checks == 4
		Act.Call(Entry)
	Stub := _UserCommandCurrent.GetOwnPropDesc("Call")
	_UserCommandCurrent.DeleteProp("Call")
	try return _UserCommandCurrent(Entry)
	finally _UserCommandCurrent.DefineProp("Call", Stub)
}

_A4CmdDone(Entry) {
	_UserCommandDone(Entry, 0)
}

_A4CmdReplaced(Entry) {
	global _UserCommandEntries
	_UserCommandEntries["a4"] := Map()
}

_A4CmdLastCheck(World) {
	for Result, Answer in Map(1, true, 0, false, 2, false, "1x", false)
		AssertTrue(_A4CmdEndsAtLastCheck(_A4CmdDone, World, Result) == Answer,
			"ended right after a start that answered " . Result)
	AssertTrue(_A4CmdEndsAtLastCheck(_A4CmdReplaced, World, 1) == false,
		"a command that lost its binding did not start")
}
Test("user command: an end seen right after the start still counts (user-command-start)",
	_A4CmdCase.Bind(_A4CmdLastCheck))

_A4CmdRefusedStart(World) {
	global _UserCommandEntries, _UserCommandGeneration
	World.StartResult := 0, World.Receipt := 0
	_UserCommandStart("a4", "line", "copy", _UserCommandGeneration)
	Entry := _UserCommandEntries["a4"]
	AssertEqual("start_failure", Entry["stop_cause"])
	_UserCommandDone(Entry, 0)
	AssertFalse(InStr(_A4LogText(World.Records), "exited with code"), "a late end of it is not reported")
}
Test("user command: a refused start stays refused when its process ends (user-command-start)",
	_A4CmdCase.Bind(_A4CmdRefusedStart))

_A4CmdStoppedWhileArming(World) {
	global _UserCommandGeneration, _UserCommandEntries
	_A4Stub(TimerSetCallback, (*) => (_UserCommandEntries["a4"]["stop_cause"] := "timeout", true))
	AssertTrue(_UserCommandStart("a4", "line", "none", _UserCommandGeneration) == false)
}
Test("user command: a command stopped as its poll is armed did not start (user-command-start)",
	_A4CmdCase.Bind(_A4CmdStoppedWhileArming))
