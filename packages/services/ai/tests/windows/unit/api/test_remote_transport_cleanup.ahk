; tests/unit/ai/api/test_remote_transport_cleanup.ahk

; ==============================================================================
; MODULE: Remote Transport Cleanup and WinHTTP
; DESCRIPTION:
; What a canceled curl request leaves behind, whether the system's curl is
; usable, and the exact exchange with the injected WinHTTP object.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/core/timers_due.ahk





; ============================================
; ============================================
; ======= 1/ Canceling and cleaning up =======
; ============================================
; ============================================

_LRC_Cleanup() {
	Always := ["tmp_payload", "tmp_stdout"]
	for Extra in [[], ["tmp_status"], ["tmp_exit"], ["tmp_config"], ["tmp_status", "tmp_exit", "tmp_config"]] {
		Keys := Always.Clone()
		Keys.Push(Extra*)
		Entry := _LRC_Artifacts(Map(), Keys)
		Cleaned := _LLMRemote_CurlCleanup(Entry)
		AssertEqual("", _LRC_Left(Entry, Keys), "every artifact the request has is deleted (" . Keys.Length . ")")
		AssertEqual(true, Cleaned, "and it says so")
	}
}
Test("Remote curl launch: every artifact a request has is deleted", _LRC_Cleanup)

_LRC_CancelReservation() {
	Keys := ["tmp_payload", "tmp_stdout", "tmp_status", "tmp_exit", "tmp_config"]
	_LRC_Run(_Direct)
	_LRC_Run(_Queued)
	_Direct(Fx) {
		Entry := _LRC_Artifacts(_LRC_Reserve(Fx), Keys)
		Entry["process_owner"] := Fx.Owner
		_LLMRemote_CancelCurlReservation(201, Entry, Fx.Port)
		AssertEqual("", _LRC_Left(Entry, Keys), "its artifacts are deleted")
		AssertEqual(1, Fx.Terminated, "its child is ended")
		AssertEqual(1, Fx.Closed, "and released")
		_LRC_AssertGone(Fx, "a canceled request")
		AssertEqual(0, Fx.Calls.Length, "nobody is told")
	}
	_Queued(Fx) {
		global _LLM_Remote_Async
		Entry := _LRC_Artifacts(_LRC_Reserve(Fx), Keys)
		Entry["process_owner"] := Fx.Owner
		TestTimersHeld(() => (_LLMRemote_QueueCurlReservationCancel(201, Entry, Fx.Port),
			AssertEqual(true, Entry["cancel_cleanup_queued"], "queued"),
			AssertTrue(_LLM_Remote_Async.Has(201), "not on the caller's thread")))
		TestTimerTurn()
		AssertEqual("", _LRC_Left(Entry, Keys), "its artifacts are deleted")
		AssertEqual(1, Fx.Terminated, "its child is ended")
		AssertFalse(_LLM_Remote_Async.Has(201))
		; A second cancel of the same request must not touch what follows it.
		_LLM_Remote_Async[201] := Entry
		_LLMRemote_QueueCurlReservationCancel(201, Entry, Fx.Port)
		TestTimerTurn()
		AssertTrue(_LLM_Remote_Async.Has(201), "it is queued once")
	}
}
Test("Remote curl launch: a canceled child is ended with its artifacts, once", _LRC_CancelReservation)

_LRC_Available() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global HTTP_CURL_RUNTIME_LIMIT_MIN_VERSION
		HTTP_CURL_RUNTIME_LIMIT_MIN_VERSION := "0.0.1"
		AssertEqual(true, _LLMRemote_CurlAvailable(), "the system's curl is usable")
		HTTP_CURL_RUNTIME_LIMIT_MIN_VERSION := "999.0.0"
		AssertEqual(false, _LLMRemote_CurlAvailable(), "one too old to bound an answer is not")
	}
}
Test("Remote curl launch: a curl that cannot bound an answer is not available", _LRC_Available)





; =====================================
; =====================================
; ======= 2/ The WinHTTP object =======
; =====================================
; =====================================

_LRC_WinHttp(Fx, Entry := 0) {
	Port := Map("create_http", (*) => _LRL_NewHttp(Fx), "poll", (Id) => Fx.Polls.Push(Id), "tick", (*) => Fx.Tick)
	return _LLMRemote_DispatchWinHttp(201, _LRL_Resolved("anthropic"), "https://an.invalid/v1/messages", '{"raw":1}',
		_LRL_Heard.Bind(Fx, "on_success"), _LRL_Heard.Bind(Fx, "on_fail"), 1500, Port, Entry)
}

