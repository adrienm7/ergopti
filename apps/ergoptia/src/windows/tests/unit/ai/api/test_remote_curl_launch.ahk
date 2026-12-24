; tests/unit/ai/api/test_remote_curl_launch.ahk

; ==============================================================================
; MODULE: Remote Curl Launch
; DESCRIPTION:
; The two injected transports of the remote API, driven to every refusal: the
; curl child (artifacts, command, proxy route, deadline) and the WinHTTP
; object. Files, child processes and requests are records of the port; every
; path must leave no artifact, no reservation and at most one callback.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

global _LRC_ALL_ARTIFACTS := ".json .out .conf .out.status .out.exit"

; Runs Body(Fx) with the curl seam installed and a direct route at hand.
_LRC_Run(Body) {
	_LRL_Run(_Inner)
	_Inner(Fx) {
		_LRL_CurlFx(Fx)
		Fx.Selection := Map("ok", true, "inherit", false, "proxy", "")
		Body.Call(Fx)
	}
}

_LRC_Reserve(Fx, Id := 201, TimeoutMs := 1500) {
	return _LLMRemote_ReserveRequest(Id, _LRL_Heard.Bind(Fx, "on_success"), _LRL_Heard.Bind(Fx, "on_fail"),
		TimeoutMs, Fx.Tick, _LRL_Resolved())
}

; Dispatches a reserved request; Selection 0 leaves the proxy to be resolved.
_LRC_Dispatch(Fx, Entry, Selection := 0, Id := 201) {
	return _LLMRemote_DispatchCurl(Id, _LRL_Resolved(), "https://fx.invalid/v1/raw", '{"raw":1}',
		Entry["on_success"], Entry["on_fail"], 1500, Fx.Port, Entry, Selection)
}

; Withdraws request 201 in the way Mode names.
_LRC_Withdraw(Entry, Mode, *) {
	global _LLM_Remote_Async
	if Mode == "cancelled"
		Entry["cancelled"] := true
	else if _LLM_Remote_Async.Has(201)
		_LLM_Remote_Async.Delete(201)
}

_LRC_AssertGone(Fx, Message, Runs := 0) {
	global _LLM_Remote_Async
	AssertFalse(_LLM_Remote_Async.Has(201), Message . ": nothing stays reserved")
	AssertEqual(Runs, Fx.Runs.Length, Message . ": children started")
	AssertEqual(0, Fx.Polls.Length, Message . ": never polled")
}





; =================================
; =================================
; ======= 2/ The curl child =======
; =================================
; =================================

