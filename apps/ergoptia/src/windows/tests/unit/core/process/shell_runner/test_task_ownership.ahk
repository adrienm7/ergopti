; tests/unit/core/process/shell_runner/test_task_ownership.ahk

; ==============================================================================
; MODULE: Task Ownership Tests
; DESCRIPTION:
; A handle closed twice can close somebody else's, and a handle nobody holds
; keeps a program alive. These tests follow each handle from the launch to its
; one owner, and check what is refused to anybody else.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\support\core\scripted_processes.ahk

_SRT_Test(Name, Fn, Launches := false) => Test("task ownership: " . Name, () => ScriptedProcesses_With(Fn, Launches))

_SRT_Log(Fn) => StrReplace(UpdaterLog_Of(Fn), "[adapters.shell_runner] ")

; The handles a Map holds, as "process thread job number".
_SRT_Handles(Owner) => Owner["ProcessHandle"] . " " . Owner["ThreadHandle"] . " " . Owner["JobHandle"] . " " . Owner["Pid"]

; A job task that runs, with what its launch gave.
_SRT_Started(World, Hook := (Handle) => 0) {
	Kept := {Native: 0, State: 0, Results: []}
	Watch(State, Native) {
		Kept.Native := Native, Kept.State := State
		Hook(Kept.Handle)
	}
	Kept.Handle := ShellRunner_SpawnTreeOwned("C:\tools\worker.exe", ["x"], (Code, *) => Kept.Results.Push(Code), , Watch)
	Kept.Started := Kept.Handle.start()
	return Kept
}





; =================================
; =================================
; ======= 1/ One owner only =======
; =================================
; =================================

_SRT_Transfer(World) {
	Task := _SRT_Started(World)
	AssertEqual("0 0 0 0", _SRT_Handles(Task.Native), "the launch keeps none of the handles it gave")
	AssertEqual(ScriptedProcesses.PROCESS . " 0 " . ScriptedProcesses.JOB . " " . ScriptedProcesses.ID, _SRT_Handles(Task.State))
	AssertEqual(0, Task.State["BeforeNativeAdopt"], "its owner is asked once")
	AssertEqual(true, Task.Handle.terminate())
	AssertEqual("0 0 0 0", _SRT_Handles(Task.State), "an ended task holds nothing")
	Claim := Task.State["TerminalClaim"]
	AssertEqual("0 0 0", Claim["ProcessHandle"] . " " . Claim["ThreadHandle"] . " " . Claim["JobHandle"])
	AssertEqual(0, Claim["OwnerState"])
	AssertEqual("1 0", Task.State["TreeQuiesced"] . " " . Task.State["FinalizationPending"])
	; While Windows refuses the end, the claim alone holds the handles.
	Task := _SRT_Started(World)
	World.Refuse("close process", 5)
	Task.Handle.terminate()
	Claim := Task.State["TerminalClaim"]
	AssertEqual("0 0 0 0", _SRT_Handles(Task.State))
	AssertEqual(ScriptedProcesses.PROCESS . " 0 " . ScriptedProcesses.JOB, Claim["ProcessHandle"] . " " . Claim["ThreadHandle"] . " " . Claim["JobHandle"])
	AssertEqual("0 1", Task.State["TreeQuiesced"] . " " . Task.State["FinalizationPending"])
	AssertTrue(Claim["OwnerState"] == Task.State)
	World.Accept("close process")
	_SR_TreePoll()
	AssertEqual("0 0", Claim["ProcessHandle"] . " " . Claim["JobHandle"])
	AssertEqual("1 0", Task.State["TreeQuiesced"] . " " . Task.State["FinalizationPending"])
}
_SRT_Test("a job task's handles have one owner", _SRT_Transfer)

