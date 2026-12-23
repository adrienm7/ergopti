; tests/unit/updater/engine/test_result_dialog_states.ahk

; ==============================================================================
; MODULE: Update Check Window (Windows)
; DESCRIPTION:
; Drives the update-check window's host without opening a window
; (_UC_PresentFn captures what it would show):
; 1. "checking" names the checked channel; an answer of another check is
;    ignored; a failure names its reason's locale key and today's log;
; 2. the page's state message carries every field the shared page reads, and
;    the page's messages act only for the open window, as actions; a cancelled
;    check closes only the window that still shows it;
; 3. the actions act on the answer the window holds: Update installs only an
;    offered release and closes, a switch goes only to a listed channel, Report
;    names the updater and the cause, the log opens only for a failure; a
;    click while the driver is paused drives no updater action;
; 4. the native window composes the page's sentences, placeholders filled, and
;    replaces a WebView2 that could not be created without losing the check;
; 5. a manual check keeps the other channels with a newer release on its
;    request; a background check does not.
; ==============================================================================

#Requires AutoHotkey v2.0

global _TUCD_Presented := []

_TUCD_Capture(State) {
	global _TUCD_Presented
	_TUCD_Presented.Push(State)
	return true
}

; Runs one case with the window replaced by the capture, restoring the host.
_TUCD_Run(Scenario) {
	global _UC_PresentFn, _UC_RequestId, _UC_State, _UC_Release, _TUCD_Presented
	SavedPresent := _UC_PresentFn
	_TUCD_Presented := []
	_UC_PresentFn := _TUCD_Capture
	Saved := _UpdaterTest_SaveRequestState()
	try {
		_UpdaterTest_ResetRequestState()
		Scenario.Call()
	} finally {
		_UC_PresentFn := SavedPresent
		_UC_RequestId := 0
		_UC_State := 0
		_UC_Release := 0
		_UpdaterTest_RestoreRequestState(Saved)
	}
}

_TUCD_Request() {
	global UPDATER_REQUEST_ORIGIN_MANUAL
	return _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false, "dev")
}

_TUCD_Last() {
	global _TUCD_Presented
	return _TUCD_Presented[_TUCD_Presented.Length]
}

_TUCD_CheckingThenAnswer() {
	_TUCD_Run(_TUCD_CheckingThenAnswerCase)
}
_TUCD_CheckingThenAnswerCase() {
	global _TUCD_Presented
	Request := _TUCD_Request()
	AssertTrue(UpdateCheck_Begin(Request, "v0.0.0-dev.144"))
	AssertEqual("checking", _TUCD_Last()["state"])
	AssertEqual("dev", _TUCD_Last()["channel"], "checking names the checked channel")
	Other := _TUCD_Request()
	AssertFalse(UpdateCheck_ShowResult(Other, Map("state", "up_to_date", "current", "v0.0.0-dev.144")),
		"the answer of another check is ignored")
	AssertEqual(1, _TUCD_Presented.Length)
	AssertTrue(UpdateCheck_ShowResult(Request, Map("state", "error", "current", "v0.0.0-dev.144",
		"reason", "no_connection", "detail", "GitHub could not be reached")))
	Shown := _TUCD_Last()
	AssertEqual("error", Shown["state"])
	AssertEqual("updater.no_connection", Shown["reason_key"])
	AssertEqual(LoggerTodayLogPath(), Shown["log_path"], "a failure names today's log")
	AssertThrows(() => UpdateCheck_ShowResult(Request, Map("state", "error", "reason", "boom")),
		"an unknown reason is refused, not shown blank")
	AssertThrows(() => UpdateCheck_ShowResult(Request, Map("state", "installing")),
		"an unknown phase is refused")
}
Test("update check: checking names the channel, then the answer of that check only (update-check-window)",
	_TUCD_CheckingThenAnswer)

