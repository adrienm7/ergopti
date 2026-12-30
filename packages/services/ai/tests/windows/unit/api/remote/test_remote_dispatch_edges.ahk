; tests/unit/ai/api/remote/test_remote_dispatch_edges.ahk

; ==============================================================================
; MODULE: Remote Dispatch Edges (Windows)
; DESCRIPTION:
; The last millisecond of a request's budget, the deadline of a proxy that
; never answers, and the line each failure leaves in the log. The fixtures are
; those of test_remote_curl_launch.ahk and test_remote_poll_outcomes.ahk.
;
; ROOT CAUSE ENCODED:
; A request that fails without its line leaves the user with an empty tooltip
; and the reader of their log with nothing to go on.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Before sending =======
; =================================
; =================================

; What stops a request before its child, and its line.
_RDE_RefusalLines() {
	for Row in [["version", "curl cannot enforce the live response-size limit."],
			["config", "Rejected curl config input containing control characters."],
			["folder", "Private curl directory unavailable: no folder."],
			["payload", "Failed to write curl payload file."],
			["key", "Failed to write curl config file — request abandoned rather than sent with the token on the command line."],
			["child", "curl launch failed: no process."]]
		_LRC_Run(_Body.Bind(Row))
	_Body(Row, Fx) {
		Resolved := _LRL_Resolved()
		if Row[1] == "config"
			Resolved["Token"] := "a`nb"
		if Row[1] == "folder"
			Fx.Hooks["temp_dir"] := () => _LRC_Raise("no folder")
		if Row[1] == "payload"
			Fx.WriteOk["payload"] := false
		if Row[1] == "key"
			Fx.WriteOk["config"] := false
		if Row[1] == "child"
			Fx.Hooks["run"] := () => _LRC_Raise("no process")
		Entry := _LRC_Reserve(Fx)
		_LTSO_With([[_HTTP_CurlRuntimeLimitSupported, (Self, *) => Row[1] != "version"]],
			() => _LLMRemote_DispatchCurl(201, Resolved, "https://fx.invalid/v1/raw", "{}", Entry["on_success"], Entry["on_fail"],
				1500, Fx.Port, Entry, Fx.Selection))
		_LRL_AssertFailed(Fx, "dispatch", Row[1])
		AssertEqual(1, _LRL_Logged(Fx, "WARNING", Row[2]), Row[1] . ": told once")
	}
}
Test("remote edge: each request stopped before its child leaves its line", _RDE_RefusalLines)

; Without a reservation of its caller's, the request takes one, and gives it back.
_RDE_OwnReservation() {
	_LRC_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_Async
		Fx.CurlExists := false
		AssertEqual(false, _LLMRemote_DispatchCurl(901, _LRL_Resolved(), "https://fx.invalid/v1/raw", "{}", (*) => 0, (*) => 0, 1500, Fx.Port),
			"without curl the caller goes on by itself")
		AssertFalse(_LLM_Remote_Async.Has(901), "and nothing stays reserved")
	}
}
Test("remote edge: a request without curl keeps no reservation of its own", _RDE_OwnReservation)

; The proxy may never answer: one deadline, once, held by the request.
_RDE_ProxyTimer() {
	_LRC_Run(_Body)
	_Body(Fx) {
		Fx.Selection := 0
		Entry := _LRC_Reserve(Fx)
		Armed := []
		_LTSO_With([[SetTimer, (Self, Fn, Period) => Armed.Push([Fn, Period])]], () => _LRC_Dispatch(Fx, Entry))
		AssertEqual(1, Armed.Length, "one deadline")
		AssertEqual(-1500, Armed[1][2], "of the request's own budget, once")
		AssertTrue(Entry["proxy_deadline"] == Armed[1][1], "which the answer can withdraw")
		AssertEqual(0, Fx.Calls.Length, "the request waits")
	}
}
Test("remote edge: a proxy resolution has one deadline, held by its request", _RDE_ProxyTimer)

_RDE_ShortestProxyTimer() {
	_LRC_Run(_Body)
	_Body(Fx) {
		Fx.Selection := 0
		Entry := _LRC_Reserve(Fx, , 1)
		Armed := []
		_LTSO_With([[SetTimer, (Self, Fn, Period) => Armed.Push(Period)]],
			() => _LLMRemote_DispatchCurl(201, _LRL_Resolved(), "https://fx.invalid/v1/raw", "{}", Entry["on_success"],
				Entry["on_fail"], 1, Fx.Port, Entry, 0))
		AssertEqual("-1", _LMCT_Joined(Armed), "one deadline, no longer than the budget")
	}
}
Test("remote edge: a proxy resolution never outlives a budget of one millisecond", _RDE_ShortestProxyTimer)

