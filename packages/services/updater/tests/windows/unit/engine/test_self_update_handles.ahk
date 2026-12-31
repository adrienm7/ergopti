; tests/unit/updater/engine/test_self_update_handles.ahk

; ==============================================================================
; MODULE: Swap Handle Step Tests
; DESCRIPTION:
; The handles of the process that replaces the executable, step by step: what a
; new transaction holds, which one owns each handle when a step fails, and how a
; handle Windows keeps is tried again. The worker is ended only when it is asked:
; ended by mistake, it would leave no executable behind.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/swap_process.ahk
#Include %A_ScriptDir%/support/updater/chosen_install.ahk
#Include %A_LineFile%\..\test_swap_exit.ahk

; The values of a Map under some names, one after the other.
_TSUH_Read(Owner, Names*) {
	Text := ""
	for Name in Names
		Text .= (A_Index == 1 ? "" : " ") . Owner[Name]
	return Text
}





; ===================================
; ===================================
; ======= 1/ The handles kept =======
; ===================================
; ===================================

; Runs Fn with no handle to close and no timer, and puts both back.
_TSUH_Debts(Fn, Doubles := []) {
	global _UpdaterSwapCleanupDebt, _UpdaterSwapCleanupRetryTimer
	Saved := [_UpdaterSwapCleanupDebt, _UpdaterSwapCleanupRetryTimer]
	_UpdaterSwapCleanupDebt := Map(), _UpdaterSwapCleanupRetryTimer := 0
	try
		UpdaterDoubles_With(Doubles, Fn)
	finally
		_UpdaterSwapCleanupDebt := Saved[1], _UpdaterSwapCleanupRetryTimer := Saved[2]
}

_TSUH_Timer() {
	Armed := 0, Broken := 0
	Arm(Arguments*) {
		Armed += 1
		if Broken
			Broken()
	}
	_TSUH_Debts(Check, [[SetTimer, Arm]])
	Check() {
		global _UpdaterSwapCleanupDebt, _UpdaterSwapCleanupRetryTimer
		AssertEqual(0, _Updater_QueueSwapCleanupDebt(0, true), "no handle, no debt")
		AssertEqual(0, _UpdaterSwapCleanupDebt.Count)
		AssertEqual(true, _Updater_ScheduleSwapCleanupRetry())
		AssertEqual(0, Armed, "nothing owed, no timer")
		AssertTrue(_Updater_QueueSwapCleanupDebt(77, false) > 0)
		AssertEqual(true, _Updater_ScheduleSwapCleanupRetry())
		AssertEqual(true, _Updater_ScheduleSwapCleanupRetry(), "the timer that runs serves every handle")
		AssertEqual(1, Armed)
		_UpdaterSwapCleanupRetryTimer := 0
		Raise() {
			throw Error("no timer")
		}
		Broken := Raise
		UpdaterLog_Of(() => ChosenInstall_Undivided(() => AssertEqual(false, _Updater_ScheduleSwapCleanupRetry(), "nobody will come back")))
		AssertEqual(0, _UpdaterSwapCleanupRetryTimer)
		Other := (*) => 0
		Replaced() {
			_UpdaterSwapCleanupRetryTimer := Other
			Raise()
		}
		Broken := Replaced
		UpdaterLog_Of(_Updater_ScheduleSwapCleanupRetry)
		AssertTrue(_UpdaterSwapCleanupRetryTimer == Other, "a timer armed meanwhile is kept")
	}
}
Test("updater swap step: a kept handle asks for one timer", _TSUH_Timer)

; The list of handles changes while one of them is being closed.
_TSUH_Meanwhile() {
	During := 0
	_TSUH_Debts(Check, [[SetTimer, (*) => 0], [PLC_CloseNativeHandle, (Handle) => (During(), true)]])
	Check() {
		global _UpdaterSwapCleanupDebt
		Id := _Updater_QueueSwapCleanupDebt(77, false)
		During := () => _UpdaterSwapCleanupDebt.Delete(Id)
		AssertEqual(true, _Updater_DrainSwapCleanupRecord(Id), "a handle closed by both is closed")
		Id := _Updater_QueueSwapCleanupDebt(78, false)
		Other := Map("handle", 79, "terminate", false, "running", false, "warned", false)
		During := () => _UpdaterSwapCleanupDebt[Id] := Other
		AssertEqual(true, _Updater_DrainSwapCleanupRecord(Id))
		AssertTrue(_UpdaterSwapCleanupDebt[Id] == Other, "another handle under its number is still owed")
		During := () => 0
		ChosenInstall_Undivided(() => AssertEqual(true, _Updater_RetrySwapCleanupDebt()))
		AssertEqual(0, _UpdaterSwapCleanupDebt.Count)
	}
}
Test("updater swap step: a handle closed meanwhile is forgotten once", _TSUH_Meanwhile)





