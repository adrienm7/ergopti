; tests/unit/updater/engine/test_recovery_handoff.ahk

; ==============================================================================
; MODULE: Update Recovery Hand-off Tests
; DESCRIPTION:
; What the driver does after an update that failed: it tells the user why, and
; when it runs from the recovery copy it puts the old executable back, retries
; while another program holds the file, then hands over to it without losing a
; pause. The files are real and temporary; no program is started and the exit
; the hand-off asks for is refused.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/scripted_request.ahk
#Include %A_ScriptDir%/support/updater/lifecycle_doubles.ahk

; Runs Fn(Folder) as a driver started from a recovery copy: every global of the
; recovery is the test's own, and no timer of it survives. A refused exit is asked
; again by a timer, which on a busy host falls between two steps: it is refused too.
_TRHO_With(Fn) {
	global _UpdaterRecoveryPublishTarget, _UpdaterRecoveryPublishStage, _UpdaterRecoveryClaimPath
	global _UpdaterRecoveryCleanupPath, _UpdaterRecoveryPublishAttemptCount, _UpdaterRecoveryCleanupAttemptCount
	global _UpdaterRecoveryHandoffPending, _UpdaterRecoveryExitInvocation, _UpdaterRecoverySuspendPrepared
	global _UpdaterInheritedBootReadyName, _UpdaterInheritedSwapFailure, _UpdaterInheritedSwapFailurePath
	SavedTarget := _UpdaterRecoveryPublishTarget
	Reset() {
		_UpdaterRecoveryPublishStage := "", _UpdaterRecoveryClaimPath := "", _UpdaterRecoveryCleanupPath := ""
		_UpdaterRecoveryPublishAttemptCount := 0, _UpdaterRecoveryCleanupAttemptCount := 0
		_UpdaterRecoveryHandoffPending := false, _UpdaterRecoveryExitInvocation := false
		_UpdaterRecoverySuspendPrepared := false, _UpdaterInheritedBootReadyName := ""
		_UpdaterInheritedSwapFailure := "", _UpdaterInheritedSwapFailurePath := ""
	}
	Reset()
	_UpdaterRecoveryPublishTarget := ""
	Refuse(*) => 1
	OnExit(Refuse, -1)
	try
		_TRIN_InFolder(Fn)
	finally {
		OnExit(Refuse, 0)
		for Callback in [_Updater_RecoveryRepublishPoll, _Updater_RecoveryCleanupPoll, _Updater_RequestRecoveryHandoffExit,
			_Updater_SurfaceInheritedSwapFailure]
			SetTimer(Callback, 0)
		Reset()
		_UpdaterRecoveryPublishTarget := SavedTarget
		_SuspendHandoffCancelMarker(_SuspendMarkerPath())
	}
}

; Waits until Condition holds; a timer of the recovery decides when.
_TRHO_Until(Condition, Message) {
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	while !Condition() && A_TickCount < Deadline
		Sleep(10)
	AssertTrue(Condition(), Message)
}

; A file as long as the running script, which a recovery copy must equal.
_TRHO_CopyOfDriver(Path) {
	File := FileOpen(Path, "w", "UTF-8-RAW")
	File.Length := FileGetSize(A_ScriptFullPath)
	File.Close()
}





; ===================================
; ===================================
; ======= 1/ Telling the user =======
; ===================================
; ===================================

_TRHO_FailureNotice() {
	_TRHO_With(Check)
	Check(Folder) {
		global _UpdaterInheritedSwapFailure, _UpdaterInheritedSwapFailurePath
		Shown := []
		TestMsgBoxResponder((Text, Title, Options) => (Shown.Push([Text, Title, Options]), "OK"))
		try {
			AssertFalse(_Updater_ArmInheritedSwapFailureNotice(), "nothing failed, nothing to say")
			AssertFalse(_Updater_SurfaceInheritedSwapFailure())
			AssertEqual(0, Shown.Length)
			Receipt := Folder . "\receipt"
			FileAppend("x", Receipt)
			_UpdaterInheritedSwapFailure := "SWAP_ERROR:locked", _UpdaterInheritedSwapFailurePath := Receipt
			AssertTrue(_Updater_ArmInheritedSwapFailureNotice())
			_TRHO_Until(() => _UpdaterInheritedSwapFailurePath == "", "the notice never came")
			AssertEqual(1, Shown.Length, "the failure is told once")
			AssertEqual(t("updater.install_error") . "`n`nSWAP_ERROR:locked", Shown[1][1])
			AssertContains(Shown[1][2], t("updater.window_title"))
			AssertEqual("Icon!", Shown[1][3])
			AssertEqual("", _UpdaterInheritedSwapFailure)
			AssertEqual("", FileExist(Receipt), "a told receipt is not told again at the next start")
			AssertFalse(_Updater_SurfaceInheritedSwapFailure())
			_UpdaterInheritedSwapFailure := "SWAP_ERROR:locked"
			AssertTrue(_Updater_SurfaceInheritedSwapFailure(), "a failure without a file is told too")
		} finally
			TestMsgBoxResponder("")
	}
}
Test("updater recovery: a swap that failed is told once at the next start", _TRHO_FailureNotice)

