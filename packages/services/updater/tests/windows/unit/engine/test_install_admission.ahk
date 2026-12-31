; tests/unit/updater/engine/test_install_admission.ahk

; ==============================================================================
; MODULE: Update Install Admission Tests
; DESCRIPTION:
; What happens between the click that installs a release and the start of its
; download: each reason to refuse is told once, in the window that asked, and
; nothing is started. A release that passes every check starts one worker, given
; the authenticated address, digest and size and nothing else.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/install_state.ahk

; Installs a release and says what the user saw: the message box, or what the
; Versions window was told.
_TIAD_Try(Install, Release, Follow := false) {
	Install.Boxes := [], Install.Phases := []
	if Follow
		Install.Follow()
	Install.Result := 0
	Install.Log := UpdaterLog_Of(() => Install.Result := Updater_DownloadAndInstall(Release))
	AssertTrue(Install.Boxes.Length + Install.Phases.Length <= 1, "a refusal is told once")
	return Install.Boxes.Length ? Install.Boxes[1] : Install.Phases.Length ? Install.Phases[1] : ""
}

; Expects a refusal, in both places it can be told.
_TIAD_Refused(Install, Release, BoxKey, PageKey, Icon := "Icon!") {
	AssertEqual(t(BoxKey) . "|" . Icon, _TIAD_Try(Install, Release))
	AssertEqual(false, Install.Result)
	AssertEqual("failed|changelog_window." . PageKey, _TIAD_Try(Install, Release, true))
	AssertEqual(false, Install.Result)
	AssertEqual(0, Install.Workers.Length, "nothing is started")
	AssertEqual(0, _UpdaterAsyncActionLeases.Count, "another updater action may follow")
}





; ============================
; ============================
; ======= 1/ The asset =======
; ============================
; ============================

_TIAD_Assets() {
	Find(Change) => _Updater_FindAsset(UpdaterInstall_Release(Change).RawJson, _Updater_ReleaseAssetName(), "v9.9.9")
	Good := Find((Asset) => 0)
	AssertEqual(StrReplace(Format("{:064}", 0), "0", "a"), Good.Digest)
	AssertEqual(6000000, Good.Size)
	AssertContains(Good.Url, "/releases/download/v9.9.9/" . _Updater_ReleaseAssetName())
	AssertEqual(1, Find((Asset) => Asset["size"] := 1).Size)
	AssertEqual(2147483647, Find((Asset) => Asset["size"] := 2147483647).Size)
	AssertEqual(StrReplace(Format("{:064}", 0), "0", "a"),
		Find((Asset) => Asset["digest"] := StrUpper(Asset["digest"])).Digest, "a digest is compared in lower case")
	Wrong := [
		(Asset) => Asset["name"] := StrUpper(Asset["name"]) . "x", (Asset) => Asset.Delete("name"), (Asset) => Asset["name"] := 7,
		(Asset) => Asset["name"] := StrLower(Asset["name"]),
		(Asset) => Asset.Delete("browser_download_url"), (Asset) => Asset["browser_download_url"] := 7,
		(Asset) => Asset["browser_download_url"] := "https://example.invalid/" . Asset["name"],
		(Asset) => Asset["browser_download_url"] := StrUpper(Asset["browser_download_url"]),
		(Asset) => Asset.Delete("digest"), (Asset) => Asset["digest"] := 7, (Asset) => Asset["digest"] := "sha256:",
		(Asset) => Asset["digest"] := "sha512:" . SubStr(Asset["digest"], 8), (Asset) => Asset["digest"] .= "a",
		(Asset) => Asset.Delete("size"), (Asset) => Asset["size"] := "6000000", (Asset) => Asset["size"] := 0,
		(Asset) => Asset["size"] := -1, (Asset) => Asset["size"] := 1.5, (Asset) => Asset["size"] := 2147483648]
	for Index, Change in Wrong
		AssertEqual(0, Find(Change), "asset " . Index)
	Json := UpdaterInstall_Release().RawJson
	AssertEqual(0, _Updater_FindAsset(StrReplace(Json, "6000000", "true"), _Updater_ReleaseAssetName(), "v9.9.9"),
		"true is no size")
	AssertEqual(0, _Updater_FindAsset(StrReplace(Json, "6000000", "6e6"), _Updater_ReleaseAssetName(), "v9.9.9"))
	Listed := RegExReplace(Json, '"digest":\s*("[^"]*")', '"digest":[$1]', &Replaced)
	AssertEqual(1, Replaced)
	AssertEqual(0, _Updater_FindAsset(Listed, _Updater_ReleaseAssetName(), "v9.9.9"), "a list of digests is no digest")
	for Text in ["{}", "[]", '{"assets":7}', '{"assets":[7]}', '{"assets":[]}', 7]
		AssertEqual(0, _Updater_FindAsset(Text, _Updater_ReleaseAssetName(), "v9.9.9"), "release " . A_Index)
	for Pair in [["", "v9.9.9"], [7, "v9.9.9"], [_Updater_ReleaseAssetName(), ""], [_Updater_ReleaseAssetName(), 7]]
		AssertEqual(0, _Updater_FindAsset(Json, Pair[1], Pair[2]))
	Unread := UpdaterLog_Of(() => AssertEqual(0, _Updater_FindAsset("{", "App.exe", "v9.9.9")))
	AssertContains(Unread, "[WARNING] [Updater] Release asset lookup for 'App.exe' could not parse the release JSON: ")
}
Test("updater install: only the exact asset GitHub authenticates is found", _TIAD_Assets)

