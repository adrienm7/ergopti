; tests/unit/core/process/shell_runner/test_task_while_suspended.ahk

; ==============================================================================
; MODULE: Task Allowed While Suspended Tests
; DESCRIPTION:
; A pause holds the end of a task until the resume, except for a task whose owner
; asked otherwise before it started: work the user asked for during the pause. The
; tasks beside it are still held, and the option cannot be taken once a task runs.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\support\core\scripted_processes.ahk

_SRTS_Task(Results, Name) => ShellRunner_SpawnTreeOwned("C:\tools\worker.exe", [Name], (Code, *) => Results.Push(Name . Code))

_SRTS_Allowed(World) {
	Results := []
	Suspend(1)
	try {
		Held := _SRTS_Task(Results, "held"), Allowed := _SRTS_Task(Results, "allowed")
		AssertEqual(true, Allowed.allowWhileSuspended())
		AssertTrue(Held.start() && Allowed.start())
		World.Exited := true, World.Code := 7, World.Active := 0
		_SR_TreePoll()
		AssertEqual(1, Results.Length, "the pause holds one task, not the other")
		AssertEqual("allowed7", Results[1])
		_SR_TreePoll()
		AssertEqual(1, Results.Length, "the other waits for the resume")
	} finally Suspend(0)
	_SR_TreePoll()
	AssertEqual(2, Results.Length)
	AssertEqual("held7", Results[2])
}
Test("shell runner: a task the user asked for ends during the pause, the others wait (task-while-suspended)",
	() => ScriptedProcesses_With(_SRTS_Allowed))

_SRTS_Requested(World) {
	Results := []
	Task := _SRTS_Task(Results, "asked")
	Task.allowWhileSuspended()
	AssertEqual(true, Task.start())
	Suspend(1)
	try AssertEqual(true, Task.requestTerminate())
	finally Suspend(0)
	AssertEqual(1, Results.Length, "an end asked for during the pause is told at once")
}
Test("shell runner: such a task ended on request tells it during the pause (task-while-suspended)",
	() => ScriptedProcesses_With(_SRTS_Requested))

_SRTS_TooLate(World) {
	Results := []
	Task := _SRTS_Task(Results, "late")
	AssertEqual(true, Task.start())
	AssertEqual(false, Task.allowWhileSuspended(), "the choice is made before the start")
	World.Exited := true, World.Active := 0
	Suspend(1)
	try _SR_TreePoll()
	finally Suspend(0)
	AssertEqual(0, Results.Length)
	_SR_TreePoll()
	AssertEqual(1, Results.Length)
}
Test("shell runner: a task already started keeps waiting for the resume (task-while-suspended)",
	() => ScriptedProcesses_With(_SRTS_TooLate))
