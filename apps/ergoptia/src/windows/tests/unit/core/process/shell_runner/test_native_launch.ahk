; tests/unit/core/process/shell_runner/test_native_launch.ahk

; ==============================================================================
; MODULE: Native Launch Tests
; DESCRIPTION:
; What Windows is asked for when a child is created: a job that ends with the
; driver, two streams that no other child receives, and nothing left open when
; one of these steps is refused.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\support\core\scripted_processes.ahk

_SRN_Test(Name, Fn) => Test("native launch: " . Name, () => ScriptedProcesses_With(Fn, true))

_SRN_Log(Fn) => StrReplace(UpdaterLog_Of(Fn), "[adapters.shell_runner] ")

global _SRN_COMPLETE := "make job, limit job, open input, open output, create, close input, close output, give process to job"

_SRN_Launch(World) {
	global _SRN_COMPLETE
	Owned := _SR_TreeCreateSuspended(A_ComSpec, '"worker" "é"', A_Temp . "\native_launch.txt")
	AssertEqual(_SRN_COMPLETE, World.Asked)
	AssertEqual(ScriptedProcesses.PROCESS . " " . ScriptedProcesses.THREAD . " " . ScriptedProcesses.JOB . " " . ScriptedProcesses.ID . " 1",
		Owned["ProcessHandle"] . " " . Owned["ThreadHandle"] . " " . Owned["JobHandle"] . " " . Owned["Pid"] . " " . Owned["Assigned"])
	AssertEqual("9 " . (A_PtrSize == 8 ? 144 : 112) . " 2000", World.Limits, "the job ends with its last handle")
	; Name, access, sharing, the size of the security record, inherited, how it is opened, attributes.
	Security := A_PtrSize == 8 ? 24 : 12
	AssertEqual("NUL 80000000 3 " . Security . " 1 3 80", World.Streams[1], "the child reads nothing")
	AssertEqual(A_Temp . "\native_launch.txt 40000000 3 " . Security . " 1 1 80", World.Streams[2], "it writes a new file")
	Startup := World.Startup
	AssertEqual(A_ComSpec . '|"worker" "é"', Startup.Program . "|" . Startup.Command)
	AssertEqual("8080004", Format("{:X}", Startup.Flags), "suspended, without a window, with its list of handles")
	AssertEqual((A_PtrSize == 8 ? 112 : 72) . " 256", Startup.Size . " " . Startup.Uses)
	AssertEqual(ScriptedProcesses.INPUT . " " . ScriptedProcesses.OUTPUT . " " . ScriptedProcesses.OUTPUT,
		Startup.Input . " " . Startup.Output . " " . Startup.Errors, "its errors go with its text")
	AssertTrue(Startup.List != 0 && Startup.Critical != 0, "no other launch of the driver runs meanwhile")
	Alone := _SR_TreeCreateSuspended(A_ComSpec, "worker", "", false)
	AssertEqual("open input, open output, create, close input, close output", World.Asked, "without a job of its own")
	AssertEqual("0 0", Alone["JobHandle"] . " " . Alone["Assigned"])
	AssertEqual("NUL 40000000 3 " . Security . " 1 3 80", World.Streams[4], "an output nobody reads goes nowhere")
}
_SRN_Test("a child receives its two streams and its job", _SRN_Launch)

_SRN_Private(World) {
	Block := Buffer(StrPut("A=1", "UTF-16") + 2, 0)
	StrPut("A=1", Block, "UTF-16")
	Results := []
	Done := (Code, *) => Results.Push(Code)
	Run_(Handle) {
		AssertEqual(true, Handle.start())
		World.Exited := true, World.Active := 0
		_SR_TreePoll()
		AssertEqual(0, World.Held())
	}
	Raw := ShellRunner_SpawnTreeOwnedCommand(A_ComSpec, 'cmd /c "a > b"', Block, "C:\work", Done, , , 0, false)
	NumPut("UShort", 0x5A, Block, 0)
	Run_(Raw)
	Given := World.Startup
	AssertEqual(A_ComSpec . '|cmd /c "a > b"', Given.Program . "|" . Given.Command, "a composed command is left as it is")
	AssertEqual("A=1|C:\work", StrGet(Given.Arguments[1], "UTF-16") . "|" . Given.Arguments[2], "with the variables it had when it was asked")
	AssertEqual("NUL", StrSplit(World.Streams[2], " ")[1])
	Run_(ShellRunner_SpawnTreeOwnedPrivate(Block, A_ComSpec, ["a b"], Done))
	Given := World.Startup
	AssertEqual('"' . A_ComSpec . '" "a b"', Given.Command)
	AssertEqual("Z=1|", StrGet(Given.Arguments[1], "UTF-16") . "|" . Given.Arguments[2])
	AssertTrue(InStr(World.Streams[4], "\output.tmp ") > 0)
	Run_(ShellRunner_SpawnTreeOwned(A_ComSpec, ["a b"], Done))
	AssertEqual(0, World.Startup.Arguments.Length, "any other child has the driver's own variables")
	AssertEqual(3, Results.Length)
}
_SRN_Test("a child can have variables of its own", _SRN_Private)

