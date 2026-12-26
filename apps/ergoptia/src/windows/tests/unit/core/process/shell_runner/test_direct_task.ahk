; tests/unit/core/process/shell_runner/test_direct_task.ahk

; ==============================================================================
; MODULE: Direct Task Tests
; DESCRIPTION:
; A child started without a job of its own, from its start to its result. What
; Windows can refuse on the way (a launch, a wait, a close, a termination) must
; neither lose the child nor its result, and must be said once in the log.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\support\core\scripted_processes.ahk

_SRD_Test(Name, Fn) => Test("direct task: " . Name, () => ScriptedProcesses_With(Fn))

; A task whose results are written down as "code/output/errors".
_SRD_Task(Program := "C:\tools\worker.exe", Arguments := ["one"]) {
	Results := []
	Handle := ShellRunner_Spawn(Program, Arguments, (Code, Output, Errors) => Results.Push(Code . "/" . Output . "/" . Errors))
	return {Handle: Handle, Results: Results}
}

; The state of the only running task.
_SRD_State() {
	global _SR_ActiveTasks
	AssertEqual(1, _SR_ActiveTasks.Count, "one task runs")
	for Id, State in _SR_ActiveTasks
		return State
}

; What the work writes in the log. The first capture of a process also names the
; folders earlier processes left on this computer, which no test here is about.
_SRD_Log(Fn) {
	global _SR_CaptureSweepDone
	Saved := _SR_CaptureSweepDone, _SR_CaptureSweepDone := true
	try
		return StrReplace(UpdaterLog_Of(Fn), "[adapters.shell_runner] ")
	finally
		_SR_CaptureSweepDone := Saved
}

_SRD_Lines(Text) => StrSplit(RTrim(Text, "`n"), "`n")





; =============================
; =============================
; ======= 1/ The result =======
; =============================
; =============================

_SRD_Result(World) {
	Task := _SRD_Task(, ["one", "two words"])
	AssertEqual(0, Task.Handle.processId(), "nothing runs before the start")
	AssertEqual(true, Task.Handle.start())
	AssertEqual('C:\tools\worker.exe|"C:\tools\worker.exe" "one" "two words"|0',
		World.Created[1].Executable . "|" . World.Created[1].Command . "|" . World.Created[1].OwnTree)
	AssertEqual("resume thread, close thread", World.Asked)
	AssertEqual(ScriptedProcesses.ID, Task.Handle.processId())
	AssertEqual("100", World.Periods(_SR_Poll), "the task is looked at ten times a second")
	AssertEqual(true, Task.Handle.start(), "a task starts once")
	AssertEqual(1, World.Created.Length)
	Capture := World.Created[1].Capture
	FileAppend("`r`nsome`r`ntext`r`n", Capture, "UTF-8-RAW")
	_SR_Poll()
	AssertEqual("wait process", World.Asked)
	AssertEqual(0, Task.Results.Length, "a child that runs has no result")
	AssertEqual("100", World.Periods(_SR_Poll))
	World.Exited := true, World.Code := 259
	_SR_Poll()
	AssertEqual("wait process, code process, close process", World.Asked)
	AssertEqual("259/some`r`ntext/", Task.Results[1], "the exit code and the text, without the empty lines around it")
	AssertEqual(0, World.Held())
	AssertEqual(false, DirExist(RegExReplace(Capture, "\\[^\\]+$")) ? true : false, "its folder is gone")
	AssertEqual(0, Task.Handle.processId())
	_SR_Poll()
	AssertEqual("100 0", World.Periods(_SR_Poll), "without a task nothing is looked at any more")
	AssertEqual(1, Task.Results.Length)
	AssertEqual(true, Task.Handle.start(), "a finished task is not started again")
	AssertEqual(1, World.Created.Length)
	AssertEqual(false, Task.Handle.terminate(), "nor ended: it already finished")
	AssertEqual("", World.Asked)
}
_SRD_Test("a child that ends gives its code and its text once", _SRD_Result)