_TUCD_StateJson() {
	State := Map("state", "available", "channel", "dev", "current", "v0.0.0-dev.144",
		"latest", "v0.0.0-dev.150", "others", [Map("channel", "main", "tag", "v1.0.0")])
	Parsed := JsonParse(_UpdateCheck_StateJson(State))
	AssertEqual("state", Parsed["type"])
	AssertEqual("available", Parsed["state"])
	AssertEqual("dev", Parsed["channel"])
	AssertEqual("v0.0.0-dev.144", Parsed["current"])
	AssertEqual("v0.0.0-dev.150", Parsed["latest"])
	AssertEqual(1, Parsed["others"].Length)
	AssertEqual("main", Parsed["others"][1]["channel"])
	AssertEqual("v1.0.0", Parsed["others"][1]["tag"])
	Failure := JsonParse(_UpdateCheck_StateJson(Map("state", "error", "channel", "main", "current", "1.0.0",
		"reason_key", "updater.parse_failed", "log_path", "C:\Users\me\logs\Ergoptia_2026-09-29.log")))
	AssertEqual("updater.parse_failed", Failure["reason_key"])
	AssertEqual("C:\Users\me\logs\Ergoptia_2026-09-29.log", Failure["log_path"], "the path survives JSON")
	AssertEqual(0, Failure["others"].Length)
}
Test("update check: the page's state message carries every field it reads (update-check-window)",
	_TUCD_StateJson)

; An offered release reaches the page with its body and the repository its link
; policy needs (PAR-52); no other answer carries notes.
_TUCD_ReleaseNotesSeed() {
	_TUCD_Run(_TUCD_ReleaseNotesSeedCase)
}
_TUCD_ReleaseNotesSeedCase() {
	global UPDATER_GH_OWNER, UPDATER_GH_REPO
	Request := _TUCD_Request()
	UpdateCheck_Begin(Request, "v0.0.0-dev.144")
	AssertFalse(_TUCD_Last().Has("notes"), "checking carries no notes")
	Body := '## Changelog`n- fix </script> "quoted"'
	Release := { Tag: "v0.0.0-dev.150", RawJson: "{}", Body: Body }
	UpdateCheck_ShowResult(Request, Map("state", "available", "current", "v0.0.0-dev.144",
		"latest", Release.Tag, "others", [], "release", Release))
	Json := _UpdateCheck_StateJson(_TUCD_Last())
	AssertEqual(0, InStr(Json, "</script>"), "release text never closes the page's script")
	Notes := JsonParse(Json)["notes"]
	AssertEqual(Body, Notes["body"], "the body survives JSON")
	AssertEqual(UPDATER_GH_OWNER, Notes["owner"])
	AssertEqual(UPDATER_GH_REPO, Notes["repo"])
	UpdateCheck_ShowResult(Request, Map("state", "up_to_date", "current", "v0.0.0-dev.144",
		"latest", "v0.0.0-dev.144", "others", []))
	AssertFalse(JsonParse(_UpdateCheck_StateJson(_TUCD_Last())).Has("notes"), "an answer without a release has no notes")
}
Test("update check: an offered release seeds the page's notes with the repository (PAR-52)",
	_TUCD_ReleaseNotesSeed)