_TIAD_AssetName() {
	global BUNDLE_RELEASE_ASSET
	Had := IsSet(BUNDLE_RELEASE_ASSET)
	Saved := Had ? BUNDLE_RELEASE_ASSET : ""
	try {
		BUNDLE_RELEASE_ASSET := "Other.exe"
		AssertEqual("Other.exe", _Updater_ReleaseAssetName(), "a build updates from its own asset")
		BUNDLE_RELEASE_ASSET := ""
		AssertEqual(Identifiers.App.EXE, _Updater_ReleaseAssetName())
	} finally
		BUNDLE_RELEASE_ASSET := Had ? Saved : unset
}
Test("updater install: a build updates from the executable it was published as", _TIAD_AssetName)

_TIAD_AssetAmongOthers() {
	Json := UpdaterInstall_Release().RawJson
	Mixed := StrReplace(Json, '"assets":[', '"assets":[7,{"name":"other.zip","browser_download_url":"x"},')
	Found := _Updater_FindAsset(Mixed, _Updater_ReleaseAssetName(), "v9.9.9")
	AssertEqual(6000000, Found.Size, "the other files of a release are passed over")
}
Test("updater install: the executable is found among the release's other files", _TIAD_AssetAmongOthers)





; ===============================
; ===============================
; ======= 2/ The refusals =======
; ===============================
; ===============================

_TIAD_Refusals() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterRecoveryPublishTarget, _UpdaterDownloadInProgress
		_UpdaterRecoveryPublishTarget := "C:\x\App.exe"
		_TIAD_Refused(Install, UpdaterInstall_Release(), "updater.install_error", "install_error_busy")
		AssertContains(Install.Log, "[WARNING] [Updater] Update-now refused while the rollback recovery")
		_UpdaterRecoveryPublishTarget := ""
		for Malformed in ["v9.9.9", {Tag: "v9.9.9"}]
			_TIAD_Refused(Install, Malformed, "updater.install_error", "install_error_unexpected")
		AssertContains(Install.Log, "[ERROR] [Updater] Install request refused malformed release data.")
		_TIAD_Refused(Install, UpdaterInstall_Release((Asset) => Asset.Delete("digest")), "updater.install_error_no_asset", "install_error_no_asset")
		AssertContains(Install.Log, "[ERROR] [Updater] No authenticated asset named '" . _Updater_ReleaseAssetName() . "' in release 'v9.9.9'.")
		_TIAD_Refused(Install, {Tag: "v1/..", RawJson: "", FeedOnly: true}, "updater.install_error_no_asset", "install_error_no_asset")
		Source := [[Updater_IsLocalSource, () => true]]
		UpdaterDoubles_With(Source, () => _TIAD_Refused(Install, UpdaterInstall_Release(), "updater.install_local_source",
			"install_error_unexpected", "Iconi"))
		Unsigned := [[AssetSignature_AllowsInstall, (*) => false], [AssetSignature_AuthenticateFeedAsset, (*) => 0]]
		UpdaterDoubles_With(Unsigned, () => _TIAD_Refused(Install, UpdaterInstall_Release(), "updater.install_error_signature",
			"install_error_signature"))
		UpdaterDoubles_With(Unsigned, () => _TIAD_Refused(Install, {Tag: "v9.9.9", RawJson: "", FeedOnly: true},
			"updater.install_error_signature", "install_error_feed_signature"))
		UpdaterDoubles_With([[ResolveLocalAppDataDir, () => ""]], () => _TIAD_Refused(Install, UpdaterInstall_Release(),
			"updater.install_error", "install_error_install"))
		_UpdaterDownloadInProgress := true
		AssertEqual("", _TIAD_Try(Install, UpdaterInstall_Release()), "a second click during a download shows no error")
		AssertContains(Install.Log, "[WARNING] [Updater] Download already in progress")
		AssertEqual("failed|changelog_window.install_error_busy", _TIAD_Try(Install, UpdaterInstall_Release(), true))
		AssertEqual(false, Install.Result)
		Over := _Updater_NewRequestContext("background", true)
		Log := UpdaterLog_Of(() => AssertEqual(false, Updater_DownloadAndInstall(UpdaterInstall_Release(), Over, true)))
		AssertFalse(InStr(Log, "already in progress"), "a request that is over is not looked at any further")
		_UpdaterDownloadInProgress := false
	}
}
Test("updater install: each refusal is told once where it was asked", _TIAD_Refusals)

