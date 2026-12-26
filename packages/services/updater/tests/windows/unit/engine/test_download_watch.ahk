; tests/unit/updater/engine/test_download_watch.ahk

; ==============================================================================
; MODULE: Update Download Watch Tests
; DESCRIPTION:
; What happens around a download that runs: its percentage reaches the window
; from the first byte, a Cancel clicked too late touches nothing, the tray is
; redrawn when it starts and nothing keeps watching once it has ended.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\test_download_completion.ahk
#Include %A_LineFile%\..\test_install_deadlines.ahk

_TDWA_Percentages() {
	AssertEqual("99 99 90", _Updater_DownloadProgressPercent(1, 1) . " " . _Updater_DownloadProgressPercent(100, 101) . " "
		. _Updater_DownloadProgressPercent(10, 11), "whole percents, never 100 before the file is verified")
	_TUDP_With(Check)
	Check(Window) {
		global _UpdaterDownloadArtifacts, _UpdaterSelfUpdateEpoch
		_UpdaterSelfUpdateEpoch := 5
		Window.DefineProp("Done", {Call: (This, Succeeded, Message) => Window.Calls.Push("done:" . Message)})
		Capture := _UpdaterTestProgressCapture()
		_UpdaterDownloadArtifacts := {CurlCapture: Capture, AuthenticatedSize: 1000}
		for Bytes in [1, 10] {
			AssertEqual("", UpdaterLog_Of(() => AssertTrue(_Updater_ShowDownloadProgress("v9.9.9", 5))), "a window that opens says nothing")
			Capture.Bytes := Bytes
			AssertTrue(_Updater_PublishDownloadProgress(), Bytes . " bytes are progress")
		}
		_Updater_FinishDownloadProgress(5, true)
		AssertEqual("show:v9.9.9,update:0,show:v9.9.9,update:1,done:" . t("menu.about.update_installing"), _TUDP_Join(Window.Calls))
	}
}
Test("updater download watch: the first percent is shown", _TDWA_Percentages)

; The buttons of a window whose download has ended.
_TDWA_LateCancel() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterSelfUpdateEpoch, _UpdaterManagedFailureOwner, _UpdaterDownloadProgressPresenter
		_TDCO_Started(Install)
		Window := _UpdaterDownloadProgressPresenter, Epoch := _UpdaterSelfUpdateEpoch
		_Updater_EndDownloadTransaction(Epoch)
		_UpdaterManagedFailureOwner := Failed := Map("retired", false)
		AssertEqual("", UpdaterLog_Of(() => AssertEqual(false, Window.OnCancel.Call())))
		AssertTrue(_UpdaterManagedFailureOwner == Failed && !Failed["retired"], "the failed download can still be tried again")
		AssertEqual(Epoch, _UpdaterSelfUpdateEpoch)
		_UpdaterManagedFailureOwner := 0
	}
}
Test("updater download watch: a Cancel clicked too late changes nothing", _TDWA_LateCancel)

_TDWA_Timer() {
	Set := [], Published := 0, Redraws := 0
	UpdaterInstall_With(Check, [[_Updater_ScheduleMenuRebuildForRequest, (*) => (Redraws += 1, true)],
		[_Updater_PublishDownloadProgress, (*) => Published += 1]])
	Check(Install) {
		global _UpdaterSelfUpdateEpoch, UPDATER_LAST_NOTIFIED_TAG
		Watch() => UpdaterDoubles_With([[SetTimer, (Fn, Period := 250) => Set.Push([Fn, Period])]], _Updater_MonitorStagingWorker)
		Watch()
		AssertEqual(0, Published)
		AssertTrue(Set.Length == 1 && Set[1][1] == _Updater_MonitorStagingWorker && Set[1][2] == 0, "no download, no watch")
		Started := []
		UpdaterDoubles_With([[SetTimer, (Fn, Period := 250) => Started.Push([Fn, Period])]],
			() => AssertEqual(true, Updater_DownloadAndInstall(UpdaterInstall_Release())))
		AssertEqual(1, Redraws, "the tray row says it downloads")
		Watched := 0
		for Timer in Started
			Watched += Timer[1] == _Updater_MonitorStagingWorker && Timer[2] == 250
		AssertEqual(1, Watched, "the download is looked at four times a second")
		Watch()
		AssertEqual(1, Published)
		AssertEqual(1, Set.Length, "a running download stays watched")
		AssertThrows(() => _Updater_AcquireStagingArtifacts(_UpdaterSelfUpdateEpoch), "its files are taken once")
		UPDATER_LAST_NOTIFIED_TAG := "v9.9.9"
		_Updater_ClearNotifiedTagForStaging(_UpdaterSelfUpdateEpoch - 1)
		AssertEqual("v9.9.9", UPDATER_LAST_NOTIFIED_TAG, "an older download forgets nothing")
		_Updater_ClearNotifiedTagForStaging(_UpdaterSelfUpdateEpoch)
		AssertEqual("", UPDATER_LAST_NOTIFIED_TAG)
		_Updater_CancelSelfUpdateTransaction("test", false)
	}
}
Test("updater download watch: a download is watched until it ends", _TDWA_Timer)
