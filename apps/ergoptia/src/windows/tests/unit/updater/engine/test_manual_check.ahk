; tests/unit/updater/engine/test_manual_check.ahk

; ==============================================================================
; MODULE: Manual Update Check Tests
; DESCRIPTION:
; The one update row of the menu: what it says, what a click on it does, and the
; one answer each check gives in its window, whatever the servers said.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\manual_check.ahk





; ===============================
; ===============================
; ======= 1/ The menu row =======
; ===============================
; ===============================

_UpdMck_Fresh() {
	global UPDATER_LATEST_RELEASE
	Latest := IsSet(UPDATER_LATEST_RELEASE) ? UPDATER_LATEST_RELEASE : unset
	UPDATER_LATEST_RELEASE := unset
	try AssertEqual("idle", Updater_GetUpdateState())
	finally UPDATER_LATEST_RELEASE := IsSet(Latest) ? Latest : unset
}
Test("Manual check: the row can be clicked as soon as the program starts (updater-manual-check)", _UpdMck_Fresh)

_UpdMck_Row(Check) {
	global UPDATER_LATEST_RELEASE, _UpdaterCheckInProgress, _UpdaterDownloadInProgress
	Row(State, Label) {
		AssertEqual(State, Updater_GetUpdateState())
		AssertEqual("menu.about." . Label, Updater_GetUpdateMenuLabel())
	}
	Idle := "check_for_updates {tag}"
	Row("idle", Idle)
	UPDATER_LATEST_RELEASE := ""
	Row("idle", Idle)
	UPDATER_LATEST_RELEASE := {Tag: "v2.0.0"}
	Row("available", "update_now v2.0.0")
	_UpdaterCheckInProgress := true
	Row("checking", "update_checking {tag}")
	_UpdaterDownloadInProgress := true
	Row("downloading", "update_downloading {tag}")
	_UpdaterCheckInProgress := false
	Row("downloading", "update_downloading {tag}")
	_UpdaterDownloadInProgress := false
	for Unnamed in [{Tag: ""}, {}] {
		UPDATER_LATEST_RELEASE := Unnamed
		Row("available", Idle)
	}
}
Test("Manual check: the menu row says what a click would do (updater-manual-check)",
	() => ManualCheck_With(_UpdMck_Row, [[t, (Key, *) => Key . " {tag}"]]))

_UpdMck_Click(Check) {
	global UPDATER_LATEST_RELEASE, _UpdaterCheckInProgress, _UpdaterDownloadInProgress, UPDATER_CHANNEL
	UPDATER_CHANNEL := "dev"
	Log := UpdaterLog_Of(() => Updater_OneClickUpdate("item", 1))
	AssertEqual("[START] [Updater] One-click update check (channel: dev, current: 1.0.0)…`n", Log)
	AssertEqual("menu 1, begin 1.0.0, ask List dev", Check.Seen())
	AssertTrue(_UpdaterCheckInProgress)
	Updater_OneClickUpdate()
	AssertEqual("", Check.Seen(), "a check that runs is not doubled")
	Check.OnList.Call('{"tag_name":"v1.0.0"}', Check.Request)
	AssertEqual("menu 0, show", Check.Seen())
	AssertEqual("1.0.0", Check.Shown["current"])
	AssertFalse(_UpdaterCheckInProgress)
	Updater_OneClickUpdate()
	Check.Seen()
	Check.OnList.Call("", Check.Request, {Kind: UPDATER_ASYNC_TERMINAL_CANCELLED, Reason: "closed"})
	AssertEqual("menu 0, abandon", Check.Seen(), "the check learns why it ended")
	_UpdaterDownloadInProgress := true
	Updater_OneClickUpdate()
	AssertEqual("", Check.Seen(), "nor started during a download")
	_UpdaterDownloadInProgress := false
	Release := {Tag: "v2.0.0"}, UPDATER_LATEST_RELEASE := Release
	Installed := []
	UpdaterDoubles_With([[_Updater_ActivateCachedRelease, (Arguments*) => Installed.Push(Arguments)]], Updater_OneClickUpdate)
	AssertEqual("", Check.Seen(), "the row named the release: it is installed, not looked for")
	AssertTrue(Installed.Length == 1 && Installed[1][1] == Release)
	AssertEqual(UPDATER_REQUEST_ORIGIN_MANUAL, Installed[1][2].Origin)
	UpdaterDoubles_With([[Updater_IsLocalSource, () => true], [_Updater_ActivateCachedRelease, (Arguments*) => Installed.Push(Arguments)]],
		Updater_OneClickUpdate)
	UpdaterDoubles_With([[_Updater_RequestMayPublish, (*) => false],
		[_Updater_ActivateCachedRelease, (Arguments*) => Installed.Push(Arguments)]], Updater_OneClickUpdate)
	AssertEqual(1, Installed.Length, "nothing is installed over a source tree, nor when nobody may answer")
}
Test("Manual check: a click checks, or installs what the row named (updater-manual-check)", () => ManualCheck_With(_UpdMck_Click))





