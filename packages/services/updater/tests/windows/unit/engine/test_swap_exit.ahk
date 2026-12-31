; tests/unit/updater/engine/test_swap_exit.ahk

; ==============================================================================
; MODULE: Swap Exit Tests
; DESCRIPTION:
; From the worker's first answer to the driver's exit: the driver leaves only
; for a worker that is ready and alive, never while paused, and an exit it
; cannot finish ends the worker, tells the user and keeps the driver running.
; The worker is a stand-in handle and every exit is refused by the test.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/swap_process.ahk
#Include %A_ScriptDir%/support/updater/lifecycle_doubles.ahk

; Runs Fn(Install, Stand, Owner) with a started worker and no timer of the
; handshake: the test takes each step itself. A refused exit is asked again 100 ms
; later, which on a busy host falls between two steps: it is refused there too.
_TSWE_With(Fn, Doubles := []) {
	All := [[_Updater_ArmSwapHandshakePoll, (*) => 0]]
	All.Push(Doubles*)
	Run(Install, Stand) {
		global _UpdaterLifecycleRecoveryPending
		Install.Follow()
		OnExit(Refuse, -1)
		try
			Fn(Install, Stand, SwapStand_Started(Install))
		finally {
			CloseLast()
			OnExit(Refuse, 0)
			SetTimer(_Updater_ShowDeferredSwapFailureNotice, 0)
			_UpdaterLifecycleRecoveryPending := false
		}
	}
	Refuse(*) => 1
	CloseLast() {
		global _UpdaterSwapOwner
		if _UpdaterSwapOwner is Map
			_Updater_CloseSwapOwner(_Updater_ClaimSwapOwner(_UpdaterSwapOwner["Id"]), true)
	}
	SwapStand_With(Run, All)
}

; Expects a transaction ended with these words, told to the window that follows.
_TSWE_Failed(Install, Stand, Words, Fn, Told := true) {
	global _UpdaterSwapOwner, _UpdaterDownloadInProgress
	Ended := Stand.Ended.Length
	Log := UpdaterLog_Of(Fn)
	AssertContains(Log, "[ERROR] [Updater] Swap transaction ")
	AssertContains(Log, " aborted: " . Words . ".`n")
	AssertEqual(0, _UpdaterSwapOwner)
	AssertFalse(_UpdaterDownloadInProgress, "another install may start")
	AssertEqual(Ended + 1, Stand.Ended.Length, "the worker is ended")
	AssertEqual(Told ? "failed|changelog_window.install_error_install" : "", Install.Phases.Length ? Install.Phases[1] : "")
	Install.Phases := []
}





; ================================
; ================================
; ======= 1/ The handshake =======
; ================================
; ================================

_TSWE_Handshake() {
	Armed := []
	_TSWE_With(Check, [[_Updater_ArmSwapHandshakePoll, (Id) => Armed.Push(Id)]])
	Check(Install, Stand, Owner) {
		global _UpdaterExitIntent, UpdaterExit_Asker
		Id := Owner["Id"]
		AssertEqual(1, Armed.Length, "the start waits for the worker's answer")
		_Updater_PollSwapHandshake(Id + 1)
		AssertEqual(1, Armed.Length, "another transaction's timer does nothing")
		_Updater_PollSwapHandshake(Id)
		AssertEqual(2, Armed.Length, "a worker not ready yet is asked again")
		AssertEqual(Id, Armed[2])
		AssertEqual("AwaitReady", Owner["Phase"])
		SwapStand_End(Owner["ReadyHandle"])
		Owner["PhaseStartedTick"] := 0
		_Updater_PollSwapHandshake(Id)
		AssertEqual(0, PLC_WaitHandle(Owner["CommitHandle"], 0), "a ready worker is told to go on")
		AssertEqual("AwaitAck", Owner["Phase"])
		AssertTrue(A_TickCount - Owner["PhaseStartedTick"] < 60000, "its answer has a delay of its own")
		AssertEqual(3, Armed.Length)
		_Updater_PollSwapHandshake(Id)
		AssertEqual(4, Armed.Length)
		SwapStand_End(Owner["AckHandle"])
		UpdaterExit_Asker := ""
		Log := UpdaterLog_Of(() => UpdaterExit_Asked(() => (_Updater_PollSwapHandshake(Id), UpdaterWait_Until(() => UpdaterExit_Asker != "", "no exit was asked"))))
		AssertContains(Log, "[INFO] [Updater] Swap worker transaction " . Id . " acknowledged commit; requesting guarded shutdown.")
		AssertEqual(4, Armed.Length, "the handshake is over")
		AssertEqual(ObjPtr(Owner), ObjPtr(_Updater_IntentOwner(Id)))
		AssertContains(UpdaterExit_Asker, "swap", "the log names who asked for the exit")
		_UpdaterExitIntent := 0
	}
}
Test("updater swap: the driver leaves once its worker has answered twice", _TSWE_Handshake)

