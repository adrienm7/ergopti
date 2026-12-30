; tests/unit/core/process/shell_runner/test_shell_command.ahk

; ==============================================================================
; MODULE: Shell Command Tests
; DESCRIPTION:
; A command run to its end and its text, the lines the log keeps of the programs
; that ran, the command lines and environments children receive, and the private
; folders their outputs go to.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\support\core\native_calls.ahk

_SRM_Log(Fn) => StrReplace(UpdaterLog_Of(Fn), "[adapters.shell_runner] ")





; ===============================
; ===============================
; ======= 1/ The commands =======
; ===============================
; ===============================

; Runs one command whose child is only written down. The first folder of a process
; also cleans what dead processes left on this computer: no test here is about it.
; @param Act {Func} What the child does, from its output path.
; @returns {Object} Text, Log, Line, Options and Folder.
_SRM_Exec(Command, Act := (Path) => 0, Doubles := []) {
	Seen := {Text: "", Line: "", Options: "", Folder: ""}
	Child(Line, WorkingDir := "", Options := "", *) {
		Seen.Line := Line, Seen.Options := Options
		RegExMatch(Line, '> "([^"]+)" 2>&1"$', &Path)
		Seen.Folder := RegExReplace(Path[1], "\\[^\\]+$")
		return Act(Path[1]) || 0
	}
	Seen.Log := _SRM_Log(() => UpdaterDoubles_With([[RunWait, Child], [_SR_RecordExit, (Args*) => Seen.Exit := Args], [_SR_CaptureSweepStale, (*) => 0], Doubles*],
		() => Seen.Text := ShellRunner_Exec(Command)))
	return Seen
}

_SRM_Commands() {
	Seen := _SRM_Exec("tool.exe /a", (Path) => (FileAppend("`r`none`r`n`r`ntwo`r`n", Path), 4))
	AssertEqual("one`r`n`r`ntwo", Seen.Text, "the text without the empty lines around it")
	AssertEqual("", Seen.Log)
	AssertTrue(RegExMatch(Seen.Line, 'i)^"[^"]+\\cmd\.exe" /c "tool\.exe /a > "[^"]+\\output\.tmp" 2>&1"$') > 0, Seen.Line)
	AssertEqual("Hide", Seen.Options, "no window flashes")
	AssertEqual("tool.exe 4", Seen.Exit[1] . " " . Seen.Exit[2])
	AssertTrue(Seen.Exit[3] >= 0 && Seen.Exit[3] < A_TickCount)
	AssertEqual("", DirExist(Seen.Folder))
	AssertEqual("", _SRM_Exec("tool.exe").Text, "a command that says nothing")
	for Bad in ["", 5, Map()]
		AssertEqual("", UpdaterDoubles_With([[RunWait, (*) => Assert(false)]], ShellRunner_Exec.Bind(Bad)))
}
Test("shell command: its text and nothing else", _SRM_Commands)

_SRM_Failures() {
	Broken(Text) => (*) => _SRM_Raise(Text)
	Seen := _SRM_Exec("tool.exe secret", Broken("no shell"))
	AssertEqual("[ERROR] exec() failed for 'tool.exe': no shell`n", Seen.Log, "the program is named, not what it was given")
	AssertEqual("", Seen.Text)
	AssertEqual("", DirExist(Seen.Folder))
	Seen := _SRM_Exec("tool.exe", (Path) => FileAppend("x", Path), [[FileRead, Broken("locked")]])
	AssertEqual("[ERROR] exec() capture read failed: locked`n", Seen.Log)
	Seen := _SRM_Exec("tool.exe", , [[_SR_AcquireCaptureDirectory, Broken("disk full")]])
	AssertEqual("[ERROR] exec() capture allocation failed: disk full`n", Seen.Log)
	AssertEqual("", Seen.Line . Seen.Text, "nothing runs without a place for its text")
	Seen := _SRM_Exec("tool.exe", (Path) => FileAppend("x", Path), [[_SR_CaptureRemove, Broken("denied")]])
	AssertEqual("x[ERROR] exec() capture cleanup failed: denied`n", Seen.Text . Seen.Log)
	DirDelete(Seen.Folder, true)
	Seen := _SRM_Exec("tool.exe", (Path) => FileAppend("x", Path), [[_SR_CaptureRemove, (*) => 32]])
	AssertEqual("x[WARNING] exec() capture is still locked by another process (Win32 32); the next start's sweep removes it.`n", Seen.Text . Seen.Log)
	DirDelete(Seen.Folder, true)
}
_SRM_Raise(Text) {
	throw Error(Text)
}
Test("shell command: a failure is said and gives no text", _SRM_Failures)