_TRHO_NoticeKept() {
	_TRHO_With(Check)
	Check(Folder) {
		global _UpdaterInheritedSwapFailure, _UpdaterInheritedSwapFailurePath
		Receipt := Folder . "\receipt"
		FileAppend("x", Receipt)
		Held := FileOpen(Receipt, "r -d")
		try {
			_UpdaterInheritedSwapFailure := "SWAP_ERROR:locked", _UpdaterInheritedSwapFailurePath := Receipt
			Log := UpdaterLog_Of(() => AssertFalse(_Updater_SurfaceInheritedSwapFailure()))
			AssertContains(Log, "[ERROR] [Updater] Previous executable replacement failed after shutdown: SWAP_ERROR:locked.`n")
			AssertContains(Log, "[ERROR] [Updater] Could not surface the inherited swap failure: ")
			AssertContains(Log, "could not be deleted")
			AssertEqual("SWAP_ERROR:locked", _UpdaterInheritedSwapFailure, "a receipt still there is still pending")
		} finally
			Held.Close()
	}
}
Test("updater recovery: a failure receipt that stays is logged", _TRHO_NoticeKept)

_TRHO_BootReady() {
	_TRHO_With(Check)
	Check(Folder) {
		global _UpdaterInheritedBootReadyName
		AssertEqual("", UpdaterLog_Of(_Updater_SignalInheritedBootReady), "no worker waits after an ordinary start")
		Name := _TRIN_EventStem(Identifiers.App.EXE) . Format("{:032}", A_TickCount)
		_UpdaterInheritedBootReadyName := Name
		Log := UpdaterLog_Of(_Updater_SignalInheritedBootReady)
		AssertEqual("[ERROR] [Updater] Inherited boot-ready event could not be signaled.`n", Log)
		AssertEqual(Name, _UpdaterInheritedBootReadyName, "a worker that was not told is still to be told")
		Event := PLC_CreateNamedManualResetEvent(Name)
		try {
			_Updater_ArmRecoveryMaintenanceAfterReady()
			AssertEqual(0, PLC_WaitHandle(Event, 0), "the swap worker learns that the new version started")
			AssertEqual("", _UpdaterInheritedBootReadyName)
		} finally
			PLC_CloseNativeHandle(Event)
	}
}
Test("updater recovery: a started driver tells the swap worker once", _TRHO_BootReady)





; ===========================================
; ===========================================
; ======= 2/ Putting the old one back =======
; ===========================================
; ===========================================

_TRHO_Delays() {
	AssertEqual(250, _Updater_RecoveryRetryDelay(1))
	AssertEqual(500, _Updater_RecoveryRetryDelay(2))
	AssertEqual(5000, _Updater_RecoveryRetryDelay(20))
	AssertEqual(5000, _Updater_RecoveryRetryDelay(21), "a held file is tried again every five seconds at least")
}
Test("updater recovery: retries slow down to five seconds", _TRHO_Delays)

_TRHO_PublishInputs() {
	_TRHO_With(Check)
	Check(Folder) {
		Stage := Folder . "\stage.exe", Target := Folder . "\App.exe"
		Refusal(StagePath, TargetPath, Size) {
			try _Updater_RepublishRecoveryExecutable(StagePath, TargetPath, Size)
			catch as Failure
				return Failure.Message
			return ""
		}
		FileAppend("", Stage), FileAppend("new", Target)
		AssertContains(Refusal(Stage, Target, 0), "authorized", "an empty copy never replaces an executable")
		AssertContains(Refusal("", Target, 3), "authorized")
		AssertContains(Refusal(Stage, "", 3), "authorized")
		AssertContains(Refusal(Stage, Target, 3), "size", "a copy cut short is refused")
		AssertEqual("new", FileRead(Target))
		FileAppend("old", Stage)
		AssertContains(Refusal(Stage, Folder . "\absent\App.exe", 3), "failed")
		AssertEqual("", Refusal(Stage, Target, 3))
		AssertEqual("old", FileRead(Target))
		FileAppend("1", Stage)
		AssertEqual("", Refusal(Stage, Target, 1), "a size is any number of bytes")
	}
}
Test("updater recovery: only a complete copy replaces the executable", _TRHO_PublishInputs)

