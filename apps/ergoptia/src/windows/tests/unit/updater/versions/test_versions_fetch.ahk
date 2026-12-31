; tests/unit/updater/versions/test_versions_fetch.ahk

; ==============================================================================
; MODULE: Versions Window Release Sources Tests
; DESCRIPTION:
; Follows one load of the release list, from the request the window sends to
; what its page receives: the API's list, the public feed when the API fails,
; or the words that say why neither came.
;
; FEATURES & RATIONALE:
; 1. The request never leaves the process, but the window's own timers carry it,
;    so a load that is replaced or closed meanwhile is replaced for real.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

_UVF_Test(Name, Body) {
	Test("Versions sources: " . Name, (*) => _UVW_Scope(Body))
}

; An answer of GitHub.
_UVF_Answer(Status, Text := "", Fields := {}) {
	Answer := {Status: Status, Text: Text}
	for Name, Value in Fields.OwnProps()
		Answer.%Name% := Value
	return ScriptedUpdaterRequest(Answer)
}

_UVF_Feed() => '<?xml version="1.0"?><feed xmlns="http://www.w3.org/2005/Atom"></feed>'

; A load on the dev channel, whose feed request is kept instead of started.
_UVF_Begin(Feeds := []) {
	global _CLW_FeedStarter, UPDATER_REQUEST_ORIGIN_MANUAL
	_CLW_FeedStarter := (Feed) => Feeds.Push(Feed)
	return _CLW_BeginFetchRequest("dev", _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL))
}

; The same load, at its second source.
_UVF_AtFeed(ApiStatus := 0) {
	Context := _UVF_Begin()
	Context.Stage := "feed", Context.ApiFailure := "HTTP " . ApiStatus, Context.ApiStatus := ApiStatus
	return Context
}

; Hands one answer to a load and returns what it logged.
_UVF_Poll(Request, Context, Polls := 0) {
	AssertTrue(_CLW_RegisterActiveRequest(Context, Request))
	return UpdaterLog_Of(() => _CLW_PollFetch(Request, Context, Polls))
}

; The page's error script for one locale key.
_UVF_Error(Key) => "injectError(" . JsonStringLiteral(t(Key)) . ")"

_UVF_LastScript(Page) {
	TestTimerTurn()
	return Page.Scripts[Page.Scripts.Length]
}





; ==============================
; ==============================
; ======= 2/ The Request =======
; ==============================
; ==============================

_UVF_Sent(State, Browser) {
	global UPDATER_HTTP_RESOLVE_TIMEOUT_MS, _CLW_ActiveRequest, _CLW_ActiveRequestEpoch
	Page := _UVW_Open(Browser)
	Accepts := Map("api", "application/vnd.github+json", "feed", "application/atom+xml")
	Urls := Map("api", "https://api.github.com/repos/adrienm7/ergopti/releases?per_page=20",
		"feed", "https://github.com/adrienm7/ergopti/releases.atom")
	for Stage in ["api", "feed"] {
		Request := _UVF_Answer(200, "", {Arrives: false})
		Context := Stage == "api" ? _UVF_Begin() : _UVF_AtFeed()
		Before := A_TickCount
		ScriptedUpdaterRequest_Serve(Request, _CLW_DoFetch.Bind(Context))
		AssertEqual(1, Request.Sends, Stage)
		AssertTrue(Request.AllowWhileSuspended, "the window the user opened loads during a pause")
		AssertTrue(Request.Method == "GET" && Request.Async, Stage)
		AssertEqual(Urls[Stage], Request.Url)
		AssertEqual(Accepts[Stage], Request.Headers["Accept"])
		AssertEqual(Identifiers.App.NAME . "-Changelog/1.0", Request.Headers["User-Agent"], "GitHub refuses a request without a name")
		AssertEqual(15000, Request.DeadlineMs, "a source has fifteen seconds")
		AssertTrue(Request.DeadlineStart >= Before && Request.DeadlineStart <= A_TickCount)
		AssertTrue(Request.Timeouts.Length == 4 && Request.Timeouts[1] == UPDATER_HTTP_RESOLVE_TIMEOUT_MS
			&& Request.Timeouts[2] == 10000 - UPDATER_HTTP_RESOLVE_TIMEOUT_MS && Request.Timeouts[3] == 0
			&& Request.Timeouts[4] == 5000, "ten of them at most to connect")
		AssertEqual(0, Request.SettingsReader)
		AssertTrue(_CLW_ActiveRequest == Request && _CLW_ActiveRequestEpoch == Context.RequestEpoch)
		AssertTrue(Request.OwnerCurrent.Call())
	}
	Polled := []
	_CLW_DoFetch(Context, Map("create_http", () => Request, "managed_settings", "settings", "poll", (Args*) => Polled.Push(Args*)))
	AssertTrue(Polled[1] == Request && Polled[2] == Context && Polled[3] == 0, "it is waited for from its first turn")
	AssertEqual("settings", Request.SettingsReader)
	_CLW_BeginFetchRequest("main", Context.Request)
	AssertTrue(Request.Aborted, "a new load stops the one before")
	AssertEqual(false, Request.OwnerCurrent.Call())
}
_UVF_Test("each source is asked once, within its time", _UVF_Sent)