_TSWE_HandshakeFailures() {
	Broken(Words, Prepare, Now := unset) {
		_TSWE_With(Check)
		Check(Install, Stand, Owner) {
			Prepare(Stand, Owner)
			Id := Owner["Id"], Start := Owner["PhaseStartedTick"]
			_TSWE_Failed(Install, Stand, Words, () => _Updater_PollSwapHandshake(Id, IsSet(Now) ? Start + Now : unset))
		}
	}
	Close(Owner, Name) {
		PLC_CloseNativeHandle(Owner[Name])
		Owner[Name] := 0
	}
	Acknowledge := (Stand, Owner) => _Updater_SetSwapPhase(Owner["Id"], "AwaitAck")
	Broken("the swap worker exited before ownership transfer", (Stand, Owner) => SwapStand_End(Stand.Process))
	Broken("the Ready event could not be queried", (Stand, Owner) => Close(Owner, "ReadyHandle"))
	Broken("the Ready event timed out", (*) => 0, 10000)
	Broken("the Commit event could not be signaled", (Stand, Owner) => (SwapStand_End(Owner["ReadyHandle"]), Close(Owner, "CommitHandle")))
	Broken("the swap handshake entered an invalid phase", (Stand, Owner) => Owner["Phase"] := "Starting")
	Broken("the Ack event could not be queried", (Stand, Owner) => (Acknowledge(Stand, Owner), Close(Owner, "AckHandle")))
	Broken("the Ack event timed out", Acknowledge, 10000)
	_TSWE_With(Lost)
	Lost(Install, Stand, Owner) {
		Process := Owner["ProcessHandle"]
		Owner["ProcessHandle"] := 0
		Log := UpdaterLog_Of(() => _Updater_PollSwapHandshake(Owner["Id"]))
		AssertContains(Log, "aborted: the exact swap-worker process handle could not be queried.")
		PLC_CloseNativeHandle(Process)
	}
	_TSWE_With(Patient)
	Patient(Install, Stand, Owner) {
		_Updater_PollSwapHandshake(Owner["Id"], Owner["PhaseStartedTick"] + 9999)
		AssertEqual("AwaitReady", Owner["Phase"], "a slow worker has its whole ten seconds")
		_Updater_SetSwapPhase(Owner["Id"], "AwaitAck")
		_Updater_PollSwapHandshake(Owner["Id"], Owner["PhaseStartedTick"] + 9999)
		AssertEqual(ObjPtr(Owner), ObjPtr(_Updater_CurrentSwapOwner(Owner["Id"])))
	}
}
Test("updater swap: a worker that fails to answer ends the update, not the driver", _TSWE_HandshakeFailures)

_TSWE_HandshakePaused() {
	_TSWE_With(Check)
	Check(Install, Stand, Owner) {
		SwapStand_End(Owner["ReadyHandle"])
		Suspend(1)
		try _Updater_PollSwapHandshake(Owner["Id"])
		finally Suspend(0)
		AssertEqual("AwaitAck", Owner["Phase"], "the worker is told to go on")
		AssertEqual(0, Stand.Ended.Length)
	}
}
Test("updater swap: a pause lets the handshake go on", _TSWE_HandshakePaused)