_TRHO_PublishRetries() {
	_TRHO_With(Check)
	Check(Folder) {
		global _UpdaterRecoveryPublishTarget, _UpdaterRecoveryPublishStage, _UpdaterRecoveryPublishAttemptCount
		global _UpdaterRecoveryHandoffPending
		AssertEqual("", UpdaterLog_Of(_Updater_RecoveryRepublishPoll), "an ordinary driver restores nothing")
		Target := Folder . "\App.exe"
		_UpdaterRecoveryPublishTarget := Target, _UpdaterRecoveryPublishStage := Folder . "\stage.exe"
		Log := UpdaterLog_Of(_Updater_RecoveryRepublishPoll)
		AssertContains(Log, "[WARNING] [Updater] Recovery republish attempt 1 failed; retrying in 250 ms: ")
		AssertFalse(_UpdaterRecoveryHandoffPending)
		SetTimer(_Updater_RecoveryRepublishPoll, 0)
		_Updater_ArmRecoveryMaintenanceAfterReady()
		_TRHO_Until(() => _UpdaterRecoveryPublishAttemptCount >= 2, "a started recovery copy tries on its own")
		_TRHO_Until(() => _UpdaterRecoveryPublishAttemptCount >= 3, "a failed attempt is followed by another")
		SetTimer(_Updater_RecoveryRepublishPoll, 0)
		_TRHO_CopyOfDriver(_UpdaterRecoveryPublishStage)
		Text := ""
		; The exit asked for ends this thread: its words are kept as they are said.
		Asked := UpdaterExit_Asked(() => UpdaterDoubles_With([[LoggerInfo, (Module, Words, Values*) => Text := Format(Words, Values*)]],
			_Updater_RecoveryRepublishPoll))
		AssertEqual(1, Asked, "the restored executable takes over")
		AssertEqual("Recovery driver atomically republished canonical executable '" . Target . "'.", Text)
		AssertTrue(_UpdaterRecoveryHandoffPending)
		AssertEqual(0, _UpdaterRecoveryPublishAttemptCount)
		AssertEqual(FileGetSize(A_ScriptFullPath), FileGetSize(Target))
		AssertEqual("", FileExist(_UpdaterRecoveryPublishStage))
		; The refused exit is asked again: that one is not this call's.
		SetTimer(_Updater_RequestRecoveryHandoffExit, 0)
		AssertEqual(0, UpdaterExit_Asked(_Updater_RecoveryRepublishPoll), "a restored executable is not restored again")
	}
}
Test("updater recovery: the old executable is restored as soon as it is free", _TRHO_PublishRetries)

_TRHO_Cleanup() {
	_TRHO_With(Check)
	Check(Folder) {
		global _UpdaterRecoveryCleanupPath, _UpdaterRecoveryCleanupAttemptCount
		Current := Folder . "\App.exe"
		Copy := Current . ".0123456789abcdef0123456789abcdef.recovery.exe"
		FileAppend("old", Copy), FileAppend("claim", Copy . ".claim")
		Clean := () => _Updater_RecoveryCleanupPoll(Current)
		AssertEqual("", UpdaterLog_Of(Clean), "nothing was left behind")
		AssertTrue(FileExist(Copy) != "")
		for Name in [".claim", ""] {
			_UpdaterRecoveryCleanupPath := Copy, _UpdaterRecoveryCleanupAttemptCount := 0
			Held := FileOpen(Copy . Name, "r -d")
			try {
				Log := UpdaterLog_Of(Clean)
				AssertContains(Log, "[WARNING] [Updater] Recovery cleanup attempt 1 failed; retrying in 250 ms: Recovery "
					. (Name == "" ? "executable" : "claim"))
				AssertEqual(Copy, _UpdaterRecoveryCleanupPath, "a held copy is still to be deleted")
			} finally
				Held.Close()
			_TRHO_Until(() => _UpdaterRecoveryCleanupPath == "", "the deletion is tried again once the file is free")
			AssertEqual("", FileExist(Copy) . FileExist(Copy . ".claim"))
			AssertEqual(0, _UpdaterRecoveryCleanupAttemptCount)
			FileAppend("old", Copy), FileAppend("claim", Copy . ".claim")
		}
		_UpdaterRecoveryCleanupPath := Copy
		AssertEqual("[INFO] [Updater] Retired rollback recovery executable after canonical driver reached ready.`n", UpdaterLog_Of(Clean))
		FileAppend("text", Folder . "\notes.txt")
		_UpdaterRecoveryCleanupPath := Folder . "\notes.txt"
		_Updater_ArmRecoveryMaintenanceAfterReady()
		_TRHO_Until(() => _UpdaterRecoveryCleanupPath == "", "the cleanup runs shortly after the start")
		AssertTrue(FileExist(Folder . "\notes.txt") != "", "another file is never deleted")
	}
}
Test("updater recovery: the recovery copy is deleted once the driver runs", _TRHO_Cleanup)
