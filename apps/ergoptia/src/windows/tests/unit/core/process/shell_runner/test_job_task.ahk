; tests/unit/core/process/shell_runner/test_job_task.ahk

; ==============================================================================
; MODULE: Job Task Tests
; DESCRIPTION:
; A child that owns every process it starts, through a Windows job. Its result
; waits for the last of them, and a refusal of Windows never leaves one running
; that nobody knows about.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\support\core\scripted_processes.ahk

_SRJ_Test(Name, Fn) => Test("job task: " . Name, () => ScriptedProcesses_With(Fn))

; A task whose results are written down as "code/output/errors".
; @param Options {Object} Program, Arguments, Hook, Limit, Capture, Private.
_SRJ_Task(Options := {}) {
	Take(Name, Usual) => Options.HasOwnProp(Name) ? Options.%Name% : Usual
	Results := []
	Handle := ShellRunner_SpawnTreeOwned(Take("Program", "C:\tools\worker.exe"), Take("Arguments", ["one", "two words"]),
		(Code, Output, Errors) => Results.Push(Code . "/" . Output . "/" . Errors), , Take("Hook", 0),
		Take("Limit", 0), Take("Capture", true), Take("Private", false))
	return {Handle: Handle, Results: Results}
}

_SRJ_Started(World, Options := {}) {
	Task := _SRJ_Task(Options)
	AssertEqual(true, Task.Handle.start())
	World.Calls := []
	return Task
}

_SRJ_Log(Fn) => StrReplace(UpdaterLog_Of(Fn), "[adapters.shell_runner] ")

_SRJ_Folder(World) => DirExist(RegExReplace(World.Created[World.Created.Length].Capture, "\\[^\\]+$"))





; =============================
; =============================
; ======= 1/ The result =======
; =============================
; =============================

_SRJ_Result(World) {
	Task := _SRJ_Task()
	AssertEqual(0, Task.Handle.processId())
	AssertEqual(true, Task.Handle.start())
	Created := World.Created[1]
	AssertEqual('C:\tools\worker.exe|"C:\tools\worker.exe" "one" "two words"|1', Created.Executable . "|" . Created.Command . "|" . Created.OwnTree)
	AssertEqual("resume thread, close thread", World.Asked)
	AssertEqual("100", World.Periods(_SR_TreePoll))
	AssertEqual(ScriptedProcesses.ID, Task.Handle.processId())
	AssertEqual(true, Task.Handle.start(), "a task starts once")
	FileAppend("`r`ntext`r`n", Created.Capture, "UTF-8-RAW")
	_SR_TreePoll()
	AssertEqual("wait process", World.Asked)
	World.Exited := true, World.Code := 7, World.Active := 2
	_SR_TreePoll()
	AssertEqual("wait process, code process, close process, count job", World.Asked)
	AssertEqual(0, Task.Handle.processId(), "the first process is gone")
	AssertEqual(0, Task.Results.Length, "a process it started still runs")
	_SR_TreePoll()
	AssertEqual("count job", World.Asked)
	World.Active := 0
	_SR_TreePoll()
	AssertEqual("count job, close job", World.Asked)
	AssertEqual("7/text/", Task.Results[1])
	AssertEqual(0, World.Held())
	AssertEqual("", _SRJ_Folder(World))
	_SR_TreePoll()
	AssertEqual("100 0", World.Periods(_SR_TreePoll))
	AssertEqual(1, Task.Results.Length)
	AssertEqual(false, Task.Handle.start(), "a finished task is not started again")
	AssertEqual(true, Task.Handle.terminate(), "nothing of it is left")
	AssertEqual("", World.Asked)
}
_SRJ_Test("the result waits for the last process", _SRJ_Result)

_SRJ_NoCapture(World) {
	Task := _SRJ_Started(World, {Capture: false})
	AssertEqual("", World.Created[1].Capture, "an output nobody reads is not kept")
	World.Exited := true, World.Active := 0
	_SR_TreePoll()
	AssertEqual("0//", Task.Results[1])
}
_SRJ_Test("an output nobody reads is not written", _SRJ_NoCapture)

