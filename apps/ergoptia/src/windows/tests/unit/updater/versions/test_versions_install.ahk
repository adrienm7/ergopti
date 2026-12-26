; tests/unit/updater/versions/test_versions_install.ahk

; ==============================================================================
; MODULE: Versions Window Install And Restore Tests
; DESCRIPTION:
; What "Install this version" may install, what the window tells its page of an
; install, and how a configuration backup is put back before the restart.
;
; FEATURES & RATIONALE:
; 1. Nothing is downloaded, installed, written or restarted: the owners of those
;    acts are replaced, and a case reads what was asked of them.
; 2. A restored configuration is on disk while the running app still holds the
;    former one, so every way a restart can fail must keep the disk protected.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

_UVI_Test(Name, Body) {
	Test("Versions install: " . Name, (*) => _UVW_Scope(Body))
}

; The page's scripts since the last call, joined by line feeds.
_UVI_Said(Page) {
	TestTimerTurn()
	Text := ""
	for Script in Page.Scripts
		Text .= (A_Index == 1 ? "" : "`n") . Script
	Page.Scripts.Length := 0
	return Text
}

; The list the window holds, as its last load left it.
_UVI_Hold(Kind, Text) {
	global _CLW_LastList, _CLW_RequestEpoch
	return _CLW_LastList := Map("kind", Kind, "json", Text, "request_epoch", _CLW_RequestEpoch)
}

_UVI_Entry(Tag) => '<entry><updated>2026-11-01T10:00:00Z</updated><link rel="alternate" href="https://github.com/'
	. 'adrienm7/ergopti/releases/tag/' . Tag . '"/><title>' . Tag . "</title></entry>"

_UVI_Reason(Found) => Found.Has("release") ? "release " . Found["release"].Tag : StrReplace(Found["reason"], "changelog_window.install_error_")





; ================================
; ================================
; ======= 2/ What Installs =======
; ================================
; ================================

_UVI_FromTheList(State, Browser) {
	global _CLW_LastList, _CLW_RequestEpoch, MINIMUM_SYSTEM_NAME
	_CLW_LastList := 0
	AssertEqual("unknown_release", _UVI_Reason(_CLW_FindRelease("v2.0.0")), "nothing installs before a list came")
	List := '[{"tag_name":"v3.0.0","body":"Minimum system: ' . MINIMUM_SYSTEM_NAME . ' 999.0"},'
		. '{"tag_name":"nightly","body":""},{"tag_name":"v2.0.0","body":"- a fix"}]'
	_UVI_Hold("json", List)
	UpdaterDoubles_With([[WebView_RuntimeVersion, () => "120.0"]], () => _UVI_FromTheListCase())
	_CLW_RequestEpoch += 1
	AssertEqual("unknown_release", _UVI_Reason(_CLW_FindRelease("v2.0.0")), "a list being replaced installs nothing")
}
_UVI_FromTheListCase() {
	Found := _CLW_FindRelease("v2.0.0", "main")
	AssertEqual("release v2.0.0", _UVI_Reason(Found))
	AssertContains(Found["release"].RawJson, "- a fix")
	AssertEqual("release v2.0.0", _UVI_Reason(_CLW_FindRelease("2.0.0")), "the v is not part of a version")
	AssertEqual("system", _UVI_Reason(_CLW_FindRelease("v3.0.0")), "a release this system cannot run")
	AssertEqual("unknown_release", _UVI_Reason(_CLW_FindRelease("v1.0.0")))
	AssertEqual("unknown_release", _UVI_Reason(_CLW_FindRelease("nightly")), "a tag of no channel is not installed")
}
_UVI_Test("a release of the list on screen installs", _UVI_FromTheList)