_SRD_TwoTasks(World) {
	global _SR_PollRunning
	First := _SRD_Task(), Second := _SRD_Task()
	First.Handle.start(), Second.Handle.start()
	AssertEqual("100", World.Periods(_SR_Poll), "one timer looks at every task")
	AssertTrue(World.Created[1].Capture != World.Created[2].Capture, "each has its own folder")
	World.Exited := true
	_SR_Poll()
	AssertEqual("0//|0//", First.Results[1] . "|" . Second.Results[1])
	_SR_Poll()
	AssertEqual(false, _SR_PollRunning)
	Third := _SRD_Task()
	Third.Handle.start()
	AssertEqual("100 0 100", World.Periods(_SR_Poll), "a later task is looked at again")
	World.Exited := true
	_SR_Poll()
	AssertEqual(1, Third.Results.Length)
}
_SRD_Test("tasks share one timer, and nothing else", _SRD_TwoTasks)

_SRD_NoReader(World) {
	for Reader in [0, "text"] {
		Handle := ShellRunner_Spawn("C:\tools\worker.exe", [], Reader)
		Handle.start()
		World.Exited := true
		AssertEqual("", _SRD_Log(_SR_Poll), "nobody asked for the result")
		AssertEqual(0, World.Held())
	}
	Handle := ShellRunner_Spawn("C:\tools\worker.exe", [])
	Handle.start()
	World.Exited := true
	_SR_Poll()
	AssertEqual(0, World.Held())
}
_SRD_Test("a result nobody asked for is dropped", _SRD_NoReader)

_SRD_BadReader(World) {
	Refuse(*) {
		throw Error("the reader broke")
	}
	Handle := ShellRunner_Spawn("C:\tools\worker.exe", [], Refuse)
	Handle.start()
	World.Exited := true
	Log := _SRD_Log(_SR_Poll)
	AssertTrue(RegExMatch(Log, "^\[ERROR\] Task \d+ on_done callback threw: the reader broke.*\n$") > 0, Log)
	AssertEqual(0, World.Held(), "its task is over all the same")
}
_SRD_Test("a reader that breaks is said, and the task is over", _SRD_BadReader)

_SRD_Unreadable(World) {
	Task := _SRD_Task()
	Task.Handle.start()
	FileDelete(World.Created[1].Capture)
	World.Exited := true, World.Code := 3
	Log := _SRD_Log(_SR_Poll)
	AssertContains(Log, "retains output read cleanup debt: ")
	AssertTrue(RegExMatch(Task.Results[1], "^3//.+") > 0, "the code is given, with the reason the text is missing")
	AssertEqual(0, World.Held())
}
_SRD_Test("a text that cannot be read is told apart from an empty one", _SRD_Unreadable)





; ===============================
; ===============================
; ======= 2/ The refusals =======
; ===============================
; ===============================

_SRD_Arguments(World) {
	Refused(Program, Arguments, Expected) {
		Task := _SRD_Task(Program, Arguments)
		Log := _SRD_Log(() => AssertEqual(false, Task.Handle.start()))
		AssertEqual(0, World.Created.Length, "nothing is started")
		AssertEqual(1, InStr(Log, "[ERROR] " . Expected), Log)
	}
	Nul := Chr(0)
	Refused("C:\a\b.exe" . Nul, ["x"], "spawn() refused for 'unknown': the executable path contains NUL")
	Refused("C:\a\b.exe", ["x", "y" . Nul, Nul], "spawn() refused for 'b.exe': argument 2 contains NUL")
	Refused("C:\a\b.exe", ["x", "y`nz", "`r"], "spawn() refused for 'C:\a\b.exe': argument 2 contains a newline")
	Refused("C:\a\b.exe", ["y`rz", "`n"], "spawn() refused for 'C:\a\b.exe': argument 1 contains a newline")
}
_SRD_Test("an argument Windows would cut is refused before the start", _SRD_Arguments)