; The process dies, or another transaction takes over, between two questions.
_TSWE_HandshakeRaces() {
	_TSWE_With(Dies)
	Dies(Install, Stand, Owner) {
		_Updater_SetSwapPhase(Owner["Id"], "AwaitAck")
		SwapStand_End(Owner["AckHandle"])
		Asked := 0
		Wait(Which, Name) {
			State := _Updater_WaitSwapOwnerHandleState(Which, Name)
			if Name == "AckHandle"
				SwapStand_End(Stand.Process)
			return State
		}
		_TSWE_Failed(Install, Stand, "the swap worker died after Ack", () => _Updater_PollSwapHandshake(Owner["Id"], , Wait))
	}
	_TSWE_With(Overtaken)
	Overtaken(Install, Stand, Owner) {
		global _UpdaterSwapOwner
		Seen := [], Id := Owner["Id"]
		SwapStand_End(Owner["ReadyHandle"])
		Fail(Which, Words) => Seen.Push(Words)
		Arm(*) => Seen.Push("arm")
		Commit(*) => (_UpdaterSwapOwner := 0, true)
		_Updater_PollSwapHandshake(Id, , , Fail, Arm, Commit)
		AssertEqual(0, Seen.Length, "a transaction that is over goes no further")
		_UpdaterSwapOwner := Owner
		_Updater_SetSwapPhase(Id, "AwaitAck")
		AssertFalse(_Updater_SetSwapPhase(Id + 1, "Starting"))
		AssertEqual("AwaitAck", Owner["Phase"])
		SwapStand_End(Owner["AckHandle"])
		Wait(Which, Name) {
			State := _Updater_WaitSwapOwnerHandleState(Which, Name)
			if Name == "AckHandle"
				_UpdaterSwapOwner := 0
			return State
		}
		_Updater_PollSwapHandshake(Id, , Wait, Fail, Arm)
		AssertEqual("the updater exit intent could not be published atomically", Seen[1])
		_UpdaterSwapOwner := Owner
	}
}
Test("updater swap: a worker lost between two answers never closes the driver", _TSWE_HandshakeRaces)





; ===========================
; ===========================
; ======= 2/ The exit =======
; ===========================
; ===========================

; Runs Fn as the shutdown does, inside the exit the swap asked for.
_TSWE_Shutdown(Id, Fn) {
	Failure := 0
	During() {
		try Fn()
		catch as Err
			Failure := Err
	}
	Asked := UpdaterExit_Asked(() => _Updater_RequestExitForIntent(Id), During)
	if IsObject(Failure)
		throw Failure
	return Asked == 1
}