; A clicked link is served only for the offered release, reaches the allowlisted
; opener with the URL as sent, and opens while paused too (PAR-52, UPD-2).
_TUCD_OpenUrlAction() {
	_TUCD_Run(_TUCD_OpenUrlActionCase)
}
_TUCD_OpenUrlActionCase() {
	global _UC_ResetDone, _UC_WindowEpoch, _TUCD_Effects
	Request := _TUCD_Request()
	UpdateCheck_Begin(Request, "v0.0.0-dev.144")
	Effects := _TUCD_NewEffects()
	Refusals := []
	Effects["refuse_paused"] := () => Refusals.Push(true)
	Link := "https://github.com/owner/repo/pull/1"
	Message := '{"action":"open_url","url":"' . Link . '"}'
	_UC_WindowEpoch += 1
	Epoch := _UC_WindowEpoch
	_UC_ResetDone := false
	try {
		_UpdateCheck_HandleMessage(Epoch, Message, false, Effects)
		AssertEqual(0, _TUCD_Effects.Links.Length, "no link opens while checking")
		Release := { Tag: "v0.0.0-dev.150", RawJson: "{}", Body: "" }
		UpdateCheck_ShowResult(Request, Map("state", "available", "current", "v0.0.0-dev.144",
			"latest", Release.Tag, "others", [], "release", Release))
		_UpdateCheck_HandleMessage(Epoch, '{"action":"open_url","url":1}', false, Effects)
		AssertEqual(0, _TUCD_Effects.Links.Length, "a URL that is not a string is refused")
		_UpdateCheck_HandleMessage(Epoch, Message, false, Effects)
		AssertEqual(1, _TUCD_Effects.Links.Length, "the offered release's link is served")
		AssertEqual(Link, _TUCD_Effects.Links[1])
		_UpdateCheck_HandleMessage(Epoch, Message, true, Effects)
		AssertEqual(2, _TUCD_Effects.Links.Length, "the link opens while paused too (UPD-2)")
		AssertEqual(0, Refusals.Length, "a paused link is not refused")
		AssertEqual(0, _TUCD_Effects.Closes, "opening a link leaves the window open")
	} finally {
		_UC_ResetDone := true
	}
	Opened := []
	AssertFalse(_Updater_OpenManualUrl(() => "https://example.com/owner/repo", , false, 0, (Url) => Opened.Push(Url)),
		"the opener's allowlist refuses a foreign host")
	AssertEqual(0, Opened.Length)
}
Test("update check: a release-notes link opens only through the allowlist of the offered answer (PAR-52)",
	_TUCD_OpenUrlAction)

global _TUCD_Effects := 0

_TUCD_NewEffects() {
	global _TUCD_Effects
	Seen := { Installs: [], Changelogs: [], Links: [], Switches: [], Reports: [], Logs: 0, Closes: 0 }
	_TUCD_Effects := Seen
	Install(Release) {
		Seen.Installs.Push(Release.Tag)
		return true
	}
	Changelog(Channel) {
		Seen.Changelogs.Push(Channel)
		return true
	}
	OpenLink(Url) {
		Seen.Links.Push(Url)
		return true
	}
	SetChannel(Channel) {
		Seen.Switches.Push(Channel)
		return true
	}
	Report(Record) {
		Seen.Reports.Push(Record)
		return true
	}
	OpenLog() {
		Seen.Logs += 1
		return true
	}
	Close() {
		Seen.Closes += 1
	}
	return Map("install", Install, "changelog", Changelog, "open_url", OpenLink, "set_channel", SetChannel,
		"report", Report, "open_log", OpenLog, "close", Close)
}

