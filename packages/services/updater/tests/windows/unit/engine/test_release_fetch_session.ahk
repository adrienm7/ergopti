; tests/unit/updater/engine/test_release_fetch_session.ahk

; ==============================================================================
; MODULE: Waited Release Fetch Tests
; DESCRIPTION:
; The two fetches a caller waits for: what they ask, how long they may take, and
; what they give back when the answer is refused, unreadable or overtaken by a
; change of channel.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/answered_request.ahk

; Runs one fetch against one scripted answer, as {Json, Log, Request}.
_UpdSync_Fetch(Fetch, Answer) {
	Request := AnsweredUpdaterRequest(Answer)
	Json := "unset"
	Log := UpdaterLog_Of(() => Json := ScriptedUpdaterRequest_Serve(Request, () => Fetch.Call("main")))
	return {Json: Json, Log: Log, Request: Request}
}

_UpdSync_List() => '[{"tag_name":"v1.0.0","assets":[{"name":"' . _Updater_ReleaseAssetName() . '"}]}]'





; ===============================
; ===============================
; ======= 1/ The question =======
; ===============================
; ===============================

_UpdSync_Question() {
	global _UpdaterChannelEpoch
	Body(Path) {
		for Fetch in [Updater_FetchLatestJson, Updater_FetchReleasesListJson] {
			UpdaterListCache_Restart()
			Before := A_TickCount
			Result := _UpdSync_Fetch(Fetch, {Status: 200, Text: _UpdSync_List()})
			Asked := Result.Request
			AssertEqual("", Result.Log)
			AssertEqual("v1.0.0", Updater_ParseTagName(Result.Json))
			AssertEqual(1, Asked.Sends)
			AssertEqual("GET", Asked.Method)
			AssertEqual(Updater_ReleaseApiUrl(), Asked.Url)
			AssertTrue(Asked.Async, "the keyboard stays served during the wait")
			AssertEqual("application/vnd.github+json", Asked.Headers["Accept"])
			AssertEqual(Identifiers.App.NAME . "-Updater/" . Updater_CurrentVersion(), Asked.Headers["User-Agent"])
			AssertFalse(Asked.Headers.Has("If-None-Match"))
			AssertEqual("5000 15000 30000 30000", _UpdSync_Join(Asked.Timeouts))
			AssertEqual(80000, Asked.DeadlineMs, "the whole request ends with the last phase")
			AssertTrue(Asked.DeadlineStart >= Before && Asked.DeadlineStart <= A_TickCount)
			AssertEqual(0, Asked.SettingsReader)
			AssertTrue(Asked.OwnerCurrent.Call())
			_UpdaterChannelEpoch += 1
			AssertFalse(Asked.OwnerCurrent.Call(), "a change of channel ends the request")
		}
	}
	SavedEpoch := _UpdaterChannelEpoch
	try UpdaterListCache_With(Body)
	finally _UpdaterChannelEpoch := SavedEpoch
}

_UpdSync_Join(Values) {
	Text := ""
	for Value in Values
		Text .= (Text == "" ? "" : " ") . Value
	return Text
}
Test("Waited fetch: a request names itself and has an end (waited-release-fetch)", _UpdSync_Question)

_UpdSync_Validator() {
	global _UpdaterFetchCache
	Body(Path) {
		Known := {Status: 200, Text: _UpdSync_List(), Headers: Map("ETag", '"a"')}
		_UpdSync_Fetch(Updater_FetchLatestJson, Known)
		AssertEqual('"a"', _UpdaterFetchCache["main"].Etag, "the answer's validator is kept")
		Result := _UpdSync_Fetch(Updater_FetchLatestJson, {Status: 304})
		AssertEqual('"a"', Result.Request.Headers["If-None-Match"])
		AssertEqual("v1.0.0", Updater_ParseTagName(Result.Json), "an unchanged list is the kept one")
		for Etag in ["", 7] {
			_UpdaterFetchCache["main"] := {Etag: Etag, Json: "[]"}
			AssertFalse(_UpdSync_Fetch(Updater_FetchLatestJson, {Status: 304}).Request.Headers.Has("If-None-Match"))
		}
		_UpdaterFetchCache["main"] := {Etag: '"b"', Json: "[]"}
		_UpdSync_Fetch(Updater_FetchLatestJson, {Status: 200, Text: _UpdSync_List()})
		AssertEqual("[]", _UpdaterFetchCache["main"].Json, "a list without a validator is not kept")
		Limited := {Status: 403, Headers: Map("X-RateLimit-Remaining", "0")}
		AssertContains(_UpdSync_Fetch(Updater_FetchLatestJson, Limited).Log, "the GitHub API rate limit is exhausted")
	}
	UpdaterListCache_With(Body)
}
Test("Waited fetch: an unchanged list is asked for by its validator (waited-release-fetch)", _UpdSync_Validator)





; ===============================
; ===============================
; ======= 2/ The failures =======
; ===============================
; ===============================

_UpdSync_Failures() {
	global _UpdaterChannelEpoch
	Overtake(*) {
		_UpdaterChannelEpoch += 1
	}
	Body(Path) {
		for Pair in [[Updater_FetchLatestJson, "HTTP request failed: ", "latest-release"],
			[Updater_FetchReleasesListJson, "Releases list HTTP request failed: ", "releases-list"]] {
			Fetch := Pair[1], Failed := "[WARNING] [Updater] " . Pair[2]
			for Answer in [{Status: 200, Text: "[]", Sent: false}, {Status: 200, Text: "[]", Arrives: false}] {
				Result := _UpdSync_Fetch(Fetch, Answer)
				AssertEqual("", Result.Json)
				AssertEqual(Failed . "The exact managed updater request refused completion..`n", Result.Log)
			}
			Result := _UpdSync_Fetch(Fetch, {Status: 200, Text: "[]", EncodingValid: false})
			AssertEqual("", Result.Json)
			AssertEqual(Failed . "The managed " . Pair[3] . " response bytes are not valid UTF-8..`n", Result.Log)
			Result := _UpdSync_Fetch(Fetch, {Status: 200, Text: "[]", OnWait: Overtake})
			AssertEqual("", Result.Json, "an answer for the previous channel is dropped")
			AssertEqual("", Result.Log)
		}
		Result := _UpdSync_Fetch(Updater_FetchReleasesListJson, {Status: 404, Text: "[]"})
		AssertEqual("", Result.Json)
		AssertEqual("[WARNING] [Updater] Releases list HTTP 404 for '" . Updater_ReleaseApiUrl() . "'.`n", Result.Log)
	}
	SavedEpoch := _UpdaterChannelEpoch
	try UpdaterListCache_With(Body)
	finally _UpdaterChannelEpoch := SavedEpoch
}
Test("Waited fetch: a request that fails gives nothing and says why (waited-release-fetch)", _UpdSync_Failures)
