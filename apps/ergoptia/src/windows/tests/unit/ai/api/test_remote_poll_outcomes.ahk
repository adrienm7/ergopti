; tests/unit/ai/api/test_remote_poll_outcomes.ahk

; ==============================================================================
; MODULE: Remote Poll Outcomes
; DESCRIPTION:
; How a request in flight ends: its answer, its refusal, its deadline, its
; cancellation or its eviction. Each end delivers at most one callback with
; the exact record its caller reads, retires the reservation and releases the
; transport, whatever withdraws the request while the answer is read.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

global _LRP_ANSWER := '{"choices":[{"message":{"content":"demain"}}],"usage":{"prompt_tokens":1000000}}'

; A curl request in flight as 301, its receipt in Fx.Terminal.
_LRP_Curl(Fx, StartedAgo := 0, TimeoutMs := 100000) {
	global LLM_REMOTE_MODEL_PRICES
	LLM_REMOTE_MODEL_PRICES := Map("fx-model", Map("in", 2.0, "out", 4.0))
	_LRL_CurlFx(Fx)
	Fx.Reads := [], Fx.Cleanups := 0
	Fx.Terminal := Map("complete", false, "exit", -1, "status", 0, "body_read", false, "body", "")
	Fx.Port["read_terminal"] := (Status, ExitPath, Out) => (Fx.Reads.Push(Status . "|" . ExitPath . "|" . Out), Fx.Terminal)
	Fx.Port["cleanup"] := (Entry) => (Fx.Cleanups += 1, _LRL_Hook(Fx, "cleanup"))
	Entry := _LRL_Reserve(Fx, 301, TimeoutMs)
	Entry["start_tick"] := A_TickCount - StartedAgo
	Entry["transport"] := "curl", Entry["process_owner"] := Fx.Owner
	Entry["tmp_status"] := "s", Entry["tmp_exit"] := "e", Entry["tmp_stdout"] := "o"
	return Entry
}

_LRP_Receipt(Fx, ExitCode, Status, Read, Body) {
	Fx.Terminal := Map("complete", true, "exit", ExitCode, "status", Status, "body_read", Read, "body", Body)
}

; An HTTP request in flight as 301, answered with Status and Body.
_LRP_Http(Fx, Status := 200, Body := "", Transport := "managed_curl") {
	global LLM_REMOTE_MODEL_PRICES
	LLM_REMOTE_MODEL_PRICES := Map("fx-model", Map("in", 2.0, "out", 4.0))
	Entry := _LRL_Reserve(Fx, 301)
	Http := _LRL_NewHttp(Fx)
	Http.Ready := true, Http.Status := Status, Http.ResponseText := Body
	Entry["http"] := Http, Entry["transport"] := Transport
	return Entry
}

; Withdraws request 301 in the way Mode names.
_LRP_Withdraw(Entry, Mode, *) {
	global _LLM_Remote_Async
	if Mode == "cancelled"
		Entry["cancelled"] := true
	else if _LLM_Remote_Async.Has(301)
		_LLM_Remote_Async.Delete(301)
}

_LRP_AssertGone(Message) {
	global _LLM_Remote_Async
	AssertFalse(_LLM_Remote_Async.Has(301), Message . ": nothing stays reserved")
}





; =================================
; =================================
; ======= 2/ The curl child =======
; =================================
; =================================

_LRP_CurlAnswer() {
	_LRL_Run(_Body)
	_Body(Fx) {
		_LRP_Curl(Fx)
		_LRP_Receipt(Fx, 0, 200, true, _LRP_ANSWER)
		_LLMRemote_PollCurl(301, Fx.Port)
		AssertEqual("s|e|o", Fx.Reads[1], "the receipt is read from the request's own files")
		_LRL_AssertSucceeded(Fx, "demain", "the answer")
		AssertEqual(2.0, Fx.Calls[1].Args[2]["est_cost_usd"], "priced by the model it was sent to")
		AssertEqual(1, Fx.Cleanups, "its artifacts are deleted")
		AssertEqual(0, Fx.Terminated, "a finished child is not ended")
		AssertEqual(1, Fx.Closed, "but released")
		_LRP_AssertGone("the answer")
		_LLMRemote_PollCurl(301, Fx.Port)
		AssertEqual(1, Fx.Reads.Length, "a request already gone is not polled")
	}
}
Test("Remote poll: a curl answer is delivered once and leaves nothing", _LRP_CurlAnswer)