_SRJ_Limit(World) {
	for Pair in [[4, "0/abcd/", ""], [3, "63//", "output exceeded its 3-byte ceiling; body was not read."], [0, "0/abcd/", ""], [-1, "0/abcd/", ""]] {
		Task := _SRJ_Started(World, {Limit: Pair[1]})
		FileAppend("abcd", World.Created[A_Index].Capture, "UTF-8-RAW")
		World.Exited := true, World.Active := 0
		Log := _SRJ_Log(_SR_TreePoll)
		AssertEqual(Pair[2], Task.Results[1])
		Pair[3] == "" ? AssertEqual("", Log) : AssertContains(Log, Pair[3])
		AssertEqual("", _SRJ_Folder(World))
	}
}
_SRJ_Test("an output over its limit is not read", _SRJ_Limit)

_SRJ_Unreadable(World) {
	for Private in [false, true] {
		Task := _SRJ_Started(World, {Private: Private})
		FileDelete(World.Created[A_Index].Capture)
		World.Exited := true, World.Active := 0, World.Code := 2
		Log := _SRJ_Log(_SR_TreePoll)
		AssertTrue(RegExMatch(Task.Results[1], "^2//.+") > 0, "the reason stands beside the code")
		AssertContains(Log, Private ? "Private user program native operation remains unacknowledged." : "output cleanup failed: ")
		AssertEqual(0, World.Held())
	}
}
_SRJ_Test("an output that cannot be read is told apart from an empty one", _SRJ_Unreadable)

_SRJ_BadReader(World) {
	Refuse(*) {
		throw Error("secret text")
	}
	for Private in [false, true] {
		Handle := ShellRunner_SpawnTreeOwned("C:\tools\worker.exe", [], Refuse, , , , , Private)
		Handle.start()
		World.Exited := true, World.Active := 0
		Log := _SRJ_Log(_SR_TreePoll)
		AssertEqual(Private ? 0 : 1, InStr(Log, "secret text") ? 1 : 0, "a private program's words stay out of the log")
		AssertContains(Log, Private ? "Private user program" : "on_done callback threw: ")
		AssertEqual(0, World.Held())
	}
}
_SRJ_Test("a reader that breaks is said, without a private text", _SRJ_BadReader)

_SRJ_Tail(World) {
	Task := _SRJ_Task()
	AssertEqual("", Task.Handle.outputTail(5), "nothing before the start")
	Task.Handle.start()
	FileAppend("progress 40", World.Created[1].Capture, "UTF-8-RAW")
	AssertEqual("ss 40", Task.Handle.outputTail(5))
	AssertEqual("progress 40", Task.Handle.outputTail(500))
	AssertEqual("0", Task.Handle.outputTail(1))
	FileAppend(" é", World.Created[1].Capture, "UTF-8-RAW")
	AssertEqual("0 é", Task.Handle.outputTail(4))
	for Bad in [0, -1, "5"]
		AssertEqual("", Task.Handle.outputTail(Bad))
	FileDelete(World.Created[1].Capture)
	Log := _SRJ_Log(() => AssertEqual("", Task.Handle.outputTail(5), "no progress is no failure"))
	AssertEqual(1, InStr(Log, "[DEBUG] tree-owned capture tail unavailable for 'C:\tools\worker.exe': "), Log)
	AssertEqual(true, Task.Handle.terminate())
	AssertEqual("", _SRJ_Log(() => AssertEqual("", Task.Handle.outputTail(5))), "nor is a finished task")
	Task := _SRJ_Started(World, {Capture: false})
	AssertEqual("", _SRJ_Log(() => AssertEqual("", Task.Handle.outputTail(5))))
	Task.Handle.terminate()
}
_SRJ_Test("the end of a running output shows its progress", _SRJ_Tail)





; ============================
; ============================
; ======= 2/ The start =======
; ============================
; ============================