_TUCD_Actions() {
	_TUCD_Run(_TUCD_ActionsCase)
}
_TUCD_ActionsCase() {
	global _TUCD_Effects
	Request := _TUCD_Request()
	UpdateCheck_Begin(Request, "v0.0.0-dev.144")
	Effects := _TUCD_NewEffects()
	AssertFalse(UpdateCheck_Perform("update", "", Effects)["ok"], "nothing installs while checking")
	AssertEqual(0, _TUCD_Effects.Installs.Length)

	UpdateCheck_ShowResult(Request, Map("state", "up_to_date", "current", "v0.0.0-dev.144",
		"latest", "v0.0.0-dev.144", "others", [Map("channel", "main", "tag", "v1.0.0")]))
	AssertFalse(UpdateCheck_Perform("update", "", Effects)["ok"], "an up-to-date answer installs nothing")
	AssertFalse(UpdateCheck_Perform("report", "", Effects)["ok"], "only a failure is reported")
	AssertFalse(UpdateCheck_Perform("switch_channel", "beta", Effects)["ok"], "an unlisted channel is refused")
	AssertEqual(0, _TUCD_Effects.Switches.Length)
	Switched := UpdateCheck_Perform("switch_channel", "main", Effects)
	AssertTrue(Switched["ok"] and Switched["closed"], "a listed channel is switched to, and the window closes")
	AssertEqual("main", _TUCD_Effects.Switches[1])

	UpdateCheck_Begin(Request, "v0.0.0-dev.144")
	Release := { Tag: "v0.0.0-dev.150", RawJson: "{}", Body: "" }
	UpdateCheck_ShowResult(Request, Map("state", "available", "current", "v0.0.0-dev.144",
		"latest", Release.Tag, "others", [], "release", Release))
	AssertTrue(UpdateCheck_Perform("whats_new", "", Effects)["ok"])
	AssertEqual("dev", _TUCD_Effects.Changelogs[1], "What's new opens the Versions window on the channel")
	Installed := UpdateCheck_Perform("update", "", Effects)
	AssertTrue(Installed["ok"] and Installed["closed"], "Update installs the offered release and closes")
	AssertEqual("v0.0.0-dev.150", _TUCD_Effects.Installs[1])

	UpdateCheck_Begin(Request, "v0.0.0-dev.144")
	UpdateCheck_ShowResult(Request, Map("state", "error", "current", "v0.0.0-dev.144",
		"reason", "no_connection", "detail", "GitHub could not be reached"))
	AssertTrue(UpdateCheck_Perform("report", "", Effects)["ok"])
	Record := _TUCD_Effects.Reports[1]
	AssertEqual("Updater", Record["module"])
	AssertContains(Record["message"], "GitHub could not be reached", "the report carries the cause")
	AssertContains(Record["message"], "dev", "the report names the checked channel")
	AssertTrue(UpdateCheck_Perform("open_log", "", Effects)["ok"])
	AssertEqual(1, _TUCD_Effects.Logs)
	AssertFalse(UpdateCheck_Perform("run", "", Effects)["ok"], "an unknown action does nothing")
}
Test("update check: the actions act only on the answer the window holds (update-check-window)",
	_TUCD_Actions)

; A page message and a native click bypass native Suspend: a click that arrives
; while the driver is paused runs its action (UPD-2), except an install, which
; the self-update transaction cannot carry through a pause: it is refused and
; says so.
_TUCD_PausedClicks() {
	_TUCD_Run(_TUCD_PausedClicksCase)
}
_TUCD_PausedClicksCase() {
	global _TUCD_Effects
	Request := _TUCD_Request()
	Refusals := []
	UpdateCheck_Begin(Request, "v0.0.0-dev.144")
	Release := { Tag: "v0.0.0-dev.150", RawJson: "{}", Body: "" }
	UpdateCheck_ShowResult(Request, Map("state", "available", "current", "v0.0.0-dev.144",
		"latest", Release.Tag, "others", [Map("channel", "main", "tag", "v1.0.0")], "release", Release))
	Effects := _TUCD_NewEffects()
	Effects["refuse_paused"] := () => Refusals.Push(true)
	AssertFalse(UpdateCheck_Perform("update", "", Effects, true)["ok"], "an install is refused while paused")
	AssertEqual(1, Refusals.Length, "the refusal tells the user the driver is paused")
	AssertEqual(0, _TUCD_Effects.Installs.Length, "nothing installs while paused")
	AssertTrue(UpdateCheck_Perform("whats_new", "", Effects, true)["ok"], "the Versions window opens while paused")
	AssertEqual(1, _TUCD_Effects.Changelogs.Length, "the Versions window opens once")
	UpdateCheck_Begin(Request, "v0.0.0-dev.144")
	UpdateCheck_ShowResult(Request, Map("state", "available", "current", "v0.0.0-dev.144",
		"latest", Release.Tag, "others", [Map("channel", "main", "tag", "v1.0.0")], "release", Release))
	AssertTrue(UpdateCheck_Perform("switch_channel", "main", Effects, true)["ok"], "the channel switches while paused")
	AssertEqual(1, _TUCD_Effects.Switches.Length, "the channel owner is reached once")
	AssertEqual(1, Refusals.Length, "only the install was refused")
	UpdateCheck_Begin(Request, "v0.0.0-dev.144")
	UpdateCheck_ShowResult(Request, Map("state", "available", "current", "v0.0.0-dev.144",
		"latest", Release.Tag, "others", [], "release", Release))
	AssertTrue(UpdateCheck_Perform("close", "", Effects, true)["closed"], "the window still closes while paused")

	UpdateCheck_Begin(Request, "v0.0.0-dev.144")
	UpdateCheck_ShowResult(Request, Map("state", "error", "current", "v0.0.0-dev.144",
		"reason", "no_connection", "detail", "GitHub could not be reached"))
	AssertTrue(UpdateCheck_Perform("report", "", Effects, true)["ok"], "a failure is still reported while paused")
	AssertTrue(UpdateCheck_Perform("open_log", "", Effects, true)["ok"], "the log still opens while paused")
	AssertEqual(1, Refusals.Length, "the error window's actions are not refused")
}
Test("update check: a click while paused runs its action, an install excepted (upd-2-manual-check-while-paused)",
	_TUCD_PausedClicks)