_LRP_CurlFailures() {
	for Row in [
			[28, 0, false, "", "transport", "", "curl terminal failure req_id=301 exit=28 status=0 body_chars=0 reason=transport server_msg=."],
			[0, 401, true, '{"error":{"message":"bad key"}}', "provider_error", "bad key",
				"curl terminal failure req_id=301 exit=0 status=401 body_chars=31 reason=provider_error server_msg=bad key."],
			[0, 200, true, '{"choices":[]}', "canonical_empty", "",
				"curl response for req_id=301 carried no completion (reason=canonical_empty, status=200, body_chars=14, server_msg=)."],
			[0, 200, true, '{"error":{"message":"busy"}}', "provider_error", "busy",
				"curl response for req_id=301 carried no completion (reason=provider_error, status=200, body_chars=28, server_msg=busy)."]]
		_LRL_Run(_Body.Bind(Row))
	_Body(Row, Fx) {
		_LRP_Curl(Fx)
		_LRP_Receipt(Fx, Row[1], Row[2], Row[3], Row[4])
		_LLMRemote_PollCurl(301, Fx.Port)
		_LRL_AssertFailed(Fx, Row[5], Row[7], Row[2], Row[6])
		AssertEqual(1, _LRL_Logged(Fx, "WARNING", Row[7]), "the log says what came back, never the body: " . Row[7])
		AssertEqual(1, Fx.Cleanups, "its artifacts are deleted")
		AssertEqual(1, Fx.Closed, "its child is released")
		_LRP_AssertGone(Row[7])
	}
}
Test("Remote poll: each curl failure reaches the caller and the log", _LRP_CurlFailures)

; Deleting the artifacts yields: a request withdrawn meanwhile hears nothing.
_LRP_CurlWithdrawn() {
	for Outcome in ["answer", "refusal", "empty", "deadline"]
		for Mode in ["cancelled", "removed"]
			_LRL_Run(_Body.Bind(Outcome, Mode))
	_Body(Outcome, Mode, Fx) {
		Entry := _LRP_Curl(Fx, Outcome == "deadline" ? 5000 : 0, Outcome == "deadline" ? 1 : 100000)
		if Outcome != "deadline"
			_LRP_Receipt(Fx, 0, Outcome == "refusal" ? 401 : 200, true, Outcome == "answer" ? _LRP_ANSWER : "{}")
		Fx.Hooks["cleanup"] := _LRP_Withdraw.Bind(Entry, Mode)
		_LLMRemote_PollCurl(301, Fx.Port)
		AssertEqual(1, Fx.Cleanups, Outcome . "/" . Mode . ": its artifacts are deleted once")
		AssertEqual(0, Fx.Calls.Length, Outcome . "/" . Mode . ": nobody is told")
		_LRP_AssertGone(Outcome . "/" . Mode)
	}
}
Test("Remote poll: a curl request withdrawn while it is cleaned up stays silent", _LRP_CurlWithdrawn)

_LRP_CurlEndings() {
	for Mode in ["cancelled, finished", "cancelled, running", "late"]
		_LRL_Run(_Body.Bind(Mode))
	_Body(Mode, Fx) {
		Entry := _LRP_Curl(Fx, Mode == "late" ? 5000 : 0, Mode == "late" ? 1 : 100000)
		Entry["cancelled"] := Mode != "late"
		if Mode == "cancelled, finished"
			_LRP_Receipt(Fx, 0, 200, true, _LRP_ANSWER)
		_LLMRemote_PollCurl(301, Fx.Port)
		AssertEqual(Mode == "cancelled, finished" ? 0 : 1, Fx.Terminated, Mode . ": only a running child is ended")
		AssertEqual(1, Fx.Closed, Mode . ": and it is released")
		AssertEqual(1, Fx.Cleanups, Mode . ": its artifacts are deleted")
		_LRP_AssertGone(Mode)
		if Mode == "late"
			_LRL_AssertFailed(Fx, "timeout", Mode)
		else
			AssertEqual(0, Fx.Calls.Length, Mode . ": nobody is told")
	}
}
Test("Remote poll: a cancelled or late curl request ends its child", _LRP_CurlEndings)