_LRC_Wire() {
	_LRC_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_Async, HTTP_CURL_MAX_RESPONSE_BYTES
		Fx.Hooks["write_payload"] := () => Fx.Tick += 250
		AssertEqual(true, _LLMRemote_DispatchCurl(201, _LRL_Resolved(), "https://fx.invalid/v1/raw", '{"raw":1}',
			_LRL_Heard.Bind(Fx, "on_success"), _LRL_Heard.Bind(Fx, "on_fail"), 1500, Fx.Port), "taken over")
		Curl := A_WinDir . "\System32\curl.exe"
		Order := ""
		for Step in Fx.Order
			Order .= Step . "`n"
		AssertEqual("exists " . Curl . "`nexists " . Curl . "`nwrite payload`nwrite config`nrun`n", Order,
			"curl is looked for, the artifacts written, then the child started")
		AssertEqual(1, Fx.Resolutions.Length, "one proxy resolution")
		AssertEqual("https://fx.invalid/v1/raw", Fx.Resolutions[1].Url, "for the request's address")
		AssertEqual(1, Fx.Sweeps, "the orphan sweep is scheduled")
		AssertTrue(RegExMatch(Fx.Files["payload"].Path, "^(Z:\\private\\ergopti_remote_201_5000_\d+)\.json$", &Base),
			"private paths named by id and tick: " . Fx.Files["payload"].Path)
		AssertEqual(Base[1] . ".conf", Fx.Files["config"].Path, "the same name for the config")
		AssertEqual('{"raw":1}', Fx.Files["payload"].Text, "the body")
		AssertEqual('url = "https://fx.invalid/v1/raw"`nheader = "Content-Type: application/json"`n'
			. 'header = "Authorization: Bearer fx-key"`nproxy = ""`n', Fx.Files["config"].Text,
			"the credential and the explicit direct route travel in the config file")
		Entry := _LLM_Remote_Async[201]
		for Key, Suffix in Map("tmp_payload", ".json", "tmp_stdout", ".out", "tmp_config", ".conf",
				"tmp_status", ".out.status", "tmp_exit", ".out.exit")
			AssertEqual(Base[1] . Suffix, Entry[Key], "the request owns " . Key)
		Run := Fx.Runs[1]
		AssertEqual('"' . Curl . '" --disable -s -S -m 1.250 --max-filesize ' . HTTP_CURL_MAX_RESPONSE_BYTES
			. ' -X POST --config "' . Base[1] . '.conf" --data-binary @"' . Base[1] . '.json" -o "' . Base[1] . '.out"',
			Run.Command["environment"]["_ERGOPTI_CURL_COMMAND"], "the command, with what is left of the budget")
		AssertEqual(Base[1] . ".out.status", Run.Command["environment"]["_ERGOPTI_CURL_STATUS"])
		AssertEqual(Base[1] . ".out.exit", Run.Command["environment"]["_ERGOPTI_CURL_EXIT"])
		AssertEqual("", Run.WorkingDir, "no working directory")
		AssertEqual("Hide", Run.Options, "no window")
		AssertEqual("curl", Entry["transport"])
		AssertEqual("openai", Entry["format"], "a request without a reservation gets one")
		AssertEqual(5000, Entry["start_tick"], "from the port's clock")
		AssertEqual(1500, Entry["timeout_ms"])
		AssertEqual(4242, Entry["pid"])
		AssertTrue(Entry["process_owner"] == Fx.Owner, "it can be cancelled by its exact child")
		AssertEqual(1, Fx.Polls.Length, "polled once")
		AssertEqual(201, Fx.Polls[1], "by its id")
		AssertEqual(0, Fx.Deleted.Length + Fx.Calls.Length, "nothing is deleted or delivered yet")
	}
}
Test("Remote curl launch: the artifacts, the exact command and the ownership", _LRC_Wire)

_LRC_NoCurl() {
	_LRC_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_Async
		Fx.CurlExists := false
		Entry := _LRC_Reserve(Fx)
		AssertEqual(false, _LRC_Dispatch(Fx, Entry), "the caller must find another transport")
		AssertTrue(_LLM_Remote_Async[201] == Entry, "under the same reservation")
		AssertEqual("pending", Entry["transport"], "without a transport")
		AssertEqual(0, Fx.Calls.Length + Fx.Resolutions.Length, "nobody is told, nothing is resolved")
	}
}
Test("Remote curl launch: a missing curl leaves the request to its caller", _LRC_NoCurl)

_LRC_Refusals() {
	for Mode in ["unowned", "spent", "old_curl", "unsafe"]
		_LRC_Run(_Body.Bind(Mode))
	_Body(Mode, Fx) {
		global HTTP_CURL_RUNTIME_LIMIT_MIN_VERSION, _LLM_Remote_Async
		Entry := _LRC_Reserve(Fx)
		Url := "https://fx.invalid/v1/raw"
		if Mode == "unowned"
			_LLM_Remote_Async.Delete(201)
		if Mode == "spent"
			Fx.Tick += 1500
		if Mode == "old_curl"
			HTTP_CURL_RUNTIME_LIMIT_MIN_VERSION := "999.0.0"
		if Mode == "unsafe"
			Url .= "`n"
		AssertEqual(true, _LLMRemote_DispatchCurl(201, _LRL_Resolved(), Url, "{}", Entry["on_success"],
			Entry["on_fail"], 1500, Fx.Port, Entry), Mode . ": handled")
		_LRC_AssertGone(Fx, Mode)
		AssertEqual(0, Fx.Resolutions.Length + Fx.Files.Count, Mode . ": before any resolution or artifact")
		if Mode == "unowned" {
			AssertEqual(0, Fx.Calls.Length, "nobody is told for a request already gone")
			AssertEqual(0, Fx.Order.Length, "and curl is not even looked for")
		} else
			_LRL_AssertFailed(Fx, Mode == "spent" ? "timeout" : "dispatch", Mode)
	}
}
Test("Remote curl launch: what is refused before any artifact", _LRC_Refusals)