; Every top-level window this process owns, hidden ones included.
_TUCD_OwnWindows() {
	PreviousDetect := DetectHiddenWindows(true)
	try return WinGetList("ahk_class AutoHotkeyGUI ahk_pid " . ProcessExist())
	finally DetectHiddenWindows(PreviousDetect)
}

; There is no native update-check window (maintainer decision 2026-11-21): the
; suite never loads the vendored binding, so a manual check refuses in words,
; builds nothing, and drops its check so a late answer cannot refuse again.
_TUCD_WebViewUnavailable() {
	_TUCD_Run(_TUCD_WebViewUnavailableCase)
}
_TUCD_WebViewUnavailableCase() {
	global _UC_PresentFn, _UC_ResetDone, _UC_RequestId, _LOGGER_TEST_SINK
	_UC_PresentFn := 0
	Shown := [], Logs := [], Before := Map()
	for Hwnd in _TUCD_OwnWindows()
		Before[Hwnd] := true
	PreviousSink := _LOGGER_TEST_SINK
	try {
		TestMsgBoxResponder((Text, Title, Options) => (Shown.Push(Text), ""))
		_LoggerFlushRepeats(true)
		LoggerSetTestSink((Line) => Logs.Push(Line))
		Request := _TUCD_Request()
		AssertFalse(UpdateCheck_Begin(Request, "v0.0.0-dev.144"), "nothing opens without WebView2")
		AssertFalse(UpdateCheck_ShowResult(Request, Map("state", "up_to_date", "current", "v0.0.0-dev.144",
			"latest", "v0.0.0-dev.144", "others", [])), "the dropped check's late answer is discarded")
		_LoggerFlushRepeats(true)
	} finally {
		LoggerSetTestSink(PreviousSink)
		TestMsgBoxResponder("")
		_UC_ResetDone := true
	}
	Created := 0
	for Hwnd in _TUCD_OwnWindows()
		if !Before.Has(Hwnd)
			Created += 1
	AssertEqual(0, Created, "no native update-check window may be built")
	AssertEqual(0, _UC_RequestId, "the refused window drops its check")
	AssertEqual(1, Shown.Length, "the user is told exactly once, not again at the answer")
	AssertEqual(t("webview.required"), Shown[1], "the message is the shared WebView2-required text")
	Errors := 0
	for Line in Logs
		if InStr(Line, "[ERROR]") && InStr(Line, "The update-check window cannot open: WebView2 is required")
			Errors += 1
	AssertEqual(1, Errors, "the refusal is logged once at ERROR")
}
Test("update check: an absent WebView2 refuses once and builds no native window (updater-webview-only)",
	_TUCD_WebViewUnavailable)