; Without a receipt the request is polled again, one tick at a time.
_LRP_CurlPending() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global LLM_REMOTE_POLL_MS, _LLM_Remote_Async
		LLM_REMOTE_POLL_MS := 5
		_LRP_Curl(Fx)
		_LLMRemote_PollCurl(301, Fx.Port)
		AssertTrue(_LLM_Remote_Async.Has(301), "still in flight")
		LLM_REMOTE_POLL_MS := 600000
		Started := A_TickCount
		while Fx.Reads.Length < 2 && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(1)
		AssertEqual(2, Fx.Reads.Length, "read again after the cadence")
		Sleep(60)
		AssertEqual(2, Fx.Reads.Length, "each tick arms the next one only")
		AssertEqual(0, Fx.Cleanups + Fx.Calls.Length + Fx.Closed, "and nothing is ended meanwhile")
	}
}
Test("Remote poll: a curl request without a receipt is read again after the cadence", _LRP_CurlPending)





; ==================================
; ==================================
; ======= 3/ The HTTP object =======
; ==================================
; ==================================

_LRP_HttpAnswer() {
	for Row in [["managed_curl", true, true], ["winhttp", false, true], ["", false, true], ["managed_curl", false, false]]
		_LRL_Run(_Body.Bind(Row))
	_Body(Row, Fx) {
		Entry := _LRP_Http(Fx, 200, _LRP_ANSWER, Row[1])
		if Row[1] == ""
			Entry.Delete("transport")
		Http := Entry["http"]
		Http.ResponseEncodingValid := Row[2]
		_LLMRemote_PollRequest(301)
		AssertEqual("wait 0", Http.Trace(), "the wait never blocks")
		_LRP_AssertGone("transport '" . Row[1] . "'")
		if Row[3] {
			_LRL_AssertSucceeded(Fx, "demain", "transport '" . Row[1] . "'")
			AssertEqual(2.0, Fx.Calls[1].Args[2]["est_cost_usd"], "priced by the model it was sent to")
		} else {
			_LRL_AssertFailed(Fx, "invalid_encoding", "repaired bytes are no answer", 200)
			AssertFalse(Fx.Calls[1].Args[1].Has("network_report"), "and no network failure")
		}
		_LLMRemote_PollRequest(301)
		AssertEqual(1, Http.Count("wait"), "a request already gone is not polled")
	}
}
Test("Remote poll: an HTTP answer is delivered once, unless its bytes were repaired", _LRP_HttpAnswer)

_LRP_HttpFailures() {
	for Row in [[401, '{"error":{"message":"bad key"}}', "provider_error", "bad key"],
			[1, '{"error":{"message":"odd"}}', "provider_error", "odd"],
			[0, '{"error":{"message":"unread"}}', "transport", ""], ["200", _LRP_ANSWER, "transport", ""],
			[200, '{"choices":[]}', "canonical_empty", ""], [200, '{"error":{"message":"busy"}}', "provider_error", "busy"]]
		_LRL_Run(_Body.Bind(Row))
	_Body(Row, Fx) {
		Entry := _LRP_Http(Fx, Row[1], Row[2])
		Entry.Delete("model_id_at_dispatch")
		_LLMRemote_PollRequest(301)
		_LRL_AssertFailed(Fx, Row[3], "status " . Row[1], Row[1], Row[4])
		AssertFalse(Fx.Calls[1].Args[1].Has("network_report"), "status " . Row[1] . ": no native report")
		_LRP_AssertGone("status " . Row[1])
	}
}
Test("Remote poll: each HTTP failure's reason, status and provider text", _LRP_HttpFailures)

