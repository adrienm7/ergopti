; tests/unit/updater/engine/test_recovery_exit.ahk

; ==============================================================================
; MODULE: Update Recovery Exit Tests
; DESCRIPTION:
; The end of a recovery: the driver running from the recovery copy leaves only
; once the old executable is back, starts it as its last act, and carries a
; pause over to it. A refused exit is asked again, and an exit the user asked
; for is never turned into a restart.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\lifecycle_doubles.ahk





; ======================================
; ======================================
; ======= 1/ Asking for the exit =======
; ======================================
; ======================================

_TREX_AsksUntilAccepted() {
	_TRHO_With(Check)
	Check(Folder) {
		global _UpdaterRecoveryHandoffPending, _UpdaterRecoveryExitInvocation, UpdaterExit_Asker
		AssertEqual(0, UpdaterExit_Asked(_Updater_RequestRecoveryHandoffExit), "nothing to hand over, no exit")
		_Updater_RequestRecoveryHandoffExit()
		AssertEqual(0, A_IsCritical, "and the keyboard is not held")
		_UpdaterRecoveryHandoffPending := true, UpdaterExit_Asker := ""
		Refuse(Reason, Code) => (Asked.Push(_UpdaterRecoveryExitInvocation), Codes.Push(Code), 1)
		Asked := [], Codes := []
		OnExit(Refuse, -1)
		try {
			SetTimer(_Updater_RecoveryReadySignalPoll, -1)
			_TRHO_Until(() => Asked.Length == 2, "a refused exit is asked again")
			AssertTrue(Asked[1], "the shutdown knows whose exit it is")
			AssertEqual("0 0", Codes[1] . " " . Codes[2], "the recovery ends well")
			AssertFalse(_UpdaterRecoveryExitInvocation, "a refused exit leaves no trace for the user's own exit")
			AssertContains(UpdaterExit_Asker, "recovery")
		} finally {
			_UpdaterRecoveryHandoffPending := false
			SetTimer(_Updater_RequestRecoveryHandoffExit, 0)
			OnExit(Refuse, 0)
		}
	}
}
Test("updater recovery: the exit to the restored driver is asked until accepted", _TREX_AsksUntilAccepted)

_TREX_Gates() {
	_TRHO_With(Check)
	Check(Folder) {
		global _UpdaterRecoveryPublishTarget, _UpdaterRecoveryHandoffPending, _UpdaterRecoveryPublishAttemptCount
		global _UpdaterRecoveryExitInvocation
		AssertTrue(_Updater_RecoveryMayEnterTerminalShutdown(), "an ordinary driver may always exit")
		_UpdaterRecoveryPublishTarget := Folder . "\App.exe"
		AssertFalse(_Updater_RecoveryMayEnterTerminalShutdown(), "the only complete driver does not leave")
		_TRHO_Until(() => _UpdaterRecoveryPublishAttemptCount == 1, "and tries at once to restore the other")
		SetTimer(_Updater_RecoveryRepublishPoll, 0)
		_UpdaterRecoveryHandoffPending := true
		AssertTrue(_Updater_RecoveryMayEnterTerminalShutdown())
		AssertFalse(_Updater_DeferRecoveryHandoffRetry(), "an exit the user asked for is not asked again")
		_UpdaterRecoveryExitInvocation := true
		Asked := 0
		Refuse(*) => (Asked += 1, 1)
		OnExit(Refuse, -1)
		try {
			AssertTrue(_Updater_DeferRecoveryHandoffRetry())
			_TRHO_Until(() => Asked == 1, "the recovery's own exit is asked again")
		} finally {
			_UpdaterRecoveryHandoffPending := false
			SetTimer(_Updater_RequestRecoveryHandoffExit, 0)
			OnExit(Refuse, 0)
		}
	}
}
Test("updater recovery: the recovery copy leaves only once the driver is restored", _TREX_Gates)





; ====================================
; ====================================
; ======= 2/ Keeping the pause =======
; ====================================
; ====================================

; Runs Fn while the driver is paused.
_TREX_Paused(Fn) {
	Suspend(1)
	try
		Fn()
	finally
		Suspend(0)
}