_SRD_NotCreated(World) {
	World.CreateError := "no such program"
	Task := _SRD_Task()
	Log := _SRD_Log(() => AssertEqual(false, Task.Handle.start()))
	AssertContains(Log, "[ERROR] spawn.start() failed for 'C:\tools\worker.exe': no such program")
	AssertEqual("", World.Asked)
	AssertEqual(0, World.Commands.Length, "no process, nothing to end")
	AssertEqual(0, World.Held())
	AssertEqual(false, DirExist(RegExReplace(World.Created[1].Capture, "\\[^\\]+$")) ? true : false, "its folder is gone")
	AssertEqual(true, Task.Handle.terminate(), "nothing is left to end")
	AssertEqual(0, Task.Results.Length)
}
_SRD_Test("a program that does not start leaves nothing behind", _SRD_NotCreated)

_SRD_NotResumed(World) {
	World.Refuse("resume thread", 8)
	Task := _SRD_Task()
	Log := _SRD_Log(() => AssertEqual(false, Task.Handle.start()))
	AssertContains(Log, "ResumeThread failed (Win32 8).")
	AssertEqual("resume thread, wait process, run, end process 1, wait process, close thread, close process", World.Asked,
		"the child that never ran is ended by its own handle")
	AssertTrue(RegExMatch(World.Commands[1], 'i)taskkill\.exe" /PID ' . ScriptedProcesses.ID . ' /T /F\|Hide$') > 0, World.Commands[1])
	AssertEqual(0, World.Held())
}
_SRD_Test("a child that cannot run is ended", _SRD_NotResumed)

_SRD_ThreadNotClosed(World) {
	World.Refuse("close thread", 6)
	Task := _SRD_Task()
	Lines := _SRD_Lines(_SRD_Log(() => AssertEqual(false, Task.Handle.start())))
	AssertContains(Lines[1], "retains native release debt: CloseHandle(ThreadHandle) failed (Win32 6).")
	AssertContains(Lines[2], "spawn.start() failed for 'C:\tools\worker.exe': CloseHandle(ThreadHandle) failed (Win32 6).")
	AssertEqual(1, World.Held(), "the handle stays known")
	AssertEqual("100", World.Periods(_SR_Poll))
	AssertEqual("", _SRD_Log(_SR_Poll), "the same refusal is said once")
	Next := _SRD_Task()
	World.Calls := []
	AssertEqual(false, Next.Handle.start(), "no other task starts over a handle that cannot be closed")
	AssertEqual("close thread", World.Asked, "but it is tried again")
	World.Accept("close thread")
	AssertEqual(true, Next.Handle.start())
	AssertEqual("close thread, close process, resume thread, close thread", World.Asked)
	AssertEqual(2, World.Created.Length)
	World.Exited := true
	_SR_Poll()
	AssertEqual(1, Next.Results.Length)
}
_SRD_Test("a handle that cannot be closed is kept and tried again", _SRD_ThreadNotClosed)

_SRD_NoIdentity(World) {
	World.Id := 0
	Task := _SRD_Task()
	AssertEqual("", _SRD_Log(() => AssertEqual(false, Task.Handle.start())))
	AssertEqual("resume thread, close thread, wait process, end process 1, wait process, close process", World.Asked,
		"a child without a number is ended by its handle, and nobody else's is")
	AssertEqual(0, World.Held())
}
_SRD_Test("a child without a number is not kept", _SRD_NoIdentity)

_SRD_NoTimer(World) {
	Refuse(*) {
		throw Error("no timer")
	}
	Task := _SRD_Task()
	Log := _SRD_Log(() => UpdaterDoubles_With([[_SR_EnsurePoller, Refuse]], () => AssertEqual(false, Task.Handle.start())))
	AssertContains(Log, "spawn.start() failed for 'C:\tools\worker.exe': no timer")
	AssertEqual("resume thread, close thread, wait process, run, end process 1, wait process, close process", World.Asked,
		"a child nobody would look at is ended")
	AssertEqual(0, World.Held())
	AssertEqual(0, Task.Handle.processId())
}
_SRD_Test("a child nobody can watch is ended", _SRD_NoTimer)

