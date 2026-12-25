; tests/unit/updater/engine/test_install_launch.ahk

; ==============================================================================
; MODULE: Update Install Launch Tests
; DESCRIPTION:
; The start of an update's download: the one worker process, what it is given,
; and what is undone when it cannot start. The process itself is a double; the
; files the parent allocates for it are real and temporary.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\install_state.ahk

; The file the update is downloaded to, below the updates folder.
global _TILA_NEW_EXE := "\" . StrReplace(Identifiers.App.EXE, ".exe", "_new.exe")

_TILA_Launch() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterDownloadInProgress, _UpdaterDownloadWorker, _UpdaterDownloadStartedTick, _VendorDir, _SharedDir
		global UPDATER_MIN_EXE_SIZE_BYTES, UPDATER_HTTP_DOWNLOAD_RECEIVE_TIMEOUT_MS, UPDATER_HTTP_DOWNLOAD_DEADLINE_MS
		Rebuilt := []
		AssertEqual(true, Updater_DownloadAndInstall(UpdaterInstall_Release(), , , () => Rebuilt.Push(1)))
		AssertEqual(1, Rebuilt.Length, "the tray says an update is under way")
		AssertEqual(1, Install.Workers.Length)
		Worker := Install.Workers[1]
		AssertEqual(1, Worker.Started)
		AssertTrue(_UpdaterDownloadInProgress && _UpdaterDownloadWorker == Worker)
		Updates := AppFoldersRoot() . "updates"
		Wanted := Map("DIGEST", StrReplace(Format("{:064}", 0), "0", "a"), "NEW_EXE", Updates . _TILA_NEW_EXE,
			"SWAP_PATH", Updates . "\swap_update.ps1", "SWAP_SOURCE", _VendorDir . "\ergopti_updater_swap.ps1",
			"CURRENT", A_ScriptFullPath, "MINIMUM", UPDATER_MIN_EXE_SIZE_BYTES, "TIMEOUT", UPDATER_HTTP_DOWNLOAD_RECEIVE_TIMEOUT_MS,
			"DOWNLOAD_MODULE", _VendorDir . "\ergopti_updater_download.ps1", "DEADLINE", UPDATER_HTTP_DOWNLOAD_DEADLINE_MS,
			"STARTED_TICK", _UpdaterDownloadStartedTick, "PROXY_POLICY", _SharedDir . "\core\network\data\proxy_policy.json",
			"UPDATER_DEFAULTS", _SharedDir . "\updater\data\defaults.json", "AUTHENTICATED_SIZE", 6000000)
		for Name, Value in Wanted
			AssertEqual(Value, Worker.Environment[Name], "the worker's " . Name)
		AssertContains(Worker.Environment["URL"], "/releases/download/v9.9.9/")
		for Name in ["CURL_CAPTURE", "STAGING_DIRECTORY_ID", "STAGED_EXECUTABLE_ID", "SWAP_WORKER_ID"]
			AssertTrue(Worker.Environment[Name] != "", "the worker's " . Name)
		for Name in Worker.Environment
			AssertEqual("", EnvGet(Worker.Prefix . "_" . Name), "nothing stays for the next program: " . Name)
		AssertTrue(FileExist(Updates . _TILA_NEW_EXE) != "", "the parent owns the file it will run")
		AssertEqual(A_WinDir . "\System32\WindowsPowerShell\v1.0\powershell.exe", Worker.Program)
		AssertEqual("", _TIAD_Try(Install, UpdaterInstall_Release()), "a second click starts nothing")
		AssertEqual(1, Install.Workers.Length)
		AssertTrue(_Updater_CancelSelfUpdateTransaction("test", false))
		AssertTrue(Worker.Ended > 0, "a cancelled update ends its worker")
		AssertEqual("", FileExist(Updates . _TILA_NEW_EXE))
	}
}
Test("updater install: a verified release starts one worker with its exact data", _TILA_Launch)