_SRN_Refusals(World) {
	Expected := Map(
		"make job", ["CreateJobObjectW failed (Win32 5).", "make job"],
		"limit job", ["SetInformationJobObject failed (Win32 5).", "make job, limit job, close job"],
		"open input", ["CreateFileW(NUL input) failed (Win32 5).", "make job, limit job, open input, close job"],
		"open output", ["CreateFileW(capture output) failed (Win32 5).", "make job, limit job, open input, open output, close input, close job"],
		"give process to job", ["AssignProcessToJobObject failed (Win32 5).",
			"make job, limit job, open input, open output, create, close input, close output, give process to job, end process 1, wait process, code process, close thread, close process, close job"],
		"close input", ["CloseHandle(input) failed (Win32 5).",
			"make job, limit job, open input, open output, create, close input, close input, close output, end process 1, wait process, code process, close thread, close process, close job"],
		"close output", ["CloseHandle(output) failed (Win32 5).",
			"make job, limit job, open input, open output, create, close input, close output, close output, end process 1, wait process, code process, close thread, close process, close job"])
	Freed := 0
	Free := _SR_DeleteInheritedHandleList
	UpdaterDoubles_With([[Free, (List) => Freed += List is Map]], () => _SR_TreeCreateSuspended(A_ComSpec, "worker", ""))
	AssertEqual(1, Freed, "the list of handles goes with the launch")
	World.Calls := []
	for Name, Answer in Expected {
		World.Exited := false
		World.Refuse(Name)
		AssertEqual("Error: " . Answer[1], _PLCH_Refusal(() => _SR_TreeCreateSuspended(A_ComSpec, "worker", A_Temp . "\native_launch.txt")))
		AssertEqual(Answer[2], World.Asked, Name . ": what was opened is closed, what was created is ended")
		AssertEqual(0, World.Held())
		World.Accept(Name)
	}
	World.Refuse("create", "CreateProcessW failed")
	AssertEqual("Error: CreateProcessW failed", _PLCH_Refusal(() => _SR_TreeCreateSuspended(A_ComSpec, "worker", "")))
	AssertEqual("make job, limit job, open input, open output, create, close input, close output, close job", World.Asked)
}
_SRN_Test("a refused step leaves nothing open and nothing running", _SRN_Refusals)

_SRN_Ports(World) {
	Launch(Ports*) => _PLCH_Refusal(() => _SR_TreeCreateSuspended(A_ComSpec, "x", "", true, Ports*))
	AssertEqual("TypeError: Native launch ports must be callable", Launch(0, (*) => 1))
	AssertEqual("TypeError: Native launch ports must be callable", Launch((*) => 1, "close"))
	AssertEqual("", World.Asked)
	Missing := "no_such_program_of_these_tests.exe"
	AssertEqual("Error: SearchPathW could not resolve executable '" . Missing . "'.", _PLCH_Refusal(() => _SR_TreeCreateSuspended(Missing, "x", "")))
	AssertEqual("make job, limit job, close job", World.Asked)
	AssertEqual("", ShellRunner_FindOnPath(Missing))
	Found := ShellRunner_FindOnPath("cmd.exe")
	AssertTrue(RegExMatch(Found, "i)^[a-z]:\\.+\\cmd\.exe$") > 0, Found)
	AssertEqual(Found, _SR_ResolveExecutableForCreateProcess("cmd.exe"), "a bare name is looked for on the path")
	AssertEqual(A_ComSpec, _SR_ResolveExecutableForCreateProcess(A_ComSpec))
	Cut(Length) => NativeCalls_With([["Kernel32\SearchPathW", (*) => Length]], () => _PLCH_Refusal(() => _SR_ResolveExecutableForCreateProcess(Missing)))
	AssertContains(Cut(32768), "could not resolve", "a path cut short is no path")
	AssertContains(Cut(40000), "could not resolve")
}
_SRN_Test("a program is found before anything is created", _SRN_Ports)

