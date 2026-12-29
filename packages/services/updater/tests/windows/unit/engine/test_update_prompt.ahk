; tests/unit/updater/engine/test_update_prompt.ahk

; ==============================================================================
; MODULE: Update Prompt Tests
; DESCRIPTION:
; The window that offers a release, and the ways to it: a click on the balloon
; or in the tray menu. It names the release, installs only on its button, and
; never outlives the request that asked for it. The window is real; the page
; that shows the notes is a double.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/install_state.ahk

; Runs Fn(Install, Page) with a page controller that remembers its calls.
_TUPR_With(Fn, Doubles := []) {
	global _Updater_PromptGui, WebView2
	AssertFalse(IsSet(WebView2), "the suite loads no page control")
	Page := {Closed: 0, Filled: 0, Notes: [], Host: 0}
	Create(This, Hwnd, *) {
		Page.Host := Hwnd
		Page.Settings := {}
		return {CoreWebView2: {Settings: Page.Settings}, Fill: (*) => Page.Filled += 1, Close: (*) => Page.Closed += 1}
	}
	WebView2 := {create: Create}
	All := [[WebView_RequireAvailable, (*) => true], [WebView_SharedEnvironment, (*) => 0],
		[_Updater_NavigateReleaseNotes, (Controller, Release) => (Page.Notes.Push(Release.Tag), {Bridge: 1})]]
	All.Push(Doubles*)
	Run(Install) {
		try
			Fn(Install, Page)
		finally if IsSet(_Updater_PromptGui)
			_Updater_CloseGui(_Updater_PromptGui)
	}
	try
		UpdaterInstall_With(Run, All)
	finally
		WebView2 := unset
}

_TUPR_Release(Changes := {}) {
	Release := UpdaterInstall_Release()
	Release.PublishedAt := "2026-12-24T08:00:00Z", Release.HtmlUrl := "https://example.invalid/v9.9.9"
	for Name, Value in Changes.OwnProps()
		Release.%Name% := Value
	return Release
}

; The words and buttons of the open window, in order.
_TUPR_Words() {
	global _Updater_PromptGui
	Words := []
	for Hwnd, Control in _Updater_PromptGui
		if Control.Text != ""
			Words.Push(Control.Type . ":" . Control.Text)
	return Words
}

_TUPR_Button(Key) {
	global _Updater_PromptGui
	for Hwnd, Control in _Updater_PromptGui
		if Control.Type == "Button" && Control.Text == t(Key)
			return Control
	throw Error("no button " . Key)
}

; Clicks a button as the user does, and waits for what it does.
_TUPR_Click(Key, Done) {
	SendMessage(0xF5, 0, 0, _TUPR_Button(Key))
	UpdaterWait_Until(Done, "the button does nothing: " . Key)
}

_TUPR_Closed() {
	global _Updater_PromptGui
	return !IsSet(_Updater_PromptGui)
}





; =============================
; =============================
; ======= 1/ The window =======
; =============================
; =============================