; The page's messages reach the actions only for the open window, as actions,
; and a paused click is refused there too; a cancelled check closes only the
; window that still shows it.
_TUCD_PageMessages() {
	_TUCD_Run(_TUCD_PageMessagesCase)
}
_TUCD_PageMessagesCase() {
	global _UC_ResetDone, _UC_WindowEpoch, _TUCD_Effects
	Request := _TUCD_Request()
	UpdateCheck_Begin(Request, "v0.0.0-dev.144")
	UpdateCheck_ShowResult(Request, Map("state", "up_to_date", "current", "v0.0.0-dev.144",
		"latest", "v0.0.0-dev.144", "others", [Map("channel", "main", "tag", "v1.0.0")]))
	Effects := _TUCD_NewEffects()
	Refusals := []
	Effects["refuse_paused"] := () => Refusals.Push(true)
	SwitchMessage := '{"action":"switch_channel","channel":"main"}'
	_UC_WindowEpoch += 1
	Epoch := _UC_WindowEpoch
	_UC_ResetDone := false
	try {
		_UpdateCheck_HandleMessage(Epoch - 1, SwitchMessage, false, Effects)
		AssertEqual(0, _TUCD_Effects.Switches.Length, "a message of a closed window does nothing")
		_UpdateCheck_HandleMessage(Epoch, "not json", false, Effects)
		_UpdateCheck_HandleMessage(Epoch, '{"action":"run"}', false, Effects)
		_UpdateCheck_HandleMessage(Epoch, '{"action":"switch_channel","channel":1}', false, Effects)
		AssertEqual(0, _TUCD_Effects.Switches.Length, "a message that is not an action does nothing")
		_UpdateCheck_HandleMessage(Epoch, SwitchMessage, true, Effects)
		AssertEqual(1, _TUCD_Effects.Switches.Length, "a switch that arrived while paused reaches the channel owner (UPD-2)")
		AssertEqual(0, Refusals.Length, "the paused switch is not refused")
		AssertEqual("main", _TUCD_Effects.Switches[1])

		UpdateCheck_Abandon(_TUCD_Request())
		AssertFalse(_UC_ResetDone, "another check's cancellation leaves the window open")
		UpdateCheck_Abandon(Request)
		AssertTrue(_UC_ResetDone, "the check's cancellation closes its window")
		_UpdateCheck_HandleMessage(Epoch, SwitchMessage, false, Effects)
		AssertEqual(1, _TUCD_Effects.Switches.Length, "a closed window's message does nothing")
	} finally {
		_UC_ResetDone := true
	}
}
Test("update check: the page's messages act only for the open window (update-check-window)",
	_TUCD_PageMessages)

_TUCD_WindowTitle() {
	Window := _UpdateCheck_NewWindow()
	try AssertEqual("Ergoptia — " . t("update_check.window_title"), Window.Title, "one product prefix")
	finally Window.Destroy()
}
Test("update check: the window host carries one product prefix (update-check-window)", _TUCD_WindowTitle)

