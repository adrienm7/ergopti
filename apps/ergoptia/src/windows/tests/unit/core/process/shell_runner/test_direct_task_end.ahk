; tests/unit/core/process/shell_runner/test_direct_task_end.ahk

; ==============================================================================
; MODULE: Direct Task End Tests
; DESCRIPTION:
; The four ways to give up a child started without a job of its own: end it now,
; ask for its end and keep its result, let go of it, forget its result. A child
; that resists stays owned until Windows says that it is gone.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\support\core\scripted_processes.ahk

_SRG_Test(Name, Fn) => Test("direct task end: " . Name, () => ScriptedProcesses_With(Fn))

; A started task, its results and its state.
_SRG_Started(World) {
	Results := []
	Handle := ShellRunner_Spawn("C:\tools\worker.exe", ["x"], (Code, *) => Results.Push(Code))
	AssertEqual(true, Handle.start())
	World.Calls := []
	for Id, State in _SR_ActiveTasks
		return {Handle: Handle, Results: Results, State: State}
}

_SRG_Log(Fn) => StrReplace(UpdaterLog_Of(Fn), "[adapters.shell_runner] ")





; ================================
; ================================
; ======= 1/ Ended at once =======
; ================================
; ================================

_SRG_Terminate(World) {
	Task := _SRG_Started(World)
	AssertEqual(true, Task.Handle.terminate())
	AssertEqual("wait process, run, end process 1, wait process, close process", World.Asked,
		"its children are asked to end, then itself by its own handle")
	AssertEqual(0, World.Held())
	AssertEqual(0, Task.Handle.processId())
	AssertEqual(true, Task.Handle.terminate(), "ending it again is done already")
	AssertEqual("", World.Asked)
	_SR_Poll()
	AssertEqual(0, Task.Results.Length, "a task that was ended gives no result")
	Task := _SRG_Started(World)
	World.Exited := true
	AssertEqual(true, Task.Handle.terminate())
	AssertEqual("wait process, close process", World.Asked, "a child already gone is not ended")
}
_SRG_Test("a task is ended by its own handle", _SRG_Terminate)

_SRG_Resists(World) {
	Task := _SRG_Started(World)
	World.ObeysEnd := false
	AssertEqual("", _SRG_Log(() => AssertEqual(false, Task.Handle.terminate(), "nobody says it is gone while it runs")))
	AssertEqual("wait process, run, end process 1, wait process", World.Asked)
	AssertEqual(1, World.Held())
	_SR_Poll()
	AssertEqual("wait process, wait process", World.Asked, "an accepted end is not asked twice")
	AssertEqual(false, Task.Handle.terminate())
	World.Exited := true
	_SR_Poll()
	AssertEqual(0, World.Held(), "it is given back once it is gone")
	AssertEqual(true, Task.Handle.terminate())
	AssertEqual(1, World.Commands.Length)
}
_SRG_Test("a child that resists stays owned", _SRG_Resists)

_SRG_EndRefused(World) {
	Task := _SRG_Started(World)
	World.Refuse("run", "no such tool"), World.Refuse("end process 1", 5)
	Log := _SRG_Log(() => AssertEqual(false, Task.Handle.terminate()))
	AssertContains(Log, "retains tree termination cleanup debt: Legacy tree termination request was refused.")
	AssertContains(Log, "retains direct termination cleanup debt: TerminateProcess failed (Win32 5).")
	World.Calls := []
	AssertEqual("", _SRG_Log(() => AssertEqual(false, Task.Handle.terminate())), "said once")
	AssertEqual("wait process, run, end process 1, wait process", World.Asked, "and tried again")
	World.Refuse("end process 1", 6)
	AssertContains(_SRG_Log(_SR_Poll), "(Win32 6)")
	Later := _SRG_Log(() => World.RunLater())
	AssertContains(Later, "process-tree termination request failed for PID " . ScriptedProcesses.ID . ": no such tool")
	World.Accept("run"), World.Accept("end process 1")
	_SR_Poll()
	AssertEqual(0, World.Held())
}
_SRG_Test("a refused end is said once and tried again", _SRG_EndRefused)

_SRG_Unseen(World) {
	Task := _SRG_Started(World)
	World.Refuse("wait process", 6)
	Log := _SRG_Log(() => AssertEqual(false, Task.Handle.terminate()))
	AssertContains(Log, "retains teardown cleanup debt: WaitForSingleObject(process) failed (Win32 6).")
	AssertEqual("wait process", World.Asked, "a child that cannot be seen is not judged")
	AssertEqual("100", World.Periods(_SR_Poll))
	World.Accept("wait process")
	World.Refuse("close process", 6)
	_SR_Poll()
	AssertEqual(1, World.Held(), "it is gone, its handle is not")
	World.Accept("close process")
	World.Calls := []
	_SR_Poll()
	AssertEqual("close process", World.Asked, "only what is left is done")
	AssertEqual(0, World.Held())
}
_SRG_Test("a child that cannot be seen stays owned", _SRG_Unseen)

