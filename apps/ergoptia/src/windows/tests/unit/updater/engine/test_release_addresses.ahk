; tests/unit/updater/engine/test_release_addresses.ahk

; ==============================================================================
; MODULE: Release Address Tests
; DESCRIPTION:
; The addresses the updater asks and the pages it opens, against the shared
; settings, and the pages it refuses to open: a link of a release's notes comes
; from outside, and only this project's own pages may reach the browser.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\function_double.ahk





; ==================================
; ==================================
; ======= 1/ The known pages =======
; ==================================
; ==================================

_UpdAddr_Shared() {
	global _SharedDir
	return JsonParse(FileRead(_SharedDir . "\updater\data\defaults.json", "UTF-8"))
}

_UpdAddr_Pages() {
	global BUNDLE_RELEASE_URL
	Shared := _UpdAddr_Shared()
	Fill(Template) => StrReplace(StrReplace(Template, "{owner}", Shared["github"]["owner"]), "{repo}", Shared["github"]["repo"])
	Page := Fill(Shared["release_sources"]["releases_page_url"])
	AssertEqual(Fill(Shared["update_check"]["releases_url"]), Updater_ReleaseApiUrl())
	AssertEqual(Fill(Shared["release_sources"]["atom_feed_url"]), Updater_ReleaseFeedUrl())
	AssertEqual(Page, Updater_ReleasesPageUrl())
	Saved := IsSet(BUNDLE_RELEASE_URL) ? BUNDLE_RELEASE_URL : unset
	try {
		BUNDLE_RELEASE_URL := unset
		AssertEqual(Page . "/latest", Updater_CurrentReleaseUrl(), "a source run opens the newest release")
		for Unstamped in ["", "__BUNDLE_RELEASE_URL__"] {
			BUNDLE_RELEASE_URL := Unstamped
			AssertEqual(Page . "/latest", Updater_CurrentReleaseUrl())
		}
		BUNDLE_RELEASE_URL := Page . "/tag/v1.0.0"
		AssertEqual(Page . "/tag/v1.0.0", Updater_CurrentReleaseUrl(), "a release opens its own page")
		_UpdAddr_Buttons(Page)
	} finally BUNDLE_RELEASE_URL := IsSet(Saved) ? Saved : unset
	SourceRun := Updater_NetworkDocumentUrl(Map("kind", "local", "version", "1.0.0"))
	AssertContains(SourceRun, "/blob/" . UpdateChannels_UnreleasedBuildChannel() . "/", "a source run has no release page")
	AssertContains(Updater_NetworkDocumentUrl(Map("kind", "release", "version", "")),
		"/blob/" . UpdateChannels_UnreleasedBuildChannel() . "/")
}

; The three menu rows that open a page.
_UpdAddr_Buttons(Page) {
	Opened := []
	UpdaterDouble_During([Run, (Url, *) => Opened.Push(Url)], () => (
		AssertTrue(Updater_OpenCurrentRelease("a menu row")),
		AssertTrue(Updater_OpenReleasesPage("a menu row")),
		AssertTrue(Updater_OpenNetworkDocument("a menu row"))))
	AssertEqual(3, Opened.Length)
	AssertEqual(Page . "/tag/v1.0.0", Opened[1])
	AssertEqual(Page, Opened[2])
	AssertEqual(Updater_NetworkDocumentUrl(), Opened[3])
}
Test("Release addresses: each request and each menu row has its shared address (release-addresses)", _UpdAddr_Pages)





; ====================================
; ====================================
; ======= 2/ The refused pages =======
; ====================================
; ====================================

_UpdAddr_Allowed() {
	global UPDATER_GH_OWNER, UPDATER_GH_REPO
	Root := UPDATER_GITHUB_WEB_ROOT . UPDATER_GH_OWNER . "/" . UPDATER_GH_REPO
	for Tail in ["", "/", "?tab=readme", "#top", "/issues/12", "/a..b/c", "/.github/x", "/a/...", "/releases?q=../x",
		"/releases#/../x", "/a%20b", "/caf%C3%A9", "/v1.2.3"]
		AssertTrue(_Updater_IsAllowedManualUrl(Root . Tail), "this project's page: " . Tail)
	for Tail in ["x", ".git", ":80", "/..", "/../x", "/a/..", "/a/../b", "/.", "/./a", "/a/./b", "/a/.", "/%2e%2E/x", "/a/%2E/b",
		"/%2e", "/.%2e/x", "/a%2f..%2fb", "/a%2F..", "/a\b", "/a%5Cb", "/a%0Ab", "/a%7Fb", "/a b", "/a`tb", "/a?b c", "/a#b`n",
		"/a" . Chr(127), "/a?" . Chr(127)]
		AssertFalse(_Updater_IsAllowedManualUrl(Root . Tail), "refused: " . Tail)
	for Tail in ["/..?tab=x", "/a/..#top"]
		AssertFalse(_Updater_IsAllowedManualUrl(Root . Tail), "a way out before a question or an anchor: " . Tail)
	Unreadable(*) {
		throw Error("no text")
	}
	AssertFalse(UpdaterDouble_During([UriDecode, Unreadable], () => _Updater_IsAllowedManualUrl(Root . "/a")),
		"an address that cannot be read")
	for Url in ["", 0, Map(), " " . Root, StrUpper(Root), SubStr(Root, 1, -1), "http" . SubStr(Root, 6), "file:///c:/x"]
		AssertFalse(_Updater_IsAllowedManualUrl(Url), "refused: another address")
}
Test("Release addresses: only this project's own pages may open (release-addresses)", _UpdAddr_Allowed)