_UVF_Owner(State, Browser) {
	global _UpdaterChannelEpoch
	_UVW_Open(Browser)
	Context := _UVF_Begin()
	AssertTrue(_CLW_ManagedOwnerCurrent(Context))
	_UpdaterChannelEpoch += 1
	AssertEqual(false, _CLW_ManagedOwnerCurrent(Context), "a channel change ends the request")
	Context.Request := {}
	AssertThrows(() => _CLW_BeginFetchRequest("dev", {}), "a request without an origin is refused")
	AssertEqual("Invalid changelog updater request provenance", _UFS_Thrown(() => _CLW_BeginFetchRequest("dev", {})))
}
_UVF_Test("a request belongs to its click", _UVF_Owner)

_UVF_NotSent(State, Browser) {
	Page := _UVW_Open(Browser)
	Feeds := []
	for Request in [_UVF_Answer(0, "", {Sent: false}), _UVF_Broken("Send"), _UVF_Broken("Open")] {
		Context := _UVF_Begin(Feeds)
		Log := UpdaterLog_Of(ScriptedUpdaterRequest_Serve.Bind(Request, _CLW_DoFetch.Bind(Context)))
		AssertContains(Log, "[INFO] [Changelog] GitHub API release list failed (managed dispatch refused); trying the Atom feed (channel=dev).")
		AssertTrue(Request.Aborted)
		AssertEqual(A_Index, Feeds.Length)
		AssertEqual(0, _CLW_ActiveRequest)
	}
	Feed := Feeds[1]
	AssertTrue(Feed.Stage == "feed" && Feed.ApiStatus == 0 && Feed.Channel == "dev" && Feed.ApiFailure == "managed dispatch refused")
	Context := _UVF_Begin(Feeds)
	Refused := UpdaterDoubles_With([[CurlAsyncRequest, _UVW_Refuse]], () => UpdaterLog_Of(() => _CLW_DoFetch(Context)))
	AssertEqual(4, Feeds.Length, "a request that cannot be built falls back too")
}
; A request one of whose steps breaks.
_UVF_Broken(Step) {
	Request := _UVF_Answer(0)
	Request.DefineProp(Step, {Call: _UVW_Refuse})
	return Request
}
_UVF_Test("a request that does not leave falls back to the feed", _UVF_NotSent)

_UVF_ReplacedRequest(State, Browser) {
	global _CLW_ActiveRequest, _CLW_LastList
	Page := _UVW_Open(Browser)
	Feeds := []
	Unasked := _UVF_Answer(200, "[]")
	Context := _UVF_Begin(Feeds)
	_UVF_Begin(Feeds)
	ScriptedUpdaterRequest_Serve(Unasked, _CLW_DoFetch.Bind(Context))
	AssertEqual(0, Unasked.Sends, "a load replaced before its turn asks nothing")
	AssertEqual(false, Unasked.HasProp("Url"))
	; Building and sending a request run the queue: the load can be replaced there.
	Built := _UVF_Answer(200, "[]")
	Context := _UVF_Begin(Feeds)
	_CLW_DoFetch(Context, Map("create_http", () => (_UVF_Begin(Feeds), Built)))
	AssertTrue(Built.Aborted && Built.Sends == 0)
	AssertEqual(0, _CLW_ActiveRequest)
	for Sent in [true, false]
		_UVF_ReplacedAtSend(Page, Feeds, Sent)
	AssertEqual(0, Feeds.Length)
}
_UVF_ReplacedAtSend(Page, Feeds, Sent) {
	global _CLW_ActiveRequest, _CLW_LastList
	Kept := Map("kind", "json", "json", "[]", "request_epoch", 0)
	_CLW_LastList := Kept
	Scripts := Page.Scripts.Length
	Request := _UVF_Answer(200, "[]")
	Context := _UVF_AtFeed()
	Newer := _UVF_Answer(200, "[]")
	Request.DefineProp("Send", {Call: (This) => (_CLW_RegisterActiveRequest(_UVF_Begin(Feeds), Newer), Sent)})
	ScriptedUpdaterRequest_Serve(Request, _CLW_DoFetch.Bind(Context))
	TestTimerTurn()
	AssertTrue(Request.Aborted, "a load replaced while it leaves is stopped")
	AssertTrue(_CLW_ActiveRequest == Newer, "and the new one keeps its request")
	AssertEqual(Scripts, Page.Scripts.Length)
	AssertTrue(_CLW_LastList == Kept)
}
_UVF_Test("a load that was replaced asks and shows nothing", _UVF_ReplacedRequest)





