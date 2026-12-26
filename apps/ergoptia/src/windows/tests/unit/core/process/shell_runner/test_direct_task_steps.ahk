; tests/unit/core/process/shell_runner/test_direct_task_steps.ahk

; ==============================================================================
; MODULE: Direct Task Step Tests
; DESCRIPTION:
; The steps of a child started without a job, one by one: what a new task holds,
; what each step answers when somebody else was quicker, and what a phase the
; runner does not know is worth. Nothing here reaches a real program.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\test_runner_constants.ahk

_SRS_Test(Name, Fn) => Test("direct task step: " . Name, () => ScriptedProcesses_With(Fn))

_SRS_Log(Fn) => StrReplace(UpdaterLog_Of(Fn), "[adapters.shell_runner] ")

; The values of a Map under some names, one after the other.
_SRS_Read(Owner, Names*) {
	Texts := []
	for Name in Names
		Texts.Push(Owner[Name])
	return _SRQ_Joined(Texts)
}

; A state without any child, starting unless told otherwise.
_SRS_State(OnDone := 0, Start := true) {
	static Id := 930000
	State := _SR_LegacyNewState(++Id, "", OnDone)
	if Start
		_SR_LegacyBeginStart(State)
	return State
}

; A started task, its results and its state.
_SRS_Started() {
	Results := []
	Handle := ShellRunner_Spawn("C:\tools\worker.exe", ["x"], (Code, Output, Errors) => Results.Push(Code . "/" . Output . "/" . Errors))
	AssertEqual(true, Handle.start())
	for Id, State in _SR_ActiveTasks
		return {Handle: Handle, Results: Results, State: State, Id: Id}
}





; ====================================
; ====================================
; ======= 1/ What a task holds =======
; ====================================
; ====================================

_SRS_Fresh(World) {
	State := _SRS_State(, false)
	AssertEqual("0 0 0", _SRS_Read(State, "Native", "TerminalClaim", "Pid"), "a new task owns nothing")
	AssertEqual("  ", _SRS_Read(State, "ProcessDiagnostic", "CaptureDir", "TerminalOwner"), "and has nothing to say")
	AssertEqual("0 0", _SRS_Read(State["CallbackToken"], "Callback", "Detached"), "nobody reads its result")
	State := _SRS_State()
	Claim := _SR_LegacyFailStart(State, 0)
	AssertEqual("0 0 0 0 0 0", _SRS_Read(Claim, "ReleaseRequested", "UseDirectFallback", "TreeKillFn", "DirectKillFn", "CompletionBusy", "CompletionResult"),
		"nothing was asked of an end just decided")
	AssertEqual("   ", _SRS_Read(Claim, "ReleaseDiagnostic", "ReleaseArmDiagnostic", "PhaseProgram", "CaptureDir"))
	AssertEqual("0 0", _SRS_Read(Claim, "CapturePending", "PhaseStartedTick"))
	AssertEqual(0, World.Held(), "without a child or a folder nothing is owed")
}
_SRS_Test("a new task owns nothing", _SRS_Fresh)