; One millisecond left is a request; none is a timeout.
_LRC_LastMillisecond() {
	_LRC_Run(_Body)
	_Body(Fx) {
		Entry := _LRC_Reserve(Fx)
		Fx.Tick += 1499
		AssertEqual(true, _LRC_Dispatch(Fx, Entry, Fx.Selection))
		AssertContains(Fx.Runs[1].Command["environment"]["_ERGOPTI_CURL_COMMAND"], " -m 0.001 ", "the last millisecond is used")
		AssertEqual(0, Fx.Calls.Length)
	}
}
Test("Remote curl launch: a request keeps its last millisecond", _LRC_LastMillisecond)

_LRC_ProxyRoutes() {
	for Row in [["inherit", Map("inherit", true, "proxy", "http://p.invalid:1"), true, false],
			["direct", Map("proxy", ""), true, true], ["unnamed", Map(), true, true],
			["proxied", Map("proxy", "http://p.invalid:1"), false, false],
			["proxied, said so", Map("inherit", false, "proxy", "http://p.invalid:1"), false, false],
			["not text", Map("proxy", 0), false, false]]
		_LRC_Run(_Body.Bind(Row))
	_Body(Row, Fx) {
		Entry := _LRC_Reserve(Fx)
		AssertEqual(true, _LRC_Dispatch(Fx, Entry, Row[2]), Row[1] . ": handled")
		AssertEqual(0, Fx.Resolutions.Length, Row[1] . ": the given route is not resolved again")
		if !Row[3] {
			_LRL_AssertFailed(Fx, "proxy_resolution", Row[1])
			_LRC_AssertGone(Fx, Row[1])
			AssertEqual(0, Fx.Files.Count, Row[1] . ": no artifact")
			return
		}
		AssertEqual(1, Fx.Runs.Length, Row[1] . ": sent")
		AssertEqual(Row[4] ? 1 : 0, InStr(Fx.Files["config"].Text, '`nproxy = ""`n') ? 1 : 0,
			Row[1] . ": the direct route is written only when chosen")
	}
}
Test("Remote curl launch: the routes this transport can serve", _LRC_ProxyRoutes)

_LRC_ResolutionRefused() {
	_LRC_Run(_Body.Bind("refused"))
	_LRC_Run(_Body.Bind("raised"))
	_Body(Mode, Fx) {
		Fx.Port["resolve_proxy"] := (*) => Mode == "raised" ? _LRC_Raise("no resolver") : false
		Entry := _LRC_Reserve(Fx)
		AssertEqual(true, _LRC_Dispatch(Fx, Entry), Mode . ": handled")
		_LRL_AssertFailed(Fx, "proxy_resolution", Mode)
		_LRC_AssertGone(Fx, Mode)
		AssertEqual(Mode == "raised" ? 1 : 0, _LRL_Logged(Fx, "ERROR", "System proxy admission failed."), Mode . ": in the log")
	}
}
_LRC_Raise(Text) {
	throw Error(Text)
}
Test("Remote curl launch: a proxy that cannot be resolved fails the request once", _LRC_ResolutionRefused)

; A resolver that never answers: the request's own budget ends the wait.
_LRC_ResolutionDeadline() {
	_LRC_Run(_Silent)
	_LRC_Run(_TooLong)
	_Silent(Fx) {
		Fx.Selection := 0
		Entry := _LRC_Reserve(Fx, 201, 20)
		AssertEqual(true, _LRC_Dispatch(Fx, Entry), "waiting")
		AssertEqual(false, Entry["proxy_resolution_done"], "for its route")
		AssertEqual(0, Fx.Calls.Length, "nobody is told yet")
		Started := A_TickCount
		while Fx.Calls.Length == 0 && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(1)
		_LRL_AssertFailed(Fx, "timeout", "the wait is over")
		AssertEqual(false, Fx.Resolutions[1].OnRoute.Call(Map("ok", true)), "a late route is ignored")
		_LRC_AssertGone(Fx, "after its deadline")
	}
	_TooLong(Fx) {
		Entry := _LRC_Reserve(Fx, 201, 0x100000001)
		Err := _LRL_Raised(() => _LRC_Dispatch(Fx, Entry), "a budget no timer can hold")
		AssertEqual("ValueError", Type(Err))
		AssertContains(Err.Message, "LLM remote proxy deadline refuses", "names its owner")
	}
}
Test("Remote curl launch: a proxy resolution that never answers ends with the budget", _LRC_ResolutionDeadline)