_SRJ_Arguments(World) {
	Nul := Chr(0)
	Refused(Program, Arguments, Expected) {
		Task := _SRJ_Task({Program: Program, Arguments: Arguments})
		Log := _SRJ_Log(() => AssertEqual(false, Task.Handle.start()))
		AssertContains(Log, Expected)
		AssertEqual(1, InStr(Log, "[ERROR] tree-owned spawn() refused for '"), Log)
		AssertEqual(0, World.Created.Length + World.Held(), "nothing is started")
		AssertEqual(false, Task.Handle.start(), "nor later")
		AssertEqual(true, Task.Handle.requestTerminate(), "nothing runs")
		AssertEqual(0, Task.Results.Length)
	}
	Refused("", [], "Executable must be a non-empty string.")
	Refused(5, [], "Executable must be a non-empty string.")
	Refused("a" . Nul, [], "Executable must not contain NUL.")
	Refused("C:\a.exe", "one", "Args must be an Array.")
	Refused("C:\a.exe", ["x", 5], "Argument 2 must be a string.")
	Refused("C:\a.exe", ["x", "y" . Nul], "Argument 2 must not contain NUL.")
	Refused("C:\a.exe", ["x", "y`nz", "`r"], "argument 2 contains a newline.")
	Refused("C:\a.exe", ["y`rz", "`n"], "argument 1 contains a newline.")
	Private := ShellRunner_SpawnTreeOwned("C:\a.exe", ["secret`ntext"], , , , , , true)
	AssertEqual(true, Private.start(), "a private program takes its lines")
	Private.terminate()
	Private := ShellRunner_SpawnTreeOwned("C:\a.exe", [5], , , , , , true)
	AssertEqual("[ERROR] Private user program native operation remains unacknowledged.`n", _SRJ_Log(() => AssertEqual(false, Private.start())))
}
_SRJ_Test("an argument Windows would cut is refused before the start", _SRJ_Arguments)

_SRJ_NotCreated(World) {
	World.CreateError := "no such program"
	Task := _SRJ_Task()
	Log := _SRJ_Log(() => AssertEqual(false, Task.Handle.start()))
	AssertContains(Log, "[ERROR] tree-owned spawn.start() failed for 'C:\tools\worker.exe': no such program")
	AssertEqual("", World.Asked)
	AssertEqual(0, World.Held())
	AssertEqual("", _SRJ_Folder(World))
	AssertEqual(false, Task.Handle.start())
	AssertEqual(true, Task.Handle.terminate())
	AssertEqual(1, World.Created.Length)
	Raise(*) {
		throw "text"
	}
	Task := _SRJ_Task()
	Log := _SRJ_Log(() => UpdaterDoubles_With([[_SR_TreeCreateSuspended, Raise]], () => AssertEqual(false, Task.Handle.start())))
	AssertContains(Log, "Native creation raised a non-Error value.")
}
_SRJ_Test("a program that does not start leaves nothing behind", _SRJ_NotCreated)

_SRJ_NoFolder(World) {
	Refuse(*) {
		throw Error("disk full")
	}
	Task := _SRJ_Task()
	Log := _SRJ_Log(() => UpdaterDoubles_With([[_SR_AcquireCaptureDirectory, Refuse]], () => AssertEqual(false, Task.Handle.start())))
	AssertContains(Log, "tree-owned capture allocation failed for 'C:\tools\worker.exe': disk full")
	AssertEqual(0, World.Created.Length)
	AssertEqual(true, Task.Handle.start(), "the task can be started once there is room")
	Task.Handle.terminate()
}
_SRJ_Test("without a folder for its output nothing starts", _SRJ_NoFolder)

_SRJ_NotResumed(World) {
	for Code, Reason in Map(8, "ResumeThread failed (Win32 8).", "gone", "ResumeThread threw: gone") {
		World.Refuse("resume thread", Code)
		Task := _SRJ_Task()
		Log := _SRJ_Log(() => AssertEqual(false, Task.Handle.start()))
		AssertContains(Log, "tree-owned spawn.start() failed for 'C:\tools\worker.exe': " . Reason)
		AssertEqual("resume thread, end job 1, wait process, code process, close thread, close process, count job, close job", World.Asked,
			"the child that never ran is ended with its job")
		AssertEqual(0, World.Held() + Task.Results.Length)
	}
}
_SRJ_Test("a child that cannot run is ended", _SRJ_NotResumed)

_SRJ_ThreadNotClosed(World) {
	for Code, Reason in Map(6, "CloseHandle(thread) failed (Win32 6).", "gone", "CloseHandle(thread) threw: gone") {
		World.Refuse("close thread", Code)
		Task := _SRJ_Task()
		Log := _SRJ_Log(() => AssertEqual(true, Task.Handle.start(), "the child runs all the same"))
		AssertContains(Log, "tree-owned spawn.start() cleanup warning for 'C:\tools\worker.exe': " . Reason)
		World.Calls := []
		_SR_TreePoll()
		AssertEqual("close thread, wait process", World.Asked)
		World.Accept("close thread")
		_SR_TreePoll()
		World.Calls := []
		_SR_TreePoll()
		AssertEqual("wait process", World.Asked, "and closed once")
		World.Exited := true, World.Active := 0
		_SR_TreePoll()
		AssertEqual(1, Task.Results.Length)
	}
}
_SRJ_Test("a handle that cannot be closed at the start is closed later", _SRJ_ThreadNotClosed)

