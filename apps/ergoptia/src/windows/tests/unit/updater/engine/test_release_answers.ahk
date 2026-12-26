; tests/unit/updater/engine/test_release_answers.ahk

; ==============================================================================
; MODULE: Release Server Answer Tests
; DESCRIPTION:
; What the updater makes of each answer of the release server: a new list, an
; unchanged one, a refusal, an exhausted rate limit, a service that is down, no
; answer at all. The log line of each is what a support request holds.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\answered_request.ahk

_UpdAns_List(Tag := "v1.0.0") => '[{"tag_name":"' . Tag . '","assets":[{"name":"' . _Updater_ReleaseAssetName() . '"}]}]'





; ===============================
; ===============================
; ======= 1/ The refusals =======
; ===============================
; ===============================

_UpdAns_Refusals() {
	global UPDATER_REQUEST_ORIGIN_MANUAL
	Url := "test://answers"
	Request := 0
	Log(Status, Body := "", RateLimit := 0) {
		Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false)
		Json := "unset"
		Text := UpdaterLog_Of(() => Json := _Updater_InterpretResponse(Status, Body, "", "main", Url, Request, RateLimit))
		AssertEqual("", Json, "status " . Status . " gives no release")
		return Text
	}
	Limit(Left, Reset := "86400") => Map("remaining", Left, "reset", Reset)
	AssertEqual("[INFO] [Updater] GitHub API gave no HTTP response for 'test://answers'.`n", Log(0))
	AssertEqual("[WARNING] [Updater] GitHub answered HTTP 200 without JSON for 'test://answers'.`n", Log(200, "<html>"))
	AssertEqual("[WARNING] [Updater] GitHub answered HTTP 200 without JSON for 'test://answers'.`n", Log(200, "x["))
	AssertEqual("[DEBUG] [Updater] GitHub releases unchanged (304) for channel main.`n", Log(304), "unchanged without a copy")
	AssertEqual("[WARNING] [Updater] GitHub API HTTP 404 for 'test://answers'.`n", Log(404))
	AssertFalse(Request.HasProp("ServerUnavailable"))
	for Status in [500, 599] {
		AssertEqual("[WARNING] [Updater] GitHub API HTTP " . Status . " for 'test://answers'.`n", Log(Status))
		AssertTrue(Request.ServerUnavailable)
	}
	Log(600)
	AssertFalse(Request.HasProp("ServerUnavailable"))
	for Status in [403, 429] {
		AssertEqual("[WARNING] [Updater] GitHub releases for 'test://answers': HTTP " . Status
			. ": the GitHub API rate limit is exhausted, it resets at 1970-01-02 00:00:00 UTC.`n", Log(Status, , Limit("0")))
		AssertTrue(Request.RateLimited, "the window names the limit")
		for Other in [Limit("1"), 0] {
			AssertEqual("[WARNING] [Updater] GitHub refused the releases request (HTTP " . Status . ") for 'test://answers'.`n",
				Log(Status, , Other))
			AssertFalse(Request.HasProp("RateLimited"))
		}
	}
	; Without a request there is nobody to tell.
	AssertEqual("", _Updater_InterpretResponse(503, "", "", "main", Url))
	AssertEqual("", _Updater_InterpretResponse(403, "", "", "main", Url, , Limit("0")))
}
Test("Release answers: each refusal says what happened (release-answers)", _UpdAns_Refusals)

