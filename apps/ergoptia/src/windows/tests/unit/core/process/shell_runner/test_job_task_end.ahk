; tests/unit/core/process/shell_runner/test_job_task_end.ahk

; ==============================================================================
; MODULE: Job Task End Tests
; DESCRIPTION:
; Ending a child with everything it started. « Ended » is only said once Windows
; counts no process left; until then every handle stays known and is tried again,
; and what Windows answered is in the log, once.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\support\core\scripted_processes.ahk

_SRK_Test(Name, Fn) => Test("job task end: " . Name, () => ScriptedProcesses_With(Fn))

_SRK_Started(World, Private := false) {
	Results := []
	Handle := ShellRunner_SpawnTreeOwned("C:\tools\worker.exe", ["x"], (Code, *) => Results.Push(Code), , , , , Private)
	AssertEqual(true, Handle.start())
	World.Calls := []
	for Id, State in _SR_TreeOwnedTasks
		return {Handle: Handle, Results: Results, State: State}
}

_SRK_Log(Fn) => StrReplace(UpdaterLog_Of(Fn), "[adapters.shell_runner] ")

; How often one call was made since the last reading.
_SRK_Count(World, Name) {
	Made := 0
	for Call in World.Calls
		Made += Call == Name
	return Made
}





; ================================
; ================================
; ======= 1/ Ended at once =======
; ================================
; ================================

_SRK_Terminate(World) {
	Whole := "end job 1, wait process, code process, close process, count job, close job"
	Ended(Give, Results) {
		Task := _SRK_Started(World)
		AssertEqual("", _SRK_Log(() => AssertEqual(true, Task.Handle.%Give%(), Give)))
		AssertEqual(Whole, World.Asked)
		AssertEqual(0, World.Held())
		AssertEqual(Results, Task.Results.Length, "a result is given only when it was asked for")
		if Results
			AssertEqual(1, Task.Results[1])
		AssertEqual(true, Task.Handle.%Give%())
		AssertEqual("", World.Asked)
		AssertEqual(0, Task.Handle.processId())
	}
	Ended("terminate", 0), Ended("terminateAsync", 0), Ended("requestTerminate", 1)
	Task := _SRK_Started(World)
	AssertEqual(true, Task.Handle.detach())
	AssertEqual(true, Task.Handle.requestTerminate())
	AssertEqual(0, Task.Results.Length, "a result let go does not come back")
	Task := _SRK_Started(World)
	World.Exited := true, World.Code := 9, World.Active := 1
	_SR_TreePoll()
	World.Calls := []
	AssertEqual(true, Task.Handle.requestTerminate())
	AssertEqual("end job 1, count job, close job", World.Asked, "the first process was already gone")
	AssertEqual(9, Task.Results[1], "and its own code is kept")
}
_SRK_Test("every process is ended before it is said", _SRK_Terminate)

_SRK_Slow(World) {
	Task := _SRK_Started(World)
	World.ObeysEnd := false
	World.OnPause := (W) => W.Pauses == 3 ? W.Exited := true : W.Pauses == 5 ? W.Active := 0 : 0
	AssertEqual("", _SRK_Log(() => AssertEqual(true, Task.Handle.terminate())), "an end that takes a moment is no failure")
	AssertEqual(5, World.Pauses)
	AssertEqual("4 3 1", _SRK_Count(World, "wait process") . " " . _SRK_Count(World, "count job") . " " . _SRK_Count(World, "end job 1"))
}
_SRK_Test("an end is waited for a moment", _SRK_Slow)

_SRK_NeverExits(World) {
	Task := _SRK_Started(World)
	World.ObeysEnd := false
	Log := _SRK_Log(() => AssertEqual(false, Task.Handle.requestTerminate()))
	AssertContains(Log, "native teardown diagnostic: Process did not exit within the bounded 500 ms confirmation budget.")
	AssertEqual("51 50", _SRK_Count(World, "wait process") . " " . World.Pauses, "half a second, no more")
	AssertEqual("0 1", _SRK_Count(World, "close process") . " " . World.Held(), "its handle stays known")
	AssertEqual(0, Task.Results.Length, "a program that runs has no result")
	World.Calls := []
	Log := _SRK_Log(_SR_TreePoll)
	AssertEqual("end job 1, wait process", World.Asked, "a later try does not wait")
	AssertEqual(50, World.Pauses)
	AssertEqual("", Log)
	World.Exited := true, World.Code := 6, World.Active := 0
	_SR_TreePoll()
	AssertEqual("end job 1, wait process, code process, close process, count job, close job", World.Asked)
	AssertEqual(6, Task.Results[1], "its result comes once it is gone")
	AssertEqual(0, World.Held())
	AssertEqual(true, Task.Handle.terminate())
}
_SRK_Test("a child that never ends stays owned", _SRK_NeverExits)