_TSWE_ExitTransfers() {
	global _UpdaterSwapTransactionCounter
	; Not the first swap of this run: its number is no default a call could fall back on.
	_UpdaterSwapTransactionCounter += 1
	_TSWE_With(Check)
	Check(Install, Stand, Owner) {
		global _UpdaterDownloadInProgress, _UpdaterDownloadArtifacts, _UpdaterDownloadStartedTick, _UpdaterSwapOwner
		global _UpdaterExitIntent, _UpdaterExitInvocation
		Id := Owner["Id"], Final := Owner["FinalExitHandle"]
		AssertTrue(_Updater_SignalFinalExitForIntent() && _Updater_TransferExitIntentAfterShutdownGates(),
			"an ordinary exit has no swap to finish")
		AssertEqual(258, PLC_WaitHandle(Final, 0), "and gives the worker no leave")
		AssertEqual(0, UpdaterExit_Asked(() => _Updater_RequestExitForIntent(Id)), "no answer yet, no exit")
		AssertFalse(_Updater_PublishExitIntent(Id + 1, Owner))
		AssertEqual(0, _Updater_IntentOwner())
		AssertTrue(_Updater_PublishExitIntent(Id, Owner))
		AssertEqual(0, _Updater_IntentOwner(Id + 1))
		AssertEqual(0, _Updater_ExitInvocationOwner(), "an answered worker is not yet an exit: the user's own Quit is not the swap's")
		Seen := {}
		InExit() {
			Seen.Owner := _Updater_ExitInvocationOwner()
			Seen.Again := _Updater_PublishExitInvocation(Id, Owner)
		}
		AssertTrue(_TSWE_Shutdown(Id, InExit))
		AssertEqual(ObjPtr(Owner), ObjPtr(Seen.Owner))
		AssertFalse(Seen.Again, "one exit at a time")
		AssertEqual(0, _Updater_ExitInvocationOwner(), "a refused exit is over")
		AssertEqual(ObjPtr(Owner), ObjPtr(_Updater_IntentOwner(Id)), "and may be asked again")
		InExit2() {
			Seen.Final := _Updater_SignalFinalExitForIntent()
			Seen.Signalled := PLC_WaitHandle(Final, 0)
			Seen.Repeat := _Updater_SignalFinalExitForIntent()
			Seen.Log := UpdaterLog_Of(() => Seen.Transfer := _Updater_TransferExitIntentAfterShutdownGates())
		}
		_UpdaterDownloadStartedTick := 5
		AssertTrue(_TSWE_Shutdown(Id, InExit2))
		AssertTrue(Seen.Final && Seen.Repeat && Seen.Transfer)
		AssertEqual(0, Seen.Signalled, "the worker may replace the executable once the driver is gone")
		AssertContains(Seen.Log, "[INFO] [Updater] Swap transaction " . Id . " transferred to the acknowledged child")
		AssertEqual(0, Stand.Ended.Length, "the worker outlives the driver")
		AssertFalse(SwapStand_Open(Final) || SwapStand_Open(Stand.Process), "with no handle left behind")
		AssertFalse(IsObject(_UpdaterSwapOwner) || IsObject(_UpdaterExitIntent) || IsObject(_UpdaterExitInvocation)
			|| _UpdaterDownloadInProgress || IsObject(_UpdaterDownloadArtifacts) || _UpdaterDownloadStartedTick,
			"a refused end of the exit cannot end the worker any more")
	}
}
Test("updater swap: the worker takes over only inside the exit it asked for", _TSWE_ExitTransfers)

_TSWE_ExitRevoked() {
	Ended := "the exact swap worker ended before the "
	_TSWE_With(Request)
	Request(Install, Stand, Owner) {
		_Updater_PublishExitIntent(Owner["Id"], Owner)
		SwapStand_End(Stand.Process)
		_TSWE_Failed(Install, Stand, Ended . "guarded shutdown", () => _Updater_RequestExitForIntent(Owner["Id"]))
	}
	_TSWE_With(Second)
	Second(Install, Stand, Owner) {
		global _UpdaterExitInvocation
		_Updater_PublishExitIntent(Owner["Id"], Owner)
		_UpdaterExitInvocation := Map("Owner", 0)
		_TSWE_Failed(Install, Stand, "the guarded updater ExitApp invocation could not be published",
			() => _Updater_RequestExitForIntent(Owner["Id"]))
	}
	Late(Words, Damage, Step) {
		_TSWE_With(Check)
		Check(Install, Stand, Owner) {
			_Updater_PublishExitIntent(Owner["Id"], Owner)
			Outcome := {}
			InExit() {
				Damage(Stand, Owner)
				Outcome.Result := true
				_TSWE_Failed(Install, Stand, Words, () => Outcome.Result := Step(), false)
			}
			AssertTrue(_TSWE_Shutdown(Owner["Id"], InExit))
			AssertFalse(Outcome.Result)
			SwapStand_Until(() => Install.Boxes.Length == 1, "the failure is told once the exit is refused")
			AssertEqual(t("updater.install_error") . "|Icon!", Install.Boxes[1])
		}
	}
	EndWorker := (Stand, Owner) => SwapStand_End(Stand.Process)
	Late(Ended . "FinalExit authorization", EndWorker, _Updater_SignalFinalExitForIntent)
	Late("the FinalExit event could not be signaled",
		(Stand, Owner) => (PLC_CloseNativeHandle(Owner["FinalExitHandle"]), Owner["FinalExitHandle"] := 0), _Updater_SignalFinalExitForIntent)
	Late("the pause, ownership, or exact-child liveness revoked final transfer", EndWorker, _Updater_TransferExitIntentAfterShutdownGates)
}
Test("updater swap: a worker lost during the exit keeps the driver and says so", _TSWE_ExitRevoked)