_SRT_Direct(World) {
	Handle := ShellRunner_Spawn("C:\tools\worker.exe", ["x"], (*) => 0)
	Handle.start()
	for Id, Running in _SR_ActiveTasks
		State := Running
	Native := State["Native"]
	AssertEqual(ScriptedProcesses.PROCESS . " 0 0 " . ScriptedProcesses.ID, _SRT_Handles(Native))
	World.Refuse("close process", 5)
	AssertEqual(false, Handle.terminate())
	AssertEqual("0 0", State["Native"] . " " . State["Pid"], "its state keeps nothing")
	Claim := State["TerminalClaim"]
	AssertTrue(Claim["Native"] == Native, "the claim holds it")
	AssertEqual(true, State["CallbackToken"]["Detached"])
	AssertEqual(0, State["CallbackToken"]["Callback"])
	World.Accept("close process")
	_SR_Poll()
	AssertEqual("0 0", Claim["Native"] . " " . Native["ProcessHandle"])
	AssertEqual("1 1", Claim["TeardownComplete"] . " " . Claim["Finished"])
	AssertEqual("0 0", Claim["TreeKillFn"] . " " . Claim["DirectKillFn"])
}
_SRT_Test("a direct task's handles have one owner", _SRT_Direct)

_SRT_Taken(World) {
	; The task is claimed by somebody else while its owner is asked.
	Held := Map()
	Adopt(Error_ := "") => (State, Native) => (Held["one"] := State, _SR_TreeClaimTask(State, false), Error_ == "" ? 0 : _SRT_Raise(Error_))
	Whole := "end job 1, wait process, code process, close thread, close process, count job, close job"
	Handle := ShellRunner_SpawnTreeOwned("C:\tools\worker.exe", ["x"], , , Adopt())
	AssertEqual("", _SRT_Log(() => AssertEqual(false, Handle.start())))
	AssertEqual(Whole, World.Asked, "a child whose task is taken never runs")
	AssertEqual(false, Held["one"]["Starting"])
	World.Refuse("end job 1", 5)
	World.OnPause := (W) => (W.Exited := true, W.Active := 0)
	Handle := ShellRunner_SpawnTreeOwned("C:\tools\worker.exe", ["x"], , , Adopt("broken"))
	Log := _SRT_Log(() => AssertEqual(false, Handle.start()))
	AssertContains(Log, "tree-owned canceled-start cleanup warning for 'C:\tools\worker.exe': TerminateJobObject failed (Win32 5).")
	AssertContains(Log, "tree-owned before-adopt hook failed for 'C:\tools\worker.exe': broken")
	AssertEqual(0, World.Held())
}
_SRT_Raise(Text) {
	throw Error(Text)
}
_SRT_Test("a child whose task was taken meanwhile never runs", _SRT_Taken)

_SRT_Natural(World) {
	Bundle(Changes*) {
		Owner := World.Native(), Owner["ProcessHandle"] := 0, Owner["ThreadHandle"] := 0
		Loop Changes.Length // 2
			Owner[Changes[2 * A_Index - 1]] := Changes[2 * A_Index]
		return Owner
	}
	AssertEqual(false, _SR_TreeQuiesceNative(0, true))
	Running := Bundle("ProcessHandle", ScriptedProcesses.PROCESS)
	AssertContains(_PLCH_Refusal(() => _SR_TreeQuiesceNative(Running, false)), "Natural tree quiescence requires a reaped root")
	AssertEqual("", World.Asked)
	Uncounted := Bundle()
	Log := _SRT_Log(() => AssertEqual(false, _SR_TreeQuiesceNative(Uncounted, false)))
	AssertContains(Log, "task unpublished native teardown diagnostic: Natural completion lacked an atomic ActiveProcesses=0 claim")
	AssertEqual("", World.Asked, "a job nobody counted is not closed: its programs would end with it")
	AssertEqual(1, World.Held())
	Uncounted["AccountingConfirmedZero"] := true
	AssertEqual(true, _SR_TreeQuiesceNative(Uncounted, false))
	AssertEqual("close job", World.Asked)
	AssertEqual(0, Uncounted["JobHandle"] + World.Held())
	Busy := Bundle("NativeBusy", true)
	AssertEqual(false, _SR_TreeQuiesceNative(Busy, true), "a bundle being closed is left to whom closes it")
	_SR_TreeNativeDebts[1] := Busy
	_SR_TreeDrainNativeDebts()
	AssertEqual("", World.Asked)
	_SR_TreeNativeDebts.Delete(1)
}
_SRT_Test("a job is closed only when it is known empty", _SRT_Natural)