_UVI_FromTheFeed(State, Browser) {
	Feed := '<feed xmlns="http://www.w3.org/2005/Atom">' . _UVI_Entry("v99.0.1") . _UVI_Entry("v99.0.0")
		. _UVI_Entry("nightly") . "</feed>"
	_UVI_Hold("feed", Feed)
	UpdaterDoubles_With([[AssetSignature_FeedInstallAvailable, () => true]], () => _UVI_FromTheFeedCase())
	UpdaterDoubles_With([[AssetSignature_FeedInstallAvailable, () => false]],
		() => AssertEqual("no_details", _UVI_Reason(_CLW_FindRelease("v99.0.1", "main")), "without a key a feed proves nothing"))
	_UVI_Hold("feed", "<feed></feed>")
	AssertEqual("unknown_release", _UVI_Reason(_CLW_FindFeedRelease("v99.0.1", "main", () => true)), "an empty feed")
	_UVI_Hold("feed", '<feed xmlns="http://www.w3.org/2005/Atom">' . _UVI_Entry("v0.0.1") . "</feed>")
	UpdaterDoubles_With([[Updater_CurrentVersion, () => "1.0.0"], [_Updater_InstalledChannel, () => "main"]],
		() => AssertEqual("feed_not_newest", _UVI_Reason(_CLW_FindFeedRelease("v0.0.1", "main", () => true)),
			"an older version is not offered from the feed"))
}
_UVI_FromTheFeedCase() {
	Log := UpdaterLog_Of(() => AssertEqual("release v99.0.1", _UVI_Reason(_CLW_FindRelease("99.0.1", "main"))))
	AssertEqual("[INFO] [Changelog] Release v99.0.1 is the newest of channel main in the public feed: "
		. "it installs only once its detached signature verifies.`n", Log)
	Release := _CLW_FindRelease("v99.0.1", "main")["release"]
	AssertTrue(Release.FeedOnly)
	AssertEqual("v99.0.1", Updater_ParseTagName(Release.RawJson))
	for Row in [["v99.0.0", "main", "feed_not_newest"], ["v98.0.0", "main", "unknown_release"],
		["nightly", "main", "unknown_release"], ["v99.0.1", "beta", "feed_not_newest"], ["v99.0.1", "", "unknown_release"]]
		AssertEqual(Row[3], _UVI_Reason(_CLW_FindRelease(Row[1], Row[2])), Row[1] . " on " . Row[2])
}
_UVI_Test("the feed installs its channel's newest release", _UVI_FromTheFeed)

_UVI_Assets(State, Browser) {
	global BUNDLE_RELEASE_ASSET
	Feed := {Tag: "v99.0.1", RawJson: "{}", FeedOnly: true}
	Asset := _CLW_ReleaseAsset(Feed)
	AssertEqual(AssetSignature_FeedAssetUrl(BUNDLE_RELEASE_ASSET, "v99.0.1"), Asset.Url)
	AssertTrue(Asset.Url != "")
	UpdaterDoubles_With([[AssetSignature_FeedAssetUrl, (*) => ""]], () => AssertEqual(0, _CLW_ReleaseAsset(Feed)))
	Asked := []
	UpdaterDoubles_With([[_Updater_FindAsset, (Args*) => (Asked.Push(Args*), "asset")]], () => _UVI_AssetsCase(Asked))
}
_UVI_AssetsCase(Asked) {
	global BUNDLE_RELEASE_ASSET
	for Release in [{Tag: "v2.0.0", RawJson: "{}"}, {Tag: "v2.0.0", RawJson: "{}", FeedOnly: false}]
		AssertEqual("asset", _CLW_ReleaseAsset(Release))
	AssertEqual("{} " . BUNDLE_RELEASE_ASSET . " v2.0.0 {} " . BUNDLE_RELEASE_ASSET . " v2.0.0", _UUC_Joined(Asked))
}
_UVI_Test("a release installs the file for this system", _UVI_Assets)

_UVI_Seed(State, Browser) {
	global _ConfigDir, MINIMUM_SYSTEM_NAME
	Backup := Map("id", "pre-1", "created_at", "2026-12-01T10:00:00Z", "tag", "v1.0.0", "path", "C:\backup")
	Seed(Latest) => UpdaterDoubles_With([[ConfigBackup_Latest, Latest], [WebView_RuntimeVersion, () => "120.0"],
		[Updater_CurrentVersion, () => "1.2.3"], [Updater_IsLocalSource, () => false]], _CLW_InstallSeed)
	System := 'window.__running_system={name:"' . MINIMUM_SYSTEM_NAME . '",version:"120.0"};'
	Head := 'window.__installed_version="1.2.3";window.__install_blocked_key="";window.__restorable_backup='
	Asked := []
	AssertEqual(Head . '{"tag":"v1.0.0","id":"pre-1","created_at":"2026-12-01T10:00:00Z"};' . System,
		Seed((Folder, Kind) => (Asked.Push(Folder, Kind), Backup)))
	AssertTrue(Asked[1] == _ConfigDir && Asked[2] == "pre_install")
	AssertEqual(Head . "null;" . System, Seed((*) => 0), "without a backup none is offered")
	Log := UpdaterLog_Of(() => AssertEqual(Head . "null;" . System, Seed(_UVW_Refuse)))
	AssertEqual("[ERROR] [Changelog] The restorable configuration backup could not be read: The browser refused.`n", Log)
	UpdaterDoubles_With([[Updater_IsLocalSource, () => true]], () => AssertEqual("changelog_window.install_blocked_source",
		_CLW_InstallBlocked(), "a copy run from its sources installs nothing"))
}
_UVI_Test("the page knows what can be installed and restored", _UVI_Seed)





