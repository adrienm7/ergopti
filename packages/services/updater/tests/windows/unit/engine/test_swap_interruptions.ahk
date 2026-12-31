; tests/unit/updater/engine/test_swap_interruptions.ahk

; ==============================================================================
; MODULE: Interrupted Swap Tests
; DESCRIPTION:
; A swap whose worker is canceled, fails to start or is lost during the exit:
; its handles are closed once, the failure is told where the user can see it and
; an older transaction changes nothing of the current one.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\test_swap_exit.ahk
#Include %A_ScriptDir%/support/updater/chosen_install.ahk

_TSWI_ClosedOnce() {
	Armed := 0
	SwapStand_With(Check)
	Check(Install, Stand) {
		global _UpdaterSwapOwner
		Owner := _Updater_ReserveSwapOwner(21)
		Owner["PhaseStartedTick"] := 1
		ChosenInstall_Undivided(() => _Updater_CreateSuspendedSwapOwner("s.ps1", "n.exe", "d1", "c.exe", 21, 0, Owner))
		AssertTrue(A_TickCount - Owner["PhaseStartedTick"] < 60000, "a worker slow to be created has its whole delay")
		UpdaterDoubles_With([[_Updater_ScheduleSwapCleanupRetry, (*) => Armed += 1]], Closed)
		Closed() {
			ChosenInstall_Undivided(() => AssertEqual(true, _Updater_CloseSwapOwner(Owner, true)))
			AssertEqual(true, _Updater_CloseSwapOwner(Owner, true), "nothing is left to close")
		}
		AssertEqual(0, Armed, "nothing to try again")
		AssertEqual(1, Stand.Ended.Length)
		_UpdaterSwapOwner := 0
	}
}
Test("updater swap interruptions: a worker is closed once", _TSWI_ClosedOnce)

; A cancellation during the creation: its creator closes what Windows gave.
_TSWI_CancelledCreation() {
	SwapStand_With(Check)
	Check(Install, Stand) {
		global _UpdaterSwapOwner
		Owner := _Updater_ReserveSwapOwner(22)
		AssertThrows(() => _Updater_CreateSuspendedSwapOwner("s.ps1", "n.exe", "d1", "c.exe", 22, 0, Owner, (*) => _UpdaterSwapOwner := 0))
		AssertEqual(1, Stand.Ended.Length)
		AssertEqual(true, _Updater_CloseSwapOwner(Owner, true))
		AssertEqual(1, Stand.Ended.Length, "a handle given back may belong to another program")
	}
}
Test("updater swap interruptions: a canceled creation gives its handles back once", _TSWI_CancelledCreation)

; A handle Windows keeps, asked twice without any process to end.
_TSWI_KeptHandle() {
	Refuse := true
	Close(Handle) => !Refuse && DllCall("CloseHandle", "Ptr", Handle, "Int") != 0
	SwapStand_With(Check)
	Check(Install, Stand) {
		Handle := SwapStand_Event()
		UpdaterDoubles_With([[_Updater_ScheduleSwapCleanupRetry, (*) => 0], [PLC_CloseNativeHandle, Close]], Body)
		Body() {
			AssertEqual(false, _Updater_ReleaseSwapHandle(Handle))
			AssertEqual(false, _Updater_ReleaseSwapHandle(Handle))
			Refuse := false
			AssertEqual(true, _Updater_ReleaseSwapHandle(Handle))
		}
		AssertEqual(0, Stand.Ended.Length, "it is only closed, never ended")
	}
}
Test("updater swap interruptions: a handle asked twice is still only closed", _TSWI_KeptHandle)

_TSWI_CancelledStart() {
	Resume(*) => (_Updater_CancelSelfUpdateTransaction("test", false), Map("Value", 0xFFFFFFFF, "Error", 5, "Exception", ""))
	SwapStand_With(Check, [[PLC_ResumeThreadHandle, Resume]])
	Check(Install, Stand) {
		global _UpdaterDownloadInProgress, _UpdaterDownloadArtifacts, _UpdaterSelfUpdateEpoch
		_UpdaterDownloadInProgress := true
		_UpdaterDownloadArtifacts := {InstallObservation: _Updater_CaptureInstallObservation()}
		AssertEqual(false, _Updater_StartSwapTransaction("s.ps1", "n.exe", "d1", "c.exe", "v9.9.9", _UpdaterSelfUpdateEpoch))
		AssertEqual(1, Stand.Ended.Length, "the cancellation has already ended the worker")
	}
}
Test("updater swap interruptions: a swap canceled while it starts is over", _TSWI_CancelledStart)