; The managed transport names a network cause: every failure carries it.
_LRP_NetworkReport() {
	for Row in [[0, "", true, "transport"], [502, '{"error":{"message":"busy"}}', true, "provider_error"],
			[200, '{"choices":[]}', true, "canonical_empty"], [200, _LRP_ANSWER, false, "invalid_encoding"]]
		_LRP_WithNetworkPolicy(_LRL_Run.Bind(_Body.Bind(Row)))
	_Body(Row, Fx) {
		Entry := _LRP_Http(Fx, Row[1], Row[2])
		Http := Entry["http"]
		Http.ManagedTransport := true, Http.NativeReceipt := _LRP_UnresolvedHost()
		Http.ResponseEncodingValid := Row[3]
		_LLMRemote_PollRequest(301)
		AssertEqual(1, Fx.Calls.Length, Row[4] . ": one callback")
		Info := Fx.Calls[1].Args[1]
		AssertEqual(Row[4], Info["reason"])
		AssertTrue(Info.Has("network_report"), Row[4] . ": the cause is attached")
		AssertEqual("unreachable", Info["network_report"]["cause"], Row[4] . ": the host could not be resolved")
	}
}

; WinHTTP's own receipt for an unresolved host on a direct route.
_LRP_UnresolvedHost() {
	return Map("backend", "winhttp", "stage", "connect", "failure_provenance", "verified", "tls_verification", "enforced",
		"proxy_mode", "direct", "http_response_source", "unavailable", "native_errno_domain", "win32", "native_errno", "12007")
}

; Runs Body with the canonical network policy loaded, then unloads it.
_LRP_WithNetworkPolicy(Body) {
	global _ManagedNetworkWindowsContract, _ManagedNetworkWindowsPorts, _ManagedNetworkWindowsInitializing
	Saved := [_ManagedNetworkWindowsContract, _ManagedNetworkWindowsPorts, _ManagedNetworkWindowsInitializing]
	_ManagedNetworkWindowsContract := 0, _ManagedNetworkWindowsPorts := 0, _ManagedNetworkWindowsInitializing := false
	try {
		AssertTrue(ManagedNetworkFailureWindows_Init(), "the canonical managed-network policy loads")
		Body.Call()
	} finally {
		_ManagedNetworkWindowsContract := Saved[1], _ManagedNetworkWindowsPorts := Saved[2]
		_ManagedNetworkWindowsInitializing := Saved[3]
	}
}
Test("Remote poll: an HTTP failure carries the transport's network cause", _LRP_NetworkReport)

_LRP_HttpRaises() {
	_LRL_Run(_Wait)
	_LRL_Run(_Read)
	_Wait(Fx) {
		Entry := _LRP_Http(Fx)
		Text := ""
		loop 13
			Text .= "0123456789"
		Fx.Hooks["wait"] := (*) => _LRC_Raise(Text)
		_LLMRemote_PollRequest(301)
		AssertEqual(1, Entry["http"].Count("abort"), "a dead connection is aborted")
		_LRL_AssertFailed(Fx, "transport", "a dead connection", 0, SubStr(Text, 1, 120))
		_LRP_AssertGone("a dead connection")
	}
	_Read(Fx) {
		Entry := _LRP_Http(Fx)
		Entry["http"].DefineProp("ResponseText", { Get: (*) => _LRC_Raise("unreadable") })
		_LLMRemote_PollRequest(301)
		_LRL_AssertFailed(Fx, "transport", "an unreadable answer")
		_LRP_AssertGone("an unreadable answer")
	}
}
Test("Remote poll: a connection that raises fails the request once", _LRP_HttpRaises)