; =============================
; =============================
; ======= 3/ An Install =======
; =============================
; =============================

_UVI_Ports(State, Browser) {
	global _CLW_LastList, _CLW_WindowEpoch, _CLW_BridgeSessionToken, UPDATER_REQUEST_ORIGIN_MANUAL
	global _UpdaterDownloadInProgress, _UpdaterRecoveryPublishTarget, _ConfigDir
	_UVW_Open(Browser)
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL)
	Ports := _CLW_InstallDeps(Request)
	Owner := Ports["failure_owner"].Call()
	AssertTrue(Owner["list"] == _CLW_LastList && Owner["window_epoch"] == _CLW_WindowEpoch
		&& Owner["session"] == _CLW_BridgeSessionToken && Owner["request"] == Request)
	Saved := [_UpdaterDownloadInProgress, _UpdaterRecoveryPublishTarget]
	try {
		_UpdaterDownloadInProgress := false, _UpdaterRecoveryPublishTarget := ""
		AssertEqual(false, Ports["busy"].Call())
		_UpdaterDownloadInProgress := true
		AssertTrue(Ports["busy"].Call(), "a download that runs")
		_UpdaterDownloadInProgress := false, _UpdaterRecoveryPublishTarget := "C:\x"
		AssertTrue(Ports["busy"].Call(), "a recovery that runs")
	} finally _UpdaterDownloadInProgress := Saved[1], _UpdaterRecoveryPublishTarget := Saved[2]
	Release := {Tag: "v2.0.0", RawJson: "{}"}
	Asked := []
	Note(Name) => (Args*) => (Asked.Push(Name, Args*), Name)
	UpdaterDoubles_With([[ConfigBackup_Create, Note("backup")], [_CLW_StartUpdatePath, Note("install")],
		[_Updater_GetManagedFailureOwnerFor, Note("stage")], [Updater_CurrentVersion, () => "1.2.3"],
		[_CLW_InstallBlocked, () => "blocked"], [_CLW_FindRelease, Note("find")], [_CLW_ReleaseAsset, Note("asset")],
		[_CLW_ReportInstall, Note("report")], [_CLW_ManagedFailureCurrent, Note("current")], [_CLW_RetryUpdatePath, Note("retry")],
		[ManagedNetworkFailureWindows_Classify, Note("classify")], [ManagedNetworkFailureWindows_PerformAction, Note("action")]],
		() => _UVI_PortsCase(Ports, Release, Request, Asked))
}
_UVI_PortsCase(Ports, Release, Request, Asked) {
	global _ConfigDir
	AssertEqual("backup", Ports["backup"].Call(Release))
	AssertTrue(Asked[2] == _ConfigDir && Asked[3] == "pre_install" && Asked[4] == "v2.0.0" && Asked[5] == "1.2.3")
	Observer := (*) => 0
	Asked.Length := 0
	AssertEqual("install", Ports["install"].Call(Release, Observer))
	AssertTrue(Asked[2] == Release && Asked[3] == Observer && Asked[4] == Request)
	Asked.Length := 0
	AssertEqual("stage", Ports["failure_stage_owner"].Call(Release))
	AssertTrue(Asked[2] == Request && Asked[3] == Release)
	AssertEqual("blocked", Ports["blocked"].Call())
	for Name, Answer in Map("find", "find", "asset", "asset", "report", "report", "failure_current", "current",
		"failure_classify", "classify", "failure_action", "action", "failure_retry", "retry")
		AssertEqual(Answer, Ports[Name].Call(Release), Name)
}
_UVI_Test("an install acts for the click that asked it", _UVI_Ports)

