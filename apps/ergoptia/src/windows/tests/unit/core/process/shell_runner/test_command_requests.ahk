; tests/unit/core/process/shell_runner/test_command_requests.ahk

; ==============================================================================
; MODULE: Command Request Tests
; DESCRIPTION:
; What the runner asks of Windows for a command, a program on the search path, a
; version or a child's environment, and what a caller gets when it leaves the
; options of a task out.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\test_runner_constants.ahk

_SRY_Log(Fn) => StrReplace(UpdaterLog_Of(Fn), "[adapters.shell_runner] ")

; Where Fn's refusal points: the file, then the function that refused.
_SRY_Points(Fn) {
	try
		Fn.Call()
	catch Error as Refusal {
		SplitPath(Refusal.File, &Name)
		return Name . " " . Refusal.What
	}
	return "nothing"
}





; ===============================
; ===============================
; ======= 1/ The commands =======
; ===============================
; ===============================

_SRY_Nothing() {
	Runs := 0
	Said(Command) {
		Runs := 0
		return UpdaterDoubles_With([[RunWait, (*) => Runs += 1], [_SR_RecordExit, (*) => 0]], () => _SRY_Log(() => ShellRunner_Exec(Command)))
	}
	AssertEqual("", Said(""))
	AssertEqual(0, Runs, "an empty command starts no shell")
	AssertEqual("[ERROR] exec() refused for 'tool.exe': the command contains NUL, which a native command line cannot carry.`n",
		Said("tool.exe secret" . Chr(0)))
	AssertEqual(0, Runs, "a command Windows would cut is not run")
	Said("tool.exe")
	AssertEqual(1, Runs)
}
Test("command request: an empty or cut command runs nothing", _SRY_Nothing)

_SRY_Exits() {
	static Runs := 0
	Program := "often_" . ++Runs . "_" . A_TickCount
	Said(Took) {
		Answer := "none"
		Log := _SRY_Log(() => Answer := _SR_RecordExit(Program, 0, Took))
		return Answer . " " . (RegExMatch(Log, "(\d+) similar run", &Found) ? Found[1] : Log)
	}
	AssertEqual("1 0", Said(999), "the first run is said, with no other before it")
	AssertEqual("0 ", Said(0), "the next ones are only counted")
	AssertEqual("0 ", Said(999))
	AssertEqual("0 ", Said(20))
	AssertEqual("1 3", Said(1000), "a run of a second is always said, with their number")
	AssertEqual("1 0", Said(1000))
}
Test("command request: quick runs of a program are counted, slow ones said", _SRY_Exits)

_SRY_NoFolder() {
	Make(Args*) => NativeCalls_With([["Kernel32\CreateDirectoryW", NativeCalls_Refusal(5)]], _SR_AcquireCaptureDirectory)
	try
		Make()
	catch OSError as Refusal
		AssertEqual("5 CreateDirectoryW", Refusal.Number . " " . Refusal.What, "the log names the step Windows refused")
	else
		throw Error("nothing was refused")
}
Test("command request: a folder Windows refuses is told with its step", _SRY_NoFolder)

_SRY_Version() {
	Asked := []
	Read(Args*) {
		Asked.Push(Args)
		return Installed == "" ? Args[3] : Installed
	}
	Said() => UpdaterDoubles_With([[RegRead, Read]], ShellRunner_WinPsVersion)
	Installed := "5.1.26100.1"
	AssertEqual("5.1.26100.1", Said())
	AssertEqual("hklm\software\microsoft\powershell\3\powershellengine powershellversion", StrLower(Asked[1][1] . " " . Asked[1][2]))
	Installed := ""
	AssertEqual("", Said(), "none installed is no version")
	; What the user reads then.
	Shown := []
	Notice(Text) => Shown.Push(Text)
	UpdaterDoubles_With([[RegRead, Read]], () => UpdaterLog_Of(() => AssertEqual(false, ShellRunner_CheckWinPsAtStart(, Notice))))
	Fill(Text) => StrReplace(StrReplace(StrReplace(Text, "{1}", "5.1"), "{2}", "4.0"), "{3}", "Windows PowerShell")
	AssertEqual(Fill(t("startup.winps_missing")), Shown[1], "it was not found")
	UpdaterLog_Of(() => AssertEqual(false, ShellRunner_CheckWinPsAtStart(() => "4.0", Notice)))
	AssertEqual(Fill(t("startup.winps_too_old")), Shown[2], "it is too old")
	AssertTrue(InStr(Shown[1], "5.1") > 0 && InStr(Shown[2], "4.0") > 0)
}
Test("command request: a missing script engine is told apart from an old one", _SRY_Version)

_SRY_Caller() {
	AssertEqual("test_command_requests.ahk ShellRunner_WinPsArgv", _SRY_Points(() => ShellRunner_WinPsArgv("-NoLogo")),
		"the error points at the caller")
}
Test("command request: wrong leading arguments point at their caller", _SRY_Caller)





; ==================================
; ==================================
; ======= 2/ The search path =======
; ==================================
; ==================================