_SRG_Folder(World) {
	Task := _SRG_Started(World)
	Folder := RegExReplace(World.Created[1].Capture, "\\[^\\]+$")
	Kept := Folder . "\kept.txt"
	FileAppend("x", Kept)
	try {
		AssertEqual(false, Task.Handle.terminate(), "its folder still holds a file")
		AssertEqual(1, World.Held())
		World.Calls := []
	} finally
		FileDelete(Kept)
	_SR_Poll()
	AssertEqual("close process", World.Asked, "the child is not looked at again")
	AssertEqual(0, World.Held())
	AssertEqual("", DirExist(Folder))
}
_SRG_Test("a folder that cannot be removed is tried again", _SRG_Folder)

_SRG_OnlyTheTree(World) {
	Task := _SRG_Started(World)
	Claim := _SR_LegacyClaimTerminate(Task.State)
	AssertEqual("1 0", Claim["CallbackToken"]["Detached"] . " " . Claim["CallbackToken"]["Callback"], "an ended task has no reader from the moment it is taken")
	Asked := []
	World.ObeysEnd := false
	AssertEqual(false, _SR_LegacyTerminateClaim(Claim, false, (Id) => (Asked.Push(Id), 1), (Handle) => Asked.Push(Handle)))
	AssertEqual(1, Asked.Length)
	AssertEqual(ScriptedProcesses.ID, Asked[1], "the root itself is not ended by hand")
	_SR_Poll()
	AssertEqual(1, Asked.Length, "nor by a later try")
	World.Exited := true
	_SR_Poll()
	AssertEqual(0, World.Held())
}
_SRG_Test("the root is ended by hand only when asked", _SRG_OnlyTheTree)

_SRG_LostHandle(World) {
	Task := _SRG_Started(World)
	Claim := _SR_LegacyClaimTerminate(Task.State)
	Native := Claim["Native"], Claim["Native"] := 0
	Log := _SRG_Log(() => AssertEqual(false, _SR_LegacyTerminateClaim(Claim, true)))
	AssertContains(Log, "retains teardown cleanup debt: Legacy teardown lost its process capability.")
	AssertEqual("", World.Asked, "a child known by its number only is never ended: the number may be another's")
	Claim["Native"] := Native
	AssertEqual(true, _SR_LegacyTerminateClaim(Claim, true))
}
_SRG_Test("a child is never ended by its number", _SRG_LostHandle)





; =================================
; =================================
; ======= 2/ The other ends =======
; =================================
; =================================

_SRG_Request(World) {
	Task := _SRG_Started(World)
	AssertEqual(true, Task.Handle.requestTerminate())
	AssertEqual("run", World.Asked)
	AssertContains(World.Commands[1], " /PID " . ScriptedProcesses.ID . " ")
	AssertEqual(ScriptedProcesses.ID, Task.Handle.processId(), "the task is still followed")
	World.Exited := true, World.Code := 1
	_SR_Poll()
	AssertEqual(1, Task.Results.Length, "its result is still given")
	AssertEqual(true, Task.Handle.requestTerminate(), "nothing is left to end")
	AssertEqual(1, World.Commands.Length)
	Task := _SRG_Started(World)
	World.Refuse("run", "no such tool")
	AssertEqual(false, Task.Handle.requestTerminate(), "a request that could not be made is said")
	AssertContains(_SRG_Log(() => World.RunLater()), "no such tool")
	World.Exited := true
	_SR_Poll()
	AssertEqual(1, Task.Results.Length)
}
_SRG_Test("a requested end keeps the result", _SRG_Request)