_TSWE_Authorization() {
	_TSWE_With(Check)
	Check(Install, Stand, Owner) {
		AssertTrue(_Updater_ExitIntentStillAuthorized(Owner))
		Suspend(1)
		try
			AssertTrue(_Updater_ExitIntentStillAuthorized(Owner), "a paused driver is replaced too")
		finally
			Suspend(0)
		AssertEqual(-1, _Updater_WaitHandleState(0))
		AssertEqual(0, _Updater_WaitHandleState(Stand.Process))
		SwapStand_End(Stand.Process)
		AssertEqual(1, _Updater_WaitHandleState(Stand.Process))
		AssertEqual(-1, UpdaterDoubles_With([[PLC_WaitHandle, (*) => 0xFFFFFFFF]], () => _Updater_WaitHandleState(Stand.Process)))
		AssertFalse(_Updater_ExitIntentStillAuthorized(Owner))
	}
}
Test("updater swap: only a live worker may replace the driver", _TSWE_Authorization)

_TSWE_ExitRetries() {
	Armed := []
	; The test runs each retry itself: a real one, 100 ms later, would come between two steps.
	_TSWE_With(Check, [[TimerArmOneShotMs, (Fn, Ms) => (Armed.Push([Fn, Ms]), true)]])
	Check(Install, Stand, Owner) {
		_Updater_DeferExitIntentRetry()
		AssertEqual(0, Owner["ExitRetryCount"], "the user's own exit is not asked again")
		_Updater_PublishExitIntent(Owner["Id"], Owner)
		Asked := 0, Codes := ""
		Gate(Reason, Code) => (Asked += 1, Codes .= Code, Asked == 1 ? _Updater_DeferExitIntentRetry() : 0, 1)
		OnExit(Gate, -1)
		try {
			AssertEqual(0, Armed.Length)
			SetTimer(() => _Updater_RequestExitForIntent(Owner["Id"]), -1)
			SwapStand_Until(() => Armed.Length == 1, "a refused exit plans another")
			AssertEqual(UPDATER_SWAP_EXIT_RETRY_MS, Armed[1][2])
			SetTimer(Armed[1][1], -1)
			SwapStand_Until(() => Asked == 2, "a refused exit is asked again")
		} finally
			OnExit(Gate, 0)
		AssertEqual("00", Codes, "the driver ends well for its successor")
		AssertEqual(1, Owner["ExitRetryCount"])
		Owner["ExitRetryCount"] := 49
		AssertTrue(_TSWE_Shutdown(Owner["Id"], () => (_Updater_DeferExitIntentRetry(), _Updater_ClearExitInvocation(0))))
		AssertEqual(UPDATER_SWAP_EXIT_RETRY_MS, Armed[2][2], "fifty tries are allowed")
		AssertTrue(_UpdaterSwapOwner is Map)
		Owner["ExitRetryCount"] := 50
		_TSWE_Shutdown(Owner["Id"], _Updater_DeferExitIntentRetry)
		AssertEqual(3, Armed.Length)
		Log := UpdaterLog_Of(Armed[3][1])
		AssertFalse(_UpdaterSwapOwner is Map, "the update is given up")
		AssertContains(Log, "aborted: shutdown refusal gates did not clear inside the bounded retry budget.")
		AssertEqual(1, Stand.Ended.Length)
	}
}
Test("updater swap: a refused exit is asked again fifty times, then given up", _TSWE_ExitRetries)





; ===============================
; ===============================
; ======= 3/ The recovery =======
; ===============================
; ===============================