_TUPR_Shows() {
	_TUPR_With(Check)
	Check(Install, Page) {
		global _Updater_PromptGui
		Manual := () => _Updater_NewRequestContext("manual", false)
		Updater_ShowUpdatePrompt("v9.9.9", Manual())
		AssertFalse(IsSet(_Updater_PromptGui), "nothing to offer, no window")
		Updater_ShowUpdatePrompt(_TUPR_Release(), Manual())
		Window := _Updater_PromptGui
		AssertTrue(DllCall("IsWindowVisible", "Ptr", Window.Hwnd))
		AssertContains(Window.Title, t("updater.update_window_title"))
		Words := _TUPR_Words()
		Wanted := ["Text:" . Format(t("updater.update_dialog_header"), "v9.9.9"), "Text:2026-12-24",
			"Text:" . t("updater.update_dialog_changelog"), "Button:" . t("updater.update_dialog_install"),
			"Button:" . t("updater.update_dialog_open"), "Button:" . t("updater.update_dialog_later")]
		AssertEqual(Wanted.Length, Words.Length)
		for Index, Text in Wanted
			AssertEqual(Text, Words[Index])
		AssertEqual("v9.9.9", Page.Notes[1], "the notes of this release")
		AssertEqual(1, Page.Filled)
		AssertTrue(DllCall("IsChild", "Ptr", Window.Hwnd, "Ptr", Page.Host), "the notes stand inside the window")
		for Name in ["AreDevToolsEnabled", "AreDefaultContextMenusEnabled", "IsStatusBarEnabled", "AreBrowserAcceleratorKeysEnabled"]
			AssertEqual(false, Page.Settings.%Name%, "the notes are no browser: " . Name)
		Log := UpdaterLog_Of(() => Updater_ShowUpdatePrompt(_TUPR_Release(), Manual()))
		AssertContains(Log, "[DEBUG] [Updater] Update prompt already open")
		AssertTrue(_Updater_PromptGui == Window, "a second click brings the same window forward")
		AssertEqual(1, Page.Notes.Length)
		_TUPR_Click("updater.update_dialog_later", _TUPR_Closed)
		AssertFalse(DllCall("IsWindow", "Ptr", Window.HasProp("Hwnd") ? Page.Host : 0), "the window is gone")
		AssertEqual(1, Page.Closed, "with its page")
		AssertEqual(0, Install.Workers.Length, "later installs nothing")
		for Release in [_TUPR_Release({PublishedAt: ""}), UpdaterInstall_Release()] {
			Updater_ShowUpdatePrompt(Release, Manual())
			AssertEqual(5, _TUPR_Words().Length, "a release without a date shows none")
			PostMessage(0x10, 0, 0, , _Updater_PromptGui)
			UpdaterWait_Until(_TUPR_Closed, "the close box closes the window")
		}
	}
}
Test("updater prompt: the window names the release and closes without installing", _TUPR_Shows)

_TUPR_Refuses() {
	_TUPR_With(Unavailable, [[WebView_RequireAvailable, (*) => false]])
	Unavailable(Install, Page) {
		global _Updater_PromptGui
		Updater_ShowUpdatePrompt(_TUPR_Release(), _Updater_NewRequestContext("manual", false))
		AssertFalse(IsSet(_Updater_PromptGui), "without WebView2 the prompt is not opened half empty")
		AssertEqual(0, Page.Host)
	}
	Raises(*) {
		throw Error("no page")
	}
	Refused := []
	_TUPR_With(Fails, [[_Updater_NavigateReleaseNotes, Raises], [WebView_RefuseUnavailable, (Surface, Why, *) => (Refused.Push(Surface . "|" . Why), false)]])
	Fails(Install, Page) {
		global _Updater_PromptGui
		AssertEqual(false, Updater_ShowUpdatePrompt(_TUPR_Release(), _Updater_NewRequestContext("manual", false)))
		AssertFalse(IsSet(_Updater_PromptGui))
		AssertEqual("update prompt|no page", Refused[1])
		AssertEqual(1, Page.Closed)
	}
}
Test("updater prompt: without its page the window refuses in words", _TUPR_Refuses)

; The channel changes while the window is being built.
_TUPR_Overtaken() {
	Steps := 0, Limit := 0
	Policy(Args*) => (Steps += 1, Steps <= Limit)
	_TUPR_With(Check, [[_Updater_RequestMayPublish, Policy]])
	Check(Install, Page) {
		global _Updater_PromptGui
		Request := _Updater_NewRequestContext("manual", false)
		loop 4 {
			Steps := 0, Limit := A_Index - 1
			Updater_ShowUpdatePrompt(_TUPR_Release(), Request)
			AssertEqual(A_Index, Steps)
			AssertFalse(IsSet(_Updater_PromptGui), "overtaken at step " . A_Index)
			AssertEqual(A_Index == 4 ? 1 : 0, Page.Notes.Length, "an overtaken prompt loads no page")
		}
		Steps := 0, Limit := 4
		Updater_ShowUpdatePrompt(_TUPR_Release(), Request)
		AssertTrue(IsSet(_Updater_PromptGui))
		Steps := 0, Limit := 1
		Updater_ShowUpdatePrompt(_TUPR_Release(), Request)
		AssertFalse(IsSet(_Updater_PromptGui), "an overtaken request closes the window it brought forward")
	}
}
Test("updater prompt: a prompt overtaken while it opens is closed", _TUPR_Overtaken)





