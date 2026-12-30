; tests/support/updater/install_state.ahk

; ==============================================================================
; MODULE: Updater Install State For Tests
; DESCRIPTION:
; Gives a test an updater where nothing is being installed, in a temporary user
; folder, and puts every global back afterwards. The message boxes are recorded
; instead of shown, no worker process can start: a double answers for it, and
; the real tray menu is not redrawn: its own log lines would join the test's.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\scripted_request.ahk

; Runs Fn(Install) where Install holds Folder (the temporary user folder), Boxes
; (each message box as "text|icon"), Phases (what the Versions window was told,
; when Install.Follow() was called) and Workers (what was started).
; @param Fn {Func}
; @param Doubles {Array} More pairs for UpdaterDoubles_With.
UpdaterInstall_With(Fn, Doubles := []) {
	global _UpdaterDownloadInProgress, _UpdaterDownloadWorker, _UpdaterDownloadRequest, _UpdaterDownloadArtifacts
	global _UpdaterDownloadStartedTick, _UpdaterSelfUpdateEpoch, _UpdaterDownloadRetirement, _UpdaterSwapOwner
	global _UpdaterExitIntent, _UpdaterExitInvocation, _UpdaterInstallObserver, _UpdaterInstallObserverEpoch
	global _UpdaterManagedFailureOwner, _UpdaterRecoveryPublishTarget, _UpdaterDownloadProgress
	global _UpdaterDownloadProgressPresenter, _UpdaterManagedFailurePresenter, _UpdaterManagedFailureRetireFn
	global UPDATER_LAST_NOTIFIED_TAG, _UpdaterCurlCaptureDebt, _UpdaterCurlCaptureRetry, _UpdaterManagedFailureContract
	static Serial := 0
	Saved := [_UpdaterDownloadInProgress, _UpdaterDownloadWorker, _UpdaterDownloadRequest, _UpdaterDownloadArtifacts,
		_UpdaterDownloadStartedTick, _UpdaterSelfUpdateEpoch, _UpdaterDownloadRetirement, _UpdaterSwapOwner,
		_UpdaterExitIntent, _UpdaterExitInvocation, _UpdaterInstallObserver, _UpdaterInstallObserverEpoch,
		_UpdaterManagedFailureOwner, _UpdaterRecoveryPublishTarget, _UpdaterDownloadProgress,
		_UpdaterDownloadProgressPresenter, _UpdaterManagedFailurePresenter, _UpdaterManagedFailureRetireFn,
		UPDATER_LAST_NOTIFIED_TAG, _UpdaterManagedFailureContract]
	Requests := _UpdaterTest_SaveRequestState()
	LocalAppData := EnvGet("LOCALAPPDATA")
	Install := {Folder: A_Temp . "\ergopti_install_" . DllCall("GetCurrentProcessId", "UInt") . "_" . A_TickCount
		. "_" . ++Serial, Boxes: [], Phases: [], Workers: [], Starts: true, Titles: []}
	Install.DefineProp("Follow", {Call: UpdaterInstall_Follow})
	Box(Text := "", Title := "", Options := "") => (Install.Boxes.Push(Text . "|" . Options), Install.Titles.Push(Title), "OK")
	try {
		_UpdaterTest_ResetRequestState()
		_UpdaterDownloadInProgress := false, _UpdaterDownloadWorker := 0, _UpdaterDownloadRequest := 0
		_UpdaterDownloadArtifacts := 0, _UpdaterDownloadStartedTick := 0, _UpdaterSelfUpdateEpoch := 40
		_UpdaterDownloadRetirement := 0, _UpdaterSwapOwner := 0, _UpdaterExitIntent := 0, _UpdaterExitInvocation := 0
		_UpdaterInstallObserver := 0, _UpdaterInstallObserverEpoch := 7, _UpdaterManagedFailureOwner := 0
		_UpdaterRecoveryPublishTarget := "", _UpdaterDownloadProgress := 0, _UpdaterManagedFailurePresenter := 0
		_UpdaterManagedFailureRetireFn := (*) => 0, _UpdaterDownloadProgressPresenter := _UpdaterTestProgressWindow()
		_UpdaterManagedFailureContract := 0
		AssertEqual(0, _UpdaterCurlCaptureDebt.Count, "an earlier test left a download behind")
		; An earlier test may have asked for a removal whose moment has not come yet:
		; taken for this test's own, it kept this one from asking.
		_UpdaterCurlCaptureRetry := 0, SetTimer(_Updater_RetryCurlCaptureDebt, 0)
		DirCreate(Install.Folder)
		EnvSet("LOCALAPPDATA", Install.Folder)
		All := [[Ui_MsgBox, Box], [Updater_IsLocalSource, () => false], [_Updater_RebuildMenu, (*) => true],
			[_Updater_ScheduleMenuRebuildForRequest, (*) => true],
			[ProxyOverride_SpawnWorker, (Args*) => UpdaterInstall_Spawn(Install, Args*)]]
		All.Push(Doubles*)
		UpdaterDoubles_With(All, () => Fn(Install))
		for Title in Install.Titles
			AssertEqual(t("updater.window_title"), Title, "a box says who speaks: " . A_Index)
	} finally {
		_Updater_CancelSelfUpdateTransaction("test teardown", false)
		SetTimer(_Updater_MonitorStagingWorker, 0), SetTimer(_Updater_RebuildMenu, 0)
		_UpdaterCurlCaptureRetry := 0, SetTimer(_Updater_RetryCurlCaptureDebt, 0)
		EnvSet("LOCALAPPDATA", LocalAppData)
		_UpdaterDownloadInProgress := Saved[1], _UpdaterDownloadWorker := Saved[2], _UpdaterDownloadRequest := Saved[3]
		_UpdaterDownloadArtifacts := Saved[4], _UpdaterDownloadStartedTick := Saved[5], _UpdaterSelfUpdateEpoch := Saved[6]
		_UpdaterDownloadRetirement := Saved[7], _UpdaterSwapOwner := Saved[8], _UpdaterExitIntent := Saved[9]
		_UpdaterExitInvocation := Saved[10], _UpdaterInstallObserver := Saved[11], _UpdaterInstallObserverEpoch := Saved[12]
		_UpdaterManagedFailureOwner := Saved[13], _UpdaterRecoveryPublishTarget := Saved[14], _UpdaterDownloadProgress := Saved[15]
		_UpdaterDownloadProgressPresenter := Saved[16], _UpdaterManagedFailurePresenter := Saved[17]
		_UpdaterManagedFailureRetireFn := Saved[18], UPDATER_LAST_NOTIFIED_TAG := Saved[19]
		_UpdaterManagedFailureContract := Saved[20]
		_UpdaterTest_RestoreRequestState(Requests)
		if DirExist(Install.Folder)
			DirDelete(Install.Folder, true)
	}
}