_SRY_Search() {
	Find(Args*) {
		Room := Args[10] is Buffer ? Args[10].Ptr : Args[10]
		StrPut("C:\found\tool.exe", Room, "UTF-16")
		return 17
	}
	Calls := NativeRecord_Of(Map("Kernel32\SearchPathW", Find), () => ShellRunner_FindOnPath("tool.exe"))
	AssertEqual("SearchPathW Ptr 0 Str tool.exe Ptr 0 UInt 32768 Ptr [65536] Ptr 0 UInt", Calls[1], "the room given is the room said")
	AssertEqual("C:\found\tool.exe", Calls.Result)
	; The other search gives an address alone: its room is read as it is made.
	Create := Buffer.GetMethod("Call"), Rooms := Map()
	Make(Args*) {
		Made := Create(Buffer, Args*)
		Rooms[Made.Ptr] := Made.Size
		return Made
	}
	Given := 0
	Measured(Args*) {
		Given := Rooms.Get(Args[10], 0)
		return Find(Args*)
	}
	Calls := UpdaterDoubles_With([[Buffer, Make]],
		() => NativeRecord_Of(Map("Kernel32\SearchPathW", Measured), () => _SR_ResolveExecutableForCreateProcess("tool_of_no_folder.exe")))
	AssertEqual("SearchPathW Ptr 0 Str tool_of_no_folder.exe Ptr 0 UInt 32768 Ptr # Ptr 0 UInt", RegExReplace(Calls[1], "(32768 Ptr) \d+", "$1 #"))
	AssertEqual(65536, Given, "two bytes for each character announced")
	AssertEqual("C:\found\tool.exe", Calls.Result)
	Calls := NativeRecord_Of(Map("Kernel32\SearchPathW", 0), () => _SR_ResolveExecutableForCreateProcess(A_ComSpec))
	AssertEqual("0 " . A_ComSpec, Calls.Length . " " . Calls.Result, "a program that is there is not searched for")
}
Test("command request: a program is searched for within its room", _SRY_Search)





; ==================================
; ==================================
; ======= 3/ The environment =======
; ==================================
; ==================================

; The environment built from an empty one, as "size: entry|entry".
_SRY_Block(Overrides) {
	Empty := Buffer(4, 0)
	Block := NativeCalls_With([["Kernel32\GetEnvironmentStringsW", (*) => Empty.Ptr], ["Kernel32\FreeEnvironmentStringsW", (*) => 1]],
		() => ShellRunner_BuildEnvironment(Overrides))
	AssertEqual(0, NumGet(Block, Block.Size - 4, "UInt"), "it ends with two marks")
	Text := Block.Size . ":", Offset := 0
	while Offset < Block.Size && NumGet(Block, Offset, "UShort") {
		Entry := StrGet(Block.Ptr + Offset, "UTF-16")
		Text .= " " . Entry
		Offset += (StrLen(Entry) + 1) * 2
	}
	return Text
}

_SRY_Environment() {
	AssertEqual("4:", _SRY_Block(Map()), "an empty environment is its two marks alone")
	AssertEqual("10: A=1", _SRY_Block(Map("A", "1")))
	AssertEqual("28: a=1 B=22 c=3", _SRY_Block(Map("c", "3", "B", "22", "a", "1")), "in the order Windows wants")
	AssertEqual("26: a=1 B=2 c=3", _SRY_Block(Map("c", "3", "a", "1", "B", "2")))
	Compare(Args*) => NativeCalls_Real("Kernel32\CompareStringOrdinal", Args*)
	Calls := NativeRecord_Of(Map("Kernel32\CompareStringOrdinal", Compare), () => _SRY_Block(Map("A", "1", "B", "2")))
	AssertEqual("CompareStringOrdinal Str B Int -1 Str A Int -1 Int 1 Int", Calls[1], "whole names, whatever their case")
}
Test("command request: an environment is sorted and closed", _SRY_Environment)





; =================================
; =================================
; ======= 4/ The usual task =======
; =================================
; =================================

_SRY_Usual(World) {
	Program := "C:\tools\worker.exe", Block := Buffer(4, 0)
	Results := []
	Keep(Code, Output, Errors) => Results.Push(Code . "/" . Output . "/" . Errors)
	Makers := [(Args) => ShellRunner_SpawnTreeOwned(Program, Args, Keep), (Args) => _SR_NewTreeOwnedTask(Program, Args, Keep),
		(Args) => ShellRunner_SpawnTreeOwnedPrivate(Block, Program, Args, Keep), (Args) => ShellRunner_SpawnTreeOwnedCommand(Program, "x", Block, , Keep)]
	for Make in Makers {
		Results.Length := 0
		Make(["one"]).start()
		FileAppend("abcd", World.Created[A_Index].Capture)
		World.Exited := true, World.Active := 0
		AssertEqual("", _SRY_Log(_SR_TreePoll))
		AssertEqual("0/abcd/", Results[1], "its text is kept, however long")
	}
	World.CreateError := "no such program"
	Refused(Make, Args) => _SRY_Log(() => Make(Args).start())
	for Make in Makers
		AssertContains(Refused(Make, ["one"]), "failed for '" . Program . "': no such program", "a refusal names the program")
	for Make in [Makers[1], Makers[2], Makers[3]]
		AssertContains(Refused(Make, ["a`nb"]), "argument 1 contains a newline", "and the argument")
}
Test("command request: a task without options keeps its text and says its failures", () => ScriptedProcesses_With(_SRY_Usual))

_SRY_UsualFolder(World) {
	Block := Buffer(4, 0)
	Handle := ShellRunner_SpawnTreeOwnedCommand(A_ComSpec, "x", Block)
	AssertEqual(true, Handle.start())
	AssertEqual("", World.Startup.Arguments[2], "without a folder of its own it runs in the driver's")
	AssertEqual(true, Handle.terminate())
	Handle := ShellRunner_SpawnTreeOwnedPrivate(Block, A_ComSpec, [])
	Handle.start()
	AssertEqual("", World.Startup.Arguments[2])
	Handle.terminate()
	for Bad in [["", []], ["a" . Chr(0), []], ["a.exe", "one"]]
		AssertEqual("", ShellRunner_ValidateSpawnArgs(Bad*)["inner_cmd"], "a refused request has no command line")
}
Test("command request: a composed command runs in the driver's folder", () => ScriptedProcesses_With(_SRY_UsualFolder, true))
