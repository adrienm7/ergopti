; tests/unit/core/process/shell_runner/test_job_task_steps.ahk

; ==============================================================================
; MODULE: Job Task Step Tests
; DESCRIPTION:
; The start of a child that owns everything it starts, step by step: what the
; task holds before, during and after, who owns the handles when its creation
; fails, and that each change is made with the keyboard thread held, so no other
; driver thread meets a task half changed.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\test_direct_task_steps.ahk

_SRW_Test(Name, Fn) => Test("job task step: " . Name, () => ScriptedProcesses_With(Fn))

; A task's state that notes, at each change, whether the keyboard thread was held.
class _SRW_Watched extends Map {
	Marks := ""

	__Item[Key] {
		get => super[Key]
		set {
			this.Marks .= " " . Key . ":" . (A_IsCritical ? "held" : "free")
			super[Key] := value
		}
	}
}

; A new task, with its state and its results.
; @param Options {Object} Arguments, Program, Hook, Capture.
_SRW_Task(Options := {}) {
	Take(Name, Usual) => Options.HasOwnProp(Name) ? Options.%Name% : Usual
	Task := {Results: [], State: 0}
	Keep(State, *) {
		Task.State := State
		return false
	}
	Task.Handle := ShellRunner_SpawnTreeOwned(Take("Program", "C:\tools\worker.exe"), Take("Arguments", ["x"]),
		(Code, *) => Task.Results.Push(Code), , Take("Hook", 0), , Take("Capture", true))
	UpdaterDoubles_With([[_SR_TreeHandleStart, Keep]], () => Task.Handle.start())
	return Task
}

; The same state, watched.
_SRW_Watch(State) {
	Watched := _SRW_Watched()
	for Key, Value in State
		Watched[Key] := Value
	Watched.Marks := ""
	return Watched
}

_SRW_Raise(Text) {
	throw Error(Text)
}

; What is left of a task once it is over: ended, nothing pending, its result
; taken, no launch and no owner behind it.
_SRW_Over(State) {
	Claim := State["TerminalClaim"]
	return _SRS_Read(State, "TreeQuiesced", "FinalizationPending", "Starting") . " " . _SRS_Read(Claim, "Finished", "OwnerState")
		. " " . State.Has("CreationFailureCarrier")
}





; ====================================
; ====================================
; ======= 1/ What a task holds =======
; ====================================
; ====================================

_SRW_Fresh(World) {
	State := _SRW_Task().State
	AssertEqual("0 0 0 0 0 0", _SRS_Read(State, "BeforeNativeAdopt", "PendingTerminationCallback", "TerminalClaim", "FinalizationPending", "ExitCode", "Detached"),
		"a new task has nothing under way")
	AssertEqual("  ", _SRS_Read(State, "CaptureDir", "TmpFile", "ExitQueryDiagnostic"))
	Handle := ShellRunner_SpawnTreeOwned("C:\tools\worker.exe", ["x"])
	UpdaterDoubles_With([[_SR_TreeHandleStart, (Given, *) => State := Given]], () => Handle.start())
	AssertEqual(0, State["OnDone"], "nobody reads its result")
}
_SRW_Test("a new task has nothing under way", _SRW_Fresh)

_SRW_NoFile(World) {
	Task := _SRW_Task({Capture: false})
	Run_() {
		AssertEqual(true, Task.Handle.start())
		World.Exited := true, World.Active := 0
		_SR_TreePoll()
	}
	AssertEqual(0, NativeRecord_Of(Map("Kernel32\DeleteFileW", 1, "Kernel32\RemoveDirectoryW", 1), Run_).Length, "a task without a file removes none")
	AssertEqual("0 0", _SRQ_Joined(Task.Results) . " " . World.Held())
}
_SRW_Test("a task that keeps no text deletes nothing", _SRW_NoFile)