; ==============================
; ==============================
; ======= 2/ The buttons =======
; ==============================
; ==============================

_TUPR_Buttons() {
	Opened := [], Installed := []
	_TUPR_With(Check, [[Run, (Url, *) => Opened.Push(Url)],
		[Updater_DownloadAndInstall, (Release, Request, *) => Installed.Push([Release, Request])]])
	Check(Install, Page) {
		global _Updater_PromptGui
		Release := _TUPR_Release()
		Updater_ShowUpdatePrompt(Release, _Updater_NewRequestContext("manual", false))
		_TUPR_Click("updater.update_dialog_open", () => Opened.Length == 1)
		AssertEqual("https://example.invalid/v9.9.9", Opened[1])
		AssertTrue(IsSet(_Updater_PromptGui), "reading more keeps the offer")
		_TUPR_Click("updater.update_dialog_install", () => _TUPR_Closed() && Installed.Length == 1)
		AssertEqual(1, Installed.Length)
		AssertTrue(Installed[1][1] == Release)
		AssertEqual("manual", Installed[1][2].Origin)
		for Other in ["v9.9.9", UpdaterInstall_Release(), _TUPR_Release({HtmlUrl: ""})] {
			AssertTrue(_Updater_OpenPromptReleaseUrl(Other))
			AssertEqual(Updater_ReleasesPageUrl(), Opened[Opened.Length], "without its own page, the list of releases")
		}
		Count := Opened.Length
		AssertTrue(_Updater_OpenPromptReleaseUrl(Release, true), "a pause does not stop reading")
		AssertEqual(Count + 1, Opened.Length)
		UpdaterDoubles_With([[_Updater_RequestMayPublish, (*) => false]], () => AssertEqual(false, _Updater_OpenPromptReleaseUrl(Release)))
		AssertEqual(Count + 1, Opened.Length)
		Raises(*) {
			throw Error("no browser")
		}
		Log := UpdaterLog_Of(() => UpdaterDoubles_With([[Run, Raises]], () => AssertEqual(false, _Updater_OpenPromptReleaseUrl(Release))))
		AssertEqual("[ERROR] [Updater] Could not open update URL 'https://example.invalid/v9.9.9': no browser.`n", Log)
	}
}
Test("updater prompt: only its button installs, the other opens the release's page", _TUPR_Buttons)

; The page of the notes is still being created when the user answers: that creation
; pumps messages. A window destroyed under it makes it fail, wherever it was asked.
_TUPR_ClickedWhileOpening() {
	Installed := [], Refused := [], Fails := false, Alive := 0
	_TUPR_With(Check, [[Updater_DownloadAndInstall, (Release, *) => Installed.Push(Release.Tag)],
		[WebView_RefuseUnavailable, (*) => (Refused.Push(1), false)]])
	Check(Install, Page) {
		global WebView2, _Updater_PromptGui
		Create := WebView2.create
		Clicked(This, Hwnd, *) {
			Window := _Updater_PromptGui, Handle := Window.Hwnd
			_TUPR_Click("updater.update_dialog_install", () => Installed.Length > 0 && _TUPR_Closed())
			Alive := DllCall("IsWindow", "Ptr", Hwnd, "Int")
			AssertFalse(DllCall("IsWindowVisible", "Ptr", Handle, "Int"), "the user sees it close")
			if Fails
				throw OSError(0x80004004)
			return Create(This, Hwnd)
		}
		WebView2.create := Clicked
		for Failing in [false, true] {
			Fails := Failing, Alive := 0, Installed.Length := 0, Closed := Page.Closed
			Updater_ShowUpdatePrompt(_TUPR_Release(), _Updater_NewRequestContext("manual", false))
			AssertTrue(Alive, "the page keeps its window until it is created")
			AssertEqual(1, Installed.Length, "the update starts at once")
			AssertFalse(DllCall("IsWindow", "Ptr", Page.Host, "Int"), "then the window is gone")
			AssertFalse(IsSet(_Updater_PromptGui))
			AssertEqual(Closed + (Failing ? 0 : 1), Page.Closed)
		}
		AssertEqual(0, Refused.Length, "a window the user closed excuses itself for nothing")
	}
}
Test("updater prompt: a click while the notes open waits to destroy the window (updater-prompt-early-click)", _TUPR_ClickedWhileOpening)