_TREX_Pause() {
	_TRHO_With(Check)
	Check(Folder) {
		global _UpdaterRecoverySuspendPrepared, _PathsFile, _UpdaterRecoveryHandoffPending
		Pending := _SuspendMarkerPath() . ".pending"
		_TREX_Paused(() => AssertTrue(_Updater_PrepareRecoverySuspendHandoff()))
		AssertTrue(_UpdaterRecoverySuspendPrepared)
		AssertTrue(FileExist(Pending) != "", "the pause is written down before the exit")
		AssertTrue(_Updater_PrepareRecoverySuspendHandoff(), "a resumed driver forgets the pause")
		AssertFalse(_UpdaterRecoverySuspendPrepared)
		AssertEqual("", FileExist(Pending))
		Saved := _PathsFile
		try {
			for Unwritable in ["", Folder . "\absent\paths.toml"] {
				_PathsFile := Unwritable
				Log := UpdaterLog_Of(() => _TREX_Paused(() => AssertFalse(_Updater_PrepareRecoverySuspendHandoff())))
				AssertEqual("[ERROR] [Updater] Recovery handoff refused because suspended state could not be published.`n", Log)
				AssertFalse(_UpdaterRecoverySuspendPrepared)
			}
			; A pause that cannot be carried over holds the exit back, and it is tried again.
			_UpdaterRecoveryHandoffPending := true
			_TREX_Paused(() => AssertEqual(0, UpdaterExit_Asked(_Updater_RequestRecoveryHandoffExit)))
			_PathsFile := Saved
			Asked := UpdaterExit_Asked(() => Sleep(2 * UPDATER_RECOVERY_HANDOFF_RETRY_MS))
			AssertTrue(Asked >= 1, "the exit is asked again once the pause is over")
		} finally {
			_PathsFile := Saved
			_UpdaterRecoveryHandoffPending := false
		}
	}
}

_TREX_Handover() {
	_TRHO_With(Check)
	Check(Folder) {
		global _UpdaterRecoveryPublishTarget, _UpdaterRecoveryHandoffPending, _UpdaterRecoveryExitInvocation
		global _UpdaterRecoveryClaimPath, _UpdaterInheritedBootReadyName, _UpdaterRecoverySuspendPrepared
		Runs := []
		Start(Command, Dir := unset, Options := "") {
			Runs.Push({Command: Command, Options: Options, Copy: EnvGet("ERGOPTI_UPDATER_RECOVERY_CLEANUP"),
				Event: EnvGet("ERGOPTI_UPDATER_BOOT_READY")})
		}
		Finish(Expected) {
			Log := UpdaterLog_Of(() => AssertEqual(Expected, UpdaterDoubles_With([[Run, Start]], _Updater_CompleteRecoveryHandoffOnExit)))
			return Log
		}
		Target := Folder . "\App.exe"
		try {
			AssertEqual("", Finish(true), "an ordinary exit starts nothing")
			_UpdaterRecoveryExitInvocation := true
			AssertEqual("", Finish(false), "nothing was restored")
			_UpdaterRecoveryHandoffPending := true
			AssertEqual("", Finish(false), "no executable was named")
			_UpdaterRecoveryPublishTarget := Target, _UpdaterRecoveryHandoffPending := false
			AssertEqual("", Finish(false), "the executable is not back yet")
			_UpdaterRecoveryHandoffPending := true
			AssertContains(Finish(false), "[ERROR] [Updater] Recovery handoff could not launch canonical driver: Canonical recovery target disappeared")
			FileAppend("short", Target)
			AssertContains(Finish(false), "Canonical recovery target changed size")
			AssertEqual(0, Runs.Length)
			_TRHO_CopyOfDriver(Target)
			_UpdaterRecoveryClaimPath := Folder . "\claim", _UpdaterInheritedBootReadyName := "event"
			FileAppend("claim", _UpdaterRecoveryClaimPath)
			AssertEqual("[INFO] [Updater] Recovery handoff launched canonical driver after every shutdown refusal gate.`n", Finish(true))
			AssertEqual(1, Runs.Length)
			AssertEqual('"' . Target . '"', Runs[1].Command)
			AssertEqual("Hide", Runs[1].Options)
			AssertEqual(A_ScriptFullPath, Runs[1].Copy, "the restored driver deletes this copy")
			AssertEqual("event", Runs[1].Event, "and tells the swap worker it runs")
			AssertEqual("", FileExist(_UpdaterRecoveryClaimPath), "the claim ends with the recovery")
			_UpdaterRecoveryClaimPath := ""
			EnvSet("ERGOPTI_UPDATER_BOOT_READY", ""), _UpdaterInheritedBootReadyName := ""
			Marker := _SuspendMarkerPath()
			_TREX_Paused(_Updater_PrepareRecoverySuspendHandoff)
			Finish(true)
			AssertEqual("", Runs[2].Event)
			AssertTrue(FileExist(Marker) != "", "the restored driver starts paused")
			AssertFalse(_UpdaterRecoverySuspendPrepared)
			FileDelete(Marker)
			_UpdaterRecoverySuspendPrepared := true, _UpdaterInheritedBootReadyName := "event"
			AssertContains(Finish(false), "Suspended recovery intent could not reach terminal publication")
			AssertEqual("", EnvGet("ERGOPTI_UPDATER_RECOVERY_CLEANUP") . EnvGet("ERGOPTI_UPDATER_BOOT_READY"),
				"a hand-over that failed leaves nothing to the next program")
		} finally {
			EnvSet("ERGOPTI_UPDATER_RECOVERY_CLEANUP", ""), EnvSet("ERGOPTI_UPDATER_BOOT_READY", "")
			if FileExist(_SuspendMarkerPath())
				FileDelete(_SuspendMarkerPath())
		}
	}
}
Test("updater recovery: a pause crosses the hand-over or holds it back", _TREX_Pause)
Test("updater recovery: the restored driver is started as the last act", _TREX_Handover)