_SRK_ChildrenLeft(World) {
	Task := _SRK_Started(World)
	World.ObeysEnd := false, World.Exited := true, World.Active := 2
	Log := _SRK_Log(() => AssertEqual(false, Task.Handle.terminate()))
	AssertContains(Log, "Job still reports 2 active process(es) after the bounded 500 ms termination confirmation budget.")
	AssertEqual("51 50", _SRK_Count(World, "count job") . " " . World.Pauses)
	AssertEqual(0, _SRK_Count(World, "close job"))
	World.Calls := []
	AssertEqual(false, Task.Handle.terminate(), "asked again, it is tried again")
	AssertEqual(100, World.Pauses)
	World.Calls := []
	_SR_TreePoll()
	AssertEqual("end job 1, count job", World.Asked)
	World.Active := 0
	_SR_TreePoll()
	AssertEqual("0 0", World.Held() . " " . Task.Results.Length)
}
_SRK_Test("a process left in the job is not forgotten", _SRK_ChildrenLeft)





; ===============================
; ===============================
; ======= 2/ The refusals =======
; ===============================
; ===============================

; Ends a task while one call refuses, then lets the runner try again.
_SRK_Refused(World, Name, Expected, Retried) {
	for Code, Reason in Map(5, " failed (Win32 5).", "gone", " threw: gone") {
		World.ObeysEnd := true, World.Active := 1
		Task := _SRK_Started(World)
		World.Refuse(Name, Code)
		Log := _SRK_Log(() => AssertEqual(false, Task.Handle.requestTerminate(), Name))
		AssertEqual(1, InStr(Log, "[ERROR] tree-owned task " . Task.State["TaskId"] . " native teardown diagnostic: " . Expected . Reason), Log)
		AssertEqual("1 0", World.Held() . " " . Task.Results.Length, Name)
		AssertEqual("", _SRK_Log(_SR_TreePoll), Name . ": said once")
		World.Accept(Name)
		World.Exited := true, World.Active := 0
		World.Calls := []
		_SR_TreePoll()
		AssertEqual(Retried, World.Asked)
		AssertEqual("0 1", World.Held() . " " . Task.Results.Length, Name . ": tried again until it is done")
	}
}

_SRK_Refusals(World) {
	_SRK_Refused(World, "wait process", "WaitForSingleObject(process)",
		"end job 1, wait process, code process, close process, count job, close job")
	_SRK_Refused(World, "close process", "CloseHandle(process)", "end job 1, wait process, code process, close process, count job, close job")
	_SRK_Refused(World, "count job", "QueryInformationJobObject", "end job 1, count job, close job")
	_SRK_Refused(World, "close job", "CloseHandle(job)", "end job 1, count job, close job")
}
_SRK_Test("a refusal keeps the handle, is said once and tried again", _SRK_Refusals)

_SRK_OtherReason(World) {
	for Name in ["wait process", "count job"] {
		World.ObeysEnd := false, World.Exited := false, World.Active := 0, World.Code := 9
		Task := _SRK_Started(World)
		World.Exited := true
		World.Refuse(Name, 5)
		AssertEqual(false, Task.Handle.requestTerminate())
		World.Refuse(Name, 7)
		AssertContains(_SRK_Log(_SR_TreePoll), "failed (Win32 7).", "another reason is said too")
		World.Accept(Name)
		_SR_TreePoll()
		AssertEqual(9, Task.Results[1], "the program's own code survives the retries")
	}
}
_SRK_Test("each new reason of a refusal is said", _SRK_OtherReason)

_SRK_EndRefused(World) {
	for Code, Reason in Map(5, "TerminateJobObject failed (Win32 5).", "gone", "TerminateJobObject threw: gone") {
		Task := _SRK_Started(World)
		World.Refuse("end job 1", Code)
		World.Exited := true, World.Active := 0
		Log := _SRK_Log(() => AssertEqual(true, Task.Handle.terminate(), "they were gone already"))
		AssertContains(Log, Reason)
		AssertEqual(0, World.Held())
	}
	Task := _SRK_Started(World)
	World.Accept("end job 1")
	World.Refuse("code process", 5)
	Log := _SRK_Log(() => AssertEqual(true, Task.Handle.requestTerminate()))
	AssertContains(Log, "GetExitCodeProcess failed (Win32 5).")
	AssertEqual(1, Task.Results[1], "an ended program without a code counts as ended")
}
_SRK_Test("an end refused for a program already gone is only said", _SRK_EndRefused)

_SRK_Private(World) {
	Task := _SRK_Started(World, true)
	World.Refuse("close job", 5)
	AssertEqual("[ERROR] Private user program native operation remains unacknowledged.`n", _SRK_Log(() => Task.Handle.terminate()))
	World.Accept("close job")
	_SR_TreePoll()
	AssertEqual(0, World.Held())
}
_SRK_Test("a private program's refusal is said without its name", _SRK_Private)