; One millisecond left is time left: the route is resolved again, or its artifacts blamed.
_RDE_LastMillisecond() {
	for Cleaned in [true, false]
		_LRC_Run(_Body.Bind(Cleaned))
	_Body(Cleaned, Fx) {
		Entry := _LRC_Reserve(Fx)
		Fx.Hooks["write_config"] := () => (Fx.Hooks.Delete("write_config"), Fx.Tick += 1499)
		Fx.DeleteOk := Cleaned
		_LRC_Dispatch(Fx, Entry, Map("current", () => false))
		AssertEqual(Cleaned ? 1 : 0, Fx.Resolutions.Length)
		if Cleaned
			AssertEqual(0, Fx.Calls.Length, "the request goes on")
		else
			_LRL_AssertFailed(Fx, "dispatch", "artifacts that stay, not the time")
	}
}
Test("remote edge: an expired route with one millisecond left is resolved again", _RDE_LastMillisecond)

_RDE_LateAnswer() {
	_LRC_Run(_Body)
	_Body(Fx) {
		Entry := _LRC_Reserve(Fx)
		Fx.Tick += 1500
		_LRC_Continue(Fx, Entry, Map("ok", false))
		_LRL_AssertFailed(Fx, "timeout", "a refusal that comes with the budget spent")
	}
}
Test("remote edge: a proxy that refuses too late is a timeout", _RDE_LateAnswer)





; ================================
; ================================
; ======= 2/ After sending =======
; ================================
; ================================

_RDE_EndingLines() {
	_LRL_Run(_LateCurl)
	_LRL_Run(_LateHttp)
	_LRL_Run(_Broken)
	_LRL_Run(_Repaired)
	_LRL_Run(_Cancelled)
	_LateCurl(Fx) {
		_LRP_Curl(Fx, 5000, 1)
		_LLMRemote_PollCurl(301, Fx.Port)
		AssertEqual(1, _LRL_Logged(Fx, "WARNING", "curl poll deadline exceeded for req_id=301 - aborting."))
	}
	_LateHttp(Fx) {
		Entry := _LRP_Http(Fx)
		Entry["start_tick"] := A_TickCount - 5000, Entry["timeout_ms"] := 1
		_LLMRemote_PollRequest(301)
		AssertEqual(1, _LRL_Logged(Fx, "WARNING", "Poll deadline exceeded for req_id=301 — aborting."))
	}
	_Broken(Fx) {
		_LRP_Http(Fx)
		Fx.Hooks["wait"] := (*) => _LRC_Raise("the network left")
		_LLMRemote_PollRequest(301)
		AssertEqual(1, _LRL_Logged(Fx, "WARNING", "WaitForResponse COM error for req_id=301: the network left — aborting."))
	}
	_Repaired(Fx) {
		Entry := _LRP_Http(Fx, 200, _LRP_ANSWER)
		Entry["http"].ResponseEncodingValid := false
		_LLMRemote_PollRequest(301)
		_LRL_AssertFailed(Fx, "invalid_encoding", "a body that is not text", 200)
		AssertEqual(1, _LRL_Logged(Fx, "WARNING", "Response body for req_id=301 is not valid UTF-8 — rejected."))
	}
	; What a canceled request answered is no news.
	_Cancelled(Fx) {
		Entry := _LRP_Curl(Fx)
		Entry["cancelled"] := true
		_LRP_Receipt(Fx, 22, 500, true, "{}")
		_LLMRemote_PollCurl(301, Fx.Port)
		AssertEqual(0, _LRL_Logged(Fx, "WARNING", "curl terminal failure"))
	}
}
Test("remote edge: each request that ends badly leaves its line, a canceled one none", _RDE_EndingLines)

; The network cause is read for the request that asked, and for it alone.
_RDE_CauseGuard() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_Async
		Entry := _LRP_Http(Fx, 500, "{}")
		Guard := 0
		_LTSO_With([[ManagedNetworkFailureWindows_FromTransport, _Capture]], () => _LLMRemote_PollRequest(301))
		AssertEqual(500, Fx.Calls[1].Args[1]["status"], "the failure is delivered")
		_Capture(Self, Http, Current) {
			AssertTrue(Current.Call() ? true : false, "a request in flight")
			Entry["cancelled"] := true
			AssertFalse(Current.Call(), "cancelled")
			Entry["cancelled"] := false
			_LLM_Remote_Async.Delete(301)
			AssertFalse(Current.Call(), "gone")
			_LLM_Remote_Async[301] := Entry
			return 0
		}
	}
}
Test("remote edge: the network cause is only read for a request still wanted", _RDE_CauseGuard)