_SRT_Carrier(World) {
	Task := _SRT_Started(World, (Handle) => Handle.terminate())
	AssertEqual(false, Task.Started)
	World.Calls := []
	State := _SRN_NewState()
	State["CreationFailureCarrier"] := Map("Published", true, "Claim", Map())
	AssertEqual(false, _SR_TreeHandleTerminate(State, true), "a failed launch that holds handles is not said ended")
	AssertEqual("0 0", State["TerminationRequested"] . " " . State["TerminalClaimed"])
	State["CreationFailureCarrier"]["Published"] := false
	AssertEqual(true, _SR_TreeHandleTerminate(State, true))
	AssertEqual("", World.Asked)
	AssertEqual(true, State["TerminationRequested"])
	AssertContains(_PLCH_Refusal(() => _SR_TreeSetPollerRunningLocked(true)), "tree-owned poller transition requires Critical")
}
_SRT_Test("a failed launch keeps its handles to itself", _SRT_Carrier)





; ==================================
; ==================================
; ======= 2/ The refused end =======
; ==================================
; ==================================

_SRT_RootNotEnded(World) {
	for Code, Reason in Map(5, "TerminateProcess failed (Win32 5).", "gone", "TerminateProcess threw: gone") {
		Handle := ShellRunner_SpawnTreeOwned(A_ComSpec, ["x"])
		World.Exited := false, World.ObeysEnd := false
		World.Refuse("give process to job"), World.Refuse("end process 1", Code)
		World.OnPause := (W) => W.Exited := true
		Log := _SRT_Log(() => AssertEqual(false, Handle.start()))
		AssertContains(Log, Reason)
		AssertEqual(0, World.Held(), "it ended by itself")
	}
	World.Accept("end process 1")
	World.Refuse("code process", "gone")
	Handle := ShellRunner_SpawnTreeOwned(A_ComSpec, ["x"])
	World.Exited := false
	AssertContains(_SRT_Log(() => Handle.start()), "GetExitCodeProcess threw: gone")
	AssertEqual(0, World.Held())
}
_SRT_Test("a child that refuses its end is said", _SRT_RootNotEnded, true)





; ===============================
; ===============================
; ======= 3/ The measures =======
; ===============================
; ===============================

_SRT_Measured(World) {
	Measured := []
	Note(Name, Took) {
		AssertTrue(Took >= 1000 && Took < A_TickCount, "from the task's creation to its end")
		Measured.Push(Name)
	}
	UpdaterDoubles_With([[PhaseStats_AddMs, Note]], () => _SRT_MeasuredCase(World, Measured))
}
_SRT_MeasuredCase(World, Measured) {
	Finish(Handle, Tasks, Poll) {
		Handle.start()
		for Id, State in Tasks
			State["PhaseStartedTick"] -= 1000
		World.Exited := true, World.Active := 0
		Poll()
	}
	Finish(ShellRunner_Spawn("C:\tools\direct.exe", []), _SR_ActiveTasks, _SR_Poll)
	Finish(ShellRunner_SpawnTreeOwned("C:\tools\job.exe", []), _SR_TreeOwnedTasks, _SR_TreePoll)
	_SR_Poll(), _SR_TreePoll()
	AssertEqual("process.direct.exe process.job.exe", _SRM_Joined(Measured), "each program is measured once")
}
_SRT_Test("each program's time is measured once", _SRT_Measured)