_UpdAddr_Opening() {
	global _UpdaterChannelEpoch
	Page := Updater_ReleasesPageUrl()
	Opened := []
	Open := (Url) => Opened.Push(Url)
	Result := ""
	Log(Resolve, RunFn := Open, Request := unset) => UpdaterLog_Of(
		() => Result := _Updater_OpenManualUrl(Resolve, Request?, false, 0, RunFn))
	AssertEqual("", Log(() => Page))
	AssertTrue(Result)
	AssertEqual(Page, Opened[1])
	AssertEqual("[WARNING] [Updater] Refused a manual URL outside the repository HTTPS allowlist.`n",
		Log(() => "https://example.test/"))
	AssertFalse(Result)
	Broken(*) {
		throw Error("no browser")
	}
	AssertEqual("[WARNING] [Updater] Failed to open release URL: no browser.`n", Log(() => Page, Broken))
	AssertFalse(Result)
	Resolved := 0
	Log(() => (Resolved += 1, Page), , 0)
	AssertFalse(Result, "a click without its request opens nothing")
	AssertEqual(0, Resolved, "and does not even look for the address")
	Saved := _UpdaterChannelEpoch
	try {
		Log(() => (_UpdaterChannelEpoch += 1, Page))
		AssertFalse(Result, "a click overtaken by a channel change opens nothing")
	} finally _UpdaterChannelEpoch := Saved
	AssertEqual(1, Opened.Length)
}
Test("Release addresses: a click opens one allowed page or says why not (release-addresses)", _UpdAddr_Opening)





; ===============================
; ===============================
; ======= 3/ The settings =======
; ===============================
; ===============================

_UpdAddr_Settings() {
	Shared := _UpdAddr_Shared()
	AssertEqual(Shared["archive_transfer"]["archive_idle_timeout_ms"], UPDATER_HTTP_DOWNLOAD_RECEIVE_TIMEOUT_MS)
	AssertEqual(Shared["archive_transfer"]["phase_timeout_ms"]["archive"], UPDATER_HTTP_DOWNLOAD_DEADLINE_MS)
	AssertEqual(524288, UPDATER_MIN_EXE_SIZE_BYTES, "a smaller program is a cut download")
	; A check waits 5 s for the name, 15 s for the connection and 30 s each way.
	AssertEqual(5000, UPDATER_HTTP_RESOLVE_TIMEOUT_MS)
	AssertEqual(15000, UPDATER_HTTP_CONNECT_TIMEOUT_MS)
	AssertEqual(30000, UPDATER_HTTP_SEND_TIMEOUT_MS)
	AssertEqual(30000, UPDATER_HTTP_RECEIVE_TIMEOUT_MS)
	AssertEqual(250, UPDATER_ASYNC_POLL_MS, "it is asked for its answer four times a second")
	AssertEqual(340, UPDATER_ASYNC_MAX_POLLS, "for those 80 s and 5 s more")
	AssertEqual(25, UPDATER_CHANNEL_RELOAD_POLL_MS)
	AssertEqual(10000, UPDATER_CHANNEL_RELOAD_QUIESCE_TIMEOUT_MS, "a channel change waits 10 s for the running requests")
	AssertEqual(2, UPDATER_BACKGROUND_ARM_MAX_ATTEMPTS)
	; The names a user's configuration and stored files already hold.
	AssertEqual("updater", UPDATER_INI_SECTION)
	AssertEqual("channel", UPDATER_INI_KEY)
	AssertEqual("check_interval_seconds", UPDATER_INI_INTERVAL_KEY)
	AssertEqual("ergopti-release-list-v1", UPDATER_LIST_CACHE_MAGIC)
	AssertEqual("release_list.cache", UPDATER_LIST_CACHE_FILE)
}
Test("Release addresses: the waits and the stored names keep their values (release-addresses)", _UpdAddr_Settings)