_SRM_Names() {
	for Command, Name in Map("tool.exe /a b", "tool.exe", '  "C:\My Tools\a-b.exe" /x', "a-b.exe", "C:\x\y+z.cmd", "y+z.cmd",
			'""', "unknown", "", "unknown", "C:\x\", "unknown", "C:\é.exe", "unknown", '"C:\a b\my tool.exe" x', "unknown")
		AssertEqual(Name, _SR_ProgramName(Command), Command)
	AssertEqual("unknown", _SR_ProgramName(5))
	for Path, Name in Map("C:\My Tools\a-b.exe", "a-b.exe", "tool", "tool", "C:\x\", "unknown", "", "unknown", "C:\my tool.exe", "unknown")
		AssertEqual(Name, _SR_ExecutableName(Path), Path)
	AssertEqual("unknown", _SR_ExecutableName(5))
}
Test("shell command: the log names a program, never what it was given", _SRM_Names)

_SRM_Exits() {
	Program := "tool_" . A_TickCount
	Measured := []
	Record(Status, Took) => _SRM_Log(() => UpdaterDoubles_With([[PhaseStats_AddMs, (Name, Ms) => Measured.Push(Name . " " . Ms)]],
		() => Answer := _SR_RecordExit(Program, Status, Took)))
	Answer := "none"
	Line(Status, Took, Similar) => "[DEBUG] Process '" . Program . "' exited (status=" . Status . ", " . Took . " ms, " . Similar . " similar run(s) since the last line).`n"
	AssertEqual(Line(3, 20, 0), Record(3, 20))
	AssertEqual(true, Answer)
	AssertEqual("", Record(0, 20), "a program that runs often is not said each time")
	AssertEqual(false, Answer)
	AssertEqual("", Record(0, 999))
	AssertEqual(Line(1, 1000, 2), Record(1, 1000), "a slow run always is, with the number of the others")
	AssertEqual("", Record(0, 5))
	AssertEqual(Line(0, 2000, 1), Record(0, 2000), "counted anew")
	AssertEqual("process." . Program . " 20", Measured[1])
	AssertEqual(6, Measured.Length, "every run is measured")
}
Test("shell command: a program that runs often is said once a minute", _SRM_Exits)

_SRM_Loggers() {
	AssertEqual("[ERROR] a 1`n", _SRM_Log(() => _SR_LogError("a {1}", 1)))
	for Level, Name in Map("Debug", "DEBUG", "Info", "INFO", "Warn", "WARNING")
		AssertEqual("[" . Name . "] a 1`n", _SRM_Log(_SR_LogAt.Bind(Level, "a {1}", 1)))
	Written := []
	Raise := (*) => _SRM_Raise("no log")
	UpdaterDoubles_With([[OutputDebug, (Text) => Written.Push(Text)], [LoggerError, Raise], [LoggerWarn, Raise]],
		() => (_SR_LogError("a {1}", 1), _SR_LogAt("Warn", "b {1}", 2)))
	AssertEqual("[adapters.shell_runner] a 1|[adapters.shell_runner] b 2", Written[1] . "|" . Written[2], "without a log a debugger still sees it")
	Armed := []
	UpdaterDoubles_With([[SetTimer, (Fn, Period) => Armed.Push([Fn, Period])]], () => AssertEqual("", _SRM_Log(() => _SR_DeferLogError("late {1}", 3))))
	AssertEqual(-1, Armed[1][2])
	AssertEqual("[ERROR] late 3`n", _SRM_Log(Armed[1][1]), "said after the call that must not wait")
	UpdaterDoubles_With([[SetTimer, Raise], [OutputDebug, (Text) => Written.Push(Text)]], () => _SR_DeferLogError("late {1}", 3))
	AssertEqual("[adapters.shell_runner] failed to defer diagnostic: no log | late 3", Written[3])
	UpdaterDoubles_With([[LoggerDebug, Raise], [OutputDebug, (Text) => Written.Push(Text)]], () => AssertEqual(true, _SR_RecordExit("other_" . A_TickCount, 0, 1)))
	AssertEqual("[adapters.shell_runner] exit record failed: no log", Written[4])
}
Test("shell command: a line that cannot be logged is not lost", _SRM_Loggers)





; ====================================
; ====================================
; ======= 2/ The command lines =======
; ====================================
; ====================================

_SRM_Shell() {
	Modules := ShellRunner_WinPsModulePath()
	AssertTrue(RegExMatch(Modules, "i)^" . StrReplace(A_WinDir, "\", "\\") . "\\.+\\v1\.0\\Modules$") > 0, Modules)
	Leading := ["-NoLogo"]
	AssertEqual("-NoLogo -ExecutionPolicy RemoteSigned -File a.ps1", _SRM_Joined(ShellRunner_WinPsArgv(Leading, "-File", "a.ps1")))
	AssertEqual(1, Leading.Length, "the caller's own list is left alone")
	AssertEqual("-NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File a.ps1", _SRM_Joined(ShellRunner_WinPsArgs("-File", "a.ps1")))
	AssertEqual("TypeError: Leading arguments must be an Array", _PLCH_Refusal(() => ShellRunner_WinPsArgv("-NoLogo")))
	Shown := []
	Log := UpdaterLog_Of(() => UpdaterDoubles_With([[Ui_MsgBox, (Args*) => Shown.Push(_SRM_Joined([Args[2], Args[3]]))]],
		() => AssertEqual(false, ShellRunner_CheckWinPsAtStart(() => "4.0"))))
	AssertEqual("Windows PowerShell Icon!", Shown[1], "the user is told in a window")
	AssertEqual("[ERROR] [ShellRunner] Windows PowerShell 5.1 is required, found '4.0'.`n", Log)
}
Test("shell command: a script is started without a profile, under its own policy", _SRM_Shell)

_SRM_Joined(Values) {
	Text := ""
	for Value in Values
		Text .= (A_Index == 1 ? "" : " ") . Value
	return Text
}

_SRM_Quotes() {
	for Value, Quoted in Map("plain", '"plain"', "", '""', "two words", '"two words"', 'say "hi"', '"say \"hi\""', "C:\dir\", '"C:\dir\\"',
			'a\\"b', '"a\\\\\"b"', "a\b\\c", '"a\b\\c"', 5, '"5"')
		AssertEqual(Quoted, _SR_QuoteCreateProcessArgument(Value))
	AssertEqual("ValueError: A native process argument cannot contain NUL.", _PLCH_Refusal(() => _SR_QuoteCreateProcessArgument("a" . Chr(0))))
	AssertEqual('"a b.exe" "x" "y z"', _SR_BuildDirectCommandLine("a b.exe", ["x", "y z"]))
	Checked := ShellRunner_ValidateSpawnArgs("a b.exe", ["x", 'y "z"', "C:\d\\"])
	AssertEqual('"a b.exe" "x" "y ""z""' . '" "C:\d\\\\"', Checked["inner_cmd"])
	AssertEqual(" 0", Checked["error"] . " " . Checked["bad_arg_index"])
}
Test("shell command: an argument arrives as it was given", _SRM_Quotes)

_SRM_Environment() {
	Name := "SHELL_COMMAND_TEST"
	EnvSet(Name . "_B", "kept"), EnvSet(Name . "_a", "old"), EnvSet("ERRORLEVEL", "9")
	try
		Block := ShellRunner_BuildEnvironment(Map(Name . "_A", "new", Name . "_C", "a=b"))
	finally
		EnvSet(Name . "_B"), EnvSet(Name . "_a"), EnvSet("ERRORLEVEL")
	Entries := [], Offset := 0
	while NumGet(Block, Offset, "UShort") {
		Entry := StrGet(Block.Ptr + Offset, "UTF-16")
		Entries.Push(Entry)
		Offset += (StrLen(Entry) + 1) * 2
	}
	AssertEqual(Block.Size, Offset + 2, "the block ends with its second mark")
	Ours := [], Previous := ""
	for Entry in Entries {
		Key := StrUpper(SubStr(Entry, 1, InStr(Entry, "=", , 2) - 1))
		AssertTrue(Previous == "" || StrCompare(Previous, Key, true) < 0, Previous . " comes before " . Key)
		AssertTrue(Key != "ERRORLEVEL", "it would hide the exit code of the child's own commands")
		Previous := Key
		if InStr(Key, Name) == 1
			Ours.Push(StrUpper(SubStr(Entry, 1, InStr(Entry, "="))) . SubStr(Entry, InStr(Entry, "=") + 1))
	}
	AssertEqual("SHELL_COMMAND_TEST_A=new SHELL_COMMAND_TEST_B=kept SHELL_COMMAND_TEST_C=a=b", _SRM_Joined(Ours))
	AssertTrue(Entries.Length > 5, "the driver's own variables follow")
}
Test("shell command: a child's environment is the driver's, with its own changes", _SRM_Environment)

_SRM_BadEnvironment() {
	Say(Overrides) => _PLCH_Refusal(() => ShellRunner_BuildEnvironment(Overrides))
	AssertEqual("TypeError: Environment overrides must be a Map.", Say(["A"]))
	for Entry in [["", "x"], ["A=B", "x"], [5, "x"], ["A", 5]]
		AssertEqual("TypeError: Environment entries require valid names and string values.", Say(Map(Entry*)))
	AssertEqual("ValueError: Native environment names and values cannot contain NUL.", Say(Map("A", "x" . Chr(0))))
	AssertEqual("ValueError: Environment overrides must not shadow the process exit status.", Say(Map("ErrorLevel", "0")))
	Freed := 0
	AssertContains(NativeCalls_With([["Kernel32\GetEnvironmentStringsW", NativeCalls_Refusal(8)], ["Kernel32\FreeEnvironmentStringsW", (*) => Freed += 1]],
		() => Say(Map())), "OSError: (8)")
	AssertEqual(0, Freed)
	Broken := Buffer(16, 0)
	StrPut("NAME", Broken, "UTF-16")
	AssertEqual("Error: The inherited environment contains an invalid entry.", NativeCalls_With([["Kernel32\GetEnvironmentStringsW", (*) => Broken.Ptr],
		["Kernel32\FreeEnvironmentStringsW", (Kind, Pointer, *) => (AssertEqual(Broken.Ptr, Pointer), Freed += 1)]], () => Say(Map())))
	AssertEqual(1, Freed, "the system's copy is given back")
	AssertContains(NativeCalls_With([["Kernel32\CompareStringOrdinal", NativeCalls_Refusal(87)]], () => Say(Map())), "OSError: (87)")
	for Bad in ["text", Buffer(2, 0), Buffer(5, 0), _SRM_Filled(8)]
		AssertEqual("TypeError: A raw tree launch requires a terminated Unicode environment block.", _PLCH_Refusal(_SR_CaptureEnvironment.Bind(Bad)))
	Copy := _SR_CaptureEnvironment(Source := Buffer(4, 0))
	AssertTrue(Copy.Ptr != Source.Ptr && Copy.Size == 4, "a copy the caller cannot change")
}
_SRM_Filled(Size) => Buffer(Size, 1)
Test("shell command: an environment Windows would misread is refused", _SRM_BadEnvironment)

_SRM_RawCommand() {
	Block := Buffer(4, 0), Nul := Chr(0)
	Say(Arguments*) => _PLCH_Refusal(() => ShellRunner_SpawnTreeOwnedCommand(Arguments*))
	for Arguments in [["cmd.exe", "x", Block], [5, "x", Block], ["\\server\cmd.exe", "x", Block], ["C:\cmd.exe", "", Block], ["C:\cmd.exe", 5, Block], ["C:\cmd.exe", "x", Block, 5]]
		AssertEqual("TypeError: A raw tree launch requires an absolute application and command strings.", Say(Arguments*))
	for Arguments in [["C:\cmd" . Nul, "x", Block], ["C:\cmd.exe", "x" . Nul, Block], ["C:\cmd.exe", "x", Block, "C:" . Nul]]
		AssertEqual("ValueError: Raw tree launch strings cannot contain NUL.", Say(Arguments*))
	AssertContains(Say("C:\cmd.exe", "x", 0), "requires a terminated Unicode environment block")
	AssertEqual("nothing", Say("C:\cmd.exe", "x", Block, "C:\"))
	Given := []
	Create(Args*) {
		Given := Args
		return 1
	}
	Launch := Map("environment", Block, "directory", "C:\work")
	AssertEqual(1, UpdaterDoubles_With([[PLC_CreateProcessWithInheritedHandles, Create]], () => _SR_TreeCreatePrivateEnvironment(Launch, 1, 2, 3, 4, 5)))
	AssertTrue(Given[6] == Block, "the child receives its own variables")
	AssertEqual("1 2 3 4 5 C:\work", _SRM_Joined([Given[1], Given[2], Given[3], Given[4], Given[5], Given[7]]))
}
Test("shell command: a composed command names its program whole", _SRM_RawCommand)





; ==============================
; ==============================
; ======= 3/ The folders =======
; ==============================
; ==============================

_SRM_Folder() {
	global _SR_CaptureSerial, _SR_CaptureSweepDone
	Serial := _SR_CaptureSerial, Swept := _SR_CaptureSweepDone
	Own := DllCall("GetCurrentProcessId", "UInt")
	Name(Number) => A_Temp . "\ergopti_sr_capture_" . Own . "_" . Number
	Sweeps := []
	Acquire() => UpdaterDoubles_With([[_SR_CaptureSweepStale, (Args*) => Sweeps.Push(_SRM_Joined(Args))]], _SR_AcquireCaptureDirectory)
	Made := []
	try {
		_SR_CaptureSerial := 900000, _SR_CaptureSweepDone := false
		DirCreate(Name(900001)), Made.Push(Name(900001))
		Made.Push(Folder := Acquire())
		AssertEqual(Name(900002) . "\", Folder, "a folder that exists is not shared")
		AssertTrue(DirExist(Folder) != "")
		Made.Push(Acquire())
		AssertEqual(Name(900003) . "\", Made[3])
		AssertEqual(1, Sweeps.Length, "folders left by former runs are looked for once")
		AssertEqual(A_Temp . " " . Own, Sweeps[1])
		Tried := 0
		Refuse(Code) => NativeCalls_With([["Kernel32\CreateDirectoryW", (*) => (Tried += 1, A_LastError := Code, 0)]], () => _PLCH_Refusal(_SR_AcquireCaptureDirectory))
		AssertContains(Refuse(5), "OSError: (5)")
		AssertEqual(1, Tried, "a refusal of the system is not insisted on")
		AssertEqual("Error: unable to acquire an exclusive shell capture directory", Refuse(183))
		AssertEqual(129, Tried)
	} finally {
		for Folder in Made
			DirDelete(Folder)
		_SR_CaptureSerial := Serial, _SR_CaptureSweepDone := Swept
	}
}
Test("shell command: each output has a folder of its own", _SRM_Folder)