_TUPR_InstallPaused() {
	Said := [], Installed := []
	_TUPR_With(Check, [[NotifierSend, (Text, *) => (Said.Push(Text), true)], [Updater_DownloadAndInstall, (*) => Installed.Push(1)]])
	Check(Install, Page) {
		global _Updater_PromptGui
		Updater_ShowUpdatePrompt(_TUPR_Release(), _Updater_NewRequestContext("manual", false))
		Suspend(1)
		try
			AssertEqual(false, _Updater_InstallPromptRelease(_Updater_PromptGui, _TUPR_Release()))
		finally
			Suspend(0)
		AssertEqual(t("script_control.paused"), Said[1])
		AssertEqual(0, Installed.Length)
		AssertTrue(IsSet(_Updater_PromptGui), "the offer stays for the end of the pause")
	}
}
Test("updater prompt: a paused driver keeps the offer and says why", _TUPR_InstallPaused)

; Another window of the updater shares the closing function.
_TUPR_ClosesOnlyItself() {
	_TUPR_With(Check)
	Check(Install, Page) {
		global _Updater_PromptGui
		Updater_ShowUpdatePrompt(_TUPR_Release(), _Updater_NewRequestContext("manual", false))
		Order := []
		Bridge := {}
		Bridge.DefineProp("__Delete", {Call: (*) => Order.Push("bridge")})
		Other := Gui()
		Other.WVSub := Bridge, Bridge := 0
		Other.WVC := {Close: (*) => Order.Push("page")}
		_Updater_CloseGui(Other)
		AssertEqual("bridge", Order[1], "the page's listener ends before the page")
		AssertEqual("page", Order[2])
		AssertTrue(IsSet(_Updater_PromptGui), "the offer is another window")
		Plain := Gui()
		Plain.WVC := {Close: (*) => (Order.Push("raised"), Missing())}
		Missing() {
			throw Error("closed twice")
		}
		_Updater_CloseGui(Plain)
		AssertEqual("raised", Order[3])
		AssertThrows(() => Plain.Hwnd, "a page that fails to close does not keep its window")
		_Updater_CloseGui(Gui())
	}
}
Test("updater prompt: closing one window leaves the offer open", _TUPR_ClosesOnlyItself)





; =======================================
; =======================================
; ======= 3/ The way to the offer =======
; =======================================
; =======================================