_SRJ_OpenThreadSaid(World) {
	World.Refuse("close thread", 6)
	Task := _SRJ_Started(World)
	AssertContains(_SRJ_Log(_SR_TreePoll), " poll diagnostic: CloseHandle(thread) failed (Win32 6).", "while the program runs, not once it is over")
	AssertEqual("", _SRJ_Log(_SR_TreePoll), "said once")
	World.Refuse("close thread", 7)
	AssertContains(_SRJ_Log(_SR_TreePoll), "(Win32 7).")
	World.Accept("close thread")
	AssertEqual(true, Task.Handle.terminate())
}
_SRJ_Test("a handle that stays open is said while the program runs", _SRJ_OpenThreadSaid)

; What the owner does while its child starts, and the answers it gets.
_SRJ_During(World, Act) {
	Receipt := "none", Again := "none"
	Hook(State, Native) {
		AssertEqual(ScriptedProcesses.PROCESS, Native["ProcessHandle"])
		Again := Handle.start()
		Receipt := Act(Handle)
	}
	Task := _SRJ_Task({Hook: Hook})
	Handle := Task.Handle
	World.Calls := []
	Started := Handle.start()
	AssertEqual(false, Again, "a start under way is not started twice")
	Text := Receipt . " " . Started . " " . World.Held()
	Calls := World.Asked
	if Started {
		AssertEqual(1, InStr(Calls, "resume thread"))
		World.Exited := true, World.Active := 0
		_SR_TreePoll()
	} else
		AssertEqual("end job 1, wait process, code process, close thread, close process, count job, close job", Calls, "a child given up never runs")
	AssertEqual(0, World.Held())
	return Text . " " . Task.Results.Length
}

_SRJ_WhileStarting(World) {
	; receipt, started, tasks held then, results given
	AssertEqual("0 0 0 0", _SRJ_During(World, (Handle) => Handle.terminate()))
	AssertEqual("0 0 0 0", _SRJ_During(World, (Handle) => Handle.terminateAsync()))
	AssertEqual("0 0 0 1", _SRJ_During(World, (Handle) => Handle.requestTerminate()))
	AssertEqual("0 0 0 0", _SRJ_During(World, (Handle) => (Handle.requestTerminate(), Handle.terminate())))
	AssertEqual("0 0 0 0", _SRJ_During(World, (Handle) => (Handle.terminate(), Handle.requestTerminate())))
	AssertEqual("1 0 0 0", _SRJ_During(World, (Handle) => (Handle.requestTerminate(), Handle.detach())))
	AssertEqual("0 0 0 0", _SRJ_During(World, (Handle) => (Handle.detach(), Handle.requestTerminate())))
	AssertEqual("1 1 1 0", _SRJ_During(World, (Handle) => Handle.detach()))
	AssertEqual("0 1 1 1", _SRJ_During(World, (Handle) => Handle.processId()))
}
_SRJ_Test("an owner is obeyed while its child starts", _SRJ_WhileStarting)

_SRJ_HookBreaks(World) {
	Broken(Value, *) {
		throw Value
	}
	for Pair in [[Error("broken"), "broken"], [Error(""), "no message"], ["words", "words"], ["", "empty String"], [5, "thrown value type Integer"]] {
		Task := _SRJ_Task({Hook: Broken.Bind(Pair[1])})
		Log := _SRJ_Log(() => AssertEqual(false, Task.Handle.start()))
		AssertContains(Log, "tree-owned before-adopt hook failed for 'C:\tools\worker.exe': " . Pair[2])
		AssertEqual("end job 1, wait process, code process, close thread, close process, count job, close job", World.Asked)
		AssertEqual(0, World.Held() + Task.Results.Length)
	}
}
_SRJ_Test("a child whose owner breaks at its start is ended", _SRJ_HookBreaks)