_LRP_HttpEndings() {
	for Mode in ["cancelled", "late"]
		for HasHttp in [true, false]
			_LRL_Run(_Body.Bind(Mode, HasHttp))
	_Body(Mode, HasHttp, Fx) {
		Entry := _LRP_Http(Fx)
		Http := Entry["http"]
		if !HasHttp
			Entry.Delete("http")
		if Mode == "cancelled"
			Entry["cancelled"] := true
		else
			Entry["start_tick"] := A_TickCount - 5000, Entry["timeout_ms"] := 1
		_LLMRemote_PollRequest(301)
		AssertEqual(HasHttp ? "abort" : "", Http.Trace(), Mode . ": its transport is stopped, not read")
		_LRP_AssertGone(Mode)
		if Mode == "late"
			_LRL_AssertFailed(Fx, "timeout", Mode)
		else
			AssertEqual(0, Fx.Calls.Length, Mode . ": nobody is told")
	}
}
Test("Remote poll: a cancelled or late HTTP request stops its transport", _LRP_HttpEndings)

; Every read of the transport may yield. A row names the read that withdraws
; the request, then the read that must not happen after it.
_LRP_HttpWithdrawn() {
	for Row in [["wait", "ManagedTransport"], ["ManagedTransport", "Status"], ["Status", "ResponseText"],
			["ResponseText", "ResponseEncodingValid"], ["ResponseEncodingValid", ""], ["abort", ""], ["failed read", ""]]
		for Mode in ["cancelled", "removed"]
			_LRL_Run(_Body.Bind(Row, Mode))
	_Body(Row, Mode, Fx) {
		Entry := _LRP_Http(Fx, 200, _LRP_ANSWER)
		Http := Entry["http"], Reads := []
		Withdraw := _LRP_Withdraw.Bind(Entry, Mode)
		for Name, Value in Map("ManagedTransport", false, "Status", 200, "ResponseText", _LRP_ANSWER, "ResponseEncodingValid", true)
			Http.DefineProp(Name, { Get: _Read.Bind(Name, Value) })
		_Read(Name, Value, *) {
			Reads.Push(Name)
			if Name == Row[1]
				Withdraw.Call()
			if Row[1] == "failed read" && Name == "ResponseText" {
				Withdraw.Call()
				throw Error("unreadable")
			}
			return Value
		}
		Fx.Hooks["wait"] := (*) => Row[1] == "wait" ? Withdraw.Call() : (Row[1] == "abort" ? _LRC_Raise("dead") : 0)
		if Row[1] == "abort"
			Fx.Hooks["abort"] := Withdraw
		_LLMRemote_PollRequest(301)
		for Name in Reads
			AssertTrue(Name != Row[2], Row[1] . "/" . Mode . ": " . Name . " is not read any more")
		AssertEqual(0, Fx.Calls.Length, Row[1] . "/" . Mode . ": nobody is told")
		_LRP_AssertGone(Row[1] . "/" . Mode)
	}
}
Test("Remote poll: a request withdrawn while it is read stays silent and is read no further", _LRP_HttpWithdrawn)

; Repaired bytes and a deadline withdraw too, on their own paths.
_LRP_HttpWithdrawnFailing() {
	for Outcome in ["encoding", "deadline"]
		for Mode in ["cancelled", "removed"]
			_LRL_Run(_Body.Bind(Outcome, Mode))
	_Body(Outcome, Mode, Fx) {
		Entry := _LRP_Http(Fx, 200, _LRP_ANSWER)
		Withdraw := _LRP_Withdraw.Bind(Entry, Mode)
		if Outcome == "encoding"
			Entry["http"].DefineProp("ResponseEncodingValid", { Get: (*) => (Withdraw.Call(), false) })
		else
			Entry["start_tick"] := A_TickCount - 5000, Entry["timeout_ms"] := 1, Fx.Hooks["abort"] := Withdraw
		_LLMRemote_PollRequest(301)
		AssertEqual(0, Fx.Calls.Length, Outcome . "/" . Mode . ": nobody is told")
		_LRP_AssertGone(Outcome . "/" . Mode)
	}
}
Test("Remote poll: a failing request withdrawn meanwhile stays silent", _LRP_HttpWithdrawnFailing)