_TUCD_OtherChannelsOnManualChecks() {
	_TUCD_Run(_TUCD_OtherChannelsCase)
}
_TUCD_OtherChannelsCase() {
	global UPDATER_REQUEST_ORIGIN_BACKGROUND, UPDATER_REQUEST_ORIGIN_MANUAL
	Exe := '"assets":[{"name":"' . _Updater_ReleaseAssetName() . '"}]'
	List := '[{"tag_name":"v1.0.1-dev.150","published_at":"2026-09-03T00:00:00Z","prerelease":true,' . Exe . '},'
		. '{"tag_name":"v1.0.0","published_at":"2026-09-02T00:00:00Z","prerelease":false,' . Exe . '}]'
	Manual := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false, "main")
	Json := _Updater_InterpretResponse(200, List, "", "main", "https://example.invalid/releases", Manual)
	AssertEqual("v1.0.0", Updater_ParseTagName(Json), "the checked channel's release is selected")
	Others := _Updater_RequestOtherChannels(Manual)
	AssertEqual(1, Others.Length, "the newer dev prerelease is kept for the window")
	AssertEqual("dev", Others[1]["channel"])
	AssertEqual("v1.0.1-dev.150", Others[1]["tag"])
	; The dev view lists main's releases, so a dev check never suggests main.
	DevCheck := _TUCD_Request()
	_Updater_InterpretResponse(200, List, "", "dev", "https://example.invalid/releases", DevCheck)
	AssertEqual(0, _Updater_RequestOtherChannels(DevCheck).Length,
		"a dev check offers the stable release itself, never a switch to main")
	Background := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_BACKGROUND, false, "main")
	_Updater_InterpretResponse(200, List, "", "main", "https://example.invalid/releases", Background)
	AssertFalse(Background.HasProp("OtherChannels"), "a background check keeps nothing for a window")
	AssertEqual(0, _Updater_RequestOtherChannels(Background).Length)
}
Test("update check: a manual check keeps the other channels with a newer release (update-check-window)",
	_TUCD_OtherChannelsOnManualChecks)

; The other-channel list named dev's newest release even when it held another
; OS's files only, inviting a switch to a release the updater cannot install
; (newer-elsewhere-platform).
_TUCD_OtherChannelsCarryTheExe() {
	_TUCD_Run(_TUCD_OtherChannelsCarryTheExeCase)
}
_TUCD_OtherChannelsCarryTheExeCase() {
	global UPDATER_REQUEST_ORIGIN_MANUAL
	Exe := '"assets":[{"name":"' . _Updater_ReleaseAssetName() . '"}]'
	Foreign := '"assets":[{"name":"macos-only.app.tar.xz"}]'
	List := '[{"tag_name":"v1.0.2-dev.160","published_at":"2026-09-04T00:00:00Z","prerelease":true,' . Foreign . '},'
		. '{"tag_name":"v1.0.1-dev.150","published_at":"2026-09-03T00:00:00Z","prerelease":true,' . Exe . '},'
		. '{"tag_name":"v1.0.0","published_at":"2026-09-02T00:00:00Z","prerelease":false,' . Exe . '}]'
	Manual := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false, "main")
	_Updater_InterpretResponse(200, List, "", "main", "https://example.invalid/releases", Manual)
	Others := _Updater_RequestOtherChannels(Manual)
	AssertEqual(1, Others.Length, "dev is listed by a release carrying the executable")
	AssertEqual("dev", Others[1]["channel"])
	AssertEqual("v1.0.1-dev.150", Others[1]["tag"], "the release for another OS only is not named")
	Lone := '[{"tag_name":"v1.0.2-dev.160","published_at":"2026-09-04T00:00:00Z","prerelease":true,' . Foreign . '},'
		. '{"tag_name":"v1.0.0","published_at":"2026-09-02T00:00:00Z","prerelease":false,' . Exe . '}]'
	Alone := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false, "main")
	_Updater_InterpretResponse(200, Lone, "", "main", "https://example.invalid/releases", Alone)
	AssertEqual(0, _Updater_RequestOtherChannels(Alone).Length, "no dev release carries the executable")
}
Test("update check: the other channels name a release carrying the executable (newer-elsewhere-platform)",
	_TUCD_OtherChannelsCarryTheExe)

#Include test_update_check_geometry_startup.ahk


