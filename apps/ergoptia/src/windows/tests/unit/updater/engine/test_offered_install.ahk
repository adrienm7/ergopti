; tests/unit/updater/engine/test_offered_install.ahk

; ==============================================================================
; MODULE: Offered Release Tests
; DESCRIPTION:
; From the release a check found to its install: it is offered once, installed only
; when the user asks and not while paused, and the window that follows an install
; stops following it when it does not start. Its notes are data in a shared page,
; whose only right is to ask for a link.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\manual_check.ahk





; =============================================
; =============================================
; ======= 1/ Offering and installing it =======
; =============================================
; =============================================

_UpdOff_Publish(Check) {
	global UPDATER_LATEST_RELEASE
	Release := {Tag: "v2.0.0"}
	Publish(Refusals*) => UpdaterDoubles_With(Refusals, () => _Updater_PublishOneClickRelease(Release, Check.Request))
	AssertFalse(Publish([_Updater_TryPublishRelease, (*) => false]))
	AssertEqual("", Check.Seen(), "a release that is refused is not in the menu")
	AssertFalse(Publish([_Updater_RequestMayPublish, (*) => false]))
	AssertEqual("menu 0", Check.Seen(), "the menu names it, no window opens for a check that ended")
	AssertTrue(UPDATER_LATEST_RELEASE == Release)
	AssertTrue(Publish())
	AssertEqual("menu 0, offer", Check.Seen())
}
Test("Offered release: a check offers what it found once (updater-offered-install)", () => ManualCheck_With(_UpdOff_Publish))

_UpdOff_Activate(Check) {
	Release := {Tag: "v2.0.0"}, Starts := true, Installs := [], Notices := UpdaterNotices(), Started := 0
	Install(Arguments*) {
		Installs.Push(Arguments)
		return Starts
	}
	Activate(Refusals*) {
		Doubles := [[Updater_DownloadAndInstall, Install], [NotifierSend, Notices]]
		Doubles.Push(Refusals*)
		return UpdaterLog_Of(() => Started := UpdaterDoubles_With(Doubles, () => _Updater_ActivateCachedRelease(Release, Check.Request)))
	}
	AssertEqual("[SUCCESS] [Updater] One-click check: new version v2.0.0 found — installing.`n", Activate())
	AssertTrue(Started)
	AssertTrue(Installs.Length == 1 && Installs[1][1] == Release && Installs[1][2] == Check.Request)
	Starts := false
	AssertEqual("", Activate(), "an install that does not start is not announced")
	AssertEqual(false, Started)
	Starts := true
	AssertEqual("", Activate([_Updater_RequestMayPublish, (*) => false]))
	AssertEqual(false, Started)
	AssertEqual(2, Installs.Length, "a request that ended installs nothing")
	Suspend(1)
	Activate()
	Suspend(0)
	AssertEqual(false, Started)
	AssertEqual(2, Installs.Length, "nothing is installed while paused")
	AssertEqual(1, Notices.Seen.Length, "and the user is told")
}
Test("Offered release: it is installed when the user asks, not while paused (updater-offered-install)",
	() => ManualCheck_With(_UpdOff_Activate))

_UpdOff_Versions(Check) {
	global UPDATER_CHANNEL
	UPDATER_CHANNEL := "dev"
	Opened := []
	UpdaterDoubles_With([[Changelog_Open, (Channel) => Opened.Push(Channel)]], () => Updater_ShowChangelog("item", 3))
	AssertTrue(Opened.Length == 1 && Opened[1] == "dev", "the Versions window opens on the channel in use")
}
Test("Offered release: the Versions window opens on the user's channel (updater-offered-install)",
	() => ManualCheck_With(_UpdOff_Versions))





; ==========================================
; ==========================================
; ======= 2/ The window that follows =======
; ==========================================
; ==========================================

