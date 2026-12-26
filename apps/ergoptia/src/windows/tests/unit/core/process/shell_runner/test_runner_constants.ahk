; tests/unit/core/process/shell_runner/test_runner_constants.ahk

; ==============================================================================
; MODULE: Runner Constants Tests
; DESCRIPTION:
; The state a fresh driver starts with, and the numbers Windows receives when a
; child is created, watched and counted. A wrong one still loads: the child then
; shows a window, outlives the driver, or is never looked at.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\support\core\scripted_processes.ahk
#Include %A_LineFile%\..\..\..\..\..\support\core\native_record.ahk

; What the runner holds before any test: read while the script still loads.
global SRQ_FRESH := {Serial: _SR_CaptureSerial, Swept: _SR_CaptureSweepDone, Poll: _SR_PollRunning, TreePoll: _SR_TreePollRunning}





; =============================
; =============================
; ======= 1/ The driver =======
; =============================
; =============================

_SRQ_FirstChildren(World) {
	global _SR_PollRunning, _SR_TreePollRunning
	_SR_PollRunning := SRQ_FRESH.Poll, _SR_TreePollRunning := SRQ_FRESH.TreePoll
	Results := []
	Keep(Code, Output, Errors) => Results.Push(Code . "/" . Output . "/" . Errors)
	Direct := ShellRunner_Spawn("C:\tools\worker.exe", [], Keep)
	Job := ShellRunner_SpawnTreeOwned("C:\tools\worker.exe", [], Keep)
	AssertEqual("", UpdaterLog_Of(() => (Direct.start(), Job.start())), "a child that starts well says nothing")
	AssertEqual("100 100", World.Periods(_SR_Poll) . " " . World.Periods(_SR_TreePoll), "the first child of a driver is watched")
	AssertEqual("", UpdaterLog_Of(() => (_SR_Poll(), _SR_TreePoll())), "a child that runs is no failure")
	AssertEqual(0, Results.Length)
	World.Exited := true, World.Active := 0
	AssertEqual("", UpdaterLog_Of(() => (_SR_Poll(), _SR_TreePoll())), "nor is one that ends")
	AssertEqual("0// 0//", _SRQ_Joined(Results))
	AssertEqual(0, World.Held())
}
Test("runner constants: the first children of a driver are watched", () => ScriptedProcesses_With(_SRQ_FirstChildren))

_SRQ_FirstFolder() {
	global _SR_CaptureSerial, _SR_CaptureSweepDone
	Saved := [_SR_CaptureSerial, _SR_CaptureSweepDone]
	Sweeps := 0
	_SR_CaptureSerial := SRQ_FRESH.Serial, _SR_CaptureSweepDone := SRQ_FRESH.Swept
	try
		Calls := UpdaterDoubles_With([[_SR_CaptureSweepStale, (*) => Sweeps += 1]],
			() => NativeRecord_Of(Map("Kernel32\CreateDirectoryW", 1), _SR_AcquireCaptureDirectory))
	finally
		_SR_CaptureSerial := Saved[1], _SR_CaptureSweepDone := Saved[2]
	Folder := A_Temp . "\ergopti_sr_capture_" . DllCall("GetCurrentProcessId", "UInt") . "_1"
	AssertEqual("CreateDirectoryW Str " . Folder . " Ptr 0 Int", _SRQ_Joined(Calls), "its first folder is number one")
	AssertEqual(Folder . "\", Calls.Result)
	AssertEqual(1, Sweeps, "a new driver looks for the folders former ones left")
}
Test("runner constants: a new driver cleans up before its first folder", _SRQ_FirstFolder)

_SRQ_Joined(Texts) {
	Whole := ""
	for Text in Texts
		Whole .= (A_Index == 1 ? "" : " ") . Text
	return Whole
}





; ==============================
; ==============================
; ======= 2/ The numbers =======
; ==============================
; ==============================

_SRQ_Launch(World) {
	Attribute := ""
	Name(Args*) {
		Attribute := Format("{:X}", Args[6])
		return NativeCalls_Real("Kernel32\UpdateProcThreadAttribute", Args*)
	}
	NativeCalls_With([["Kernel32\UpdateProcThreadAttribute", Name]], () => _SR_TreeCreateSuspended(A_ComSpec, "worker", ""))
	AssertEqual("9 " . (A_PtrSize == 8 ? 144 : 112) . " 2000", World.Limits, "the programs of a job end with the driver")
	AssertEqual("8080004", Format("{:X}", World.Startup.Flags), "suspended, without a window, with a list of handles")
	AssertEqual(A_PtrSize == 8 ? 112 : 72, World.Startup.Size)
	AssertTrue(World.Startup.List != 0, "the list stands at the end of the record")
	AssertEqual("20002", Attribute, "which names the handles the child receives")
}
Test("runner constants: a child is created as Windows expects", () => ScriptedProcesses_With(_SRQ_Launch, true))

_SRQ_Looks() {
	Count(Args*) {
		NumPut("UInt", 7, Args[6], 40)
		return 1
	}
	Text := ""
	Calls := NativeRecord_Of(Map("Kernel32\QueryInformationJobObject", Count), () => _SR_TreeActiveProcessCount(41, &Text))
	AssertEqual("QueryInformationJobObject Ptr 41 Int 1 Ptr # UInt 48 Ptr 0 Int", RegExReplace(Calls[1], "(Int 1 Ptr) \d+", "$1 #"))
	AssertEqual(7, Calls.Result, "the programs of the job that still run")
	Said(Answer) {
		Text := "none"
		A_LastError := 6
		Gone := NativeRecord_Of(Map("Kernel32\WaitForSingleObject", Answer), () => _SR_TreeProcessHasExited(41, &Text)).Result
		return Gone . " " . Text
	}
	AssertEqual("1 ", Said(0), "a signal says that the program is gone")
	AssertEqual("0 ", Said(258), "no signal yet is no failure")
	AssertContains(Said(0xFFFFFFFF), "0 WaitForSingleObject(process) failed (Win32 ")
}
Test("runner constants: a child is looked at as Windows expects", _SRQ_Looks)

; Each number of the lifecycle must be told apart from the others.
_SRQ_Lifecycle(World) {
	Handle := ShellRunner_Spawn("C:\tools\worker.exe", [])
	AssertEqual(true, Handle.terminate(), "nothing runs yet")
	Again := []
	Create(Args*) {
		Again.Push(Handle.start(), Handle.processId())
		return World.Create(Args*)
	}
	AssertEqual(true, UpdaterDoubles_With([[_SR_TreeCreateSuspended, Create]], () => Handle.start()))
	AssertEqual("1 0", _SRQ_Joined(Again), "a second start is the same one, and no child is there yet")
	AssertEqual(ScriptedProcesses.ID, Handle.processId())
	AssertEqual(true, Handle.start())
	AssertEqual(true, Handle.terminate())
	AssertEqual(0, Handle.processId())
	AssertEqual(true, Handle.start(), "an ended task is not started again")
	AssertEqual(1, World.Created.Length)
	Given := ShellRunner_Spawn("C:\tools\worker.exe", [])
	Given.requestTerminate()
	AssertEqual(false, Given.start(), "a task given up is refused")
	AssertEqual(1, World.Created.Length)
}
Test("runner constants: a task is ready, starting, running, then over", () => ScriptedProcesses_With(_SRQ_Lifecycle))