_TUPR_FromTheTray() {
	Shown := [], Asked := [], Boxes := 0
	_TUPR_With(Check, [[Updater_ShowUpdatePrompt, (Release, Request) => Shown.Push([Release, Request])],
		[_Updater_FetchLatestJsonAsync, (Channel, Request, OnJson) => Asked.Push([Channel, Request, OnJson])]])
	Check(Install, Page) {
		global UPDATER_LATEST_RELEASE, UPDATER_CHANNEL, _UpdaterChannelEpoch
		Had := IsSet(UPDATER_LATEST_RELEASE), Saved := Had ? UPDATER_LATEST_RELEASE : ""
		try {
			Known := _TUPR_Release()
			UPDATER_LATEST_RELEASE := Known
			Updater_ShowAvailableUpdate()
			AssertTrue(Shown[1][1] == Known, "a known release is offered at once")
			AssertEqual("manual", Shown[1][2].Origin)
			AssertEqual(0, Asked.Length)
			loop 2 {
				UPDATER_LATEST_RELEASE := ""
				if A_Index == 2
					UPDATER_LATEST_RELEASE := unset
				Install.Boxes := []
				Updater_ShowAvailableUpdate()
				AssertEqual(Format(t("updater.checking"), _Updater_ChannelLabel(UPDATER_CHANNEL)) . "|Iconi T2", Install.Boxes[1])
				AssertEqual(A_Index, Asked.Length)
			}
			AssertEqual(UPDATER_CHANNEL, Asked[1][1])
			Asked[1][3].Call('{"tag_name":"v9999.0.0","html_url":"h","published_at":"p","body":"b","prerelease":false}', Asked[1][2])
			Offered := Shown[2][1]
			AssertEqual("v9999.0.0 h p b", Offered.Tag . " " . Offered.HtmlUrl . " " . Offered.PublishedAt . " " . Offered.Body)
			AssertEqual(false, Offered.Prerelease)
			AssertContains(Offered.RawJson, "v9999.0.0")
			Install.Boxes := []
			UpdaterDoubles_With([[Updater_IsLocalSource, () => true]], Updater_ShowAvailableUpdate)
			AssertEqual(t("updater.local_source") . "|Iconi", Install.Boxes[1])
			AssertEqual(2, Asked.Length, "a source run asks nothing")
		} finally
			UPDATER_LATEST_RELEASE := Had ? Saved : unset
	}
}
Test("updater prompt: the tray offers the known release or looks for one", _TUPR_FromTheTray)

_TUPR_Answers() {
	Shown := []
	_TUPR_With(Check, [[Updater_ShowUpdatePrompt, (Release, *) => Shown.Push(Release)], [_Updater_InstalledChannel, () => "main"]])
	Check(Install, Page) {
		global _UpdaterChannelEpoch, UPDATER_NO_CHANNEL_RELEASE
		Answer(Json, Terminal := 0, Before := () => 0) {
			Install.Boxes := []
			Request := _Updater_NewRequestContext("manual", false, "main")
			Before()
			Install.Log := UpdaterLog_Of(() => _Updater_ShowAvailableUpdateCallback(Json, Request, Terminal, , , "1.0.0"))
			return Install.Boxes.Length ? Install.Boxes[1] : ""
		}
		AssertEqual(t("updater.no_connection") . "|Icon!", Answer(""))
		AssertEqual(_Updater_NoChannelReleaseMessage("main") . "|Iconi", Answer(UPDATER_NO_CHANNEL_RELEASE))
		AssertEqual(t("updater.parse_failed") . "|Icon!", Answer('{"name":"x"}'))
		AssertEqual(Format(t("updater.up_to_date"), "1.0.0") . "|Iconi", Answer('{"tag_name":"v1.0.0"}'))
		AssertEqual("[INFO] [Updater] Update prompt not shown: 1.0.0 is up to date (latest v1.0.0, channel main).`n", Install.Log)
		AssertEqual("", Answer("", _Updater_NewAsyncCancellation("test end")))
		AssertEqual("[DEBUG] [Updater] Manual update check cancelled (test end).`n", Install.Log)
		AssertEqual("", Answer("", , () => _UpdaterChannelEpoch += 1), "another channel was chosen")
		AssertEqual(0, Shown.Length)
		; The answer is read, then the channel changes before anything is shown.
		Late(Json) {
			Install.Boxes := []
			Overtake(*) => _UpdaterChannelEpoch += 1
			Request := _Updater_NewRequestContext("manual", false, "main")
			UpdaterDoubles_With([[LoggerInfo, Overtake], [_Updater_ParsePrerelease, (*) => Overtake()]],
				() => _Updater_ShowAvailableUpdateCallback(Json, Request, 0, , , "1.0.0"))
			AssertEqual(0, Install.Boxes.Length + Shown.Length)
		}
		Late('{"tag_name":"v1.0.0"}'), Late('{"tag_name":"v2.0.0"}')
	}
}
Test("updater prompt: a search from the tray is answered in one box", _TUPR_Answers)