_UpdOff_Follow(Check) {
	global _UpdaterInstallObserver, _UpdaterInstallObserverEpoch
	Saved := [_UpdaterInstallObserver, _UpdaterInstallObserverEpoch]
	Before(*) => "before"
	Follower(*) => "follower"
	Release := {Tag: "v2.0.0"}, Owner := Map("owner", 1), Current := Owner, Answer := true, Calls := []
	Install(Arguments*) {
		Calls.Push(Arguments)
		AssertTrue(_UpdaterInstallObserver == Follower, "the window follows from the start")
		if Answer is Error
			throw Answer
		return Answer
	}
	Start(Failed*) {
		_UpdaterInstallObserver := Before, _UpdaterInstallObserverEpoch := 10
		return UpdaterDoubles_With([[Updater_DownloadAndInstall, Install], [_Updater_GetManagedFailureOwnerFor, (Request, Wanted) =>
			(AssertTrue(Request == Check.Request && Wanted == Release), Current)]],
			() => _Updater_StartObservedInstall(Release, Follower, Check.Request, Failed*))
	}
	Left(Observer, Epoch, Label) {
		AssertTrue(_UpdaterInstallObserver == Observer, Label)
		AssertEqual(Epoch, _UpdaterInstallObserverEpoch, Label)
	}
	try {
		AssertTrue(Start())
		Left(Follower, 11, "an install that started is followed")
		AssertTrue(Calls[1][1] == Release && Calls[1][2] == Check.Request)
		AssertEqual(0, Calls[1][6], "a first install repeats no failure")
		AssertFalse(Calls[1].Has(3), "the pause is read when it starts")
		AssertTrue(Start(Owner))
		AssertTrue(Calls[2][6] == Owner, "a retry says which failure it repeats")
		for Refused in [false, 0, "started"] {
			Answer := Refused
			AssertEqual(0, Start())
			Left(Before, 12, "an install that did not start is not followed")
		}
		Answer := Error("no memory")
		AssertThrows(() => Start())
		Left(Before, 12, "nor one that failed to start")
		Answer := true, Current := 0, Count := Calls.Length
		AssertEqual(0, Start(Owner))
		Left(Before, 10, "a failure that is no longer the last one")
		AssertEqual(0, Start(1))
		Left(Before, 10, "a failure that is none")
		AssertEqual(Count, Calls.Length, "nothing is installed then")
	} finally
		_UpdaterInstallObserver := Saved[1], _UpdaterInstallObserverEpoch := Saved[2]
}
Test("Offered release: a window follows the install it started, and only it (updater-offered-install)",
	() => ManualCheck_With(_UpdOff_Follow))

_UpdOff_Restore() {
	global _UpdaterInstallObserver, _UpdaterInstallObserverEpoch
	Saved := [_UpdaterInstallObserver, _UpdaterInstallObserverEpoch]
	try UpdaterLog_Of(_UpdOff_RestoreOnce)
	finally _UpdaterInstallObserver := Saved[1], _UpdaterInstallObserverEpoch := Saved[2]
}

_UpdOff_RestoreOnce() {
	global _UpdaterInstallObserver, _UpdaterInstallObserverEpoch
	Before(*) => 0
	Follower(*) => 0
	_UpdaterInstallObserver := Before, _UpdaterInstallObserverEpoch := 3
	for Unknown in [1, Map("owner", 1)]
		AssertEqual(0, _Updater_AdmitInstallObserver({}, Follower, 0, Unknown), "a failure nobody knows")
	AssertTrue(_UpdaterInstallObserver == Before)
	First := _Updater_AdmitInstallObserver({}, Follower, 0)
	AssertEqual(4, First["epoch"])
	Second := _Updater_AdmitInstallObserver({}, Follower, 0)
	AssertEqual(0, _Updater_RestoreInstallObserver(First), "an older install leaves the newer one's window")
	AssertTrue(_UpdaterInstallObserver == Follower && _UpdaterInstallObserverEpoch == 5)
	AssertEqual(1, _Updater_RestoreInstallObserver(Second))
	AssertTrue(_UpdaterInstallObserver == Follower && _UpdaterInstallObserverEpoch == 6)
}
Test("Offered release: an older install does not take the window of a newer one (updater-offered-install)", _UpdOff_Restore)





; ====================================
; ====================================
; ======= 3/ The release notes =======
; ====================================
; ====================================

; A browser that remembers what it was asked, in order.
class _UpdOff_Browser {
	Calls := [], Refuses := ""