_SRN_HandleList(World) {
	Refused(Name, Answers, Expected) {
		Asked := 0
		Say(Args*) {
			Asked += 1
			Answer := Answers[Min(Asked, Answers.Length)]
			if Answer is Func
				return Answer(Args*)
			A_LastError := Answer[1]
			return Answer[2]
		}
		Freed := 0
		Failure := NativeCalls_With([["Kernel32\" . Name, Say], ["Kernel32\DeleteProcThreadAttributeList", (*) => Freed += 1]],
			() => _PLCH_Refusal(() => _SR_NewInheritedHandleList([1, 2])))
		AssertEqual("Error: " . Expected, Failure)
		return Freed
	}
	Size := (Args*) => NativeCalls_Real("Kernel32\InitializeProcThreadAttributeList", Args*)
	AssertEqual(0, Refused("InitializeProcThreadAttributeList", [[5, 0]], "InitializeProcThreadAttributeList could not size the handle list (Win32 5)."))
	AssertEqual(0, Refused("InitializeProcThreadAttributeList", [[122, 1]], "InitializeProcThreadAttributeList could not size the handle list (Win32 122)."))
	AssertEqual(0, Refused("InitializeProcThreadAttributeList", [[122, 0]], "InitializeProcThreadAttributeList could not size the handle list (Win32 122)."))
	AssertEqual(0, Refused("InitializeProcThreadAttributeList", [Size, [6, 0]], "InitializeProcThreadAttributeList failed (Win32 6)."))
	AssertEqual(1, Refused("UpdateProcThreadAttribute", [[7, 0]], "UpdateProcThreadAttribute(handle list) failed (Win32 7)."), "a list half made is freed")
	Named := ""
	Update(Args*) {
		Named := Format("{:X} {} {}", Args[6], NumGet(Args[8], 0, "Ptr"), NumGet(Args[8], A_PtrSize, "Ptr")) . " " . Args[10] // A_PtrSize
		return NativeCalls_Real("Kernel32\UpdateProcThreadAttribute", Args*)
	}
	List := NativeCalls_With([["Kernel32\UpdateProcThreadAttribute", Update]], () => _SR_NewInheritedHandleList([41, 42]))
	AssertEqual("20002 41 42 2", Named, "the child receives these handles and no other")
	Freed := 0
	NativeCalls_With([["Kernel32\DeleteProcThreadAttributeList", (Kind, Pointer) => (AssertEqual(List["List"].Ptr, Pointer), Freed += 1)]],
		() => (_SR_DeleteInheritedHandleList(List), _SR_DeleteInheritedHandleList(0)))
	AssertEqual(1, Freed)
	_SR_DeleteInheritedHandleList(List)
}
_SRN_Test("a child receives the handles of its list and no other", _SRN_HandleList)





; ==================================
; ==================================
; ======= 2/ The failed task =======
; ==================================
; ==================================

; Starts a job task whose child cannot join its job.
_SRN_FailedStart(World, Act := (Handle) => 0) {
	Results := []
	Handle := ShellRunner_SpawnTreeOwned(A_ComSpec, ["x"], (Code, *) => Results.Push(Code))
	World.Refuse("give process to job")
	World.OnPause := (W) => (W.Pauses == 1 ? Act(Handle) : 0, W.Pauses == 2 ? W.Exited := true : 0)
	World.ObeysEnd := false
	Log := _SRN_Log(() => AssertEqual(false, Handle.start()))
	return {Handle: Handle, Results: Results, Log: Log}
}

_SRN_Failed(World) {
	Task := _SRN_FailedStart(World)
	AssertContains(Task.Log, "tree-owned spawn.start() failed for '" . A_ComSpec . "': AssignProcessToJobObject failed (Win32 5).")
	AssertEqual("0 0", World.Held() . " " . Task.Results.Length)
	AssertEqual(true, Task.Handle.terminate(), "nothing is left to end")
	AssertEqual(false, Task.Handle.start())
}
_SRN_Test("a child outside of its job is ended", _SRN_Failed)

_SRN_FailedLate(World) {
	Task := _SRN_FailedStart(World, (Handle) => World.Refuse("close process", 6))
	AssertContains(Task.Log, "CloseHandle(process) failed (Win32 6).")
	AssertEqual(1, World.Held(), "its handle stays known")
	AssertEqual(false, Task.Handle.terminate())
	World.Accept("close process")
	_SR_TreePoll()
	AssertEqual(0, World.Held())
	AssertEqual(true, Task.Handle.terminate())
	AssertEqual(0, Task.Results.Length)
}
_SRN_Test("a child outside of its job stays owned until it is closed", _SRN_FailedLate)

_SRN_UnseenLater(World) {
	Task := _SRN_FailedStart(World, (Handle) => World.Refuse("wait process", 6))
	AssertContains(Task.Log, "native teardown diagnostic: WaitForSingleObject(process) failed (Win32 6).")
	AssertEqual("", _SRN_Log(_SR_TreePoll), "the same reason is said once")
	World.Refuse("wait process", 7)
	AssertContains(_SRN_Log(_SR_TreePoll), "native teardown diagnostic: WaitForSingleObject(process) failed (Win32 7).")
	World.Accept("wait process")
	World.Exited := true
	_SR_TreePoll()
	AssertEqual(0, World.Held())
}
_SRN_Test("a child outside of its job that cannot be seen is said", _SRN_UnseenLater)

_SRN_Capsule(World) {
	Handle := ShellRunner_SpawnTreeOwned(A_ComSpec, ["x"])
	Handle.start()
	for Id, Running in _SR_TreeOwnedTasks
		State := Running
	AssertEqual("Error: Creation failure capsule cannot borrow native ownership", _PLCH_Refusal(() => _SR_TreeCreationFailureCarrier(State)),
		"a running task's handles are not lent")
	AssertEqual("TypeError: Creation failure adopter must be callable", _PLCH_Refusal(() => _SR_TreeCreationFailureCarrier(State, 0)))
	Handle.terminate()
	Fresh(Change := (State) => 0) {
		Task := _SRN_NewState()
		Task["Starting"] := true
		Change(Task)
		return Task
	}
	Carrier := _SR_TreeCreationFailureCarrier(Fresh())
	AssertEqual("Error: Creation failure capsule has no native receipt", _PLCH_Refusal(() => _SR_TreeAttachCreationFailure(Carrier)))
	Carrier["Published"] := true
	AssertEqual("TypeError: Invalid creation failure capsule", _PLCH_Refusal(() => _SR_TreeValidateCreationFailureCarrier(Carrier)))
	AssertEqual(true, _SR_TreeAttachCreationFailure(Carrier))
	AssertEqual(true, _SR_TreeAttachCreationFailure(Carrier), "attached once")
	Carrier["State"]["TerminalClaim"] := Map()
	AssertEqual("Error: Creation failure capsule has a competing owner", _PLCH_Refusal(() => _SR_TreeAttachCreationFailure(Carrier)))
	Break1(Carrier) => Carrier["State"]["Started"] := true
	Break2(Carrier) => Carrier["State"]["Starting"] := false
	Break3(Carrier) => Carrier["State"]["ProcessHandle"] := 1
	Break4(Carrier) => Carrier["State"]["ThreadHandle"] := 1
	Break5(Carrier) => Carrier["State"]["JobHandle"] := 1
	for Break_ in [Break1, Break2, Break3, Break4, Break5] {
		Carrier := _SR_TreeCreationFailureCarrier(Fresh())
		Break_(Carrier)
		AssertEqual("Error: Creation failure capsule cannot borrow native ownership", _PLCH_Refusal(() => _SR_TreeValidateCreationFailureCarrier(Carrier)))
		Carrier["Published"] := true
		AssertEqual("Error: Creation failure State cannot borrow native ownership", _PLCH_Refusal(() => _SR_TreeAttachCreationFailure(Carrier)))
	}
}

; The state of a task that was never started.
_SRN_NewState() {
	State := 0
	Keep(Given, *) {
		State := Given
		return false
	}
	Handle := ShellRunner_SpawnTreeOwned(A_ComSpec, ["x"])
	UpdaterDoubles_With([[_SR_TreeHandleStart, Keep]], () => Handle.start())
	return State
}
_SRN_Test("a failed creation gives its handles to its own task only", _SRN_Capsule)