; ==========================
; ==========================
; ======= 2/ Answers =======
; ==========================
; ==========================

; The answers of the check: what the server gave, whether it was the public feed,
; what the window is told and what is logged.
_UpdMck_Cases() => [
	{Json: "", Feed: true, Shown: "current=1.0.0 detail=GitHub could not be reached network_report=0 rate_limited=0 reason=no_connection "
		. "server_unavailable=0 state=error", Log: "[INFO] [Updater] unreached 0 0 0`n"
		. "[DONE] [Updater] One-click update check finished without a network response.`n"},
	{Json: UPDATER_NO_CHANNEL_RELEASE, Feed: false, Shown: "current=1.0.0 others=OtherChannels state=no_release withheld=Withheld",
		Log: "[DONE] [Updater] One-click update check: no release on channel dev yet.`n"},
	{Json: '{"name":"x"}', Feed: false, Shown: "current=1.0.0 detail=the latest release names no tag reason=parse_failed state=error",
		Log: "[WARNING] [Updater] One-click check: tag parse failed.`n"
		. "[DONE] [Updater] One-click update check finished with invalid release metadata.`n"},
	{Json: '{"tag_name":"v1.0.0"}', Feed: false,
		Shown: "current=1.0.0 latest=v1.0.0 others=OtherChannels state=up_to_date withheld=Withheld",
		Log: "[SUCCESS] [Updater] One-click check: already up to date (1.0.0).`n"},
	{Json: '{"tag_name":"v2.0.0"}', Feed: true,
		Shown: "check_only=1 current=1.0.0 latest=v2.0.0 others=OtherChannels release=Object state=available withheld=Withheld",
		Log: "[INFO] [Updater] One-click check: v2.0.0 found through the public feed, check only.`n"}]

_UpdMck_Unreached(Flags*) => LoggerInfo("Updater", "unreached {1} {2} {3}", Flags*)

_UpdMck_Answers(Check) {
	global UPDATER_LATEST_RELEASE, _UpdaterCheckInProgress
	for Expected in _UpdMck_Cases() {
		_UpdaterCheckInProgress := true
		Check.Ends := 0
		Check.Complete(Expected.Json, 0, Expected.Feed)
		AssertEqual("menu 0, show", Check.Seen(), "case " . A_Index)
		AssertEqual(Expected.Shown, Check.Answer())
		AssertEqual(Expected.Log, Check.Log)
		AssertFalse(IsSet(UPDATER_LATEST_RELEASE), "none of them is offered in the menu")
		Check.Ends := 2
		Check.Complete(Expected.Json, 0, Expected.Feed)
		AssertEqual("menu 0, abandon", Check.Seen(), "an answer nobody waits for any more, case " . A_Index)
	}
	Check.Ends := 0
	Check.Request.RateLimited := true
	Check.Request.NetworkFailureReport := Map("cause", "timeout")
	Check.Complete("", 0, true)
	AssertContains(Check.Answer(), "network_report=NetworkFailureReport rate_limited=1 reason=no_connection server_unavailable=0")
	Check.Request.ServerUnavailable := true
	Check.Complete("", 0, true)
	AssertContains(Check.Answer(), "rate_limited=1 reason=no_connection server_unavailable=1")
}
Test("Manual check: every answer is one state of its window (updater-manual-check)", () => ManualCheck_With(
	(Check) => UpdaterDoubles_With([[_Updater_RequestMayPublish, ObjBindMethod(Check, "MayPublish")],
		[_Updater_LogUnreachedCheck, _UpdMck_Unreached]], () => _UpdMck_Answers(Check))))

_UpdMck_Ended(Check) {
	global _UpdaterCheckInProgress
	_UpdaterCheckInProgress := true
	Check.Complete("", {Kind: UPDATER_ASYNC_TERMINAL_CANCELLED, Reason: "the window was closed"})
	AssertEqual("menu 0, abandon", Check.Seen(), "the row can be clicked again")
	AssertEqual("[DONE] [Updater] One-click update check cancelled (the window was closed).`n", Check.Log)
	AssertFalse(_UpdaterCheckInProgress)
	Check.Ends := 1
	UpdaterDoubles_With([[_Updater_RequestMayPublish, ObjBindMethod(Check, "MayPublish")]], () => Check.Complete('{"tag_name":"v2.0.0"}'))
	AssertEqual("menu 0, abandon", Check.Seen())
	AssertEqual("[DONE] [Updater] One-click update check cancelled at a suspend boundary.`n", Check.Log)
}
Test("Manual check: a check that ended closes its window (updater-manual-check)", () => ManualCheck_With(_UpdMck_Ended))