; =============================
; =============================
; ======= 3/ The Answer =======
; =============================
; =============================

_UVF_Lists(State, Browser) {
	global _CLW_LastList, _CLW_ActiveRequest, _CLW_RequestEpoch
	Page := _UVW_Open(Browser)
	Context := _UVF_Begin()
	Log := _UVF_Poll(_UVF_Answer(200, '[{"tag_name":"v1.0.0"}]'), Context)
	AssertEqual("[DONE] [Changelog] Injecting releases from the GitHub API (channel=dev)…`n", Log)
	AssertEqual('injectReleasesJson("[{\"tag_name\":\"v1.0.0\"}]","dev")', _UVF_LastScript(Page))
	AssertEqual(0, _CLW_ActiveRequest)
	AssertTrue(_CLW_LastList["kind"] == "json" && _CLW_LastList["json"] == '[{"tag_name":"v1.0.0"}]'
		&& _CLW_LastList["request_epoch"] == _CLW_RequestEpoch, "the list on screen is the one that installs")
	Context := _UVF_AtFeed(403)
	Log := _UVF_Poll(_UVF_Answer(200, _UVF_Feed()), Context)
	AssertEqual("[DONE] [Changelog] Injecting releases from the Atom feed (channel=dev; API failed: HTTP 403)…`n", Log)
	AssertEqual("injectReleasesFeed(" . JsonStringLiteral(_UVF_Feed()) . ',"dev")', _UVF_LastScript(Page))
	AssertTrue(_CLW_LastList["kind"] == "feed" && _CLW_LastList["json"] == _UVF_Feed())
}
_UVF_Test("the page gets the list of the source that answered", _UVF_Lists)

_UVF_Unusable(State, Browser) {
	Page := _UVW_Open(Browser)
	Cases := [
		[_UVF_Answer(200, "<html>Blocked</html>"), 200, "HTTP 200 without a JSON release array"],
		[_UVF_Answer(200, "[]", {EncodingValid: false}), 200, "response bytes are not valid UTF-8"],
		[_UVF_Answer(503, "[]"), 503, "HTTP 503"],
		[_UVF_Answer(0), 0, "no HTTP response (network, proxy or timeout)"]]
	for Row in Cases {
		Feeds := []
		Log := _UVF_Poll(Row[1], _UVF_Begin(Feeds))
		AssertContains(Log, "[WARNING] [Changelog] Release source api returned HTTP " . Row[2] . ": " . Row[3] . " (channel=dev).")
		AssertTrue(Feeds.Length == 1 && Feeds[1].ApiFailure == Row[3] && Feeds[1].ApiStatus == Row[2], Row[3])
		AssertEqual(0, InStr(Log, "[ERROR]"))
	}
	Feeds := []
	Waiting := _UVF_Broken("WaitForResponse")
	Log := _UVF_Poll(Waiting, _UVF_Begin(Feeds))
	AssertContains(Log, "Release source api returned HTTP 0: transport failed: The browser refused (channel=dev).")
	AssertTrue(Waiting.Aborted)
	Reading := _UVF_Answer(200)
	Reading.DefineProp("ResponseText", {Get: _UVW_Refuse})
	Log := _UVF_Poll(Reading, _UVF_Begin(Feeds))
	AssertContains(Log, "Release source api returned HTTP 200: response read failed: The browser refused (channel=dev).")
	AssertEqual(2, Feeds.Length)
	AssertEqual("HTTP 200 without a body", _CLW_ClassifySource("api", 200, 0))
	AssertEqual("HTTP 200 without a body", _CLW_ClassifySource("feed", 200, 0))
	AssertEqual("HTTP 200 without an Atom feed", _CLW_ClassifySource("feed", 200, "<feedback></feedback>"))
	AssertEqual("", _CLW_ClassifySource("feed", 200, "<feed>"))
	AssertEqual("", _CLW_ClassifySource("api", 200, Chr(0xFEFF) . " [`n] `n"))
	AssertEqual("HTTP 200 without a JSON release array", _CLW_ClassifySource("api", 200, "x[]"))
	AssertEqual("HTTP 200 without a JSON release array", _CLW_ClassifySource("api", 200, "[] x"))
}
_UVF_Test("an answer that is no list starts the feed", _UVF_Unusable)