_UpdAns_LimitTime() {
	Prefix := "HTTP 403: the GitHub API rate limit is exhausted"
	AssertEqual(Prefix . ", it resets at 1970-01-01 00:01:01 UTC", _Updater_RateLimitDetail(403, "0", "61"))
	AssertEqual(Prefix . ", it resets at 2286-11-20 17:46:39 UTC", _Updater_RateLimitDetail(403, "0", "9999999999"))
	for Reset in ["", "-86400", "86400.5", "soon", "10000000000", "99999999999999999999"]
		AssertEqual(Prefix, _Updater_RateLimitDetail(403, "0", Reset), "no time in <" . Reset . ">")
	Headers := Map("X-RateLimit-Remaining", "0", "X-RateLimit-Reset", "61")
	Read := _Updater_ReadRateLimit(AnsweredUpdaterRequest({Status: 403, Headers: Headers}))
	AssertEqual("0", Read["remaining"])
	AssertEqual("61", Read["reset"])
	Read := _Updater_ReadRateLimit(AnsweredUpdaterRequest({Status: 403}))
	AssertEqual("", Read["remaining"], "a missing header is no limit")
	AssertEqual("", Read["reset"])
}
Test("Release answers: an exhausted limit names its end only when it is known (release-answers)", _UpdAns_LimitTime)





; ===============================
; ===============================
; ======= 2/ The new list =======
; ===============================
; ===============================

_UpdAns_Fresh() {
	global _UpdaterFetchCache, UPDATER_REQUEST_ORIGIN_MANUAL, UPDATER_REQUEST_ORIGIN_BACKGROUND
	Body(Path) {
		Url := Updater_ReleaseApiUrl()
		Answer(Text, Etag, Request := unset) => _Updater_InterpretResponse(200, Text, Etag, "main", Url, Request?)
		AssertEqual("v1.0.0", Updater_ParseTagName(Answer(_UpdAns_List(), "")))
		AssertEqual(0, _UpdaterFetchCache.Count, "a list without a validator cannot be asked again by it")
		AssertFalse(FileExist(Path))
		AssertEqual('{"message":"no"}', Answer('{"message":"no"}', '"a"'), "a document that is no list is left to its reader")
		AssertFalse(FileExist(Path), "and is not kept for the next start")
		Marked := Chr(0xFEFF) . "[]"
		AssertEqual(Marked, Answer(Marked, ""), "a marked document is read as malformed")
		Stale := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_BACKGROUND, true)
		_UpdaterFetchCache := Map()
		AssertEqual("v2.0.0", Updater_ParseTagName(Answer(_UpdAns_List("v2.0.0"), '"b"', Stale)))
		AssertEqual(0, _UpdaterFetchCache.Count, "a check a pause overtook keeps nothing")
		AssertFalse(FileExist(Path))
		AssertFalse(Stale.HasProp("OtherChannels"))
		Live := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false)
		Answer(_UpdAns_List("v3.0.0"), '"c"', Live)
		AssertEqual('"c"', _UpdaterFetchCache["main"].Etag)
		AssertEqual(_UpdAns_List("v3.0.0"), _UpdaterFetchCache["main"].Json)
		AssertTrue(FileExist(Path) != "", "the list is kept for the next start")
		AssertTrue(Live.HasProp("OtherChannels"), "the window receives the other channels")
		Again := _Updater_InterpretResponse(304, "", "", "main", Url, Live)
		AssertEqual("v3.0.0", Updater_ParseTagName(Again))
	}
	UpdaterListCache_With(Body)
}
Test("Release answers: a new list is kept with its validator (release-answers)", _UpdAns_Fresh)

; The list of a kept answer is decoded once, whoever asks first.
_UpdAns_KeptIndex() {
	Entry := _Updater_NewFetchCacheEntry('"a"', _UpdAns_List())
	AssertFalse(Entry.HasProp("Index"))
	Index := _Updater_CachedListIndex(Entry)
	AssertEqual("v1.0.0", Index[1]["members"]["tag_name"])
	AssertEqual(ObjPtr(Index), ObjPtr(_Updater_CachedListIndex(Entry)), "the second reader decodes nothing")
	Known := []
	AssertEqual(ObjPtr(Known), ObjPtr(_Updater_CachedListIndex(_Updater_NewFetchCacheEntry('"a"', "[]", Known))))
}
Test("Release answers: a kept list is decoded once (release-answers)", _UpdAns_KeptIndex)