	CoreWebView2 => this

	Note(Name, Arguments*) {
		if Name == this.Refuses
			throw Error("closed")
		Text := Name
		for Argument in Arguments
			Text .= "|" . Argument
		this.Calls.Push(Text)
	}

	SetVirtualHostNameToFolderMapping(Host, Folder, Access) => this.Note("map", Host, Folder, Access)

	AddScriptToExecuteOnDocumentCreated(Script) => this.Note("seed", Script)

	WebMessageReceived(Handler) {
		this.Note("listen"), this.Handler := Handler
		return "subscription"
	}

	Navigate(Url) => this.Note("open", Url)
}

_UpdOff_Notes() {
	global RELEASE_NOTES_VHOST, _SharedDir, CHANGELOG_HOST_ACCESS_ALLOW
	Browser := _UpdOff_Browser(), Tracked := [], Given := 0, Heard := []
	Load(Release) => UpdaterDoubles_With([[ReadingPrefs_Track, (View) => Tracked.Push(View)], [_CLW_NewBridgeSessionToken, () => "token"],
		[_Updater_ReleaseNotesUrl, () => "https://page"], [_Updater_ReleaseNotesSeed, (Body, Session) => "seed " . Body . " " . Session],
		[_Updater_OnReleaseNotesMessage, (Arguments*) => Heard.Push(Arguments)]], () => _Updater_NavigateReleaseNotes(Browser, Release))
	Log := UpdaterLog_Of(() => Given := Load({Tag: "v2.0.0", Body: "Notes"}))
	AssertEqual("[START] [Updater] Loading the release notes pane for v2.0.0…`n"
		. "[SUCCESS] [Updater] Release notes pane navigation issued for v2.0.0.`n", Log)
	AssertEqual("subscription", Given, "the caller keeps what it must end")
	AssertEqual(4, Browser.Calls.Length)
	AssertEqual("map|" . RELEASE_NOTES_VHOST . "|" . _SharedDir . "|" . CHANGELOG_HOST_ACCESS_ALLOW, Browser.Calls[1])
	AssertEqual("seed|seed Notes token", Browser.Calls[2])
	AssertEqual("listen", Browser.Calls[3])
	AssertEqual("open|https://page", Browser.Calls[4], "the page opens once everything is ready")
	AssertTrue(Tracked.Length == 1 && Tracked[1] == Browser)
	UpdaterDoubles_With([[_Updater_OnReleaseNotesMessage, (Arguments*) => Heard.Push(Arguments)]], () => Browser.Handler.Call("sender", "event"))
	AssertEqual("https://page token sender event", Heard[1][1] . " " . Heard[1][2] . " " . Heard[1][3] . " " . Heard[1][4])
	Browser := _UpdOff_Browser()
	Log := UpdaterLog_Of(() => Load({}))
	AssertEqual("seed|seed  token", Browser.Calls[2], "a release without notes shows none")
	AssertContains(Log, "pane for …")
	Browser := _UpdOff_Browser(), Browser.Refuses := "open"
	Refusal := ""
	Refused() {
		try Load({Tag: "v2.0.0"})
		catch as Err
			Refusal := Err.Message
	}
	AssertContains(UpdaterLog_Of(Refused), "[ERROR] [Updater] The release notes pane for v2.0.0 could not load: closed.`n")
	AssertEqual("closed", Refusal, "the caller hears of it")
}
Test("Offered release: its notes load in the shared page (updater-offered-install)", _UpdOff_Notes)