; A refusal the reservation gives, after every other check passed.
_TIAD_Reservation() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterDownloadRetirement, _UpdaterCurlCaptureDebt
		_UpdaterCurlCaptureDebt[1] := 0
		try
			_TIAD_Refused(Install, UpdaterInstall_Release(), "updater.install_error", "install_error_busy")
		finally
			_UpdaterCurlCaptureDebt.Delete(1)
		AssertContains(Install.Log, "[START] [Updater] Downloading update 'v9.9.9' from https://github.com/")
		AssertContains(Install.Log, "[WARNING] [Updater] Update reservation refused while recovery or resource retirement is pending.")
		_UpdaterDownloadRetirement := {}
		AssertEqual("failed|changelog_window.install_error_busy", _TIAD_Try(Install, UpdaterInstall_Release(), true))
		AssertContains(Install.Log, "[WARNING] [Updater] Download reservation lost to a concurrent install request.")
		_UpdaterDownloadRetirement := 0
		AssertEqual("", _TIAD_Try(Install, UpdaterInstall_Release()))
		AssertEqual(1, Install.Workers.Length, "the next click installs")
	}
}
Test("updater install: a download being cleaned up holds the next one back", _TIAD_Reservation)

_TIAD_Pause() {
	UpdaterInstall_With(Check)
	Check(Install) {
		Said := []
		Notify(Message, Options) => Said.Push(Message . "|" . Options["title"] . "|" . Options["level"])
		Suspend(1)
		try AssertEqual(true, Updater_DownloadAndInstall(UpdaterInstall_Release(), , , 0, Notify))
		finally Suspend(0)
		AssertEqual(0, Said.Length + Install.Boxes.Length)
		AssertEqual(1, Install.Workers.Length, "the download starts during the pause")
		_Updater_CancelSelfUpdateTransaction("test", false)
		Channel := _Updater_BeginAsyncAdmissionBoundary("channel switch")
		AssertEqual(false, Updater_DownloadAndInstall(UpdaterInstall_Release(), , false, 0, Notify))
		AssertEqual(1, Said.Length, "a channel being changed refuses the install in words")
		AssertTrue(_Updater_EndAsyncAdmissionBoundary(Channel))
	}
}
Test("updater install: a paused driver installs, a channel being changed does not", _TIAD_Pause)

; A channel changed while a refusal is being logged: the request is no longer
; the user's, so nothing is told for it.
_TIAD_Overtaken() {
	UpdaterInstall_With(Check)
	Check(Install) {
		global _UpdaterRecoveryPublishTarget, _UpdaterChannelEpoch
		Overtake := (Args*) => _UpdaterChannelEpoch += 1
		Quiet(Release, Doubles) {
			Overtaken := false
			UpdaterDoubles_With(Doubles, () => AssertEqual("", _TIAD_Try(Install, Release)))
			AssertEqual(false, Install.Result)
			AssertEqual(0, Install.Workers.Length)
		}
		_UpdaterRecoveryPublishTarget := "C:\x\App.exe"
		Quiet(UpdaterInstall_Release(), [[LoggerWarn, Overtake]])
		_UpdaterRecoveryPublishTarget := ""
		Quiet({Tag: "v9.9.9"}, [[LoggerError, Overtake]])
		Quiet(UpdaterInstall_Release((Asset) => Asset.Delete("digest")), [[LoggerError, Overtake]])
		Quiet(UpdaterInstall_Release(), [[Updater_IsLocalSource, () => Overtake() > 0]])
		Quiet(UpdaterInstall_Release(), [[_Updater_FindAsset, (*) => (Overtake(), 0)]])
		Quiet(UpdaterInstall_Release(), [[AssetSignature_AllowsInstall, (*) => (Overtake(), false)]])
		Quiet({Tag: "v9.9.9", RawJson: "", FeedOnly: true}, [[AssetSignature_AuthenticateFeedAsset, (*) => (Overtake(), 0)]])
		Quiet(UpdaterInstall_Release(), [[LoggerStart, Overtake]])
		Quiet(UpdaterInstall_Release(), [[_Updater_BeginDownloadTransaction, (*) => (Overtake(),
			{RetryStale: false, ShouldDrop: false, RecoveryBusy: true, DuplicateDownload: false, Reserved: false})]])
		Stale := _Updater_NewRequestContext("manual", false)
		Overtake()
		Install.Result := 0
		AssertEqual(false, Updater_DownloadAndInstall(UpdaterInstall_Release(), Stale, false))
		AssertEqual(0, Install.Boxes.Length)
	}
}
Test("updater install: an install overtaken by another choice tells nothing", _TIAD_Overtaken)
