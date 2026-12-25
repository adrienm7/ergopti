; tests/unit/ai/api/test_remote_readiness_answer.ahk

; ==============================================================================
; MODULE: Remote Readiness Answer
; DESCRIPTION:
; Which answers of a readiness probe count as reachable: the status bounds, a
; pending or broken request, a model listing, a local server, and a key whose
; token exchange settles the probe by itself. The recording request and its port
; are those of test_remote_readiness_probe.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Reading the answer =======
; =====================================
; =====================================

; Polls Http once for a fresh owner, given the owner fields of Fields.
_LRRP_Poll(Env, Http, Fields := 0, Elapsed := 0) {
	Env.Results := []
	Owner := _LRRP_Owner(Elapsed)
	if (Fields is Map)
		for Name, Value in Fields
			Owner[Name] := Value
	_LLMRemote_PollReady(Http, Env.OnResult, Owner["network_start_tick"], 60000, Owner)
	return Owner
}

_LRRP_PollStatuses(Env) {
	for Row in [[199, false], [200, true], [299, true], [300, false], [401, false], ["broken", false]] {
		Http := _LRRP_Http()
		Http.StatusCode := Row[1]
		Owner := _LRRP_Poll(Env, Http)
		_LRRP_AssertHeard(Env, Row[2], "an answer with status " . Row[1])
		AssertEqual(Row[1] == "broken" ? 0 : Row[1], Owner["http_status"], "the owner keeps the status " . Row[1])
		AssertFalse(LLM_AuxIsCurrent(Owner))
		AssertEqual(0, Http.Waits[1], "the poll never blocks")
	}
}
Test("readiness probe: only a 2xx answer is reachable", _LRRP_Run.Bind(_LRRP_PollStatuses))

_LRRP_PollPending(Env) {
	Http := _LRRP_Http()
	Http.Ready := false
	Owner := _LRRP_Poll(Env, Http)
	AssertEqual(0, Env.Results.Length, "a pending answer is not a verdict")
	AssertEqual(0, Http.Aborts)
	AssertTrue(HasMethod(Owner["timer"], "Call"), "the next poll is armed")
	Http.Ready := true
	Owner["timer"].Call()
	AssertEqual(2, Http.Waits.Length)
	_LRRP_AssertHeard(Env, true, "the next poll reads the answer")

	Http := _LRRP_Http()
	Http.Ready := false
	Owner := _LRRP_Poll(Env, Http, 0, 60001)
	_LRRP_AssertHeard(Env, false, "a pending answer past the budget")
	AssertEqual(1, Http.Aborts, "and its request is dropped")

	Http := _LRRP_Http()
	Http.Ready := "broken"
	Owner := _LRRP_Poll(Env, Http)
	_LRRP_AssertHeard(Env, false, "a dropped connection")
	AssertEqual(1, Http.Aborts)
	AssertEqual(1, Http.Waits.Length)

	Env.Results := []
	Http := _LRRP_Http()
	Stale := _LRRP_Owner()
	_LRRP_Supersede()
	_LLMRemote_PollReady(Http, Env.OnResult, A_TickCount, 60000, Stale)
	AssertEqual(1, Http.Aborts, "a superseded probe's request is dropped")
	AssertEqual(0, Http.Waits.Length, "without reading its answer")
	AssertEqual(0, Env.Results.Length)
	AssertFalse(Stale.Has("http_status"))
}
Test("readiness probe: a pending answer is polled again until the budget ends", _LRRP_Run.Bind(_LRRP_PollPending))

_LRRP_PollListing(Env) {
	for Row in [[200, '{"data":[]}', '{"data":[]}'], [500, "oops", "oops"], [200, "broken", ""]] {
		Http := _LRRP_Http()
		Http.StatusCode := Row[1], Http.Body := Row[2]
		_LRRP_Poll(Env, Http, Map("listing", true))
		AssertEqual(1, Env.Results.Length)
		AssertTrue(Env.Results[1] is Map, "a listing hands its whole answer on")
		AssertEqual(Row[1], Env.Results[1]["status"])
		AssertEqual(Row[3], Env.Results[1]["body"])
	}
	_LRRP_Poll(Env, _LRRP_AnsweredCurl.Answered(200, "{}", true), Map("listing", true))
	AssertTrue(Env.Results[1] is Map && Env.Results[1]["body"] == "{}", "a well-encoded curl answer is a listing")
	_LRRP_Poll(Env, _LRRP_AnsweredCurl.Answered(200, "{}", false), Map("listing", true))
	_LRRP_AssertHeard(Env, false, "a listing whose bytes were repaired")
}
Test("readiness probe: a listing receives the status and body it asked for", _LRRP_Run.Bind(_LRRP_PollListing))

