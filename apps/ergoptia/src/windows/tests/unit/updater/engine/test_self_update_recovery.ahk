; tests/unit/updater/engine/test_self_update_recovery.ahk

; ==============================================================================
; MODULE: Recovery Step Tests
; DESCRIPTION:
; What each step of a recovery answers, and that an ordinary driver, which has
; nothing to recover, asks nothing of the system. A recovery the boot admitted is
; kept when the updater loads after it.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\test_recovery_exit.ahk
#Include %A_LineFile%\..\test_recovery_handoff.ahk

_TSUR_Answers() {
	_TRHO_With(Check)
	Check(Folder) {
		global _UpdaterInheritedBootReadyName
		AssertEqual(true, _Updater_SignalInheritedBootReady(), "no worker waits, nothing is owed")
		_UpdaterInheritedBootReadyName := "event"
		Said := (Answer) => UpdaterDoubles_With([[PLC_SignalNamedEvent, (*) => Answer]], _Updater_SignalInheritedBootReady)
		UpdaterLog_Of(() => AssertEqual(false, Said(false), "a worker that was not told"))
		AssertEqual(true, Said(true))
		Stage := Folder . "\stage.exe", Target := Folder . "\App.exe"
		FileAppend("old", Stage)
		AssertEqual(true, _Updater_RepublishRecoveryExecutable(Stage, Target, 3), "the old executable is back")
		AssertEqual("old", FileRead(Target))
	}
}
Test("updater recovery step: each step says whether it was done", _TSUR_Answers)

; Runs Fn and says how often each named step was asked.
_TSUR_Asked(Function, Answer, Fn) {
	Asked := []
	Note(Arguments*) {
		Asked.Push(Arguments.Length ? Arguments[1] : "")
		return Answer
	}
	UpdaterDoubles_With([[Function, Note]], Fn)
	return Asked
}

_TSUR_Ordinary() {
	_TRHO_With(Check)
	Check(Folder) {
		global _PathsFile
		AssertEqual(0, _TSUR_Asked(TimerArmOneShotMs, true, _Updater_ArmRecoveryMaintenanceAfterReady).Length, "nothing to restore or delete, no timer")
		Saved := _PathsFile, Kept := "unset"
		Suspend(1)
		try {
			_PathsFile := ""
			UpdaterLog_Of(() => Kept := _TSUR_Asked(_SuspendHandoffPrepareMarker, true, () => AssertEqual(false, _Updater_PrepareRecoverySuspendHandoff())))
		} finally {
			_PathsFile := Saved
			Suspend(0)
		}
		AssertEqual(0, Kept.Length, "a pause without a place is not written anywhere")
	}
}
Test("updater recovery step: an ordinary driver asks nothing", _TSUR_Ordinary)

; Only what is known is told to the restored driver, and only a claim is deleted.
_TSUR_Handover() {
	_TRHO_With(Check)
	Check(Folder) {
		global _UpdaterRecoveryPublishTarget, _UpdaterRecoveryHandoffPending, _UpdaterRecoveryExitInvocation
		_UpdaterRecoveryPublishTarget := Folder . "\App.exe"
		_UpdaterRecoveryHandoffPending := true, _UpdaterRecoveryExitInvocation := true
		_TRHO_CopyOfDriver(_UpdaterRecoveryPublishTarget)
		Started := 0, Named := 0
		Finish() => UpdaterLog_Of(() => UpdaterDoubles_With([[Run, (*) => Started += 1]],
			() => Named := _TSUR_Asked(EnvSet, "", () => AssertEqual(true, _Updater_CompleteRecoveryHandoffOnExit()))))
		Deleted := _TSUR_Asked(FSDelete, true, Finish)
		AssertEqual("1 1 0", Started . " " . Named.Length . " " . Deleted.Length, "no worker waits and no claim was left")
		AssertEqual("ERGOPTI_UPDATER_RECOVERY_CLEANUP", Named[1])
	}
}
Test("updater recovery step: the restored driver is told only what is known", _TSUR_Handover)

; The entry reads the recovery's claim before it loads the updater. A script that
; does the same runs in a process of its own: here the updater is already loaded.
_TSUR_KeptByTheBoot() {
	global TEST_NATIVE_SETTLE_TIMEOUT_MS
	Folder := A_Temp . "\self_update_boot_" . ProcessExist() . "_" . A_TickCount
	DirCreate(Folder)
	Source := _DriverProductionFileForSymbol("_Updater_CompleteRecoveryHandoffOnExit")
	Loaded(Before) {
		Script := Folder . "\boot.ahk", Report := Folder . "\report.txt"
		for Path in [Script, Report]
			if FileExist(Path)
				FileDelete(Path)
		FileAppend("#Requires AutoHotkey v2.0`n#Warn All, Off`n" . Before . "`n#Include " . Source
			. "`nFileAppend('target=' . _UpdaterRecoveryPublishTarget, '" . Report . "')`nExitApp(0)`n", Script, "UTF-8")
		Run('"' . A_AhkPath . '" /ErrorStdOut "' . Script . '"', , "Hide", &Child)
		if ProcessWaitClose(Child, TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000) {
			ProcessClose(Child)
			throw Error("the script did not end")
		}
		return FileExist(Report) ? FileRead(Report) : "no report"
	}
	try {
		AssertEqual("target=C:\kept\App.exe", Loaded("global _UpdaterRecoveryPublishTarget := 'C:\kept\App.exe'"),
			"the executable to restore is still known")
		AssertEqual("target=", Loaded(""), "an ordinary driver has none")
	} finally
		DirDelete(Folder, true)
}
Test("updater recovery step: loading the updater keeps the recovery the boot admitted", _TSUR_KeptByTheBoot)