_SRK_Reentered(World) {
	Task := _SRK_Started(World)
	World.ObeysEnd := false
	Seen := []
	Meanwhile(W) {
		if W.Pauses > 1
			return
		Seen.Push(_SRK_Log(() => Seen.Push(Task.Handle.terminate())))
		Before := W.Calls.Length
		_SR_TreePoll()
		Seen.Push(W.Calls.Length - Before)
		W.Exited := true, W.Active := 0
	}
	World.OnPause := Meanwhile
	AssertEqual(true, Task.Handle.requestTerminate())
	AssertEqual(false, Seen[1], "a second end under way promises nothing")
	AssertEqual("", Seen[2])
	AssertEqual(0, Seen[3], "and the poll leaves it alone")
	AssertEqual(0, Task.Results.Length, "the second one gave the result up")
}
_SRK_Test("an end under way is not doubled", _SRK_Reentered)





; ===============================
; ===============================
; ======= 3/ The watching =======
; ===============================
; ===============================

_SRK_Watch(World) {
	Task := _SRK_Started(World)
	World.Exited := true, World.Code := 3, World.Active := 0
	World.Refuse("code process", 5)
	Log := _SRK_Log(_SR_TreePoll)
	AssertEqual("[ERROR] tree-owned task " . Task.State["TaskId"] . " poll diagnostic: GetExitCodeProcess failed (Win32 5). Native ownership retained for retry.`n", Log)
	AssertEqual("wait process, code process", World.Asked)
	AssertEqual("", _SRK_Log(_SR_TreePoll), "said once")
	World.Accept("code process")
	World.Refuse("close process", 6)
	AssertContains(_SRK_Log(_SR_TreePoll), "poll diagnostic: CloseHandle(process) failed (Win32 6).")
	AssertEqual("", _SRK_Log(_SR_TreePoll))
	AssertEqual(ScriptedProcesses.ID, Task.Handle.processId())
	AssertEqual(0, Task.Results.Length)
	World.Accept("close process")
	_SR_TreePoll()
	AssertEqual(3, Task.Results[1], "no code is invented")
}
_SRK_Test("a result waits for its code and its handle", _SRK_Watch)

_SRK_Unseen(World) {
	Task := _SRK_Started(World)
	World.Refuse("wait process", 6)
	World.OnPause := (W) => W.Accept("wait process")
	Log := _SRK_Log(_SR_TreePoll)
	AssertContains(Log, "poll diagnostic: WaitForSingleObject(process) failed (Win32 6).")
	AssertContains(Log, "native teardown diagnostic: WaitForSingleObject(process) failed (Win32 6). WaitForSingleObject(process) failed (Win32 6).")
	AssertEqual("1 0", World.Held() . " " . Task.Results.Length)
	World.Accept("wait process")
	_SR_TreePoll()
	AssertEqual("0 1", World.Held() . " " . Task.Results.Length, "a program nobody can watch is ended, and its reader told")
}
_SRK_Test("a program that cannot be watched is ended", _SRK_Unseen)

_SRK_Uncounted(World) {
	Task := _SRK_Started(World)
	World.Exited := true, World.Code := 3, World.Active := 1
	World.Refuse("count job", 5)
	Log := _SRK_Log(_SR_TreePoll)
	AssertContains(Log, "poll diagnostic: QueryInformationJobObject failed (Win32 5).")
	World.Accept("count job")
	AssertEqual("", _SRK_Log(_SR_TreePoll), "one refusal is forgiven")
	World.Refuse("count job", 5)
	AssertContains(_SRK_Log(_SR_TreePoll), "poll diagnostic: ")
	AssertEqual(0, Task.Results.Length)
	World.Calls := []
	Log := _SRK_Log(_SR_TreePoll)
	AssertEqual(0, InStr(Log, "poll diagnostic"), "said once")
	AssertContains(Log, "Repeated job-accounting failure forced fail-closed teardown: QueryInformationJobObject failed (Win32 5).")
	AssertEqual("count job, end job 1, count job", World.Asked, "two in a row end the program")
	AssertEqual("1 0", World.Held() . " " . Task.Results.Length)
	World.Accept("count job")
	_SR_TreePoll()
	AssertEqual("0 1", World.Held() . " " . Task.Results.Length)
	AssertEqual(3, Task.Results[1])
}
_SRK_Test("a job that cannot be counted twice is ended", _SRK_Uncounted)

_SRK_Pause(World) {
	Task := _SRK_Started(World)
	World.Exited := true, World.Active := 0
	Was := A_IsSuspended
	Suspend(true)
	try {
		_SR_TreePoll()
		AssertEqual("", World.Asked, "a paused driver looks at nothing")
		AssertEqual("100", World.Periods(_SR_TreePoll))
	} finally
		Suspend(Was)
	_SR_TreePoll()
	AssertEqual(1, Task.Results.Length)
	First := _SRK_Started(World), Second := _SRK_Started(World)
	AssertEqual("100", World.Periods(_SR_TreePoll), "one timer for every task")
	World.Exited := true, World.Active := 0
	_SR_TreePoll()
	AssertEqual("1 1", First.Results.Length . " " . Second.Results.Length)
}
_SRK_Test("a paused driver gives its results later", _SRK_Pause)
