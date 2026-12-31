; tests/support/updater/swap_process.ahk

; ==============================================================================
; MODULE: Stand-in For The Swap Process
; DESCRIPTION:
; Lets a test run the driver's side of the executable swap without a process: a
; real event handle plays the worker (signaled means it ended) and another its
; suspended thread. Waiting, signaling and closing stay the native calls.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\install_state.ahk

; The events made for a test: handle value -> a second handle on the same event.
; Windows gives the value of a closed handle to the next object any thread of the
; process opens, so a value that is in use may name something else by then.
SwapStand_Witnesses() {
	static Witnesses := Map()
	return Witnesses
}

; Whether a handle of this stand-in still opens the event it was made for.
SwapStand_Open(Handle) => Handle != 0 && DllCall("KernelBase\CompareObjectHandles",
	"Ptr", Handle, "Ptr", SwapStand_Witnesses()[Handle], "Int") != 0

; A new unsignaled event, as a handle.
SwapStand_Event() {
	Handle := DllCall("CreateEventW", "Ptr", 0, "Int", true, "Int", false, "Ptr", 0, "Ptr")
	SwapStand_Watch(Handle)
	return Handle
}

; Keeps a second handle on what Handle opens, for SwapStand_Open.
SwapStand_Watch(Handle) {
	static DUPLICATE_SAME_ACCESS := 2
	Process := DllCall("GetCurrentProcess", "Ptr"), Witness := 0
	AssertTrue(DllCall("DuplicateHandle", "Ptr", Process, "Ptr", Handle, "Ptr", Process, "Ptr*", &Witness,
		"UInt", 0, "Int", false, "UInt", DUPLICATE_SAME_ACCESS, "Int") != 0, "a second handle on the same object")
	Witnesses := SwapStand_Witnesses()
	if Witnesses.Has(Handle)
		DllCall("CloseHandle", "Ptr", Witnesses[Handle])
	Witnesses[Handle] := Witness
}

; Closes every second handle, at the end of a test.
SwapStand_Forget() {
	Witnesses := SwapStand_Witnesses()
	for _, Witness in Witnesses
		DllCall("CloseHandle", "Ptr", Witness)
	Witnesses.Clear()
}

SwapStand_End(Handle) => DllCall("SetEvent", "Ptr", Handle, "Int")

; Runs Fn(Install, Stand) where Stand holds the last process created (Process,
; Thread, Command, Program, Flags), and counts how often one was ended or resumed.
; @param Fn {Func}
; @param Doubles {Array} More pairs for UpdaterDoubles_With.
SwapStand_With(Fn, Doubles := []) {
	Stand := {Process: 0, Thread: 0, Command: "", Program: "", Flags: 0, Created: 0, Ended: [], Resumed: [], CanEnd: true, Made: []}
	Create(Program, Command, Flags, Startup, Info, *) {
		Stand.Created += 1
		Stand.Process := SwapStand_Event(), Stand.Thread := SwapStand_Event()
		Stand.Made.Push(Stand.Process, Stand.Thread)
		Stand.Program := Program, Stand.Command := StrGet(Command, "UTF-16"), Stand.Flags := Flags
		AssertEqual("104 104", Startup.Size . " " . NumGet(Startup, 0, "UInt"), "Windows refuses a structure without its size")
		NumPut("Ptr", Stand.Process, "Ptr", Stand.Thread, "UInt", 4321, Info)
	}
	Terminate(Handle, *) => (Stand.Ended.Push(Handle), Stand.CanEnd && SwapStand_End(Handle) != 0)
	Resume(Handle) => (Stand.Resumed.Push(Handle), Map("Value", 1, "Error", 0, "Exception", ""))
	All := [[PLC_CreateProcessWithInheritedHandles, Create], [PLC_TerminateProcessHandle, Terminate], [PLC_ResumeThreadHandle, Resume]]
	All.Push(Doubles*)
	Run(Install) {
		global _UpdaterSwapCleanupDebt
		AssertEqual(0, _UpdaterSwapCleanupDebt.Count, "an earlier test left a handle behind")
		Fn(Install, Stand)
		AssertEqual(0, _UpdaterSwapCleanupDebt.Count, "no handle is left to close")
	}
	try UpdaterInstall_With(Run, All)
	finally SwapStand_Forget()
}

; A swap transaction whose worker has been started.
; @returns {Map} The transaction's owner.
SwapStand_Started(Install) {
	global _UpdaterDownloadInProgress, _UpdaterDownloadArtifacts, _UpdaterSelfUpdateEpoch, _UpdaterSwapOwner
	_UpdaterDownloadInProgress := true
	_UpdaterDownloadArtifacts := {InstallObservation: _Updater_CaptureInstallObservation()}
	AssertTrue(_Updater_StartSwapTransaction(Install.Folder . "\swap.ps1", Install.Folder . "\new.exe", "d1", Install.Folder . "\App.exe",
		"v9.9.9", _UpdaterSelfUpdateEpoch))
	for Name in ["ProcessHandle", "ReadyHandle", "CommitHandle", "AckHandle", "FinalExitHandle"]
		SwapStand_Watch(_UpdaterSwapOwner[Name])
	return _UpdaterSwapOwner
}

; Lets the timers of the transaction run until Condition holds.
SwapStand_Until(Condition, Message) => UpdaterWait_Until(Condition, Message)