; The driver already closed its services when the swap fails: it must restart.
_TSWE_Teardown() {
	Reloads := [], Balloons := []
	Reload(BeforeFn, Bundle, RefusedFn) => (Reloads.Push(RefusedFn), Reloads.Length > 1)
	_TSWE_With(Check, [[ReloadPreservingSuspend, Reload],
		[NotifierSend, (Text, Options) => (Balloons.Push(Text . "|" . Options["title"] . "|" . Options["level"]), true)]])
	Check(Install, Stand, Owner) {
		global _UpdaterLifecycleRecoveryPending, _UpdaterBalloon
		AssertFalse(_Updater_CancelExitIntentAfterLifecycleTeardown("test"), "an ordinary exit has no swap to cancel")
		_Updater_PublishExitIntent(Owner["Id"], Owner)
		_UpdaterBalloon := {Owned: true, ShowPending: true}
		; Inside the exit, as the shutdown does: no timer runs before it returns. The
		; notice of the failure would else come first, when no restart is planned yet.
		Log := ""
		AssertTrue(_TSWE_Shutdown(Owner["Id"], () => Log := UpdaterLog_Of(
			() => AssertTrue(_Updater_CancelExitIntentAfterLifecycleTeardown("the last gate refused")))))
		AssertContains(Log, "aborted: the last gate refused.")
		AssertTrue(_UpdaterLifecycleRecoveryPending)
		SwapStand_Until(() => Reloads.Length == 2, "a refused restart is tried again")
		AssertEqual(1, Balloons.Length, "the failure is told once")
		AssertEqual(t("updater.install_error") . "|" . t("updater.title_update") . "|error", Balloons[1])
		AssertFalse(_UpdaterBalloon.Owned, "a click on it offers no update")
		AssertEqual(0, Install.Boxes.Length, "no box holds a half-closed driver")
	}
}
Test("updater swap: a driver whose services are closed restarts after a failed swap", _TSWE_Teardown)

_TSWE_RecoveryDetails() {
	Armed := []
	; The restart itself is due 1 ms later: only its request is wanted here.
	_TSWE_With(Check, [[TimerArmOneShotMs, (Fn, Ms) => (Armed.Push(Fn), true)]])
	Check(Install, Stand, Owner) {
		global _UpdaterLifecycleRecoveryPending, _UpdaterLifecycleRecoveryNoticeShown
		global _UpdaterLifecycleRecoveryNoticeRequested, _UpdaterLifecycleRecoveryAttemptCount
		_UpdaterLifecycleRecoveryPending := false
		AssertFalse(_Updater_AttemptLifecycleRecovery((*) => 0, (*) => 0, (*) => 1), "a running driver does not restart")
		_UpdaterLifecycleRecoveryNoticeShown := true, _UpdaterLifecycleRecoveryNoticeRequested := true
		_UpdaterLifecycleRecoveryAttemptCount := 9
		Armed := []
		_Updater_ScheduleLifecycleRecoveryReload()
		AssertEqual(1, Armed.Length, "the restart is asked for")
		AssertTrue(Armed[1] == _Updater_ShowDeferredSwapFailureNotice)
		AssertFalse(_UpdaterLifecycleRecoveryNoticeShown || _UpdaterLifecycleRecoveryNoticeRequested, "a new recovery starts afresh")
		AssertEqual(0, _UpdaterLifecycleRecoveryAttemptCount)
		_UpdaterLifecycleRecoveryNoticeShown := true, _UpdaterLifecycleRecoveryAttemptCount := 2
		_Updater_ScheduleLifecycleRecoveryReload(true)
		AssertEqual(2, Armed.Length)
		AssertTrue(_UpdaterLifecycleRecoveryNoticeShown && _UpdaterLifecycleRecoveryNoticeRequested)
		AssertEqual(2, _UpdaterLifecycleRecoveryAttemptCount, "a recovery under way keeps its count")
		Raises(*) {
			throw Error("not now")
		}
		Delays := []
		Log := UpdaterLog_Of(() => AssertTrue(_Updater_AttemptLifecycleRecovery(Raises, (Ms) => Delays.Push(Ms), Raises)))
		AssertEqual("[ERROR] [Updater] Lifecycle recovery Reload failed after swap cancellation: not now.`n", Log)
		AssertEqual(750, Delays[1], "the third try waits three times the first")
		Log := UpdaterLog_Of(() => _Updater_AttemptLifecycleRecovery((*) => 0, Raises, (*) => 0))
		AssertEqual("[ERROR] [Updater] Lifecycle recovery retry could not be armed: not now.`n", Log)
		_UpdaterLifecycleRecoveryNoticeShown := false, _UpdaterLifecycleRecoveryNoticeRequested := false
		_UpdaterLifecycleRecoveryAttemptCount := 0
	}
}
Test("updater swap: the restart after a failed swap is retried with growing delays", _TSWE_RecoveryDetails)