_SRD_NotWatched(World) {
	Task := _SRD_Task()
	Task.Handle.start()
	World.Refuse("wait process", 6)
	AssertTrue(RegExMatch(_SRD_Log(_SR_Poll), "^\[ERROR\] Legacy task \d+ exit observation failed: WaitForSingleObject failed \(Win32 6\)\.\n$") > 0)
	AssertEqual("", _SRD_Log(_SR_Poll), "said once")
	World.Refuse("wait process", 7)
	AssertContains(_SRD_Log(_SR_Poll), "(Win32 7)")
	World.Accept("wait process")
	World.Exited := true, World.Code := 4
	World.Refuse("code process", 5)
	AssertContains(_SRD_Log(_SR_Poll), "GetExitCodeProcess failed (Win32 5).")
	AssertEqual(0, Task.Results.Length, "no result is invented")
	World.Accept("code process")
	_SR_Poll()
	AssertEqual(1, InStr(Task.Results[1], "4/"), "the real one comes later")
	Task := _SRD_Task()
	Task.Handle.start()
	State := _SRD_State()
	Handle := State["Native"]["ProcessHandle"]
	State["Native"]["ProcessHandle"] := 0
	AssertContains(_SRD_Log(_SR_Poll), "Legacy process capability is missing.")
	State["Native"]["ProcessHandle"] := Handle
	World.Exited := true
	_SR_Poll()
	AssertEqual(1, Task.Results.Length)
}
_SRD_Test("a child that cannot be watched keeps its task", _SRD_NotWatched)

_SRD_ResultBeforeClose(World) {
	Task := _SRD_Task()
	Task.Handle.start()
	World.Exited := true
	World.Refuse("close process", 6)
	Log := _SRD_Log(_SR_Poll)
	AssertContains(Log, "retains native release debt: CloseHandle(ProcessHandle) failed (Win32 6).")
	AssertEqual(1, Task.Results.Length, "the result does not wait for the handle")
	AssertEqual(1, World.Held())
	World.Refuse("close process", 7)
	AssertContains(_SRD_Log(_SR_Poll), "(Win32 7)")
	World.Accept("close process")
	_SR_Poll()
	AssertEqual(0, World.Held())
	AssertEqual(1, Task.Results.Length, "it is given once")
}
_SRD_Test("a result does not wait for its handle to close", _SRD_ResultBeforeClose)

_SRD_NoRetryTimer(World) {
	Task := _SRD_Task()
	Task.Handle.start()
	World.Exited := true
	World.Refuse("close process", 6)
	Refuse(*) {
		throw Error("no timer")
	}
	Log := _SRD_Log(() => UpdaterDoubles_With([[_SR_EnsurePoller, Refuse]], _SR_Poll))
	AssertContains(Log, " release retry timer failed: no timer")
	AssertContains(Log, " completion retry timer failed: no timer")
	AssertEqual(1, Task.Results.Length, "its result is given all the same")
	StrReplace(Log, "release retry timer failed", , , &Said)
	AssertEqual(1, Said, "said once")
	World.Accept("close process")
	_SR_Poll()
	AssertEqual(0, World.Held())
}
_SRD_Test("a handle nobody can come back for is said", _SRD_NoRetryTimer)

; The driver is paused while the result is read: it is given after the pause.
_SRD_PausedReading(World) {
	Paused(Path) {
		Suspend(true)
		return "text"
	}
	Was := A_IsSuspended
	Direct := _SRD_Task()
	Results := []
	Job := ShellRunner_SpawnTreeOwned("C:\tools\worker.exe", [], (Code, Output, *) => Results.Push(Code . "/" . Output))
	for Task in [{Handle: Direct.Handle, Results: Direct.Results, Poll: _SR_Poll}, {Handle: Job, Results: Results, Poll: _SR_TreePoll}] {
		Task.Handle.start()
		World.Exited := true, World.Active := 0
		try {
			UpdaterDoubles_With([[FileRead, Paused]], Task.Poll)
			AssertEqual("0 1", Task.Results.Length . " " . World.Held(), "nothing is given during a pause")
			Task.Poll.Call()
			AssertEqual(0, Task.Results.Length)
		} finally
			Suspend(Was)
		Task.Poll.Call()
		AssertEqual(1, InStr(Task.Results[1], "0/text"))
		AssertEqual(0, World.Held())
	}
}
_SRD_Test("a result read during a pause is given after it", _SRD_PausedReading)
