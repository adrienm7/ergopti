; tests/unit/updater/versions/test_versions_loads.ahk

; ==============================================================================
; MODULE: Versions Window Load Limits Tests
; DESCRIPTION:
; When the Versions window asks GitHub, how often, and for how long: a load of a
; former channel asks nothing, and nothing the window arms runs for ever.
;
; FEATURES & RATIONALE:
; 1. A timer that repeats is invisible in a short run: the periods the window asks
;    for are read instead of waited for.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 1/ Loads =======
; ========================
; ========================

_UVL_Test(Name, Body) {
	Test("Versions loads: " . Name, (*) => _UVW_Scope(Body))
}

; The periods of the timers Fn arms, none of which runs.
_UVL_Periods(Fn) {
	Periods := []
	UpdaterDoubles_With([[SetTimer, (Callback, Period) => Periods.Push(Period)]], Fn)
	return Periods
}

_UVL_ArmsOnce(State, Browser) {
	global _CLW_FeedStarter
	Delay := TimingsGet("ui", "webview_page_safety_flush_ms")
	Asked := _UVL_Periods(() => Changelog_Open("main"))
	Looks := 0
	for Period in Asked
		Looks += Period == -Delay
	AssertEqual(1, Looks, "a silent page is served once, after the shared delay")
	Page := Browser.Page
	Ready := UpdaterBrowserMessage(Page.Address, _UVW_Message("ready"))
	Asked.Push(_UVL_Periods(() => Page.OnMessage.Call({Ptr: Page.Ptr}, Ready))*)
	Asked.Push(_UVL_Periods(() => _CLW_Eval("now"))*)
	Context := _UVF_Begin()
	_CLW_FeedStarter := 0
	Feed := _UVL_Periods(() => _UVF_Poll(_UVF_Answer(500), Context))
	AssertEqual(1, Feed.Length, "a failed source starts the next one")
	Asked.Push(Feed*)
	AssertTrue(Asked.Length >= 5)
	for Period in Asked
		AssertTrue(Period < 0, "timer " . A_Index . " runs once, period " . Period)
}
_UVL_Test("nothing it arms repeats", _UVL_ArmsOnce)

_UVL_ReadyAgain(State, Browser) {
	global _UpdaterChannelEpoch
	Page := _UVW_Open(Browser)
	_UpdaterChannelEpoch += 1
	Changelog_Open("dev")
	TestTimerTurn()
	Sends := State["http"].Sends
	_UVW_Post(Page, "ready")
	AssertEqual(Sends + 1, State["http"].Sends, "a page that loads again after a channel change is served")
	AssertContains(Page.Scripts[Page.Scripts.Length], '"dev"')
}
_UVL_Test("the last opening serves a page that comes back", _UVL_ReadyAgain)

_UVL_FormerOpening(State, Browser) {
	global _UpdaterChannelEpoch
	Page := _UVW_Open(Browser)
	_UpdaterChannelEpoch += 1
	Http := State["http"]
	Http.Arrives := false
	_UVW_Post(Page, "fetch", '"channel":"dev"')
	Http.Aborted := false, Scripts := Page.Scripts.Length
	_UVW_Post(Page, "ready")
	AssertEqual(false, Http.Aborted, "an opening of a former channel does not stop the load the user asked")
	Http.Arrives := true
	_UVW_Until(() => Page.Scripts.Length > Scripts, "whose list still comes")
	AssertContains(Page.Scripts[Page.Scripts.Length], '"dev"')
}
_UVL_Test("a former opening stops no load", _UVL_FormerOpening)

_UVL_FormerChannel(State, Browser) {
	global _UpdaterChannelEpoch
	_UVW_Open(Browser)
	Context := _UVF_Begin()
	_UpdaterChannelEpoch += 1
	Request := _UVF_Answer(200, "[]")
	ScriptedUpdaterRequest_Serve(Request, _CLW_DoFetch.Bind(Context))
	AssertEqual(0, Request.Sends, "GitHub is not asked for a channel that changed")
}
_UVL_Test("a load of a former channel asks nothing", _UVL_FormerChannel)

_UVL_UnsentFeed(State, Browser) {
	Page := _UVW_Open(Browser)
	ScriptedUpdaterRequest_Serve(_UVF_Answer(0, "", {Sent: false}), _CLW_DoFetch.Bind(_UVF_AtFeed(500)))
	AssertEqual(_UVF_Error("changelog_window.error_network"), _UVF_LastScript(Page))
}
_UVL_Test("a feed that cannot be asked is a network failure", _UVL_UnsentFeed)

_UVL_LastLook(State, Browser) {
	global UPDATER_ASYNC_POLL_MS
	_UVW_Open(Browser)
	Feeds := []
	Request := _UVF_Answer(200, "[]", {Arrives: false})
	_UVF_Poll(Request, _UVF_Begin(Feeds), Ceil(15000 / UPDATER_ASYNC_POLL_MS) + 20)
	AssertTrue(Feeds.Length == 1 && Request.Aborted, "past the source's time the next look is the last")
}
_UVL_Test("a source is not looked at past its time", _UVL_LastLook)





; =======================================
; =======================================
; ======= 2/ Scripts And Installs =======
; =======================================
; =======================================

_UVL_FormerScript(State, Browser) {
	global _CLW_Queue, _CLW_WindowEpoch, _CLW_RequestEpoch
	Changelog_Open("main")
	loop 200
		_CLW_Eval("script" . A_Index)
	Context := {WindowEpoch: _CLW_WindowEpoch, RequestEpoch: _CLW_RequestEpoch, Request: _UVO_FormerClick()}
	AssertEqual(false, _CLW_Eval("late", Context))
	AssertEqual("script1", _CLW_Queue[1].Js, "a dropped script takes no waiting script's place")
	Work := {Js: "late", WindowEpoch: _CLW_WindowEpoch, RequestEpoch: _CLW_RequestEpoch - 1, Request: Context.Request}
	AssertContains(UpdaterLog_Of(() => _CLW_RunScript(Work)), "discarded", "a channel change is logged, even for a list that was replaced")
}
_UVL_Test("a script of a former channel leaves the others alone", _UVL_FormerScript)

_UVL_FeedWithoutChannel(State, Browser) {
	_UVI_Hold("feed", '<feed xmlns="http://www.w3.org/2005/Atom">' . _UVI_Entry("v99.0.1") . "</feed>")
	UpdaterDoubles_With([[AssetSignature_FeedInstallAvailable, () => true]],
		() => AssertEqual("unknown_release", _UVI_Reason(_CLW_FindRelease("v99.0.1")), "the newest release of no channel is unknown"))
}
_UVL_Test("a feed installs for a channel only", _UVL_FeedWithoutChannel)

_UVL_OneRestart(State, Browser) {
	_UVR_Case((Plan, Page) => (_CLW_RestoreBackup("pre-1"), ChosenInstall_Undivided(() => AssertEqual(true, Plan.Timer.Call()))), Browser)
}
_UVL_Test("a restart is handed over in one step", _UVL_OneRestart)