_SRW_Tail(World) {
	Early := "none"
	Hook(State, *) {
		FileAppend("text", State["TmpFile"])
		Early := Task.Handle.outputTail(4)
	}
	Task := _SRW_Task({Hook: Hook})
	Task.Handle.start()
	AssertEqual("", Early, "a child that does not run yet shows no progress")
	AssertEqual("text", Task.Handle.outputTail(4))
	FileDelete(World.Created[1].Capture)
	AssertEqual("", _SRS_Log(() => AssertEqual("", Task.Handle.outputTail(0))), "nothing asked, nothing looked for")
	Task.State["TmpFile"] := ""
	AssertEqual("", _SRS_Log(() => AssertEqual("", Task.Handle.outputTail(4))), "a task without a file has no progress")
	Task.Handle.terminate()
}
_SRW_Test("the progress is read only from a child that runs", _SRW_Tail)





; ====================================
; ====================================
; ======= 2/ The refused start =======
; ====================================
; ====================================

_SRW_Refused(World) {
	for Options in [{Program: ""}, {Arguments: ["a`nb"]}] {
		Task := _SRW_Task(Options)
		_SRS_Log(() => AssertEqual(false, _SR_TreeHandleStart(Task.State)))
		AssertEqual("1 0 0 1 0 0", _SRW_Over(Task.State), "a refused task is over at once")
		AssertEqual(1, Task.State["TerminalClaim"]["ExitCode"], "and counts as ended, not as done")
	}
	Task := _SRW_Task()
	World.Refuse("resume thread", 8)
	_SRS_Log(() => AssertEqual(false, Task.Handle.start()))
	AssertEqual("1 0 0 1 0 0", _SRW_Over(Task.State), "so is one whose child cannot run")
	AssertEqual(0, Task.State["TerminalClaim"]["AccountingConfirmedZero"], "its job was ended, not found empty")
	AssertEqual("0 0", World.Held() . " " . Task.Results.Length)
	World.Accept("resume thread")
	World.CreateError := "no such program"
	Task := _SRW_Task()
	_SRS_Log(() => AssertEqual(false, Task.Handle.start()))
	AssertEqual("1 0 0 1 0 0", _SRW_Over(Task.State), "so is one without a child")
	AssertEqual("0 0", World.Held() . " " . Task.Results.Length, "a child that never was gives no result")
}
_SRW_Test("a refused start is over at once", _SRW_Refused)

; A launch that fails with its handles already handed over.
; @param Before {Func} Receives the state, before the launch hands them over.
_SRW_HandedOver(World, Task, Before := (State) => 0) {
	Create(Executable, Command, Path, Carrier) {
		FileAppend("", Path)
		Before(Task.State)
		for Key, Value in World.Native()
			Carrier["Claim"][Key] := Value
		Carrier["Published"] := true
		throw Error("late failure")
	}
	World.Calls := []
	return _SRS_Log(() => AssertEqual(false, _SR_TreeHandleStart(Task.State, Create)))
}

_SRW_LateFailure(World) {
	Task := _SRW_Task()
	Log := _SRW_HandedOver(World, Task)
	AssertEqual("[ERROR] tree-owned spawn.start() failed for 'C:\tools\worker.exe': late failure`n", Log)
	AssertEqual("end job 1, wait process, code process, close thread, close process, count job, close job", World.Asked, "the child is ended by the handles handed over")
	AssertEqual("1 0 0 1 0 0", _SRW_Over(Task.State), "and its task is over")
	AssertEqual("0 0", World.Held() . " " . Task.Results.Length)
}
_SRW_Test("a launch that fails late still ends its child", _SRW_LateFailure)

_SRW_Rival(World) {
	Rival := 0
	Task := _SRW_Task()
	_SRW_HandedOver(World, Task, (State) => Rival := _SR_TreeClaimTask(State, false))
	AssertTrue(Task.State["TerminalClaim"] == Rival, "the first to end the task keeps it")
	AssertEqual("0 1", _SRS_Read(Task.State, "TreeQuiesced", "FinalizationPending"), "another's end is not said done for it")
	AssertEqual(true, Task.State["CreationFailureCarrier"]["AdoptionFailed"], "the launch stays known, and refused")
	AssertEqual("end job 1, wait process, code process, close thread, close process, count job, close job", World.Asked, "its child is ended all the same")
}
_SRW_Test("a late failure never takes a task from its owner", _SRW_Rival)

