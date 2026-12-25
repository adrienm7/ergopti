; tests/unit/updater/engine/test_download_ends.ahk

; ==============================================================================
; MODULE: Download End Tests
; DESCRIPTION:
; What is left once a download has ended, whoever ended it: its watch stops, the
; tray is redrawn, a failure offered for retry is withdrawn, and the clean-up of
; one download lets no other begin.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\test_download_completion.ahk

; Runs Fn and says how often the tray was asked to redraw.
_TDEN_Redraws(Fn) {
	Count := 0
	UpdaterDoubles_With([[_Updater_RebuildMenuSoon, (*) => Count += 1]], Fn)
	return Count
}

_TDEN_Cancelled() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterDownloadProgressPresenter, _UpdaterManagedFailureOwner, _UpdaterPendingManualPauseNoticeCount
		_TDCO_Started(Install)
		AssertEqual(1, _TDEN_Redraws(() => AssertEqual(true, _UpdaterDownloadProgressPresenter.OnCancel.Call())),
			"the tray row offers the update again")
		_TDCO_Free("a Cancel from the window")
		Worker := _TDCO_Started(Install)
		AssertEqual(1, _TDEN_Redraws(() => AssertEqual(true, _Updater_QuiesceSelfUpdateForSuspend())), "so it does during a pause")
		AssertTrue(Worker.Ended > 0, "a pause ends the download")
		AssertEqual(1, _UpdaterPendingManualPauseNoticeCount, "and says so when it is over")
		_TDCO_Free("a pause")
		_UpdaterPendingManualPauseNoticeCount := 0
		_TDCO_Started(Install)
		_UpdaterManagedFailureOwner := Failed := Map("retired", false)
		AssertEqual(1, _TDEN_Redraws(() => AssertEqual(true, _Updater_CancelSelfUpdateTransaction("test"))))
		AssertEqual(0, _UpdaterPendingManualPauseNoticeCount, "no pause, no notice of one")
		AssertEqual(0, _UpdaterManagedFailureOwner, "a cancelled update offers no retry")
		AssertTrue(Failed["retired"])
	}
}
Test("updater download end: every cancellation redraws the tray and offers no retry", _TDEN_Cancelled)

_TDEN_Redraw() {
	Set := []
	UpdaterDoubles_With([[SetTimer, (Fn, Period) => Set.Push([Fn, Period])]], _Updater_RebuildMenuSoon)
	AssertEqual(1, Set.Length)
	AssertEqual(ObjPtr(_Updater_RebuildMenu), ObjPtr(Set[1][1]))
	AssertTrue(Set[1][2] < 0, "the tray is redrawn once, not for ever")
}
Test("updater download end: the tray is redrawn once", _TDEN_Redraw)

_TDEN_Late() {
	Balloons := []
	UpdaterInstall_With(Check, [[NotifierSend, (Text, Options) => (Balloons.Push(Text), true)]])
	Check(Install) {
		Worker := _TDCO_Started(Install)
		AssertEqual(1, _TDEN_Redraws(() => UpdaterDoubles_With([[TickExpired64, (*) => true]], () => Worker.OnDone.Call(0, "READY", ""))),
			"a download that took too long leaves the tray as before")
		AssertEqual(1, Balloons.Length)
		_TDCO_Free("a download that ends after its deadline")
	}
}
Test("updater download end: a file that comes too late is not installed", _TDEN_Late)

_TDEN_WatchStops() {
	SwapStand_With(Check)
	Check(Install, Stand) {
		Worker := _TDCO_Started(Install), Set := []
		UpdaterDoubles_With([[TimerSetCallback, (Fn, Period) => Set.Push([Fn, Period])]], () => Worker.OnDone.Call(0, "READY", ""))
		Stopped := 0
		for Timer in Set
			Stopped += Timer[1] == _Updater_MonitorStagingWorker && Timer[2] == 0
		AssertEqual(1, Stopped, "the deadline of the download does not end the swap")
		AssertTrue(_Updater_CancelSelfUpdateTransaction("test", false))
	}
}
Test("updater download end: a finished download is no longer watched", _TDEN_WatchStops)

