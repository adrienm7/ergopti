; tests/unit/updater/engine/test_manual_check_across_pause.ahk

; ==============================================================================
; MODULE: Manual Update Check Across a Pause Tests
; DESCRIPTION:
; A click on the menu row during a pause is the user's own request: the check
; runs, its answer is shown and the release it finds can be installed. A pause
; that begins while the servers are asked changes none of that.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/manual_check.ahk

; Clicks the row with the pause begun before the click or right after it.
_MCAP_Click(Check, PausedFirst) {
	global UPDATER_CHANNEL
	UPDATER_CHANNEL := "dev"
	Suspend(PausedFirst)
	Updater_OneClickUpdate("item", 1)
	Suspend(1)
	AssertEqual("menu 1, begin 1.0.0, ask List dev", Check.Seen(), "the click starts a check")
}

_MCAP_Each(Fn) {
	WasSuspended := A_IsSuspended
	try {
		for PausedFirst in [true, false]
			ManualCheck_With(_MCAP_One.Bind(Fn, PausedFirst))
	} finally Suspend(WasSuspended)
}

_MCAP_One(Fn, PausedFirst, Check) {
	_MCAP_Click(Check, PausedFirst)
	Fn(Check)
	AssertTrue(A_IsSuspended, "the driver stays paused")
}

_MCAP_Offered(Check) {
	Check.OnList.Call('{"tag_name":"v2.0.0"}', Check.Request)
	AssertEqual("menu 0, menu 0, offer", Check.Seen())
	AssertEqual("v2.0.0", Check.Shown.Tag)
	AssertEqual("available", Updater_GetUpdateState(), "the row names the release")
	Installed := []
	UpdaterDoubles_With([[Updater_DownloadAndInstall, (Release, *) => (Installed.Push(Release.Tag), true)]], Updater_OneClickUpdate)
	AssertTrue(Installed.Length == 1 && Installed[1] == "v2.0.0", "and a second click installs it")
}
Test("Manual check across a pause: the release it finds is offered, then installed (update-asked-while-paused)",
	() => _MCAP_Each(_MCAP_Offered))

_MCAP_Current(Check) {
	Check.OnList.Call('{"tag_name":"v1.0.0"}', Check.Request)
	AssertEqual("menu 0, show", Check.Seen())
	AssertEqual("up_to_date", Check.Shown["state"])
}
Test("Manual check across a pause: an up-to-date driver is told so (update-asked-while-paused)", () => _MCAP_Each(_MCAP_Current))

_MCAP_Unreached(Check) {
	Check.OnList.Call("", Check.Request)
	AssertEqual("menu 0, menu 1, ask Feed dev", Check.Seen(), "the public feed is asked during the pause too")
	Check.OnFeed.Call("", Check.Request)
	AssertEqual("menu 0, show", Check.Seen())
	AssertEqual("error", Check.Shown["state"], "a check that reached nobody says so instead of ending in silence")
	AssertEqual("idle", Updater_GetUpdateState(), "and the row can be clicked again")
}
Test("Manual check across a pause: a check without network gives its answer (update-asked-while-paused)", () => _MCAP_Each(_MCAP_Unreached))