_LRC_ArtifactFailures() {
	for Mode in ["temp_dir", "payload", "config"]
		_LRC_Run(_Body.Bind(Mode))
	_Body(Mode, Fx) {
		if Mode == "temp_dir"
			Fx.Hooks["temp_dir"] := () => _LRC_Raise("no private folder")
		else
			Fx.WriteOk[Mode] := false
		Entry := _LRC_Reserve(Fx)
		AssertEqual(true, _LRC_Dispatch(Fx, Entry, Fx.Selection), Mode . ": handled")
		_LRL_AssertFailed(Fx, "dispatch", Mode)
		_LRC_AssertGone(Fx, Mode)
		AssertEqual(Mode == "temp_dir" ? 0 : (Mode == "payload" ? 1 : 2), Fx.Files.Count, Mode . ": artifacts tried")
		AssertEqual(Mode == "temp_dir" ? "" : _LRC_ALL_ARTIFACTS, _LRL_DeletedKinds(Fx), Mode . ": every one is deleted")
	}
}
Test("Remote curl launch: an artifact that cannot be written sends nothing and leaves nothing", _LRC_ArtifactFailures)

_LRC_WithdrawnWhileWriting() {
	for When in ["write_payload", "write_config"]
		for Mode in ["cancelled", "removed"]
			_LRC_Run(_Body.Bind(When, Mode))
	_Body(When, Mode, Fx) {
		Entry := _LRC_Reserve(Fx)
		Fx.Hooks[When] := _LRC_Withdraw.Bind(Entry, Mode)
		AssertEqual(true, _LRC_Dispatch(Fx, Entry, Fx.Selection), When . "/" . Mode . ": handled")
		AssertEqual(When == "write_payload" ? 1 : 2, Fx.Files.Count, When . "/" . Mode . ": no artifact after it")
		AssertEqual(_LRC_ALL_ARTIFACTS, _LRL_DeletedKinds(Fx), When . "/" . Mode . ": every one is deleted")
		_LRC_AssertGone(Fx, When . "/" . Mode)
		AssertEqual(0, Fx.Calls.Length, When . "/" . Mode . ": nobody is told")
	}
}
Test("Remote curl launch: a request withdrawn while its artifacts are written leaves none", _LRC_WithdrawnWhileWriting)

; The route may expire while the artifacts are written: it is resolved again.
_LRC_ExpiredRoute() {
	_LRC_Run(_Body.Bind("said"))
	_LRC_Run(_Body.Bind("raised"))
	_Body(Mode, Fx) {
		global _LLM_Remote_Async
		Entry := _LRC_Reserve(Fx)
		Expired := Map("current", Mode == "said" ? () => false : () => _LRC_Raise("gone"))
		AssertEqual(true, _LRC_Dispatch(Fx, Entry, Expired), Mode . ": handled")
		AssertEqual(_LRC_ALL_ARTIFACTS, _LRL_DeletedKinds(Fx), Mode . ": the first artifacts are deleted")
		AssertEqual(1, Fx.Resolutions.Length, Mode . ": the route is resolved again")
		AssertEqual(1, Fx.Runs.Length, Mode . ": then the request is sent once")
		AssertEqual(1, Fx.Polls.Length, Mode . ": and polled")
		AssertTrue(_LLM_Remote_Async[201] == Entry, Mode . ": under the same reservation")
		AssertEqual(0, Fx.Calls.Length, Mode . ": nobody is told")
	}
}
Test("Remote curl launch: a route that expired is resolved again before sending", _LRC_ExpiredRoute)

_LRC_CurrentRoute() {
	_LRC_Run(_Body)
	_Body(Fx) {
		Entry := _LRC_Reserve(Fx)
		AssertEqual(true, _LRC_Dispatch(Fx, Entry, Map("current", () => true)))
		AssertEqual(0, Fx.Resolutions.Length + Fx.Deleted.Length, "a route still current is used as it is")
		AssertEqual(1, Fx.Runs.Length)
	}
}
Test("Remote curl launch: a route still current is not resolved again", _LRC_CurrentRoute)

