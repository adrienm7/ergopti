; tests/unit/updater/engine/test_release_feed_reading.ahk

; ==============================================================================
; MODULE: Release Feed Reading Tests
; DESCRIPTION:
; What the updater reads from the public release feed when the release server
; gives no list: the tag, the time and the minimum system of each release of this
; project, and nothing an entry only pretends to be.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\answered_request.ahk





; ============================
; ============================
; ======= 1/ One entry =======
; ============================
; ============================

_UpdFeed_Prefix() => UPDATER_GITHUB_WEB_ROOT . "o/r/releases/tag/"

_UpdFeed_Tags() {
	Prefix := _UpdFeed_Prefix()
	Tag(Links) => _Updater_FeedEntryTag("<entry>" . Links . "</entry>", Prefix)
	Link(Url, Rel := "") => "<link " . Rel . 'href="' . Url . '"/>'
	AssertEqual("v1.0.0", Tag(Link(Prefix . "v1.0.0")), "a link without a relation is the entry's page")
	AssertEqual("v1.0.0", Tag(Link(Prefix . "v1.0.0", 'rel="alternate" ')))
	AssertEqual("v1.0.0", Tag("<link rel = 'alternate' type='text/html'`nhref = '" . Prefix . "v1.0.0'>"))
	AssertEqual("v2", Tag(Link(Prefix . "v1", 'rel="self" ') . Link(Prefix . "v2", 'rel="alternate" ')),
		"another relation is another address")
	AssertEqual("v3", Tag('<link rel="alternate"/>' . Link(Prefix . "v3")), "a link without an address is passed over")
	AssertEqual("v1+b_2-c", Tag(Link(Prefix . "v1%2Bb_2-c")))
	for Links in ["", "<links href='" . Prefix . "v1'/>", Link("https://example.test/v1") . Link(Prefix . "v1"),
		Link(StrUpper(Prefix) . "v1"), Link(Prefix), Link(Prefix . "v1/x"), Link(Prefix . "v1%0A"), Link(Prefix . "v%201")]
		AssertEqual("", Tag(Links), "no release of this project: " . Links)
	AssertEqual("a", _Updater_FeedAttribute('<x name="a" other="b">', "name"))
	AssertEqual("it's", _Updater_FeedAttribute('<x name="it`'s">', "name"), "the closing quote is the opening one")
	AssertEqual("", _Updater_FeedAttribute('<x data-name="a">', "name"), "a longer name is another attribute")
	AssertEqual("", _Updater_FeedAttribute('<x name="a">', "other"))
}
Test("Release feed: an entry names the release its page shows (release-feed-reading)", _UpdFeed_Tags)

_UpdFeed_Escapes() {
	for Text, Expected in Map("", "", "plain", "plain", "%41", "A", "a%2Bb%2bc", "a+b+c", "%7E", "~", "x%00y", "x%00y",
		"%C3%A9", "%C3%A9", "%4", "%4", "%zz!", "%zz!", "%41%42z", "ABz", "%01", Chr(1))
		AssertEqual(Expected, _Updater_FeedPercentDecode(Text), "escapes of <" . Text . ">")
}
Test("Release feed: only plain characters are decoded in an address (release-feed-reading)", _UpdFeed_Escapes)





; ===============================
; ===============================
; ======= 2/ The document =======
; ===============================
; ===============================

_UpdFeed_Entry(Tag, More := "") => '<entry><link href="' . _UpdFeed_Prefix() . Tag . '"/>' . More . "</entry>"

_UpdFeed_Documents() {
	Detail := "unread"
	Read(Body) => _Updater_ParseReleaseFeed(Body, "o", "r", &Detail)
	Row(Tag, At := "", Notes := "") => '{"tag_name":"' . Tag . '","published_at":"' . At . '"' . Notes . "}"
	At := "<updated>2026-01-02T03:04:05Z</updated>"
	AssertEqual("[" . Row("v1", "2026-01-02T03:04:05Z") . "]", Read('<feed xmlns="x">' . _UpdFeed_Entry("v1", At) . "</feed>"))
	AssertEqual("", Detail, "a feed that gives a list has nothing to explain")
	Spaced := "<entry x='1'>`n<link href='" . _UpdFeed_Prefix() . "v2'/><updated a='b'> 2026-01-02 `n</updated></entry >"
	AssertEqual("[" . Row("v2", "2026-01-02") . "," . Row("v1") . "]",
		Read("<feed>" . Spaced . "<entry></entry>" . _UpdFeed_Entry("v1", '<updated>1"2</updated>') . "</feed>"),
		"the newest stays first, and a time that is none is left out")
	Notes := "<content>Minimum system: macOS 12.3, WebView2 99.0</content>"
	AssertEqual("[" . Row("v3", , ',"body":"Minimum system: WebView2 99.0, macOS 12.3"') . "]",
		Read("<feed>" . _UpdFeed_Entry("v3", Notes) . "</feed>"), "what a release needs is kept")
	for Body in ["", 7, "<feeder></feeder>", "<html></html>"] {
		AssertEqual("", Read(Body))
		AssertEqual("not an Atom feed", Detail)
	}
	AssertEqual("", Read("<feed></feed>"))
	AssertEqual("an Atom feed without a release of o/r", Detail)
}
Test("Release feed: the releases are listed in the feed's order (release-feed-reading)", _UpdFeed_Documents)





; =============================
; =============================
; ======= 3/ The answer =======
; =============================
; =============================

_UpdFeed_Answers() {
	global UPDATER_GH_OWNER, UPDATER_GH_REPO, UPDATER_REQUEST_ORIGIN_MANUAL
	Answer := ""
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false)
	Log(Status, Body) => UpdaterLog_Of(() => Answer := _Updater_InterpretFeedResponse(Status, Body, "main", Request))
	AssertEqual("[INFO] [Updater] The public release feed gave no HTTP response.`n", Log(0, ""))
	AssertEqual("", Answer)
	AssertEqual("[WARNING] [Updater] The public release feed answered HTTP 404.`n", Log(404, "<feed></feed>"))
	AssertEqual("", Answer)
	AssertFalse(Request.HasProp("ServerUnavailable"), "a refusal is not a service that is down")
	AssertEqual("[WARNING] [Updater] The public release feed answered HTTP 503.`n", Log(503, ""))
	AssertTrue(Request.ServerUnavailable, "the window says that the service is down")
	AssertEqual("[WARNING] [Updater] The public release feed gives no list: not an Atom feed.`n", Log(200, "<html>"))
	AssertEqual("", Answer)
	Root := UPDATER_GITHUB_WEB_ROOT . UPDATER_GH_OWNER . "/" . UPDATER_GH_REPO . "/releases/tag/"
	Entry(Tag) => '<entry><link href="' . Root . Tag . '"/><updated>2026-01-02T03:04:05Z</updated></entry>'
	AssertEqual("", Log(200, "<feed>" . Entry("v1.0.1-dev.1") . Entry("v1.0.0") . "</feed>"))
	AssertEqual("v1.0.0", Updater_ParseTagName(Answer))
	AssertEqual("v1.0.1-dev.1", _Updater_RequestOtherChannels(Request)[1]["tag"], "the other channel is kept for the window")
	AssertContains(Log(200, "<feed>" . Entry("v1.0.1-dev.1") . "</feed>"), "No release of channel 'main' among the 1 listed.")
	AssertTrue(_Updater_JsonIsNoChannelRelease(Answer))
}
Test("Release feed: its answer is a release, an empty channel or a failure (release-feed-reading)", _UpdFeed_Answers)