; The transport may have stopped itself (its own deadline): the outcome is
; still owed to the Backboard exchange the request belongs to.
_LRP_HttpOwedOutcomes() {
	for Outcome in ["answer", "refusal", "empty", "encoding", "unreadable", "dead", "late"]
		_LRL_Run(_Body.Bind(Outcome))
	_Body(Outcome, Fx) {
		global _LLM_Remote_BackboardExchanges
		Entry := _LRP_Http(Fx, Outcome == "refusal" ? 401 : 200, Outcome == "empty" ? "{}" : _LRP_ANSWER)
		Http := Entry["http"]
		Http.Aborted := true
		Owner := _LRL_Exchange(Fx, 301, Entry)
		if Outcome == "encoding"
			Http.ResponseEncodingValid := false
		if Outcome == "unreadable"
			Http.DefineProp("ResponseText", { Get: (*) => _LRC_Raise("unreadable") })
		if Outcome == "dead"
			Fx.Hooks["wait"] := (*) => _LRC_Raise("dead")
		if Outcome == "late"
			Entry["start_tick"] := A_TickCount - 5000, Entry["timeout_ms"] := 1
		_LLMRemote_PollRequest(301)
		AssertEqual(1, Fx.Calls.Length, Outcome . ": one callback")
		AssertEqual(Outcome == "answer" ? "on_success" : "on_fail", Fx.Calls[1].Kind, Outcome)
		AssertTrue(_LLM_Remote_BackboardExchanges.Has(Owner["id"]), Outcome . ": the exchange is still there to hear it")
	}
}
Test("Remote poll: a stopped transport still owes its outcome to the exchange", _LRP_HttpOwedOutcomes)

_LRP_HttpPending() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global LLM_REMOTE_POLL_MS, _LLM_Remote_Async
		LLM_REMOTE_POLL_MS := 5
		Http := _LRP_Http(Fx)["http"]
		Http.Ready := false
		_LLMRemote_PollRequest(301)
		AssertTrue(_LLM_Remote_Async.Has(301), "still in flight")
		LLM_REMOTE_POLL_MS := 600000
		Started := A_TickCount
		while Http.Count("wait") < 2 && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(1)
		AssertEqual(2, Http.Count("wait"), "asked again after the cadence")
		Sleep(60)
		AssertEqual("wait 0`nwait 0", Http.Trace(), "each tick arms the next one only")
		AssertEqual(0, Fx.Calls.Length, "nobody is told meanwhile")
	}
}
Test("Remote poll: an HTTP request not answered yet is asked again after the cadence", _LRP_HttpPending)





; ===============================
; ===============================
; ======= 4/ Cancellation =======
; ===============================
; ===============================

class _LRP_Tree {
	Ended := 0

	requestTerminate() {
		this.Ended += 1
		return true
	}
}

; Four requests in flight: a curl child, a curl child not started yet, an
; HTTP object, and one whose transport is not named yet.
_LRP_InFlight(Fx) {
	State := { Tree: _LRP_Tree(), Entries: Map() }
	for Id, Transport in Map(311, "curl", 312, "curl", 313, "winhttp", 314, "") {
		Entry := _LRL_Reserve(Fx, Id)
		if Transport == ""
			Entry.Delete("transport")
		else
			Entry["transport"] := Transport
		State.Entries[Id] := Entry
	}
	State.Entries[311]["process_owner"] := Map("tree", State.Tree, "released", false)
	State.Http := _LRL_NewHttp(Fx), State.Early := _LRL_NewHttp(Fx)
	State.Entries[313]["http"] := State.Http
	State.Entries[314]["http"] := State.Early
	return State
}