; Expired route or spent budget, and whether the artifacts could be deleted.
_LRC_LateRefusals() {
	for Row in [["spent", true, true, "timeout"], ["spent", true, false, "timeout"], ["kept", false, false, "dispatch"]]
		_LRC_Run(_Body.Bind(Row))
	_Body(Row, Fx) {
		Entry := _LRC_Reserve(Fx)
		if Row[1] == "spent"
			Fx.Hooks["write_config"] := () => Fx.Tick += 1500
		Fx.DeleteOk := Row[3]
		AssertEqual(true, _LRC_Dispatch(Fx, Entry, Map("current", () => Row[2])), Row[1] . ": handled")
		_LRL_AssertFailed(Fx, Row[4], Row[1])
		_LRC_AssertGone(Fx, Row[1])
		AssertEqual(0, Fx.Resolutions.Length, Row[1] . ": nothing is tried again")
	}
}
Test("Remote curl launch: a budget spent on artifacts, or artifacts that stay, fail the request", _LRC_LateRefusals)

_LRC_ChildFailure() {
	_LRC_Run(_Body)
	_Body(Fx) {
		Fx.Hooks["run"] := () => _LRC_Raise("no process")
		Entry := _LRC_Reserve(Fx)
		AssertEqual(true, _LRC_Dispatch(Fx, Entry, Fx.Selection), "handled")
		_LRL_AssertFailed(Fx, "dispatch", "a child that does not start")
		AssertEqual(_LRC_ALL_ARTIFACTS, _LRL_DeletedKinds(Fx), "every artifact is deleted")
		_LRC_AssertGone(Fx, "a child that does not start", 1)
	}
}
Test("Remote curl launch: a child that does not start leaves no artifact", _LRC_ChildFailure)

_LRC_WithdrawnWhileStarting() {
	_LRC_Run(_Body.Bind("cancelled"))
	_LRC_Run(_Body.Bind("removed"))
	_Body(Mode, Fx) {
		Entry := _LRC_Reserve(Fx)
		Fx.Hooks["run"] := _LRC_Withdraw.Bind(Entry, Mode)
		AssertEqual(true, _LRC_Dispatch(Fx, Entry, Fx.Selection), Mode . ": handled")
		AssertEqual(0, Fx.Terminated, Mode . ": the child is not ended on the caller's thread")
		TestTimerTurn()
		AssertEqual(1, Fx.Terminated, Mode . ": it is ended just after")
		AssertEqual(1, Fx.Closed, Mode . ": and released")
		_LRC_AssertGone(Fx, Mode, 1)
		AssertEqual(0, Fx.Calls.Length, Mode . ": nobody is told")
	}
}
Test("Remote curl launch: a request withdrawn while its child starts ends that child", _LRC_WithdrawnWhileStarting)





; =========================================
; =========================================
; ======= 3/ After the proxy answer =======
; =========================================
; =========================================

_LRC_Continue(Fx, Entry, Selection) {
	return _LLMRemote_ContinueProxyDispatch(201, Entry, _LRL_Resolved(), "https://fx.invalid/v1/raw", "{}",
		Entry["on_success"], Entry["on_fail"], 1500, Fx.Port, Selection)
}

_LRC_ContinueRefusals() {
	Ok := Map("ok", true, "proxy", "")
	for Row in [["unowned", Ok, false, false, ""], ["cancelled", Ok, false, false, ""], ["paused", Ok, false, false, ""],
			["answered", Ok, false, true, ""], ["spent", Ok, true, false, "timeout"],
			["no answer", 0, true, false, "proxy_resolution"], ["refused", Map("ok", false), true, false, "proxy_resolution"],
			["unsaid", Map("proxy", ""), true, false, "proxy_resolution"]]
		_LRC_Run(_Body.Bind(Row))
	_Body(Row, Fx) {
		global _LLM_Remote_Async
		Entry := _LRC_Reserve(Fx)
		Mode := Row[1]
		if Mode == "unowned"
			_LLM_Remote_Async.Delete(201)
		if Mode == "cancelled"
			Entry["cancelled"] := true
		if Mode == "answered"
			Entry["proxy_resolution_done"] := true
		if Mode == "spent"
			Fx.Tick += 1500
		if Mode == "paused"
			Suspend(true)
		try AssertEqual(Row[3], _LRC_Continue(Fx, Entry, Row[2]), Mode . ": handled or not")
		finally Suspend(false)
		AssertEqual(Row[4], _LLM_Remote_Async.Has(201), Mode . ": still reserved or not")
		AssertEqual(0, Fx.Files.Count + Fx.Runs.Length, Mode . ": nothing is written or started")
		if Row[5] == ""
			AssertEqual(0, Fx.Calls.Length, Mode . ": nobody is told")
		else
			_LRL_AssertFailed(Fx, Row[5], Mode)
	}
}
Test("Remote curl launch: a proxy answer that comes too late or refuses", _LRC_ContinueRefusals)