_UVF_FeedStarts(State, Browser) {
	global _CLW_FeedStarter
	Page := _UVW_Open(Browser)
	Context := _UVF_Begin()
	_CLW_FeedStarter := 0
	State["http"].Status := 200, State["http"].ResponseText := _UVF_Feed()
	_UVF_Poll(_UVF_Answer(500), Context)
	AssertEqual("injectReleasesFeed(" . JsonStringLiteral(_UVF_Feed()) . ',"dev")', _UVF_LastScript(Page))
	AssertEqual("https://github.com/adrienm7/ergopti/releases.atom", State["http"].Url)
}
_UVF_Test("the feed is asked when the API fails", _UVF_FeedStarts)

_UVF_Exhausted(State, Browser) {
	global _CLW_LastList
	Page := _UVW_Open(Browser)
	for ApiStatus, Key in Map(403, "changelog_window.error_rate_limited", 429, "changelog_window.error_rate_limited",
		500, "changelog_window.error_network", 0, "changelog_window.error_network") {
		_CLW_LastList := Map("kind", "json", "json", "[]", "request_epoch", 1)
		Log := _UVF_Poll(_UVF_Answer(404), _UVF_AtFeed(ApiStatus))
		AssertContains(Log, "[WARNING] [Changelog] Release source feed returned HTTP 404: HTTP 404 (channel=dev).")
		AssertContains(Log, "[WARNING] [Changelog] Release sources exhausted: API failed (HTTP " . ApiStatus
			. "), Atom feed failed (HTTP 404) (channel=dev).")
		AssertEqual(_UVF_Error(Key), _UVF_LastScript(Page), "API " . ApiStatus)
		AssertEqual(0, _CLW_LastList, "a list that is gone from the page installs nothing")
	}
}
_UVF_Test("without any source the page says why", _UVF_Exhausted)

_UVF_KnownCause(State, Browser) {
	Page := _UVW_Open(Browser)
	Reports := Map()
	for Cause in ["proxy", "offline", "timeout"]
		Reports[Cause] := _UUA_Report(Cause)
	UpdaterDoubles_With([[ManagedNetworkFailureWindows_FromTransport, (Http, Current) => (AssertTrue(Current.Call()), Reports[Http.Cause])]],
		() => _UVF_KnownCauseCase(Page))
}
_UVF_KnownCauseCase(Page) {
	for Cause in ["proxy", "offline"] {
		Log := _UVF_PollCause(Cause, _UVF_AtFeed(0))
		AssertEqual("[INFO] [Changelog] Release source feed returned HTTP 0, the network is offline: no HTTP response (network, proxy or timeout) (channel=dev).`n"
			. "[INFO] [Changelog] Release sources unreachable, the network is offline (cause " . Cause
			. "): API (HTTP 0), Atom feed (no HTTP response (network, proxy or timeout)) (channel=dev).`n", Log)
		AssertEqual(_UVF_Error("network.failure." . Cause), _UVF_LastScript(Page), Cause)
	}
	Log := _UVF_PollCause("timeout", _UVF_AtFeed(500))
	AssertContains(Log, "[WARNING] [Changelog] Release sources exhausted")
	AssertEqual(_UVF_Error("network.failure.timeout"), _UVF_LastScript(Page))
	Log := _UVF_PollCause("offline", _UVF_AtFeed(429))
	AssertContains(Log, "[WARNING] [Changelog] Release sources exhausted", "GitHub answered: the network is there")
	AssertEqual(_UVF_Error("changelog_window.error_rate_limited"), _UVF_LastScript(Page))
}
_UVF_PollCause(Cause, Context) {
	Request := _UVF_Answer(0)
	Request.Cause := Cause
	return _UVF_Poll(Request, Context)
}
_UVF_Test("a cause that is proven is the one shown", _UVF_KnownCause)





; ==========================
; ==========================
; ======= 4/ Waiting =======
; ==========================
; ==========================