; Makes the Versions window follow the install: its phases go to Phases as
; "phase|reason" and no message box is shown for them.
UpdaterInstall_Follow(Install) {
	global _UpdaterInstallObserver, _UpdaterInstallObserverEpoch
	_UpdaterInstallObserver := (Phase, Reason := "", Receipt := 0) => Install.Phases.Push(Phase . "|" . Reason)
	_UpdaterInstallObserverEpoch += 1
}

; Stands in for the staging process: remembers what it was given.
UpdaterInstall_Spawn(Install, Program, Arguments, OnDone, OnChunk := 0, OnAdopt := 0, *) {
	Worker := {Program: Program, Arguments: Arguments, OnDone: OnDone, OnAdopt: OnAdopt, Ended: 0, Started: 0, ThroughPause: 0, Environment: Map()}
	Prefix := Arguments[Arguments.Length]
	for Name in ["URL", "DIGEST", "NEW_EXE", "SWAP_PATH", "SWAP_SOURCE", "CURRENT", "MINIMUM", "TIMEOUT", "DOWNLOAD_MODULE",
		"DEADLINE", "STARTED_TICK", "PROXY_POLICY", "UPDATER_DEFAULTS", "AUTHENTICATED_SIZE", "CURL_CAPTURE",
		"STAGING_DIRECTORY_ID", "STAGED_EXECUTABLE_ID", "SWAP_WORKER_ID"]
		Worker.Environment[Name] := EnvGet(Prefix . "_" . Name)
	Worker.Prefix := Prefix
	Worker.start := (This) => (This.Started += 1, Install.Starts)
	Worker.terminate := (This) => (This.Ended += 1, true)
	Worker.allowWhileSuspended := (This) => (This.ThroughPause := This.Started == 0, true)
	Install.Workers.Push(Worker)
	return Worker
}

; A release GitHub's API lists with this driver's executable.
; @param Change {Func} Optional, changes the asset Map before it is written.
UpdaterInstall_Release(Change := (Asset) => 0) {
	global UPDATER_GH_OWNER, UPDATER_GH_REPO
	Name := _Updater_ReleaseAssetName()
	Asset := Map("name", Name, "size", 6000000, "digest", "sha256:" . StrReplace(Format("{:064}", 0), "0", "a"),
		"browser_download_url", "https://github.com/" . UPDATER_GH_OWNER . "/" . UPDATER_GH_REPO . "/releases/download/v9.9.9/" . Name)
	Change(Asset)
	Text := ""
	for Key, Value in Asset
		Text .= (A_Index > 1 ? "," : "") . '"' . Key . '":' . (Value is String ? '"' . Value . '"' : Value)
	return {Tag: "v9.9.9", RawJson: '{"tag_name":"v9.9.9","assets":[{' . Text . '}]}'}
}