_SRG_Async(World) {
	Task := _SRG_Started(World)
	AssertEqual(true, Task.Handle.terminateAsync())
	AssertEqual("run", World.Asked, "nobody waits for the child")
	AssertEqual(true, Task.State["TerminationRequested"])
	World.Exited := true
	_SR_Poll()
	AssertEqual(0, Task.Results.Length, "and its result is forgotten")
	AssertEqual(0, World.Held())
	AssertEqual(true, Task.Handle.terminateAsync())
	AssertEqual(1, World.Commands.Length)
	Task := _SRG_Started(World)
	World.Refuse("run", "no such tool")
	AssertEqual(false, Task.Handle.terminateAsync())
	; Another task took its place: the handle of the first one reaches nothing.
	_SR_ActiveTasks[Task.State["TaskId"]] := Map("Identity", 1)
	World.Accept("run")
	Asked := World.Commands.Length
	AssertEqual(false, Task.Handle.terminateAsync())
	AssertEqual(false, Task.Handle.detach())
	AssertEqual(true, Task.Handle.requestTerminate())
	AssertEqual(false, Task.Handle.terminate())
	AssertEqual(0, Task.Handle.processId())
	AssertEqual(Asked, World.Commands.Length)
	_SR_ActiveTasks[Task.State["TaskId"]] := Task.State
	AssertEqual(true, Task.Handle.terminate())
}
_SRG_Test("an end nobody waits for forgets the result", _SRG_Async)

_SRG_Detach(World) {
	Task := _SRG_Started(World)
	AssertEqual(true, Task.Handle.detach())
	AssertEqual(true, Task.Handle.detach())
	AssertEqual("", World.Asked, "the child goes on")
	World.Exited := true
	_SR_Poll()
	AssertEqual("0 0", Task.Results.Length . " " . World.Held(), "it is still given back")
	; While its result is being read, the task asks for its own end.
	Late := []
	Handle := ShellRunner_Spawn("C:\tools\worker.exe", [], (*) => Late.Push(Handle.detach() . " " . Handle.terminateAsync() . " " . Handle.terminate()))
	Handle.start()
	World.Exited := true
	_SR_Poll()
	AssertEqual("0 0 0", Late[1], "a result already given cannot be taken back")
}
_SRG_Test("a task let go is still given back", _SRG_Detach)

; What a task's owner does while Windows starts the child.
_SRG_During(World, Act) {
	Results := []
	Handle := ShellRunner_Spawn("C:\tools\worker.exe", ["x"], (Code, *) => Results.Push(Code))
	Receipt := "none"
	Create(Args*) {
		Receipt := Act(Handle)
		return World.Create(Args*)
	}
	World.Commands := []
	Started := UpdaterDoubles_With([[_SR_TreeCreateSuspended, Create]], () => Handle.start())
	Text := Receipt . " " . Started . " " . World.Commands.Length . " " . World.Held()
	World.Exited := true
	_SR_Poll()
	AssertEqual(0, World.Held())
	return Text . " " . Results.Length
}

_SRG_WhileStarting(World) {
	; receipt, started, trees ended, tasks held then, results given
	AssertEqual("0 0 1 0 0", _SRG_During(World, (Handle) => Handle.terminate()), "ended: the child never ran for long")
	AssertEqual("1 1 1 1 1", _SRG_During(World, (Handle) => Handle.requestTerminate()), "asked to end: its result still comes")
	AssertEqual("1 0 1 1 0", _SRG_During(World, (Handle) => Handle.terminateAsync()), "nobody waits for it")
	AssertEqual("1 1 0 1 0", _SRG_During(World, (Handle) => Handle.detach()))
	AssertEqual("1 1 0 1 1", _SRG_During(World, (Handle) => Handle.start()), "a second start is the same one")
}
_SRG_Test("an owner is obeyed while its child starts", _SRG_WhileStarting)

_SRG_BeforeStart(World) {
	Handle := ShellRunner_Spawn("C:\tools\worker.exe", ["x"])
	AssertEqual(true, Handle.terminate(), "nothing runs")
	AssertEqual(true, Handle.detach())
	AssertEqual(true, Handle.start(), "the task can still start")
	World.Exited := true
	_SR_Poll()
	for Give in ["requestTerminate", "terminateAsync"] {
		Handle := ShellRunner_Spawn("C:\tools\worker.exe", ["x"])
		AssertEqual(true, Handle.%Give%())
		AssertEqual("", _SRG_Log(() => AssertEqual(false, Handle.start(), "a task given up does not start")))
	}
	AssertEqual(1, World.Created.Length)
	AssertEqual(0, World.Commands.Length)
}
_SRG_Test("a task given up before its start does not start", _SRG_BeforeStart)





; ================================
; ================================
; ======= 3/ The ownership =======
; ================================
; ================================