_LRRP_PollLocalServer(Env) {
	Listed := '{"data":[{"id":"m"}]}'
	for Row in [[200, Listed, true], [201, Listed, false], [404, Listed, false], [200, "{}", false], [200, "<html>", false],
			[200, "broken", false]] {
		Http := _LRRP_Http()
		Http.StatusCode := Row[1], Http.Body := Row[2]
		_LRRP_Poll(Env, Http, Map("local_server", true))
		_LRRP_AssertHeard(Env, Row[3], "a local server answering " . Row[1] . " " . Row[2])
	}
	_LRRP_Poll(Env, _LRRP_AnsweredCurl.Answered(200, Listed, true), Map("local_server", true))
	_LRRP_AssertHeard(Env, true, "a local server's well-encoded curl answer")
	_LRRP_Poll(Env, _LRRP_AnsweredCurl.Answered(200, Listed, false), Map("local_server", true))
	_LRRP_AssertHeard(Env, false, "a local server's answer whose bytes were repaired")
}
Test("readiness probe: a local server must answer a model list, not only a status", _LRRP_Run.Bind(_LRRP_PollLocalServer))

_LRRP_LocalServerEndToEnd(Env) {
	; The same answer proves a remote provider and not a local server
	for Row in [["alpha", "k", true], ["nearby", "", false], ["nearby", "k", false]] {
		Env.Results := [], Env.Http := _LRRP_CurlHttp()
		Env.Http.Body := "<html>a proxy's page</html>"
		LLM_RemoteIsReady_Async(Map("Provider", Row[1], "Token", Row[2]), Env.OnResult, 0, _LRRP_Port(Env))
		Env.Continue.Call(_LRRP_Direct())
		_LRRP_AssertHeard(Env, Row[3], "a page answered in place of " . Row[1] . " with the key '" . Row[2] . "'")
	}
}
Test("readiness probe: a page is no local server, whether or not it has a key", _LRRP_Run.Bind(_LRRP_LocalServerEndToEnd))





; ==============================================
; ==============================================
; ======= 2/ A key exchanged for a token =======
; ==============================================
; ==============================================

; Hands the exchange's verdict to a probe of Owner.
_LRRP_OnAccess(Env, Owner, Ok, Failure) {
	Env.Results := []
	_LLMRemote_ReadyOnAccess(Owner, Env.OnResult, "alpha", Map(), "k", "https://x.invalid/v1", "openai", _LRRP_Port(Env), Ok, Failure)
}

_LRRP_AccessVerdicts(Env) {
	; [failure, status kept on the owner]
	for Row in [
		[Map("key_refused", true, "status", 400), 401],
		[Map("key_refused", false, "status", 503), 503],
		[Map("status", 429), 429],
		[Map("key_refused", false), 0]
	] {
		Owner := _LRRP_Owner()
		_LRRP_OnAccess(Env, Owner, false, Row[1])
		_LRRP_AssertHeard(Env, false, "a refused exchange kept as " . Row[2])
		AssertEqual(Row[2], Owner["http_status"])
		AssertFalse(LLM_AuxIsCurrent(Owner))
	}
	Owner := _LRRP_Owner()
	_LRRP_OnAccess(Env, Owner, true, 0)
	_LRRP_AssertHeard(Env, true, "an access token proves the key")
	AssertEqual(0, Env.Resolved.Length, "without asking the models")

	Late := _LRRP_Owner(60001)
	_LRRP_OnAccess(Env, Late, true, 0)
	_LRRP_AssertHeard(Env, false, "a token past the budget")

	Stale := _LRRP_Owner()
	_LRRP_Supersede()
	_LRRP_OnAccess(Env, Stale, false, Map("status", 503))
	AssertEqual(0, Env.Results.Length, "a superseded probe hears no verdict")
	AssertFalse(Stale.Has("http_status"), "and keeps none")
}
Test("readiness probe: the exchange's verdict is the validation of the key", _LRRP_Run.Bind(_LRRP_AccessVerdicts))

_LRRP_AccessListing() {
	_LTE_Run(_Exchange)
	_Exchange(Posts, Lines) {
		global LLM_API_PROVIDERS, LTE_PROVIDER, LTE_BASE_URL
		Exchanging := LLM_API_PROVIDERS[LTE_PROVIDER]
		_LRRP_Run(_Body)
		_Body(Env) {
			LLM_API_PROVIDERS[LTE_PROVIDER] := Exchanging
			Owner := _LRRP_Owner()
			Owner["listing"] := true
			AssertEqual(ObjPtr(Owner), ObjPtr(LLM_RemoteIsReady_Async(_LTE_Entry(), Env.OnResult, Owner, _LRRP_Port(Env))))
			AssertEqual(0, Env.Resolved.Length, "a listing waits for its token")
			_LTE_Pump()
			AssertEqual(1, Posts.Length)
			_LTE_Answer(Posts[1])
			AssertEqual(0, Env.Results.Length, "a token is no listing")
			AssertEqual(LTE_BASE_URL . "/models", Env.Resolved[1], "the listing is asked once the token is known")
			Env.Http.Ready := false
			Env.Continue.Call(_LRRP_Direct())
			AssertEqual("Bearer fixture-access-token", Env.Http.Headers["Authorization"], "with the access token, never the stored key")
		}
	}
}
Test("readiness probe: a listing sends the exchanged token", _LRRP_AccessListing)