_SRS_Owed(World) {
	Owed(File, Folder) {
		State := _SRS_State()
		State["TmpFile"] := File, State["CaptureDir"] := Folder
		_SR_LegacyPublishStart(State, 4242)
		Claim := _SR_LegacyClaimCompletion(State["TaskId"], State)
		Before := World.Held()
		_SR_LegacyReleaseOwners.Clear()
		return Claim["CapturePending"] . " " . Before
	}
	AssertEqual("0 0", Owed("", ""))
	AssertEqual("1 1", Owed("C:\f\output.tmp", "C:\f\"))
	AssertEqual("1 1", Owed("C:\f\output.tmp", ""), "a file alone is still to be removed")
	AssertEqual("1 1", Owed("", "C:\f\"), "so is a folder alone")
}
_SRS_Test("a file or a folder still to remove is not forgotten", _SRS_Owed)

_SRS_Numbers(World) {
	Direct() => ShellRunner_Spawn("C:\tools\worker.exe", [])
	Job() => ShellRunner_SpawnTreeOwned("C:\tools\worker.exe", [])
	Tasks := [Direct(), Job(), Direct(), Job(), Direct(), Job()]
	AssertEqual("", _SRS_Log(() => _SRS_StartAll(Tasks)))
	AssertEqual("3 3", _SR_ActiveTasks.Count . " " . _SR_TreeOwnedTasks.Count, "each task has a number of its own")
	for Task in Tasks
		AssertEqual(true, Task.terminate())
	AssertEqual(0, World.Held())
}
_SRS_StartAll(Tasks) {
	for Task in Tasks
		AssertEqual(true, Task.start())
}
_SRS_Test("tasks of both kinds never share a number", _SRS_Numbers)





; ============================
; ============================
; ======= 2/ The start =======
; ============================
; ============================

_SRS_Refused(World) {
	Nul := Chr(0)
	Handle := ShellRunner_Spawn("C:\a\b.exe" . Nul, ["x", "y" . Nul])
	AssertContains(_SRS_Log(() => AssertEqual(false, Handle.start())), "refused for 'unknown': the executable path contains NUL",
		"the first wrong value is the one named")
	Refuse(*) {
		throw Error("disk full")
	}
	Handle := ShellRunner_Spawn("C:\a\b.exe", ["x"])
	Removed := 0
	Log := _SRS_Log(() => UpdaterDoubles_With([[_SR_AcquireCaptureDirectory, Refuse]],
		() => Removed := NativeRecord_Of(Map("Kernel32\DeleteFileW", 1, "Kernel32\RemoveDirectoryW", 1), () => AssertEqual(false, Handle.start())).Length))
	AssertEqual("[ERROR] spawn.start() failed for 'C:\a\b.exe': disk full`n", Log)
	AssertEqual(0, Removed, "nothing is deleted when nothing was made")
	AssertEqual("0 0", World.Created.Length . " " . World.Held())
}
_SRS_Test("a refused start names its reason and deletes nothing", _SRS_Refused)

; The task is ended by somebody else while Windows creates its child.
_SRS_Overtaken(World) {
	Claim := 0
	Overtake(Keep) {
		Create(Executable, Command, Path, State, *) {
			Claim := _SR_LegacyFailStart(State, 0)
			State["Native"] := Keep ? Map("Pid", 5) : 0
		}
		Handle := ShellRunner_Spawn("C:\a\b.exe", ["x"])
		return _SRS_Log(() => UpdaterDoubles_With([[_SR_LegacyCreateDirect, Create]], () => AssertEqual(false, Handle.start())))
	}
	AssertEqual("", Overtake(true), "its end is the other one's to say")
	AssertEqual(true, _SR_LegacyTerminateClaim(Claim, true))
	Log := Overtake(false)
	AssertTrue(RegExMatch(Log, "^\[ERROR\] spawn\.start\(\) failed for 'C:\\a\\b\.exe': [^\n]+\n$") > 0, "a failure after it is said once: " . Log)
	AssertEqual(true, _SR_LegacyTerminateClaim(Claim, true))
	AssertEqual(0, World.Held())
}
_SRS_Test("a start overtaken by an end answers no", _SRS_Overtaken)

_SRS_Published(World) {
	Fields := ["Published", "RequestKill", "StartCanceled"]
	Answered(Given, Owner) {
		AssertEqual("0 0 0", _SRS_Read(Given, Fields*), "nothing is left to ask of it")
		AssertEqual(Owner . " 1 0", Given["Claim"]["Owner"] . " " . _SRS_Read(Given["Claim"]["CallbackToken"], "Detached", "Callback"), "its result is nobody's")
	}
	Reader := (*) => 0
	Answered(_SR_LegacyPublishStart(_SRS_State(Reader), 0), "launch_cancelled")
	First := _SRS_State(Reader), Second := _SRS_State(Reader)
	AssertEqual("1 0 0", _SRS_Read(_SR_LegacyPublishStart(First, 4242), Fields*))
	Second["TaskId"] := First["TaskId"]
	Answered(_SR_LegacyPublishStart(Second, 4243), "identity_collision")
	Claim := _SR_LegacyFailStart(First, 9)
	AssertEqual("start_failed 4242", _SRS_Read(Claim, "Owner", "Pid"), "a failure after the start keeps the child's number")
	Running := _SRS_State(Reader)
	_SR_LegacyPublishStart(Running, 4244)
	AssertEqual("terminate 4244", _SRS_Read(_SR_LegacyClaimTerminate(Running), "Owner", "Pid"))
}
_SRS_Test("a start that is not published leaves nothing to ask", _SRS_Published)





; ===========================
; ===========================
; ======= 3/ The ends =======
; ===========================
; ===========================

_SRS_WhileStarting(World) {
	State := _SRS_State((*) => 0)
	AssertEqual(0, _SR_LegacyClaimTerminate(State))
	AssertEqual("1 0", _SRS_Read(State["CallbackToken"], "Detached", "Callback"), "its result is given up at once")
	AssertEqual("terminate_pending_launch", State["TerminalOwner"], "and it is known who ended it")
	Before := _SRS_State((*) => 0, false)
	AssertEqual("1 0", _SRS_Read(_SR_LegacyClaimAsyncTerminate(Before), "Accepted", "Pid"))
	AssertEqual("1 1", _SRS_Read(Before, "TerminationRequested", "AsyncTerminationRequested"), "an end asked before the start is kept")
	AssertEqual(0, _SR_LegacyBeginStart(Before))
	Running := _SRS_State((*) => 0)
	_SR_LegacyPublishStart(Running, 4242)
	; Its result is being given at this very moment.
	Running["CallbackToken"]["DispatchClaimed"] := true
	AssertEqual("0 0", _SRS_Read(_SR_LegacyClaimAsyncTerminate(Running), "Accepted", "Pid"), "an end refused names no child to end")
	Running["CallbackToken"]["DispatchClaimed"] := false
	AssertEqual("1 4242", _SRS_Read(_SR_LegacyClaimAsyncTerminate(Running), "Accepted", "Pid"))
	AssertEqual("1 1", _SRS_Read(Running, "TerminationRequested", "AsyncTerminationRequested"))
}
_SRS_Test("an end nobody waits for is remembered", _SRS_WhileStarting)

_SRS_UnknownPhase(World) {
	State := _SRS_State((*) => 0)
	_SR_LegacyPublishStart(State, 4242)
	State["Phase"] := 99
	AssertEqual(0, _SR_LegacyBeginStart(State), "an unknown phase starts nothing")
	AssertEqual(0, _SR_LegacyClaimTerminate(State), "and ends nothing")
	AssertEqual(0, _SR_LegacyClaimRequestTerminate(State))
	AssertEqual("0 0", _SRS_Read(_SR_LegacyClaimAsyncTerminate(State), "Accepted", "Pid"))
	AssertEqual(0, _SR_LegacyClaimCompletion(State["TaskId"], State), "nor gives a result")
	AssertEqual("0 0", _SRS_Read(State, "TerminationRequested", "AsyncTerminationRequested"))
	AssertEqual(1, World.Held())
}
_SRS_Test("a task in an unknown phase is left alone", _SRS_UnknownPhase)

_SRS_Copy(World) {
	Task := _SRS_Started()
	; A copy knows the task's name and nothing more.
	_SR_ActiveTasks[Task.Id] := Task.State.Clone()
	AssertEqual(false, _SR_LegacyRegistryOwnsLocked(Task.State))
	AssertEqual(false, Task.Handle.terminate(), "a task replaced by its copy ends nothing")
	AssertEqual(0, Task.Handle.processId())
	_SR_ActiveTasks[Task.Id] := Task.State
	AssertEqual(true, Task.Handle.terminate())
}
_SRS_Test("a copy never stands for its task", _SRS_Copy)

; The child is gone and its result is about to be read.
_SRS_BeforeResult(World) {
	Task := _SRS_Started()
	World.Exited := true
	Claim := _SR_LegacyObserveCompletion(Task.Id, Task.State)
	AssertEqual("completion", Claim["Owner"])
	AssertEqual("completion", Task.State["TerminalOwner"])
	World.Calls := []
	AssertEqual(false, Task.Handle.terminate(), "a task that ended by itself was not ended")
	AssertEqual("", World.Asked)
	AssertEqual(true, _SR_LegacyFinishCompletion(Claim, 0))
	AssertEqual("0 0", Task.Results.Length . " " . World.Held(), "but its result is given up")
}
_SRS_Test("an end asked too late gives the result up", _SRS_BeforeResult)
