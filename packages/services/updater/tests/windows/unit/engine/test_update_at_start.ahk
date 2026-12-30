; tests/unit/updater/engine/test_update_at_start.ahk

; ==============================================================================
; MODULE: Updater At Start Tests
; DESCRIPTION:
; What the updater knows when the driver has just started: no check, download,
; swap, exit or recovery under way, and nothing owed to the user. The values are
; read as this file loads, before any test has run.
; ==============================================================================

#Requires AutoHotkey v2.0

global _TUAS_AtStart := [
	["UpdaterClockFn", _UpdaterClockFn],
	["UpdaterCheckState", _UpdaterCheckState], ["UpdaterDownloadWorker", _UpdaterDownloadWorker],
	["UpdaterDownloadRequest", _UpdaterDownloadRequest], ["UpdaterDownloadArtifacts", _UpdaterDownloadArtifacts],
	["UpdaterDownloadStartedTick", _UpdaterDownloadStartedTick],
	["UpdaterDownloadRetirement", _UpdaterDownloadRetirement],
	["UpdaterStagingTransportCounter", _UpdaterStagingTransportCounter], ["UpdaterSwapOwner", _UpdaterSwapOwner],
	["UpdaterExitIntent", _UpdaterExitIntent], ["UpdaterExitInvocation", _UpdaterExitInvocation],
	["UpdaterSwapTransactionCounter", _UpdaterSwapTransactionCounter],
	["UpdaterSelfUpdateEpoch", _UpdaterSelfUpdateEpoch],
	["UpdaterLifecycleRecoveryPending", _UpdaterLifecycleRecoveryPending],
	["UpdaterLifecycleRecoveryNoticeShown", _UpdaterLifecycleRecoveryNoticeShown],
	["UpdaterLifecycleRecoveryNoticeRequested", _UpdaterLifecycleRecoveryNoticeRequested],
	["UpdaterLifecycleRecoveryAttemptCount", _UpdaterLifecycleRecoveryAttemptCount],
	["UpdaterDownloadProgressPresenter", _UpdaterDownloadProgressPresenter],
	["UpdaterDownloadProgress", _UpdaterDownloadProgress],
	["a balloon that offers an update", _UpdaterBalloon.Owned],
	["a balloon of an update about to show", _UpdaterBalloon.ShowPending], ["UpdaterInstallObserver", _UpdaterInstallObserver],
	["UpdaterInstallObserverEpoch", _UpdaterInstallObserverEpoch],
	["UpdaterManagedFailureContract", _UpdaterManagedFailureContract],
	["UpdaterManagedFailurePresenter", _UpdaterManagedFailurePresenter],
	["UpdaterManagedFailureOwner", _UpdaterManagedFailureOwner], ["UpdaterAsyncCounter", _UpdaterAsyncCounter],
	["UpdaterActiveSendLeaseCount", _UpdaterActiveSendLeaseCount],
	["UpdaterActiveAsyncTerminalDeliveryCount", _UpdaterActiveAsyncTerminalDeliveryCount],
	["UpdaterAsyncAdmissionBoundary", _UpdaterAsyncAdmissionBoundary],
	["UpdaterAsyncActionLeaseCounter", _UpdaterAsyncActionLeaseCounter],
	["UpdaterChannelReloadTransition", _UpdaterChannelReloadTransition],
	["UpdaterPauseGeneration", _UpdaterPauseGeneration],
	["UpdaterBackgroundGeneration", _UpdaterBackgroundGeneration],
	["UpdaterRequestCounter", _UpdaterRequestCounter],
	["UpdaterMenuRebuildPending", _UpdaterMenuRebuildPending],
	["UpdaterPendingReleaseNotification", _UpdaterPendingReleaseNotification],
	["UpdaterBackgroundOwner", _UpdaterBackgroundOwner], ["UpdaterListDiskLoaded", _UpdaterListDiskLoaded],
	["UpdaterListDiskEntry", _UpdaterListDiskEntry], ["ReleaseInstallCurrent", _ReleaseInstallCurrent]
]
global _TUAS_TextsAtStart := [_UpdaterRecoveryPublishTarget, UPDATER_LAST_NOTIFIED_TAG, _UpdaterListCacheDir, _ReleaseInstallTag]

_TUAS_NothingUnderWay() {
	for Fact in _TUAS_AtStart
		AssertEqual(0, Fact[2], Fact[1])
	for Text in _TUAS_TextsAtStart
		AssertEqual("", Text, "text " . A_Index)
	AssertEqual(AppFoldersRoot() . "updater\release_list.cache", _Updater_ListCachePath(), "the list kept from the last run")
}
Test("updater: a driver that has just started has nothing under way", _TUAS_NothingUnderWay)