_LRC_WinHttpWire() {
	for Row in [["", ""], ["direct", "proxy 1|`n"], ["http://p.invalid:3128", "proxy 2|p.invalid:3128`n"]]
		_LRC_Run(_Body.Bind(Row))
	_Body(Row, Fx) {
		global _LLM_Remote_Async
		ProxyOverride_Publish(Row[1])
		AssertEqual(true, _LRC_WinHttp(Fx), "taken over")
		Http := Fx.Https[1]
		AssertEqual(Row[2] . "open POST https://an.invalid/v1/messages`ntimeouts 4321,4321,20000,20000`n"
			. "header Content-Type: application/json`nheader x-api-key: fx-key`nheader anthropic-version: 2023-06-01`nsend",
			Http.Trace(), "the exact exchange with the object, proxy '" . Row[1] . "'")
		AssertEqual('{"raw":1}', Http.Body, "the body")
		Entry := _LLM_Remote_Async[201]
		AssertEqual("winhttp", Entry["transport"])
		AssertTrue(Entry["http"] == Http, "it can be canceled by its object")
		AssertEqual(5000, Entry["start_tick"], "from the port's clock")
		AssertEqual(1500, Entry["timeout_ms"])
		AssertEqual("anthropic", Entry["format"])
		AssertEqual(1, Fx.Polls.Length, "polled once")
		AssertEqual(201, Fx.Polls[1], "by its id")
		AssertEqual(0, Fx.Calls.Length, "nothing is delivered yet")
	}
}
Test("Remote curl launch: the WinHTTP object's exact exchange, by proxy route", _LRC_WinHttpWire)

_LRC_WinHttpRefusals() {
	for Mode in ["unowned", "cancelled", "bad_route", "no_object", "no_send"]
		_LRC_Run(_Body.Bind(Mode))
	_Body(Mode, Fx) {
		global _LLM_Remote_Async
		Entry := _LRC_Reserve(Fx)
		if Mode == "unowned"
			_LLM_Remote_Async.Delete(201)
		if Mode == "cancelled"
			Entry["cancelled"] := true
		if Mode == "bad_route"
			ProxyOverride_Publish("not a proxy")
		if Mode == "no_object"
			Fx.Hooks["create"] := (*) => _LRC_Raise("no COM")
		if Mode == "no_send"
			Fx.Refuse := true
		AssertEqual(Mode != "unowned", _LRC_WinHttp(Fx, Entry), Mode . ": handled or not")
		_LRC_AssertGone(Fx, Mode)
		AssertEqual(InStr(Mode, "no_") || Mode == "bad_route" ? 1 : 0, Fx.Https.Length, Mode . ": objects built")
		if Mode == "bad_route" {
			AssertEqual("", Fx.Https[1].Trace(), "nothing is opened on a refused route")
			_LRL_AssertFailed(Fx, "proxy_resolution", Mode)
		} else if InStr(Mode, "no_")
			_LRL_AssertFailed(Fx, "dispatch", Mode)
		else
			AssertEqual(0, Fx.Calls.Length, Mode . ": nobody is told")
	}
}
Test("Remote curl launch: a WinHTTP request that cannot be sent", _LRC_WinHttpRefusals)

; Without a port the system's own object is built. The refused route ends the
; request before anything is opened, so no request can leave.
_LRC_WinHttpSystemObject() {
	_LRC_Run(_Body)
	_Body(Fx) {
		Entry := _LRC_Reserve(Fx)
		ProxyOverride_Publish("not a proxy")
		AssertEqual(true, _LLMRemote_DispatchWinHttp(201, _LRL_Resolved(), "https://fx.invalid/", "{}", Entry["on_success"],
			Entry["on_fail"], 1500, Map("poll", (Id) => Fx.Polls.Push(Id)), Entry), "handled")
		AssertEqual("WinHttpRequest", RegExReplace(ComObjType(Entry["http"], "Name"), "^I"), "the system's WinHTTP object")
		_LRL_AssertFailed(Fx, "proxy_resolution", "a refused route")
		_LRC_AssertGone(Fx, "a refused route")
	}
}
Test("Remote curl launch: the WinHTTP object is the system's own", _LRC_WinHttpSystemObject)

_LRC_WinHttpWithdrawn() {
	for When in ["create", "header", "send"]
		for Mode in ["cancelled", "removed"]
			_LRC_Run(_Body.Bind(When, Mode))
	_Body(When, Mode, Fx) {
		Entry := _LRC_Reserve(Fx)
		Fx.Hooks[When] := _LRC_Withdraw.Bind(Entry, Mode)
		AssertEqual(true, _LRC_WinHttp(Fx, Entry), When . "/" . Mode . ": handled")
		AssertEqual(When == "create" ? 0 : 1, Fx.Https[1].Count("open"), When . "/" . Mode . ": opened only while wanted")
		AssertEqual(When == "send" ? 1 : 0, Fx.Https[1].Count("send"), When . "/" . Mode . ": sent only while wanted")
		_LRC_AssertGone(Fx, When . "/" . Mode)
		AssertEqual(0, Fx.Calls.Length, When . "/" . Mode . ": nobody is told")
	}
}
Test("Remote curl launch: a WinHTTP request withdrawn while it is prepared", _LRC_WinHttpWithdrawn)
