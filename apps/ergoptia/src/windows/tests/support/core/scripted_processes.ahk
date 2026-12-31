; tests/support/core/scripted_processes.ahk

; ==============================================================================
; MODULE: Scripted Child Processes
; DESCRIPTION:
; Child processes that exist only as numbers: the shell runner starts, watches,
; ends and closes them, and the test decides when they exit and what Windows
; refuses. Every other native call stays real.
;
; FEATURES & RATIONALE:
; 1. A refusal of Windows on a handle (a wait, a close, a termination) cannot be
;    obtained on demand from a real child, and is where a handle gets lost.
; 2. The runner's registries are the test's own while it runs, so a child left
;    behind by the code under test is seen, and never reaches another test.
; 3. Timers are written down instead of armed: a test turns the poll by itself.
; 4. The first capture of a process names in the log the folders dead processes
;    left on this computer. The driver of a test has already done that cleaning:
;    its log does not depend on what ran here before.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\native_calls.ahk

class ScriptedProcesses {
	static PROCESS := 0x7F000001
	static THREAD := 0x7F000002
	static JOB := 0x7F000003
	static INPUT := 0x7F000005
	static OUTPUT := 0x7F000006
	static ID := 0x7E000004

	__New() {
		this.Calls := []
		this.Refusals := Map()
		this.Exited := false
		this.Code := 0
		this.Active := 1
		this.ObeysEnd := true
		this.Timers := []
		this.Commands := []
		this.Created := []
		this.Pauses := 0
		this.OnPause := (*) => 0
		this.Id := ScriptedProcesses.ID
		this.CreateError := ""
		this.Limits := ""
		this.Streams := []
		this.Startup := {}
	}

	; What was asked of Windows since the last reading, as "end job, wait".
	Asked {
		get {
			Text := ""
			for Name in this.Calls
				Text .= (A_Index == 1 ? "" : ", ") . Name
			this.Calls := []
			return Text
		}
	}

	; Makes a call refuse with a Win32 error, or raise when Code is a text.
	Refuse(Name, Code := 5) => this.Refusals[Name] := Code
	Accept(Name) => this.Refusals.Delete(Name)

	; Answers one call: the refused value, or what Fn gives.
	Answer(Name, Refused, Fn) {
		this.Calls.Push(Name)
		if !this.Refusals.Has(Name)
			return Fn.Call()
		if this.Refusals[Name] is String
			throw Error(this.Refusals[Name])
		A_LastError := this.Refusals[Name]
		return Refused
	}

	Known(Handle) => Handle == ScriptedProcesses.PROCESS ? "process" : Handle == ScriptedProcesses.THREAD ? "thread"
		: Handle == ScriptedProcesses.JOB ? "job" : Handle == ScriptedProcesses.INPUT ? "input"
		: Handle == ScriptedProcesses.OUTPUT ? "output" : ""

	; The handles a launch gives.
	Native(OwnTree := true) {
		this.Exited := false
		return Map("ProcessHandle", ScriptedProcesses.PROCESS, "ThreadHandle", ScriptedProcesses.THREAD,
			"JobHandle", OwnTree ? ScriptedProcesses.JOB : 0, "Pid", this.Id, "Assigned", OwnTree)
	}

	; Stands for the suspended creation.
	Create(Executable, CommandLine, CapturePath, OwnTree := true, *) {
		this.Created.Push({Executable: Executable, Command: CommandLine, Capture: CapturePath, OwnTree: OwnTree})
		if this.CreateError
			throw Error(this.CreateError)
		; Windows makes the child's output file with the child.
		if CapturePath != ""
			FileAppend("", CapturePath)
		return this.Native(OwnTree == true)
	}

	End() {
		if this.ObeysEnd
			this.Exited := true, this.Code := 1, this.Active := 0
		return 1
	}

	; Opens a stream of the child: the input when it is read, else its output.
	Open(Args) {
		Reads := Args[4] == 0x80000000
		return this.Answer("open " . (Reads ? "input" : "output"), -1, () => (
			this.Streams.Push(Format("{} {:X} {} {} {} {} {:X}", Args[2], Args[4], Args[6], NumGet(Args[8], "UInt"), NumGet(Args[8], A_PtrSize == 8 ? 16 : 8, "Int"), Args[10], Args[12])),
			Reads ? ScriptedProcesses.INPUT : ScriptedProcesses.OUTPUT))
	}

	; Stands for the creation of a process, and reads what the child would receive.
	Launch(Program, Command, Flags, Startup, Info, Arguments*) {
		Streams := A_PtrSize == 8 ? 80 : 56
		this.Startup := {Program: Program, Command: StrGet(Command, "UTF-16"), Flags: Flags, Arguments: Arguments, Critical: A_IsCritical,
			Size: NumGet(Startup, "UInt"), Uses: NumGet(Startup, 60, "UInt"), Input: NumGet(Startup, Streams, "Ptr"),
			Output: NumGet(Startup, Streams + A_PtrSize, "Ptr"), Errors: NumGet(Startup, Streams + 2 * A_PtrSize, "Ptr"),
			List: NumGet(Startup, Startup.Size - A_PtrSize, "Ptr")}
		return this.Answer("create", 0, () => (NumPut("Ptr", ScriptedProcesses.PROCESS, "Ptr", ScriptedProcesses.THREAD, "UInt", this.Id, Info), 1))
	}