_TSWI_Asked() {
	Armed := [], Polled := []
	UpdaterDoubles_With([[TimerArmOneShotMs, (Fn, Delay) => Armed.Push([Fn, Delay])], [_Updater_PollSwapHandshake, (Id) => Polled.Push(Id)]], Body)
	Body() {
		global _UpdaterLifecycleRecoveryPending
		_Updater_ArmSwapHandshakePoll(31)
		AssertEqual(1, Armed.Length)
		Armed[1][1].Call()
		AssertEqual("31 50", Polled[1] . " " . Armed[1][2], "the worker is asked twenty times a second")
		Pending := _UpdaterLifecycleRecoveryPending
		try {
			_Updater_ScheduleLifecycleRecoveryReload()
			AssertEqual(2, Armed.Length, "the restart does not wait for another event")
			AssertEqual(ObjPtr(_Updater_ShowDeferredSwapFailureNotice), ObjPtr(Armed[2][1]))
		} finally
			_UpdaterLifecycleRecoveryPending := Pending
	}
}
Test("updater swap interruptions: the worker and the restart are looked at by timers", _TSWI_Asked)

_TSWI_Told() {
	SwapStand_With(Unfollowed)
	Unfollowed(Install, Stand) {
		global _UpdaterSwapOwner
		UpdaterDoubles_With([[_Updater_ArmSwapHandshakePoll, (*) => 0]], () => SwapStand_Started(Install))
		Id := _UpdaterSwapOwner["Id"]
		AssertEqual("", UpdaterLog_Of(() => _Updater_FailSwapTransaction(Id + 1, "test")), "another transaction fails nothing")
		AssertTrue(_UpdaterSwapOwner is Map)
		_Updater_FailSwapTransaction(Id, "test")
		AssertEqual(1, Install.Boxes.Length)
		AssertEqual(t("updater.install_error") . "|Icon!", Install.Boxes[1])
	}
	Later(Words, Fail) {
		; The restart, due 1 ms later, is what shows the failure: it is only asked for here.
		_TSWE_With(Check, [[ReloadPreservingSuspend, (*) => 1], [TimerArmOneShotMs, (*) => true]])
		Check(Install, Stand, Owner) {
			_Updater_PublishExitIntent(Owner["Id"], Owner)
			_TSWE_Failed(Install, Stand, Words, () => Fail(Owner["Id"]), false)
			AssertEqual(0, Install.Boxes.Length, "nothing is shown inside the exit")
		}
	}
	Later("shutdown refusal gates did not clear inside the bounded retry budget", _Updater_ExhaustExitIntentRetry)
	Later("the last gate refused", (Id) => _Updater_CancelExitIntentAfterLifecycleTeardown("the last gate refused"))
}
Test("updater swap interruptions: a failure is told where the user can see it", _TSWI_Told)

_TSWI_Invocations() {
	_TSWE_With(Check)
	Check(Install, Stand, Owner) {
		global _UpdaterExitInvocation, _UpdaterExitIntent
		_Updater_PublishExitIntent(Owner["Id"], Owner)
		AssertEqual("", UpdaterLog_Of(() => AssertEqual(true, _Updater_PublishExitInvocation(Owner["Id"], Owner))))
		_Updater_ClearExitInvocation(Map())
		AssertEqual(ObjPtr(Owner), ObjPtr(_Updater_ExitInvocationOwner()), "another swap's exit ends nothing")
		AssertEqual("", UpdaterLog_Of(() => _Updater_ClearExitInvocation(Owner)))
		AssertEqual(0, _Updater_ExitInvocationOwner())
		_Updater_PublishExitInvocation(Owner["Id"], Owner)
		AssertTrue(_Updater_TransferExitIntentAfterShutdownGates())
		AssertFalse(IsObject(_UpdaterExitInvocation), "a later exit is the user's own")
	}
}
Test("updater swap interruptions: an exit belongs to one swap", _TSWI_Invocations)