_UpdMck_Feed(Check) {
	global _UpdaterCheckInProgress
	Check.Complete("")
	AssertEqual("menu 0, menu 1, ask Feed dev", Check.Seen(), "the row still says that a check runs")
	AssertEqual("[INFO] [Updater] One-click check: the GitHub API gave no list; reading the public Atom feed.`n", Check.Log)
	AssertTrue(_UpdaterCheckInProgress)
	Check.OnFeed.Call('{"tag_name":"v2.0.0"}', Check.Request)
	AssertEqual("menu 0, show", Check.Seen())
	AssertEqual("1.0.0", Check.Shown["current"])
	AssertTrue(Check.Shown["check_only"])
	Check.OnFeed.Call("", Check.Request)
	AssertEqual("menu 0, show", Check.Seen(), "the feed is asked once")
	Check.OnFeed.Call("", Check.Request, {Kind: UPDATER_ASYNC_TERMINAL_CANCELLED, Reason: "x"})
	AssertEqual("menu 0, abandon", Check.Seen())
}
Test("Manual check: the public feed answers when the list does not (updater-manual-check)", () => ManualCheck_With(_UpdMck_Feed))

_UpdMck_Newer(Check) {
	global UPDATER_LATEST_RELEASE
	Json := '{"tag_name":"v2.0.0","body":"Notes","html_url":"https://example.invalid/r","published_at":"2026-01-02T03:04:05Z","prerelease":true}'
	Fields := "Body=Notes HtmlUrl=https://example.invalid/r Prerelease=1 PublishedAt=2026-01-02T03:04:05Z RawJson=" . Json . " Tag=v2.0.0"
	Check.Complete(Json, 0, true)
	AssertEqual(Fields, _UpdMck_Fields(Check.Shown["release"]))
	Check.Complete(Json)
	AssertEqual("menu 0, menu 0, offer", Check.Seen(), "the menu names the release")
	AssertEqual("[INFO] [Updater] One-click check: new version v2.0.0 found — offering it before any download.`n", Check.Log)
	AssertEqual(Fields, _UpdMck_Fields(Check.Shown))
	AssertTrue(UPDATER_LATEST_RELEASE == Check.Shown)
	UpdaterDoubles_With([[_Updater_PublishOneClickRelease, (*) => false]], () => Check.Complete(Json))
	AssertEqual("[DONE] [Updater] One-click update check completed without offering the release.`n", Check.Log)
}

_UpdMck_Fields(Release) {
	Text := ""
	for Name in ["Body", "HtmlUrl", "Prerelease", "PublishedAt", "RawJson", "Tag"]
		Text .= (A_Index > 1 ? " " : "") . Name . "=" . Release.%Name%
	return Text
}
Test("Manual check: a newer release is offered with its notes, not installed (updater-manual-check)",
	() => ManualCheck_With(_UpdMck_Newer))





; =======================================
; =======================================
; ======= 3/ Why nothing answered =======
; =======================================
; =======================================

_UpdMck_Why() {
	Told := ""
	Line(State, Arguments*) => UpdaterLog_Of(() => UpdaterDoubles_With(
		[[UpdateCheck_ClassifyFailure, (Why*) => (Told := Why[1] . " " . Why[2] . " " . Why[3], Map("state", State))]],
		() => _Updater_LogUnreachedCheck(Arguments*)))
	Report := Map("cause", "unreachable", "evidence", "12007")
	AssertEqual("[INFO] [Updater] One-click check: offline, GitHub unreachable (network cause unreachable (12007)).`n",
		Line("offline", false, false, Report), "a PC without Internet is no fault")
	AssertEqual("no_connection 0 0", Told)
	AssertEqual("[WARNING] [Updater] One-click check: no release list (unavailable; rate limited yes, HTTP 5xx no, network cause no report).`n",
		Line("unavailable", true, false, 0))
	AssertEqual("no_connection 1 0", Told)
	AssertEqual("[WARNING] [Updater] One-click check: no release list (error; rate limited no, HTTP 5xx yes, "
		. "network cause unnamed (no evidence)).`n", Line("error", false, true, Map()))
}
Test("Manual check: the log says why GitHub did not answer (updater-manual-check)", _UpdMck_Why)