	; The native functions of a launch.
	LaunchAnswers() => [
		["Kernel32\CreateJobObjectW", (*) => this.Answer("make job", 0, () => ScriptedProcesses.JOB)],
		["Kernel32\SetInformationJobObject", (Args*) => this.Answer("limit " . this.Known(Args[2]), 0,
			() => (this.Limits := Args[4] . " " . Args[8] . " " . Format("{:X}", NumGet(Args[6], 16, "UInt")), 1))],
		["Kernel32\CreateFileW", (Args*) => this.Open(Args)],
		["Kernel32\AssignProcessToJobObject", (Args*) => this.Answer("give " . this.Known(Args[4]) . " to " . this.Known(Args[2]), 0, () => 1)]
	]

	; The native functions and what they answer for the scripted handles.
	NativeAnswers() {
		On(Name, Fn) => [Name, (Args*) => (this.Known(Args[2]) != "" ? Fn(Args) : NativeCalls_Real(Name, Args*))]
		Code(Args) => (NativeCalls_Store(Args[4], this.Code), 1)
		Count(Args) => (NumPut("UInt", this.Active, Args[6], 40), 1)
		return [
			On("Kernel32\ResumeThread", (Args) => this.Answer("resume " . this.Known(Args[2]), 0xFFFFFFFF, () => 1)),
			On("Kernel32\CloseHandle", (Args) => this.Answer("close " . this.Known(Args[2]), 0, () => 1)),
			On("Kernel32\WaitForSingleObject", (Args) => this.Answer("wait " . this.Known(Args[2]), 0xFFFFFFFF, () => this.Exited ? 0 : 258)),
			On("Kernel32\GetExitCodeProcess", (Args) => this.Answer("code " . this.Known(Args[2]), 0, () => Code(Args))),
			On("Kernel32\TerminateProcess", (Args) => this.Answer("end " . this.Known(Args[2]) . " " . Args[4], 0, () => this.End())),
			On("Kernel32\TerminateJobObject", (Args) => this.Answer("end " . this.Known(Args[2]) . " " . Args[4], 0, () => this.End())),
			On("Kernel32\QueryInformationJobObject", (Args) => this.Answer("count " . this.Known(Args[2]), 0, () => Count(Args)))
		]
	}

	; The timers a test turns itself: runs the one-shot ones armed so far.
	RunLater() {
		Timers := this.Timers, this.Timers := []
		for Timer in Timers
			if Timer.Period < 0
				Timer.Fn.Call()
	}

	; The periods asked for one timer, in order.
	Periods(Fn) {
		Text := ""
		for Timer in this.Timers
			if Timer.Fn == Fn
				Text .= (Text == "" ? "" : " ") . Timer.Period
		return Text
	}

	; The tasks and the debts the runner still holds.
	Held() {
		global _SR_ActiveTasks, _SR_LegacyReleaseOwners, _SR_PendingCallbacks
		global _SR_TreeOwnedTasks, _SR_TreeNativeDebts, _SR_TreeCaptureDebts
		return _SR_ActiveTasks.Count + _SR_LegacyReleaseOwners.Count + _SR_PendingCallbacks.Count
			+ _SR_TreeOwnedTasks.Count + _SR_TreeNativeDebts.Count + _SR_TreeCaptureDebts.Count
	}
}

NativeCalls_Store(Target, Value) => %Target% := Value

; Runs Body with scripted children and registries of its own.
; @param Body {Func} Receives the ScriptedProcesses.
; @param Launches {Boolean} True to run the runner's own launch, over scripted
;   Windows functions, instead of standing for it.
ScriptedProcesses_With(Body, Launches := false) {
	global _SR_ActiveTasks, _SR_LegacyReleaseOwners, _SR_PendingCallbacks, _SR_PollRunning
	global _SR_TreeOwnedTasks, _SR_TreeNativeDebts, _SR_TreeCaptureDebts, _SR_TreePollRunning, _SR_CaptureSweepDone
	Saved := [_SR_ActiveTasks, _SR_LegacyReleaseOwners, _SR_PendingCallbacks, _SR_PollRunning,
		_SR_TreeOwnedTasks, _SR_TreeNativeDebts, _SR_TreeCaptureDebts, _SR_TreePollRunning, _SR_CaptureSweepDone]
	World := ScriptedProcesses()
	_SR_ActiveTasks := Map(), _SR_LegacyReleaseOwners := Map(), _SR_PendingCallbacks := Map(), _SR_PollRunning := false
	_SR_TreeOwnedTasks := Map(), _SR_TreeNativeDebts := Map(), _SR_TreeCaptureDebts := Map(), _SR_TreePollRunning := false
	_SR_CaptureSweepDone := true
	Answers := World.NativeAnswers()
	if Launches
		Answers.Push(World.LaunchAnswers()*)
	Pause(*) {
		World.Pauses += 1
		World.OnPause.Call(World)
	}
	try
		NativeCalls_With(Answers, () => UpdaterDoubles_With([
			[SetTimer, (Fn, Period := 250) => World.Timers.Push({Fn: Fn, Period: Period})],
			[Sleep, Pause], [Run, (Command, Folder := "", Options := "", *) => World.Answer("run", 0, () => World.Commands.Push(Command . "|" . Options))],
			Launches ? [PLC_CreateProcessWithInheritedHandles, (Args*) => World.Launch(Args*)]
				: [_SR_TreeCreateSuspended, (Args*) => World.Create(Args*)]], () => Body.Call(World)))
	finally {
		_SR_ActiveTasks := Saved[1], _SR_LegacyReleaseOwners := Saved[2], _SR_PendingCallbacks := Saved[3], _SR_PollRunning := Saved[4]
		_SR_TreeOwnedTasks := Saved[5], _SR_TreeNativeDebts := Saved[6], _SR_TreeCaptureDebts := Saved[7], _SR_TreePollRunning := Saved[8]
		_SR_CaptureSweepDone := Saved[9]
	}
}