_LRC_ContinueSends() {
	_LRC_Run(_Body)
	_Body(Fx) {
		Entry := _LRC_Reserve(Fx)
		Fired := { Count: 0 }
		Deadline := (*) => Fired.Count += 1
		Entry["proxy_deadline"] := Deadline
		SetTimer(Deadline, -1)
		Fx.Tick += 1499
		AssertEqual(true, _LRC_Continue(Fx, Entry, Map("ok", true, "proxy", "")), "sent")
		TestTimerTurn()
		SetTimer(Deadline, 0)
		AssertEqual(0, Fired.Count, "its resolution deadline is withdrawn")
		AssertEqual(true, Entry["proxy_resolution_done"], "a second answer would be ignored")
		AssertEqual(1, Fx.Runs.Length, "one child")
		AssertContains(Fx.Runs[1].Command["environment"]["_ERGOPTI_CURL_COMMAND"], " -m 0.001 ", "with what is left")
		AssertEqual(false, _LRC_Continue(Fx, Entry, Map("ok", true, "proxy", "")), "the second answer is refused")
		AssertEqual(1, Fx.Runs.Length, "and starts nothing")
	}
}
Test("Remote curl launch: the first proxy answer sends the request, a second does not", _LRC_ContinueSends)

_LRC_ProxyDeadline() {
	_LRC_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_Async
		Entry := _LRC_Reserve(Fx)
		AssertEqual(false, _LLMRemote_ProxyDeadline(202, Entry, Entry["on_fail"]), "another request's")
		Entry["proxy_resolution_done"] := true
		AssertEqual(false, _LLMRemote_ProxyDeadline(201, Entry, Entry["on_fail"]), "after the answer")
		AssertTrue(_LLM_Remote_Async.Has(201), "the request goes on")
		AssertEqual(0, Fx.Calls.Length, "nobody is told")
		Entry.Delete("proxy_resolution_done")
		AssertEqual(true, _LLMRemote_ProxyDeadline(201, Entry, Entry["on_fail"]), "before the answer")
		AssertEqual(true, Entry["proxy_resolution_done"], "the answer would come too late")
		_LRL_AssertFailed(Fx, "timeout", "the deadline")
		AssertFalse(_LLM_Remote_Async.Has(201))
	}
}
Test("Remote curl launch: the proxy deadline fails a request still waiting for its route", _LRC_ProxyDeadline)





; =============================================
; =============================================
; ======= 4/ Cancelling and cleaning up =======
; =============================================
; =============================================

; Creates the named artifacts in the temporary folder; returns the entry.
_LRC_Artifacts(Entry, Keys) {
	for Key in Keys {
		Entry[Key] := A_Temp . "\lrc_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount . "_" . Key
		FileAppend("private", Entry[Key])
	}
	return Entry
}

_LRC_Left(Entry, Keys) {
	Left := ""
	for Key in Keys {
		if FileExist(Entry[Key]) {
			Left .= Key . " "
			FileDelete(Entry[Key])
		}
	}
	return Left
}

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
		_LRC_AssertGone(Fx, "a cancelled request")
		AssertEqual(0, Fx.Calls.Length, "nobody is told")
	}
	_Queued(Fx) {
		global _LLM_Remote_Async
		Entry := _LRC_Artifacts(_LRC_Reserve(Fx), Keys)
		Entry["process_owner"] := Fx.Owner
		_LLMRemote_QueueCurlReservationCancel(201, Entry, Fx.Port)
		AssertEqual(true, Entry["cancel_cleanup_queued"], "queued")
		AssertTrue(_LLM_Remote_Async.Has(201), "not on the caller's thread")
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
Test("Remote curl launch: a cancelled child is ended with its artifacts, once", _LRC_CancelReservation)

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
; ======= 5/ The WinHTTP object =======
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
		AssertTrue(Entry["http"] == Http, "it can be cancelled by its object")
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