; Every step of a task, asked with something that is not its owner.
_SRG_Strangers(World) {
	Task := _SRG_Started(World)
	State := Task.State, Id := State["TaskId"]
	Copy := State.Clone()
	for Stranger in [Copy, 0, Map("Identity", 0)]
		AssertEqual(false, _SR_LegacyRegistryOwnsLocked(Stranger), "a copy owns nothing")
	AssertEqual(true, _SR_LegacyRegistryOwnsLocked(State))
	AssertEqual(0, _SR_LegacyClaimCompletion(Id, 0))
	AssertEqual(0, _SR_LegacyClaimCompletion(Id + 1, State))
	AssertEqual(0, _SR_LegacyClaimCompletion(Id, Copy))
	AssertEqual(0, _SR_LegacyObserveCompletion(Id, 0))
	AssertEqual(0, _SR_LegacyObserveCompletion(Id + 1, State))
	AssertEqual(0, _SR_LegacyObserveCompletion(Id, Copy))
	AssertEqual("", World.Asked, "nothing is asked for a stranger")
	AssertEqual(0, _SR_LegacyFailStart(Copy, 9))
	AssertEqual(1, World.Held())
	_SR_ActiveTasks.Delete(Id)
	AssertEqual(false, _SR_LegacyRegistryOwnsLocked(State))
	AssertEqual(0, _SR_LegacyClaimTerminate(State))
	AssertEqual(0, _SR_LegacyFailStart(State, 9))
	AssertEqual(0, _SR_LegacyClaimCompletion(Id, State))
	_SR_ActiveTasks[Id] := State
	Refused := _SR_LegacyPublishStart(State, 9)
	AssertEqual("0 0 0 0", Refused["Published"] . " " . Refused["Claim"] . " " . Refused["RequestKill"] . " " . Refused["StartCanceled"],
		"a task that runs is not published twice")
	AssertEqual(ScriptedProcesses.ID, Task.Handle.processId())
	AssertEqual(true, Task.Handle.terminate())
	AssertEqual(0, _SR_LegacyFailStart(State, 9))
	AssertEqual(0, _SR_LegacyClaimCompletion(Id, State))
	AssertEqual(0, _SR_LegacyObserveCompletion(Id, State))
}
_SRG_Test("only the task itself decides for its child", _SRG_Strangers)

_SRG_Claims(World) {
	Task := _SRG_Started(World)
	Claim := _SR_LegacyClaimTerminate(Task.State)
	AssertEqual(1, InStr(_PLCH_Refusal(() => _SR_CompletionInitClaim(Claim, Map())), "Error: Completion claim is already initialized."))
	AssertEqual(false, _SR_CompletionBegin(0))
	AssertEqual(false, _SR_CompletionBegin(Claim.Clone()))
	AssertEqual(false, _SR_LegacyBeginTeardown(Claim.Clone(), true, 0, 0))
	AssertEqual(false, _SR_LegacyReleaseProcess(Map("TeardownRequested", true, "ProcessExited", false)), "a child that may run keeps its handle")
	AssertEqual("", World.Asked)
	AssertEqual(true, _SR_LegacyTerminateClaim(Claim, true))
	AssertEqual(false, _SR_CompletionBegin(Claim), "an ended task has no result to give")
	Unread := Map("TeardownRequested", false, "ProcessExited", true, "Native", 0, "CapturePending", true)
	AssertEqual(false, _SR_LegacyReleaseProcess(Unread), "a task whose output is still to remove is not let go")
	Unread["CapturePending"] := false
	AssertEqual(true, _SR_LegacyReleaseProcess(Unread))
	Stranger := Map("TeardownRequested", false, "ProcessExited", false, "Native", World.Native(false), "ReleaseBusy", false)
	AssertEqual(1, InStr(_PLCH_Refusal(() => _SR_LegacyReleaseProcess(Stranger)), "Error: Legacy native release owner is missing."))
	Task := _SRG_Started(World)
	World.Exited := true
	Claim := _SR_LegacyObserveCompletion(Task.State["TaskId"], Task.State)
	AssertEqual(true, _SR_LegacyFinishCompletion(Claim, 5))
	AssertEqual(5, Task.Results[1])
	AssertEqual(false, _SR_LegacyFinishCompletion(Claim, 6))
	AssertEqual(false, _SR_LegacyBeginTeardown(Claim, true, 0, 0), "a finished task is not ended")
	Claim["CompletionResult"] := [7]
	AssertEqual(1, InStr(_PLCH_Refusal(() => _SR_CompletionQueue(Claim, 6, "", "")), "Error: Completion result ownership is invalid."))
	AssertEqual(1, InStr(_PLCH_Refusal(() => _SR_CompletionQueue(Claim.Clone(), 6, "", "")), "Error: Completion result ownership is invalid."))
	AssertEqual(false, _SR_CompletionDispatch(Claim))
	AssertEqual(1, Task.Results.Length)
}
_SRG_Test("a result and an end are taken once, by their owner", _SRG_Claims)