_UVF_Waits(State, Browser) {
	global UPDATER_ASYNC_POLL_MS
	Page := _UVW_Open(Browser)
	Limit := Ceil(15000 / UPDATER_ASYNC_POLL_MS) + 20
	Request := _UVF_Answer(200, "[]", {Arrives: false})
	Feeds := []
	Context := _UVF_Begin(Feeds)
	Scripts := Page.Scripts.Length
	TestTimersHeld(() => (AssertEqual("", _UVF_Poll(Request, Context, Limit - 1), "an answer that is late is waited for"),
		AssertEqual(false, Request.Aborted), AssertEqual(0, Feeds.Length)))
	_UVW_Until(() => Feeds.Length > 0, "the feed is asked")
	AssertTrue(Request.Aborted, "but not for ever")
	AssertEqual("poll budget exceeded", Feeds[1].ApiFailure)
	Request := _UVF_Answer(200, "[]", {Arrives: false})
	_UVF_Poll(Request, _UVF_Begin(Feeds))
	Sleep(3 * UPDATER_ASYNC_POLL_MS)
	AssertEqual(Scripts, Page.Scripts.Length)
	Request.Arrives := true
	_UVW_Until(() => Page.Scripts.Length > Scripts, "the late answer is shown")
	AssertEqual('injectReleasesJson("[]","dev")', _UVF_LastScript(Page), "it is shown when it comes")
	AssertEqual(1, Feeds.Length)
}
_UVF_Test("a late answer is waited for, not for ever", _UVF_Waits)

_UVF_ReplacedAnswer(State, Browser) {
	global _CLW_LastList, _CLW_ActiveRequest
	Page := _UVW_Open(Browser)
	Feeds := []
	Newer := _UVF_Answer(200)
	Replace() => _CLW_RegisterActiveRequest(_UVF_Begin(Feeds), Newer)
	Kept := _CLW_LastList
	Scripts := Page.Scripts.Length
	; Before it is asked, while it is asked, and while its text is read.
	Before := _UVF_Answer(200, "[]"), Context := _UVF_Begin(Feeds)
	AssertTrue(_CLW_RegisterActiveRequest(Context, Before))
	Replace()
	_CLW_PollFetch(Before, Context, 0)
	Asked := _UVF_Answer(200, "[]")
	Asked.DefineProp("WaitForResponse", {Call: (This, Seconds) => (AssertEqual(0, Seconds), Replace(), true)})
	_UVF_Poll(Asked, _UVF_Begin(Feeds))
	AssertTrue(Asked.Aborted)
	for Text in ["[]", "none"] {
		Read := _UVF_Answer(200)
		Read.DefineProp("ResponseText", {Get: _UVF_ReplacedText.Bind(Replace, Text)})
		AssertEqual("", _UVF_Poll(Read, _UVF_Begin(Feeds)))
	}
	TestTimerTurn()
	AssertTrue(_CLW_ActiveRequest == Newer, "the new load keeps its request")
	AssertEqual(0, Feeds.Length)
	AssertEqual(Scripts, Page.Scripts.Length, "the answer of a replaced load is not shown")
	AssertTrue(_CLW_LastList == Kept)
}
_UVF_ChannelChanged(State, Browser) {
	global _CLW_ActiveRequest, _CLW_ActiveRequestEpoch, _UpdaterChannelEpoch
	Page := _UVW_Open(Browser)
	Feeds := []
	Scripts := Page.Scripts.Length
	Change := (*) => (_UpdaterChannelEpoch += 1, true)
	Before := _UVF_Answer(200, "[]"), Context := _UVF_Begin(Feeds)
	Change()
	_UVF_Poll(Before, Context)
	During := _UVF_Answer(200, "[]")
	During.DefineProp("WaitForResponse", {Call: Change})
	for Request in [Before, During] {
		if A_Index == 2
			_UVF_Poll(During, _UVF_Begin(Feeds))
		AssertTrue(Request.Aborted && _CLW_ActiveRequest == 0 && _CLW_ActiveRequestEpoch == 0, "the request is stopped and let go")
	}
	TestTimerTurn()
	AssertEqual(Scripts, Page.Scripts.Length)
	AssertEqual(0, Feeds.Length)
}
_UVF_Test("a channel change ends the load", _UVF_ChannelChanged)

_UVF_ReplacedText(Replace, Text, Request) => (Replace.Call(), Text)
_UVF_Test("the answer of a load that was replaced is dropped", _UVF_ReplacedAnswer)