; ================================
; ================================
; ======= 2/ A transaction =======
; ================================
; ================================

_TSUH_New() {
	SwapStand_With(Check)
	Check(Install, Stand) {
		global _UpdaterSwapOwner, _UpdaterExitIntent, _UpdaterExitInvocation
		Owner := _Updater_NewSwapOwner(5)
		AssertEqual("5 0 0 ", _TSUH_Read(Owner, "Id", "ProcessId", "ProcessInfo", "Tag"), "a new swap names no process and no release")
		AssertEqual(true, _Updater_CloseSwapOwner(0), "no swap, nothing to close")
		AssertEqual(-1, UpdaterDoubles_With([[PLC_WaitHandle, (*) => 0]], () => _Updater_WaitHandleState(0)), "no process is not a process that ended")
		UpdaterDoubles_With([[_Updater_ArmSwapHandshakePoll, (*) => 0]], () => Owner := SwapStand_Started(Install))
		AssertEqual("4321 v9.9.9 0", _TSUH_Read(Owner, "ProcessId", "Tag", "ProcessInfo"), "a started one names both")
		_UpdaterExitIntent := Map("Owner", Owner), _UpdaterExitInvocation := Map("Owner", Owner)
		AssertTrue(_Updater_ClaimSwapOwner(Owner["Id"]) == Owner)
		AssertEqual("0 0", _UpdaterExitIntent . " " . _UpdaterExitInvocation, "a swap taken away asks for no exit")
		AssertEqual(true, _Updater_CloseSwapOwner(Owner))
		AssertEqual(0, Stand.Ended.Length, "closing its handles does not end the worker")
		SwapStand_End(Stand.Process)
	}
}
Test("updater swap step: a transaction names its process and its release", _TSUH_New)

_TSUH_Rights() {
	Asked := []
	Open(Rights) => (Asked.Push(Rights), SwapStand_Event())
	SwapStand_With(Check, [[PLC_OpenCurrentProcessHandle, Open]])
	Check(Install, Stand) {
		Owner := _Updater_CreateSuspendedSwapOwner("s.ps1", "n.exe", "d1", "c.exe", 5)
		AssertEqual("1 1048576", Asked.Length . " " . Asked[1], "the worker may wait for the driver, and do nothing else to it")
		AssertTrue(_Updater_CloseSwapOwner(Owner, true))
	}
}
Test("updater swap step: the worker may only wait for the driver", _TSUH_Rights)

; The same buffer holds the new process until somebody owns it.
_TSUH_Published() {
	SwapStand_With(Check)
	Check(Install, Stand) {
		global _UpdaterSwapOwner
		Info := 0, Ended := "none"
		Owner := _Updater_ReserveSwapOwner(5)
		_Updater_CreateSuspendedSwapOwner("s.ps1", "n.exe", "d1", "c.exe", 5, 0, Owner, (Which, *) => Info := Which["ProcessInfo"])
		AssertEqual("0 0", NumGet(Info, 0, "Ptr") . " " . NumGet(Info, A_PtrSize, "Ptr"), "its handles are held in one place")
		AssertTrue(_Updater_CloseSwapOwner(_Updater_ClaimSwapOwner(5), true))
		AssertEqual(0, Owner["ProcessInfo"])
		Owner := _Updater_ReserveSwapOwner(6)
		Leave(*) {
			Before := Stand.Ended.Length
			_Updater_CloseSwapOwner(_Updater_ClaimSwapOwner(6), true)
			Ended := Stand.Ended.Length - Before
		}
		AssertThrows(() => _Updater_CreateSuspendedSwapOwner("s.ps1", "n.exe", "d1", "c.exe", 6, 0, Owner, Leave))
		AssertEqual(1, Ended, "an exit ends the worker itself, whatever its creator does next")
		AssertEqual(0, Owner["ProcessInfo"], "and leaves nothing of it to its former owner")
		AssertEqual("Starting", Owner["Phase"], "a worker taken away is never waited for")
	}
}
Test("updater swap step: a created worker is owned at once", _TSUH_Published)