; The feed's release: its address, size and digest come from its signature.
_TILA_FeedLaunch() {
	Asked := []
	Verified := {Url: "https://example.invalid/App.exe", Digest: StrReplace(Format("{:064}", 0), "0", "b"), Size: 55}
	UpdaterInstall_With(Check, [[AssetSignature_AuthenticateFeedAsset, (Name, Tag, *) => (Asked.Push(Name . " " . Tag), Verified)],
		[AssetSignature_AllowsInstall, (*) => (Asked.Push("api"), false)]])
	Check(Install) {
		Click := _Updater_NewRequestContext("manual", false)
		AssertEqual(true, Updater_DownloadAndInstall({Tag: "v9.9.9", RawJson: "", FeedOnly: true}, Click))
		AssertTrue(_UpdaterDownloadRequest == Click, "the click that asked owns the download")
		AssertEqual(1, Asked.Length, "the signature is checked once")
		AssertEqual(_Updater_ReleaseAssetName() . " v9.9.9", Asked[1])
		Given := Install.Workers[1].Environment
		AssertEqual(Verified.Url . " " . Verified.Digest . " 55", Given["URL"] . " " . Given["DIGEST"] . " " . Given["AUTHENTICATED_SIZE"])
	}
}
Test("updater install: a feed release downloads what its signature covers", _TILA_FeedLaunch)

_TILA_Failures() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _VendorDir, _UpdaterDownloadInProgress, _UpdaterDownloadWorker, _UpdaterCurlCaptureDebt
		Failed(Doubles, Words) {
			Shown := UpdaterDoubles_With(Doubles, () => _TIAD_Try(Install, UpdaterInstall_Release()))
			AssertEqual(t("updater.install_error_download") . "|Icon!", Shown, Install.Log)
			AssertEqual(false, Install.Result)
			AssertContains(Install.Log, "[ERROR] [Updater] Could not " . Words)
			AssertFalse(_UpdaterDownloadInProgress || IsObject(_UpdaterDownloadWorker), "another try is possible")
			AssertEqual(0, _UpdaterCurlCaptureDebt.Count)
			AssertEqual("", FileExist(AppFoldersRoot() . "updates" . _TILA_NEW_EXE), "no half-made executable stays")
		}
		Raises(*) {
			throw Error("no such program")
		}
		Failed([[ProxyOverride_SpawnWorker, Raises]], "prepare or launch the isolated update staging worker: no such program.")
		Failed([[_Updater_AcquireStagingArtifacts, (*) => 0]], "prepare or launch the isolated update staging worker: Staged artifact")
		Install.Starts := false
		Failed([], "launch the isolated update staging worker.")
		AssertTrue(Install.Workers[1].Ended > 0, "a worker that did not start is ended")
		Saved := _VendorDir
		try {
			_VendorDir := Install.Folder
			Failed([], "prepare or launch the isolated update staging worker: Bundled updater worker is missing: ")
			AssertContains(Install.Log, _VendorDir . "\ergopti_updater_staging.ps1")
			FileAppend("", _VendorDir . "\ergopti_updater_staging.ps1")
			Failed([], "prepare or launch the isolated update staging worker: Bundled updater worker is missing: ")
			AssertContains(Install.Log, _VendorDir . "\ergopti_updater_swap.ps1")
		} finally
			_VendorDir := Saved
		Sized(Size) => [[_Updater_FindAsset, (*) => {Url: "https://example.invalid/x", Digest: "", Size: Size}]]
		for Size in [0, -1, "7"]
			Failed(Sized(Size),
				"prepare or launch the isolated update staging worker: Authenticated release byte length")
	}
}
Test("updater install: a worker that cannot start leaves nothing behind", _TILA_Failures)

; A cancellation while the worker is being prepared or started: the update is
; over, nothing more is told and the worker does not outlive it.
_TILA_CancelledMeanwhile() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterDownloadInProgress
		Cancel(*) => _Updater_CancelSelfUpdateTransaction("test cancel", false)
		Then(Function) {
			Real(Args*) {
				Function.DeleteProp("Call")
				Result := Function(Args*)
				Cancel()
				return Result
			}
			return [Function, Real]
		}
		for Pair in [Then(_Updater_BuildStagingTransport), Then(ProxyOverride_SpawnWorker), Then(_Updater_RegisterDownloadArtifacts),
			Then(_Updater_BeginDownloadTransaction)] {
			Doubles := [Pair]
			if Pair[1] == ProxyOverride_SpawnWorker
				Doubles := [[ProxyOverride_SpawnWorker, (Args*) => (Started := UpdaterInstall_Spawn(Install, Args*), Cancel(), Started)]]
			UpdaterDoubles_With(Doubles, () => AssertEqual("", _TIAD_Try(Install, UpdaterInstall_Release())))
			AssertEqual(false, Install.Result, "cancelled at " . A_Index)
			AssertFalse(_UpdaterDownloadInProgress)
			for Worker in Install.Workers
				AssertEqual(0, Worker.Started, "a cancelled update starts nothing")
		}
		AssertEqual(1, Install.Workers.Length)
	}
}
Test("updater install: a cancelled preparation starts nothing", _TILA_CancelledMeanwhile)