_TDEN_OtherFiles() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterDownloadArtifacts, _UpdaterSelfUpdateEpoch, _UpdaterDownloadInProgress
		_TDCO_Started(Install)
		Epoch := _UpdaterSelfUpdateEpoch, Files := _UpdaterDownloadArtifacts
		AssertEqual(ObjPtr(Files.StagingRetirement), ObjPtr(_Updater_RetainVerifiedStagingArtifacts(Epoch)))
		AssertEqual("", _Updater_RetainVerifiedStagingArtifacts(Epoch - 1), "an older download gets none of its files")
		_Updater_CancelSelfUpdateTransaction("test", false)
		_UpdaterDownloadInProgress := true, _UpdaterDownloadArtifacts := {}
		AssertEqual("", _Updater_RetainVerifiedStagingArtifacts(_UpdaterSelfUpdateEpoch), "a download without files has none to give")
		AssertEqual("", _Updater_AcquireStagingArtifacts(_UpdaterSelfUpdateEpoch - 1))
		AssertEqual(0, ObjOwnPropCount(_UpdaterDownloadArtifacts), "and gets none from an older one")
	}
}
Test("updater download end: a download hands over its own files only", _TDEN_OtherFiles)

; The worker's own reason is told, whatever became of its files.
_TDEN_WorkerReason() {
	UpdaterInstall_With(Check, [[_Updater_RetainVerifiedStagingArtifacts, (*) => 0]])
	Check(Install) {
		Report := '{"schema_version":1,"state":"failed","operation":"download","reason":"verify","receipt":{}}'
		for Ended in [[1, Report], [0, Report], [1, "READY"]] {
			_TDCO_Started(Install).OnDone.Call(Ended[1], Ended[2], "")
			Wanted := Ended[2] == Report ? StrReplace(t("changelog_window.install_error_verify"), "{tag}", "v9.9.9")
				: t("updater.install_error_download")
			AssertEqual(Wanted . "|Icon!", _TDCO_Told(Install))
			_TDCO_Free("a worker that failed")
		}
	}
}
Test("updater download end: the worker's own reason is the one told", _TDEN_WorkerReason)

_TDEN_CancelledInside() {
	SwapStand_With(Check)
	Check(Install, Stand) {
		Cancel(*) => _Updater_CancelSelfUpdateTransaction("test cancel", false)
		Inside(Double, Announced) {
			Worker := _TDCO_Started(Install)
			Log := UpdaterLog_Of(() => UpdaterDoubles_With([Double], () => Worker.OnDone.Call(0, "READY", "")))
			AssertEqual(Announced, InStr(Log, "[SUCCESS]") > 0, "a cancelled file is not announced")
			AssertFalse(InStr(Log, "Could not"), "nor tried")
			AssertEqual(0, Install.Boxes.Length, "a cancellation is no failure")
			_TDCO_Free("a cancellation inside the completion")
		}
		Inside([_Updater_RetainVerifiedStagingArtifacts, (*) => {Validate: (*) => (Cancel(), true)}], false)
		Inside([_Updater_StartSwapTransaction, (*) => (Cancel(), false)], true)
		AssertEqual(0, Stand.Created)
	}
}
Test("updater download end: a cancelled file is neither announced nor installed", _TDEN_CancelledInside)

_TDEN_OneEnd() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterDownloadWorker, _UpdaterSelfUpdateEpoch
		_TDCO_Started(Install)
		Seen := {Calls: 0}
		Meanwhile(Args*) {
			_Updater_RetireCurlCaptureArtifacts.DeleteProp("Call")
			Seen.Calls += 1
			Seen.Second := _Updater_EndDownloadTransaction()
			Seen.Next := _TIAD_Try(Install, UpdaterInstall_Release(), true)
			return _Updater_RetireCurlCaptureArtifacts(Args*)
		}
		UpdaterDoubles_With([[_Updater_RetireCurlCaptureArtifacts, Meanwhile]],
			() => AssertEqual(true, _Updater_EndDownloadTransaction(_UpdaterSelfUpdateEpoch)))
		AssertEqual(1, Seen.Calls)
		AssertEqual(false, Seen.Second, "one download ends once")
		AssertEqual("failed|changelog_window.install_error_busy", Seen.Next, "the next one waits for its files to be gone")
		_UpdaterDownloadWorker := 0
		_TDCO_Free("the end of a download")
	}
}
Test("updater download end: no install begins while the files of the last one go", _TDEN_OneEnd)