_SRW_NoCarrier(World) {
	Task := _SRW_Task()
	Log := _SRS_Log(() => UpdaterDoubles_With([[_SR_TreeCreationFailureCarrier, (*) => _SRW_Raise("no room")]],
		() => AssertEqual(false, Task.Handle.start())))
	AssertContains(Log, "[ERROR] tree-owned spawn.start() failed for 'C:\tools\worker.exe': no room`n")
	AssertEqual("1 0 0 1 0 0", _SRW_Over(Task.State))
	AssertEqual("0 0", World.Created.Length . " " . World.Held())
}
_SRW_Test("a launch that cannot be prepared is only refused", _SRW_NoCarrier)

_SRW_NoThread(World) {
	Task := _SRW_Task()
	Create(Args*) {
		Native := World.Native()
		Native["ThreadHandle"] := 0
		return Native
	}
	Log := _SRS_Log(() => AssertEqual(false, _SR_TreeHandleStart(Task.State, Create)))
	AssertContains(Log, "ResumeThread failed (Win32 ")
	AssertEqual(0, World.Held(), "a child that cannot be told to run is ended")
}
_SRW_Test("a child without a thread is ended", _SRW_NoThread)





; ==================================
; ==================================
; ======= 3/ The thread held =======
; ==================================
; ==================================

_SRW_Held(World) {
	; Starts a watched task and reads its changes of one name.
	Changes(Name, Create?, Hook := 0, Doubles := []) {
		State := _SRW_Watch(_SRW_Task({Hook: Hook}).State)
		_SRS_Log(() => UpdaterDoubles_With(Doubles, () => _SR_TreeHandleStart(State, Create?)))
		Text := ""
		for Mark in StrSplit(LTrim(State.Marks), " ")
			if InStr(Mark, Name . ":") == 1
				Text .= " " . SubStr(Mark, StrLen(Name) + 2)
		return LTrim(Text)
	}
	Whole := (Text) => Text != "" && !InStr(Text, "free")
	Broken := (*) => _SRW_Raise("broken")
	AssertTrue(Whole(Changes("Starting")), "a start")
	AssertTrue(Whole(Changes("ProcessHandle")), "the child's handles")
	AssertEqual("held held", Changes("Starting", , , [[_SR_AcquireCaptureDirectory, Broken]]), "a start without a folder")
	AssertEqual("held held held", Changes("Starting", Broken), "a start without a child")
	AssertEqual("held", Changes("TerminationRequested", , Broken), "a start its owner breaks")
}
_SRW_Test("a task is changed with the keyboard thread held", _SRW_Held)





; =================================
; =================================
; ======= 4/ The good start =======
; =================================
; =================================

_SRW_Good(World) {
	Task := _SRW_Task()
	Calls := NativeRecord_Of(Map("Kernel32\CloseHandle", 1), () => AssertEqual("", _SRS_Log(() => AssertEqual(true, Task.Handle.start())), "a good start says nothing"))
	AssertEqual("CloseHandle Ptr " . ScriptedProcesses.THREAD . " Int", _SRQ_Joined(Calls))
	AssertEqual(false, Task.State.Has("CreationFailureCarrier"), "nothing is left of its launch")
	AssertEqual("0 0", _SRS_Read(Task.State, "ThreadHandle", "Starting"))
	AssertEqual(true, Task.Handle.terminate())
	AssertEqual(0, Task.State["TerminalClaim"]["AccountingConfirmedZero"], "its job was ended, not found empty")
	AssertEqual("", _SRS_Log(() => AssertEqual(true, Task.Handle.terminate(), "over is over")))
}
_SRW_Test("a good start leaves nothing behind", _SRW_Good)