class _TUCD_RetiredGui {
	__New(Events, Name) {
		this.Events := Events, this.Name := Name
	}
	Destroy() => this.Events.Push("destroy-" . this.Name)
}
class _TUCD_RetiredSubscription {
	__New(Events) => this.Events := Events
	__Delete() => this.Events.Push("unsubscribe")
}
class _TUCD_RetiredController {
	__New(Events, Epoch, Replace := false) {
		this.Events := Events, this.Epoch := Epoch, this.Replace := Replace
		this.Calls := 0, this.Fail := false
		this.CallerCritical := A_IsCritical
	}
	Close() {
		global _UC_Controller, _UC_Gui, _UC_WindowEpoch, _UC_RequestId, _UC_ResetDone, _UC_State
		AssertEqual(this.CallerCritical, A_IsCritical, "native Close must run after restoring the caller's thread mode")
		this.Calls += 1
		this.Events.Push("close")
		if this.Fail
			throw Error("injected retirement refusal")
		if this.Replace {
			_UC_WindowEpoch += 1
			_UC_RequestId := 202
			_UC_ResetDone := false
			_UC_State := Map("state", "checking")
			_UC_Gui := _TUCD_RetiredGui(this.Events, "B")
			_UC_Controller := _TUCD_RetiredController(this.Events, _UC_WindowEpoch)
		}
		if this.Replace
			_UpdateCheck_CloseWindow(this.Epoch)
		else
			_UpdateCheck_CloseWindow()
	}
}

_TUCD_ReentrantRetirement(Replace := false, Refuse := false) {
	global _UC_Gui, _UC_Controller, _UC_WebView, _UC_MsgSub, _UC_WindowEpoch, _UC_RequestId
	global _UC_ResetDone, _UC_State, _UC_Release, _UC_RetiredHosts
	AssertFalse(IsSet(_UC_Gui) || IsSet(_UC_Controller) || IsSet(_UC_MsgSub) || IsSet(_UC_WebView),
		"the passive retirement fixture must not replace a live native host")
	AssertEqual(0, _UC_RetiredHosts.Length, "the passive fixture must not replace existing cleanup debt")
	Saved := [_UC_WindowEpoch, _UC_RequestId, _UC_ResetDone, _UC_State, _UC_Release]
	Events := []
	try {
		_UC_WindowEpoch += 1
		Epoch := _UC_WindowEpoch
		_UC_RequestId := 101
		_UC_ResetDone := false
		_UC_State := Map("state", "checking")
		_UC_Gui := _TUCD_RetiredGui(Events, "A")
		Controller := _TUCD_RetiredController(Events, Epoch, Replace)
		Controller.Fail := Refuse
		_UC_Controller := Controller
		_UC_MsgSub := _TUCD_RetiredSubscription(Events)
		AssertEqual(!Refuse, _UpdateCheck_CloseWindow(Epoch))
		AssertEqual("unsubscribe", Events[1], "unsubscribe must precede native controller closure")
		if Refuse {
			AssertEqual(2, Events.Length, "a refused controller must retain its undestroyed host")
			AssertEqual(1, _UC_RetiredHosts.Length)
			Controller.Fail := false
			AssertTrue(_UpdateCheck_CloseWindow(), "detached cleanup debt remains retryable")
			AssertEqual(2, Controller.Calls, "the refused attempt is retried exactly once")
		} else
			AssertEqual(1, Controller.Calls, "reentrant closure cannot close the old controller twice")
		AssertEqual("destroy-A", Events[Events.Length], "host destruction follows successful controller closure")
		AssertEqual(0, _UC_RetiredHosts.Length)
		if Replace {
			AssertEqual(202, _UC_RequestId, "the retired stack preserves the replacement request")
			AssertFalse(_UC_ResetDone)
			AssertTrue(_UC_Controller != Controller, "the replacement controller remains owned")
		}
	} finally {
		Controller.Fail := false
		_UpdateCheck_CloseWindow()
		_UC_WindowEpoch := Saved[1], _UC_RequestId := Saved[2], _UC_ResetDone := Saved[3]
		_UC_State := Saved[4], _UC_Release := Saved[5]
	}
}
Test("update check: reentrant Close retires once (update-check-retirement-owner)", _TUCD_ReentrantRetirement)
Test("update check: retirement preserves a replacement (update-check-retirement-owner)",
	_TUCD_ReentrantRetirement.Bind(true))
Test("update check: refused retirement keeps retry ownership (update-check-retirement-owner)",
	_TUCD_ReentrantRetirement.Bind(false, true))
