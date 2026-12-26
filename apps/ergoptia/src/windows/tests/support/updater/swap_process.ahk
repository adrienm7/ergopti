; tests/support/updater/swap_process.ahk

; ==============================================================================
; MODULE: Stand-in For The Swap Process
; DESCRIPTION:
; Lets a test run the driver's side of the executable swap without a process: a
; real event handle plays the worker (signalled means it ended) and another its
; suspended thread. Waiting, signalling and closing stay the native calls.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\install_state.ahk

; Whether a native handle is still open.
SwapStand_Open(Handle) => Handle != 0 && DllCall("GetHandleInformation", "Ptr", Handle, "UInt*", 0, "Int") != 0

; A new unsignalled event, as a handle.
SwapStand_Event() => DllCall("CreateEventW", "Ptr", 0, "Int", true, "Int", false, "Ptr", 0, "Ptr")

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
	UpdaterInstall_With(Run, All)
}

; A swap transaction whose worker has been started.
; @returns {Map} The transaction's owner.
SwapStand_Started(Install) {
	global _UpdaterDownloadInProgress, _UpdaterDownloadArtifacts, _UpdaterSelfUpdateEpoch, _UpdaterSwapOwner
	_UpdaterDownloadInProgress := true
	_UpdaterDownloadArtifacts := {InstallObservation: _Updater_CaptureInstallObservation()}
	AssertTrue(_Updater_StartSwapTransaction(Install.Folder . "\swap.ps1", Install.Folder . "\new.exe", Install.Folder . "\App.exe",
		"v9.9.9", _UpdaterSelfUpdateEpoch))
	return _UpdaterSwapOwner
}

; Lets the timers of the transaction run until Condition holds.
SwapStand_Until(Condition, Message) {
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	while !Condition() && A_TickCount < Deadline
		Sleep(10)
	AssertTrue(Condition(), Message)
}