; Starts a task whose owner acts while its child is created.
; @returns {Object} Log, Results and what Act returned.
_SRW_Meanwhile(World, Act) {
	Said := "none"
	Hook(State, *) => Said := Act(Task.Handle, State)
	Task := _SRW_Task({Hook: Hook})
	Log := _SRS_Log(() => AssertEqual(false, Task.Handle.start()))
	AssertEqual(0, World.Held())
	AssertEqual(0, Task.State["TerminalClaim"]["AccountingConfirmedZero"])
	return {Log: Log, Results: Task.Results.Length, Said: Said}
}

_SRW_Owner(World) {
	Seen := _SRW_Meanwhile(World, (Handle, *) => Handle.terminate())
	AssertEqual(" 0", Seen.Log . " " . Seen.Results, "a child given up is no failure")
	Seen := _SRW_Meanwhile(World, (Handle, State) => (Handle.requestTerminate(), _SRS_Read(State, "OnDone", "FinalizationPending")))
	AssertEqual("0 1 1", Seen.Said . " " . Seen.Results, "its result has moved to its end")
	Seen := _SRW_Meanwhile(World, (Handle, *) => (Handle.requestTerminate(), Handle.requestTerminate()))
	AssertEqual(1, Seen.Results, "an end asked twice still gives its result")
	Seen := _SRW_Meanwhile(World, (Handle, *) => (Handle.requestTerminate(), _SRW_Raise("broken")))
	AssertContains(Seen.Log, "before-adopt hook failed for 'C:\tools\worker.exe': broken")
	AssertEqual(1, Seen.Results, "so does one asked before its owner broke")
	Seen := _SRW_Meanwhile(World, (*) => _SRW_Raise("broken"))
	AssertEqual(0, Seen.Results)
	Unread := ""
	Look(State, *) => (Handle.requestTerminate(), Unread := State["PendingTerminationCallback"])
	Handle := ShellRunner_SpawnTreeOwned("C:\tools\worker.exe", [], , , Look)
	AssertEqual(false, Handle.start())
	AssertEqual(0, Unread, "without a reader no result waits")
}
_SRW_Test("an owner's wish is kept while its child is created", _SRW_Owner)





; ===========================
; ===========================
; ======= 5/ The ends =======
; ===========================
; ===========================

_SRW_Detach(World) {
	Task := _SRW_Task()
	AssertEqual(true, Task.Handle.detach())
	AssertEqual("1 0 0", _SRS_Read(Task.State, "Detached", "OnDone", "PendingTerminationCallback"), "a task let go forgets its reader at once")
	Task := _SRW_Task()
	Task.Handle.start()
	World.Refuse("close process", 6)
	_SRS_Log(() => AssertEqual(false, Task.Handle.requestTerminate()))
	Token := Task.State["TerminalClaim"]["CallbackToken"]
	AssertTrue(IsObject(Token["Callback"]), "its result waits for its handle")
	AssertEqual(true, Task.Handle.detach())
	AssertEqual("1 0", _SRS_Read(Token, "Detached", "Callback"), "even an end under way forgets it")
	World.Accept("close process")
	_SR_TreePoll()
	AssertEqual("0 0", World.Held() . " " . Task.Results.Length)
}
_SRW_Test("a task let go forgets its reader", _SRW_Detach)

_SRW_Unfinished(World) {
	; The end of the task broke before anybody owned its handles.
	Task := _SRW_Task()
	AssertEqual("Error: no room", UpdaterDoubles_With([[_SR_TreeNewTerminalClaim, (*) => _SRW_Raise("no room")]], () => _PLCH_Refusal(() => Task.Handle.terminate())))
	Log := _SRS_Log(() => AssertEqual(false, Task.Handle.terminate(), "nobody can say that it ended"))
	AssertEqual("[ERROR] tree-owned task " . Task.State["TaskId"]
		. " termination is already being finalized; returning false instead of claiming an unverified empty tree.`n", Log)
}
_SRW_Test("an end that broke halfway is not said done", _SRW_Unfinished)