_UpdOff_Seed() {
	global RELEASE_NOTES_VHOST, _I18nLocale, UPDATER_GH_OWNER, UPDATER_GH_REPO, _SharedDir
	Saved := [_I18nLocale, UPDATER_GH_OWNER, UPDATER_GH_REPO, RELEASE_NOTES_VHOST]
	try {
		; Each value would open a tag if the page read it as markup.
		_I18nLocale := "<fr>", UPDATER_GH_OWNER := "<o>", UPDATER_GH_REPO := "<r>", RELEASE_NOTES_VHOST := "<h>"
		Quoted(Text) => JsonStringLiteral(Text, true)
		AssertEqual("window.__i18n_base=" . Quoted("https://" . RELEASE_NOTES_VHOST . "/core/i18n/data/locales/")
			. ";window._i18n_locale=" . Quoted("<fr>") . ";READING;window.__release_notes={body:" . Quoted("<b>") . ",owner:"
			. Quoted(UPDATER_GH_OWNER) . ",repo:" . Quoted(UPDATER_GH_REPO) . ",session:" . Quoted("<s>") . "};",
			UpdaterDoubles_With([[ReadingPrefs_SeedScript, () => "READING;"]], () => _Updater_ReleaseNotesSeed("<b>", "<s>")))
	} finally
		_I18nLocale := Saved[1], UPDATER_GH_OWNER := Saved[2], UPDATER_GH_REPO := Saved[3], RELEASE_NOTES_VHOST := Saved[4]
	Prefix := "https://" . RELEASE_NOTES_VHOST . "/"
	Url := _Updater_ReleaseNotesUrl()
	AssertTrue(RegExMatch(Url, "^https://[a-z.]+/(.+)\?cb=(\d+)$", &Part) > 0, Url)
	AssertEqual(1, InStr(Url, Prefix))
	AssertTrue(FileExist(_SharedDir . "\" . StrReplace(Part[1], "/", "\")) != "", "the page exists")
	AssertTrue(Abs(A_TickCount - Part[2]) < TEST_NATIVE_SETTLE_TIMEOUT_MS, "each opening has its own address")
	AssertTrue(FileExist(_SharedDir . "\core\i18n\data\locales\en.json") != "", "and so do its texts")
}
Test("Offered release: the notes are data for the page (updater-offered-install)", _UpdOff_Seed)

_UpdOff_Link() {
	Opened := [], Answer := 0
	Good := Map("action", "open_url", "url", "https://u", "session", "s1")
	Send(Message, Source := "page") => UpdaterLog_Of(() => Answer := UpdaterDoubles_With(
		[[_Updater_OpenManualUrl, (Resolve, Request) => (Opened.Push([Resolve(), Request]), "opened")]],
		() => _Updater_OnReleaseNotesMessage("page", "s1", 0, {Source: Source, TryGetWebMessageAsString: (*) => Message()})))
	Text(Changes*) {
		Message := Good.Clone()
		loop Changes.Length // 2
			if Changes[A_Index * 2] == ""
				Message.Delete(Changes[A_Index * 2 - 1])
			else
				Message[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
		Json := ""
		for Key, Value in Message
			Json .= (A_Index > 1 ? "," : "{") . '"' . Key . '":"' . Value . '"'
		return () => Json . "}"
	}
	Unread() {
		throw Error("gone")
	}
	AssertEqual("", Send(Text()))
	AssertEqual("opened", Answer)
	AssertEqual("https://u", Opened[1][1])
	AssertEqual(UPDATER_REQUEST_ORIGIN_MANUAL, Opened[1][2].Origin, "a click asks for itself")
	Send(Text("url", ""))
	AssertEqual("", Opened[2][1], "a link without address is refused by who opens links")
	Refused(Log, Expected, Label) {
		AssertEqual(Expected, Log, Label)
		AssertEqual(false, Answer, Label)
		AssertEqual(2, Opened.Length, Label)
	}
	Refused(Send(Text(), "other"), "[WARNING] [Updater] Release notes pane: rejected a message from another document.`n", "another page")
	Refused(Send(Unread), "[ERROR] [Updater] Could not read changelog bridge message: gone.`n", "a message that cannot be read")
	AssertContains(Send(() => "{"), "[WARNING] [Updater] Release notes pane: rejected an unreadable message (")
	AssertEqual(false, Answer)
	Odd := "[WARNING] [Updater] Release notes pane: rejected a message without the session or with another action.`n"
	for Message in [() => "[]", Text("session", "S1"), Text("session", ""), Text("action", "Open_url"), Text("action", "")]
		Refused(Send(Message), Odd, "case " . A_Index)
}
Test("Offered release: the page may only ask for a link (updater-offered-install)", _UpdOff_Link)