_UVI_FailureOwner(State, Browser) {
	_UVW_Open(Browser)
	_UFW_WithFailedUpdate((Owner, Installs) => _UVI_FailureOwnerCase(Owner, Installs))
}
_UVI_FailureOwnerCase(StageOwner, Installs) {
	global _CLW_LastList, _CLW_RequestEpoch, _CLW_WindowEpoch, _CLW_BridgeSessionToken, _UpdaterManagedFailureOwner
	Native := _CLW_InstallDeps(StageOwner["request"])["failure_owner"].Call()
	Current := Map("native_owner", Native, "stage_owner", StageOwner)
	AssertTrue(_CLW_ManagedFailureCurrent(Current))
	Held := _CLW_LastList
	_CLW_LastList := Held.Clone()
	AssertEqual(false, _CLW_ManagedFailureCurrent(Current), "a list loaded again is another list")
	_CLW_LastList := 0, Native["list"] := 0
	AssertEqual(false, _CLW_ManagedFailureCurrent(Current), "no list, no failure to act on")
	_CLW_LastList := Held, Native["list"] := Held
	_CLW_RequestEpoch += 1
	AssertEqual(false, _CLW_ManagedFailureCurrent(Current), "nor while the next list loads")
	_CLW_RequestEpoch -= 1
	Native["window_epoch"] -= 1
	AssertEqual(false, _CLW_ManagedFailureCurrent(Current), "nor from another window")
	Native["window_epoch"] += 1
	AssertTrue(_CLW_ManagedFailureCurrent(Current))
	Observer := (*) => 0
	AssertEqual(true, _CLW_RetryUpdatePath(StageOwner, Observer))
	AssertTrue(Installs.Length == 1 && Installs[1][2] == Observer && Installs[1][4] == StageOwner)
	StageOwner["retired"] := true
	AssertEqual(false, _CLW_ManagedFailureCurrent(Current), "nor once the download started again")
	AssertEqual(false, _CLW_RetryUpdatePath(StageOwner, Observer))
}
_UVI_Test("a failed install belongs to its list and window", _UVI_FailureOwner)

_UVI_Observed(State, Browser) {
	global _UpdaterInstallObserver, _UpdaterInstallObserverEpoch, UPDATER_REQUEST_ORIGIN_MANUAL
	Saved := [_UpdaterInstallObserver, _UpdaterInstallObserverEpoch]
	Former := (*) => 1, Observer := (*) => 2
	Release := {Tag: "v2.0.0", RawJson: "{}"}
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL)
	Seen := []
	Start(Install) {
		_UpdaterInstallObserver := Former
		return UpdaterDoubles_With([[Updater_DownloadAndInstall, Install]], () => _CLW_StartUpdatePath(Release, Observer, Request))
	}
	try {
		AssertEqual(true, Start((Args*) => (Seen.Push(Args[1], Args[2], _UpdaterInstallObserver), true)))
		AssertTrue(Seen[1] == Release && Seen[2] == Request && Seen[3] == Observer, "the window follows the install from its start")
		AssertTrue(_UpdaterInstallObserver == Observer)
		AssertEqual(false, Start((*) => false))
		AssertTrue(_UpdaterInstallObserver == Former, "an install that did not start is not followed")
		AssertThrows(() => Start(_UVW_Refuse))
		AssertTrue(_UpdaterInstallObserver == Former)
	} finally _UpdaterInstallObserver := Saved[1], _UpdaterInstallObserverEpoch := Saved[2]
}
_UVI_Test("the window follows the install it started", _UVI_Observed)

_UVI_Reported(State, Browser) {
	Page := _UVW_Open(Browser)
	Page.Scripts.Length := 0
	Failed := Map("tag", "v2.0.0", "phase", "failed", "reason_key", "x", "backup_path", "")
	_CLW_ReportInstall(Map("tag", "v2.0.0", "phase", "downloading"))
	AssertEqual('setInstallProgress({"tag":"v2.0.0","phase":"downloading"})', _UVI_Said(Page))
	_CLW_ReportInstall(Failed)
	AssertEqual('setInstallProgress(' . ReleaseInstall_MessageJson(Failed) . ")", _UVI_Said(Page))
	AssertEqual(0, State["boxes"].Length)
	Changelog_Close()
	Boxes := []
	TestMsgBoxResponder((Text, Title, Options) => (Boxes.Push(Text, Title, Options), ""))
	_CLW_ReportInstall(Map("tag", "v2.0.0", "phase", "installing"))
	AssertEqual(0, Boxes.Length)
	_CLW_ReportInstall(Failed)
	AssertEqual(3, Boxes.Length, "a failure is told even when the window is gone")
	AssertTrue(Boxes[1] == t("updater.install_error") && Boxes[2] == WindowTitle(t("updater.window_title")) && Boxes[3] == "Icon!")
}
_UVI_Test("the page follows the install, or a message tells its failure", _UVI_Reported)