; What a failed creation leaves is closed, even what it did not know of.
_TSUH_FailedCreation() {
	SwapStand_With(Check)
	Check(Install, Stand) {
		global _UpdaterDownloadInProgress, _UpdaterDownloadArtifacts, _UpdaterSelfUpdateEpoch
		Raises(*) {
			throw Error("no process")
		}
		Owner := _Updater_NewSwapOwner(5), Process := Owner["ProcessHandle"] := SwapStand_Event()
		UpdaterDoubles_With([[PLC_OpenCurrentProcessHandle, Raises]], () => AssertThrows(() => _Updater_CreateSuspendedSwapOwner("s", "n", "d1", "c", 5, 0, Owner)))
		AssertEqual("1 0", Stand.Ended.Length . " " . SwapStand_Open(Process), "a process its owner already had is ended")
		_UpdaterDownloadInProgress := true
		_UpdaterDownloadArtifacts := {InstallObservation: _Updater_CaptureInstallObservation()}
		Half(Script, NewExe, Digest, CurrentExe, Id, Parent, Given) {
			Process := Given["ProcessHandle"] := SwapStand_Event()
			throw Error("half made")
		}
		UpdaterLog_Of(() => UpdaterDoubles_With([[_Updater_CreateSuspendedSwapOwner, Half]],
			() => AssertEqual(false, _Updater_StartSwapTransaction("s", "n", "d1", "c", "v9.9.9", _UpdaterSelfUpdateEpoch))))
		AssertEqual("2 0", Stand.Ended.Length . " " . SwapStand_Open(Process), "so is one half made")
	}
}
Test("updater swap step: a failed creation ends what it made", _TSUH_FailedCreation)

_TSUH_Unpublished() {
	SwapStand_With(Check)
	Check(Install, Stand) {
		Names := ["ParentHandle", "ReadyHandle", "CommitHandle", "AckHandle", "FinalExitHandle"]
		Closed(Kept) {
			Handles := Map("ProcessInfo", Buffer(2 * A_PtrSize + 8, 0))
			NumPut("Ptr", 101, "Ptr", 102, Handles["ProcessInfo"])
			for Name in Names
				Handles[Name] := 102 + A_Index
			Answer := UpdaterDoubles_With([[_Updater_ReleaseSwapHandle, (Handle, *) => Handle != Kept]], () => _Updater_CloseUnpublishedSwapHandles(Handles, true))
			AssertEqual(0, NumGet(Handles["ProcessInfo"], 0, "Ptr") + NumGet(Handles["ProcessInfo"], A_PtrSize, "Ptr"))
			return Answer
		}
		AssertEqual(true, Closed(0), "all are closed")
		loop 7
			AssertEqual(false, Closed(100 + A_Index), "handle " . A_Index . " is kept")
	}
}
Test("updater swap step: one kept handle is enough to say so", _TSUH_Unpublished)

_TSUH_Leave() {
	_TSWE_With(Check)
	Check(Install, Stand, Owner) {
		_Updater_PublishExitIntent(Owner["Id"], Owner)
		Signals := 0
		Signal(Handle) => (Signals += 1, true)
		AssertTrue(_TSWE_Shutdown(Owner["Id"], () => UpdaterDoubles_With([[_Updater_SetSwapEvent, Signal]],
			() => AssertTrue(_Updater_SignalFinalExitForIntent() && _Updater_SignalFinalExitForIntent()))))
		AssertEqual("1 1", Signals . " " . Owner["FinalExitSignaled"], "the worker gets its leave once")
	}
	UpdaterInstall_With(Bare)
	Bare(Install) {
		global _UpdaterDownloadInProgress, _UpdaterSelfUpdateEpoch
		_UpdaterDownloadInProgress := true
		AssertEqual(true, _Updater_EndDownloadTransaction(_UpdaterSelfUpdateEpoch), "a download without files ends too")
		AssertEqual(false, _UpdaterDownloadInProgress)
	}
}
Test("updater swap step: the worker gets its leave once", _TSUH_Leave)