_LRP_CancelOne() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_Async
		State := _LRP_InFlight(Fx)
		LLM_RemoteCancelAsync(999)
		for Id, Entry in State.Entries
			AssertEqual(false, Entry["cancelled"], "an unknown id cancels nothing")
		LLM_RemoteCancelAsync(311)
		AssertEqual(true, State.Entries[311]["cancelled"], "flagged at once")
		AssertEqual(false, State.Entries[313]["cancelled"], "and only that request")
		AssertEqual(0, State.Tree.Ended, "its child is not ended on the caller's thread")
		TestTimerTurn()
		AssertEqual(1, State.Tree.Ended, "but just after")
		for Id in [312, 313, 314]
			LLM_RemoteCancelAsync(Id)
		AssertEqual(0, State.Http.Count("abort") + State.Early.Count("abort"), "nor is an HTTP request aborted there")
		TestTimerTurn()
		AssertEqual(1, State.Http.Count("abort"), "an HTTP request is aborted once")
		AssertEqual(1, State.Early.Count("abort"), "its transport named or not")
		for Id, Entry in State.Entries
			AssertEqual(true, Entry["cancelled"], "request " . Id . " is flagged")
		AssertEqual(4, _LLM_Remote_Async.Count, "each poll retires its own request")
		AssertEqual(0, Fx.Calls.Length, "nobody is told")
	}
}
Test("Remote poll: cancelling one request stops its transport just after", _LRP_CancelOne)

_LRP_CancelAll() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global LLM_REMOTE_KIND_API_TEST, _LLM_Remote_BackboardExchanges
		AssertEqual("api_test", LLM_REMOTE_KIND_API_TEST, "the kind of the user's own probe")
		State := _LRP_InFlight(Fx)
		State.Entries[313]["kind"] := "api_test"
		State.Entries[314]["kind"] := "other"
		Spared := _LLMRemote_BackboardBegin((*) => 0, (*) => 0, "api_test")["id"]
		Ordinary := _LLMRemote_BackboardBegin((*) => 0, (*) => 0, "")["id"]
		LLM_RemoteCancelAllAsync("api_test")
		AssertEqual(false, State.Entries[313]["cancelled"], "the user's probe goes on")
		for Id in [311, 312, 314]
			AssertEqual(true, State.Entries[Id]["cancelled"], "request " . Id . " is flagged")
		AssertTrue(_LLM_Remote_BackboardExchanges.Has(Spared), "the probe's exchange goes on")
		AssertFalse(_LLM_Remote_BackboardExchanges.Has(Ordinary), "another exchange does not")
		AssertEqual(0, State.Tree.Ended + State.Early.Count("abort"), "nothing is stopped on the caller's thread")
		TestTimerTurn()
		AssertEqual(1, State.Tree.Ended, "the child is ended just after")
		AssertEqual(1, State.Early.Count("abort"), "the HTTP request aborted")
		AssertEqual(0, State.Http.Count("abort"), "the probe's is not")
		LLM_RemoteCancelAllAsync()
		AssertEqual(true, State.Entries[313]["cancelled"], "without a kind to spare the probe goes too")
		AssertFalse(_LLM_Remote_BackboardExchanges.Has(Spared), "with its exchange")
		TestTimerTurn()
		AssertEqual(1, State.Http.Count("abort"), "and its transport")
	}
}
Test("Remote poll: cancelling every request spares the kind it is told to", _LRP_CancelAll)

; A request that names no kind is never the one to spare.
_LRP_CancelAllUnnamed() {
	_LRL_Run(_Body)
	_Body(Fx) {
		Entry := _LRL_Reserve(Fx, 321)
		AssertFalse(Entry.Has("kind"), "not named yet")
		LLM_RemoteCancelAllAsync("api_test")
		AssertEqual(true, Entry["cancelled"])
		Other := _LRL_Reserve(Fx, 322)
		Other["kind"] := ""
		LLM_RemoteCancelAllAsync("")
		AssertEqual(true, Other["cancelled"], "an empty kind spares nothing")
	}
}
Test("Remote poll: cancelling every request spares none without a kind", _LRP_CancelAllUnnamed)

_LRP_CancelLinked() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_RetryOf, _LLM_Remote_BackboardExchanges
		Retry := _LRL_Reserve(Fx, 332)
		_LLM_Remote_RetryOf[331] := 332
		LLM_RemoteCancelAsync(331)
		AssertEqual(true, Retry["cancelled"], "the corrected request of a prediction")
		AssertEqual(0, _LLM_Remote_RetryOf.Count, "the link is spent")
		Child := _LRL_Reserve(Fx, 333)
		Owner := _LRL_Exchange(Fx, 333, Child)
		LLM_RemoteCancelAsync(Owner["id"])
		AssertFalse(_LLM_Remote_BackboardExchanges.Has(Owner["id"]), "an exchange is retired")
		AssertEqual(true, Child["cancelled"], "with its request")
		AssertEqual(0, Fx.Calls.Length, "nobody is told")
	}
}
Test("Remote poll: cancelling an id reaches its corrected request or its exchange", _LRP_CancelLinked)





; ===========================
; ===========================
; ======= 5/ Eviction =======
; ===========================
; ===========================

_LRP_Evictions() {
	for Mode in ["http", "curl", "cancelled", "unnamed", "no callback", "not a function", "exchange"]
		_LRL_Run(_Body.Bind(Mode))
	_Body(Mode, Fx) {
		global _LLM_Remote_Async, LLM_REMOTE_MAX_INFLIGHT, _LLM_Remote_BackboardExchanges
		Oldest := _LRL_Reserve(Fx, 341), Newer := _LRL_Reserve(Fx, 342)
		Http := _LRL_NewHttp(Fx), Tree := _LRP_Tree(), Keys := ["tmp_payload", "tmp_stdout"], Owner := 0
		Oldest["transport"] := "winhttp", Oldest["http"] := Http
		if Mode == "curl" {
			Oldest["transport"] := "curl", Oldest.Delete("http")
			_LRC_Artifacts(Oldest, Keys)
			Oldest["process_owner"] := Map("tree", Tree, "released", false)
		}
		if Mode == "cancelled"
			Oldest["cancelled"] := true
		if Mode == "unnamed"
			Oldest.Delete("transport")
		if Mode == "no callback"
			Oldest.Delete("on_fail")
		if Mode == "not a function"
			Oldest["on_fail"] := "text"
		if Mode == "exchange"
			Owner := _LRL_Exchange(Fx, 341, Oldest), Http.Aborted := true
		LLM_REMOTE_MAX_INFLIGHT := 3
		_LLMRemote_TrimAsyncRegistry()
		AssertEqual(2, _LLM_Remote_Async.Count, Mode . ": below the cap nothing is dropped")
		LLM_REMOTE_MAX_INFLIGHT := 2
		_LLMRemote_TrimAsyncRegistry()
		Left := Mode == "curl" ? _LRC_Left(Oldest, Keys) : ""
		AssertFalse(_LLM_Remote_Async.Has(341), Mode . ": the oldest is dropped at the cap")
		AssertTrue(_LLM_Remote_Async[342] == Newer, Mode . ": the newer one stays")
		AssertEqual(Mode == "curl" ? 0 : 1, Http.Count("abort"), Mode . ": its HTTP request is aborted")
		AssertEqual(Mode == "curl" ? 1 : 0, Tree.Ended, Mode . ": its child is ended")
		AssertEqual("", Left, Mode . ": its artifacts are deleted")
		if Mode == "exchange"
			AssertTrue(_LLM_Remote_BackboardExchanges.Has(Owner["id"]), "the exchange is still there to hear it")
		if Mode == "cancelled" || Mode == "no callback" || Mode == "not a function" {
			AssertEqual(0, Fx.Calls.Length, Mode . ": nobody is told")
			AssertEqual(0, _LRL_Logged(Fx, "ERROR", "Callback"), Mode . ": and nothing is attempted")
		} else
			_LRL_AssertFailed(Fx, "trimmed", Mode)
	}
}
Test("Remote poll: the request dropped at the cap is stopped, cleaned and told", _LRP_Evictions)

_LRP_EvictNothing() {
	_LRL_Run(_Body)
	_Body(Fx) {
		global _LLM_Remote_Async, LLM_REMOTE_MAX_INFLIGHT
		LLM_REMOTE_MAX_INFLIGHT := 0
		_LLMRemote_TrimAsyncRegistry()
		AssertEqual(0, _LLM_Remote_Async.Count + Fx.Calls.Length, "an empty registry has nothing to drop")
	}
}
Test("Remote poll: an empty registry drops nothing", _LRP_EvictNothing)
