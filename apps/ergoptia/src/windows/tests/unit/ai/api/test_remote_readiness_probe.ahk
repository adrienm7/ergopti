; tests/unit/ai/api/test_remote_readiness_probe.ahk

; ==============================================================================
; MODULE: Remote Readiness Probe
; DESCRIPTION:
; Saving an API entry and listing its models both ask the provider's /models
; route once, inside one budget and for one auxiliary owner. These cases drive
; that probe through its transport port with a recording request: which address
; and headers leave, what a withdrawn owner still does, which answers count as
; reachable and what each failure leaves behind. No request leaves.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; A request that records what the probe asks of it.
class _LRRP_Http {
	Calls := []
	Headers := Map()
	Aborts := 0
	Sends := 0
	Waits := []
	Ready := true
	SendResult := true
	StatusCode := 200
	Body := ""
	OnHeader := 0

	Named(Name) {
		Found := []
		for Call in this.Calls
			if (Call[1] == Name)
				Found.Push(Call[2])
		return Found
	}

	SetManagedRouting(Args*) => this.Calls.Push(["routing", Args])
	SetTimeouts(Args*) => this.Calls.Push(["timeouts", Args])
	SetProxy(Args*) => this.Calls.Push(["proxy", Args])
	Open(Args*) => this.Calls.Push(["open", Args])

	SetRequestHeader(Name, Value) {
		this.Headers[Name] := Value
		if IsObject(this.OnHeader)
			this.OnHeader.Call()
	}

	Send(*) {
		this.Sends += 1
		return this.SendResult
	}

	Abort() {
		this.Aborts += 1
		return true
	}

	WaitForResponse(Seconds) {
		this.Waits.Push(Seconds)
		if (this.Ready == "broken")
			throw Error("the connection dropped")
		return this.Ready
	}

	Status {
		get {
			if (this.StatusCode == "broken")
				throw Error("no status")
			return this.StatusCode
		}
	}

	ResponseText {
		get {
			if (this.Body == "broken")
				throw Error("no body")
			return this.Body
		}
	}
}

; The same with the curl request's own deadline and proxy admission.
class _LRRP_CurlHttp extends _LRRP_Http {
	SetDeadline(Args*) => this.Calls.Push(["deadline", Args])
	SetProxyAdmission(Args*) => this.Calls.Push(["admission", Args])
}

; A real curl request that already holds its answer: nothing is spawned.
class _LRRP_AnsweredCurl extends CurlAsyncRequest {
	static Answered(Status, Body, EncodingValid) {
		Http := _LRRP_AnsweredCurl()
		Http.Status := Status
		Http.ResponseText := Body
		Http.ResponseEncodingValid := EncodingValid
		return Http
	}

	WaitForResponse(*) => true
}

; An owner whose network clock the test holds at Elapsed ms.
class _LRRP_HeldOwner extends Map {
	__Item[Key] {
		get {
			if (Key == "network_start_tick") {
				Tick := A_TickCount
				while (A_TickCount == Tick)
					continue
				return A_TickCount - this.Elapsed
			}
			return super[Key]
		}
		set => super[Key] := Value
	}
}

; Runs Body(Env) with fixture providers, one keyless local server, private
; auxiliary owners and a readiness budget of 60 s, then puts everything back.
; Env.Results receives what the probe's caller hears, Env.Lines the log.
_LRRP_Run(Body) {
	global LLM_API_PROVIDERS, LLM_LOCAL_API_SERVERS, LLM_LOCAL_SERVER_SCANS, LLM_AGENT_FORMAT
	global LLM_REMOTE_READY_PING_DEADLINE_MS, _LLM_AuxOwners, _LOGGER_TEST_SINK, _LOGGER_INFO_ENABLED
	Saved := { Providers: LLM_API_PROVIDERS, Servers: LLM_LOCAL_API_SERVERS, Scans: LLM_LOCAL_SERVER_SCANS,
		Budget: LLM_REMOTE_READY_PING_DEADLINE_MS, Owners: _LLM_AuxOwners, Sink: _LOGGER_TEST_SINK, Info: _LOGGER_INFO_ENABLED }
	Env := { Results: [], Lines: [], Resolved: [], Creates: 0, Http: _LRRP_CurlHttp(), Continue: 0 }
	Env.OnResult := (Value) => Env.Results.Push(Value)
	try {
		LLM_API_PROVIDERS := Map(
			"openai_compat", Map("Format", "openai", "BaseUrl", ""),
			"alpha", Map("Format", "openai", "BaseUrl", "https://alpha.invalid/v1"),
			"claude", Map("Format", "anthropic", "BaseUrl", "https://claude.invalid/v1"),
			"gem", Map("Format", "gemini", "BaseUrl", "https://gem.invalid/v1beta"),
			"agent", Map("Format", LLM_AGENT_FORMAT, "BaseUrl", "https://agent.invalid/v1"),
			"decide", Map("Format", "decisions", "BaseUrl", "https://decide.invalid/answer"),
			"nearby", Map("Format", "openai", "BaseUrl", "http://127.0.0.1:9/v1"))
		LLM_LOCAL_API_SERVERS := Map("nearby", Map("auth", "optional", "base_url", "http://127.0.0.1:9/v1"))
		LLM_LOCAL_SERVER_SCANS := Map()
		LLM_REMOTE_READY_PING_DEADLINE_MS := 60000
		_LLM_AuxOwners := Map()
		_LOGGER_INFO_ENABLED := true
		LoggerSetTestSink((Line) => Env.Lines.Push(Line))
		Body(Env)
	} finally {
		if A_IsSuspended
			Suspend(false)
		Left := []
		for Kind, Owner in _LLM_AuxOwners
			Left.Push(Owner)
		for Owner in Left
			_LLM_AuxRetireOwner(Owner, false)
		_LOGGER_TEST_SINK := Saved.Sink
		_LOGGER_INFO_ENABLED := Saved.Info
		_LLM_AuxOwners := Saved.Owners
		LLM_REMOTE_READY_PING_DEADLINE_MS := Saved.Budget
		LLM_LOCAL_SERVER_SCANS := Saved.Scans
		LLM_LOCAL_API_SERVERS := Saved.Servers
		LLM_API_PROVIDERS := Saved.Providers
	}
}

; The proxy-resolving port: the test holds the continuation.
_LRRP_Port(Env, Extra := 0) {
	_Resolve(Url, Proceed) {
		Env.Resolved.Push(Url)
		Env.Continue := Proceed
		return true
	}
	_Create() {
		Env.Creates += 1
		return Env.Http
	}
	Port := Map("resolve_proxy", _Resolve, "create_http", _Create)
	if (Extra is Map)
		for Name, Value in Extra
			Port[Name] := Value
	return Port
}

_LRRP_Direct() {
	return Map("ok", true, "inherit", false, "proxy", "")
}

; An owner of one probe, with the network clock LLM_RemoteIsReady_Async gives it.
_LRRP_Owner(Elapsed := 0, Timeout := 60000) {
	Owner := LLM_AuxBegin("probe_fixture", Map("backend", "api", "endpoint", "https://alpha.invalid/v1", "identity", "fixture"))
	Owner["network_start_tick"] := A_TickCount - Elapsed
	Owner["network_timeout_ms"] := Timeout
	return Owner
}

; Replaces the fixture's owner, as a newer probe of the same entry does.
_LRRP_Supersede(*) {
	return LLM_AuxBegin("probe_fixture", Map())
}

; Holds an owner's network clock so that Left ms of its budget remain.
_LRRP_HoldAt(Owner, Left) {
	Owner.Elapsed := Owner["network_timeout_ms"] - Left
	Owner.Base := _LRRP_HeldOwner.Prototype
}

_LRRP_CountLines(Env, Needle) {
	Count := 0
	for Line in Env.Lines
		Count += InStr(Line, Needle, true) > 0
	return Count
}

; One callback, with this exact value.
_LRRP_AssertHeard(Env, Expected, Message) {
	AssertEqual(1, Env.Results.Length, Message . ": the caller hears once")
	AssertEqual(Expected, Env.Results[1], Message)
}





; ========================================
; ========================================
; ======= 2/ Admitting a readiness =======
; ========================================
; ========================================

_LRRP_BudgetAdmission(Env) {
	global LLM_REMOTE_READY_PING_DEADLINE_MS
	Refusal := "Error: Readiness requires an initialized canonical request budget."
	for Row in [[0, false], [-1, false], ["30000", false], [30000.0, false], [0x80000000, false],
			[1, true], [0x7fffffff, true]] {
		LLM_REMOTE_READY_PING_DEADLINE_MS := Row[1]
		Env.Resolved := [], Thrown := ""
		try LLM_RemoteIsReady_Async(Map("Provider", "alpha", "Token", "k"), Env.OnResult, 0, _LRRP_Port(Env))
		catch Error as Err
			Thrown := Type(Err) . ": " . Err.Message
		AssertEqual(Row[2] ? "" : Refusal, Thrown, "the refusal of a budget of " . String(Row[1]) . " (" . Type(Row[1]) . ")")
		AssertEqual(Row[2] ? 1 : 0, Env.Resolved.Length, "probes started with a budget of " . String(Row[1]))
	}
	LLM_REMOTE_READY_PING_DEADLINE_MS := unset
	Thrown := ""
	try LLM_RemoteIsReady_Async(Map("Provider", "alpha", "Token", "k"), Env.OnResult, 0, _LRRP_Port(Env))
	catch Error as Err
		Thrown := Type(Err) . ": " . Err.Message
	AssertEqual(Refusal, Thrown, "a budget never set is refused with the same words")
}
Test("readiness probe: only a loaded native budget starts one", _LRRP_Run.Bind(_LRRP_BudgetAdmission))

_LRRP_BudgetDefaults() {
	global LLM_REMOTE_READY_PING_DEADLINE_MS, LLM_REMOTE_READY_PING_POLL_MS
	AssertEqual(0, LLM_REMOTE_READY_PING_DEADLINE_MS, "before the shared timings load there is no budget to probe with")
	AssertEqual(250, LLM_REMOTE_READY_PING_POLL_MS, "a pending probe is read four times a second")
}
Test("readiness probe: its budget comes from the shared timings alone", _LRRP_BudgetDefaults)

_LRRP_OwnerIdentity(Env) {
	Bare := LLM_RemoteIsReady_Async(Map("Provider", "alpha", "Token", "k"), Env.OnResult, 0, _LRRP_Port(Env))
	AssertEqual("remote_ready", Bare["kind"], "an unsaved entry's probe")
	AssertEqual("", Bare["identity"])
	AssertEqual("", Bare["endpoint"], "the entry gives no address")
	AssertEqual("api", Bare["backend"])
	Saved := LLM_RemoteIsReady_Async(Map("Id", "e1", "Provider", "alpha", "BaseUrl", "https://own.invalid/v2", "Token", "k"),
		Env.OnResult, 0, _LRRP_Port(Env))
	AssertEqual("api_validation:e1", Saved["kind"], "a saved entry's validation belongs to that entry")
	AssertEqual("e1", Saved["identity"])
	AssertEqual("https://own.invalid/v2", Saved["endpoint"])
	Mine := _LRRP_Owner()
	Given := LLM_RemoteIsReady_Async(Map("Id", "e1", "Provider", "alpha", "Token", "k"), Env.OnResult, Mine, _LRRP_Port(Env))
	AssertEqual(ObjPtr(Mine), ObjPtr(Given), "a caller's own owner is used as it is")
	AssertTrue(LLM_AuxIsCurrent(Saved), "and retires no validation of the entry")
	AssertEqual(0, Env.Results.Length, "nothing is answered yet")
}
Test("readiness probe: each probe belongs to its entry or to its caller's owner", _LRRP_Run.Bind(_LRRP_OwnerIdentity))

_LRRP_Addresses(Env) {
	global LLM_AGENT_FORMAT
	; [entry, address asked]
	Rows := [
		[Map("Provider", "alpha", "Token", "k"), "https://alpha.invalid/v1/models"],
		[Map("Provider", "alpha", "BaseUrl", "https://own.invalid/v2/", "Token", "k"), "https://own.invalid/v2/models"],
		[Map("BaseUrl", "https://compat.invalid/v1", "Token", "k"), "https://compat.invalid/v1/models"],
		[{ Provider: "alpha", Token: "k" }, "https://alpha.invalid/v1/models"],
		[Map("Provider", "claude", "Token", "k"), "https://claude.invalid/v1/models"],
		[Map("Provider", "agent", "Token", "k"), "https://agent.invalid/v1/models"],
		[Map("Provider", "gem", "Token", "k"), "https://gem.invalid/v1beta/models?key=k"],
		[Map("Provider", "nearby", "Token", ""), "http://127.0.0.1:9/v1/models"]
	]
	for Row in Rows {
		Env.Resolved := []
		LLM_RemoteIsReady_Async(Row[1], Env.OnResult, 0, _LRRP_Port(Env))
		AssertEqual(1, Env.Resolved.Length, "one probe for " . Row[2])
		AssertEqual(Row[2], Env.Resolved[1])
	}
	AssertEqual(0, Env.Results.Length)
}
Test("readiness probe: each provider format is asked at its own models address", _LRRP_Run.Bind(_LRRP_Addresses))

_LRRP_Refusals(Env) {
	global LLM_API_TOKEN_DPAPI_PREFIX
	Sealed := LLM_API_TOKEN_DPAPI_PREFIX . "QUJD"
	AssertTrue(LLM_ApiToken_Unusable(Sealed), "precondition: a key still encrypted is unusable")
	Rows := [
		["an unknown provider", Map("Provider", "nobody", "BaseUrl", "https://own.invalid/v1", "Token", "k")],
		["no address at all", Map("Provider", "openai_compat", "Token", "k")],
		["an address without a scheme", Map("Provider", "alpha", "BaseUrl", "own.invalid", "Token", "k")],
		["a C1 control character in the address", Map("Provider", "alpha", "BaseUrl", "https://own.invalid/v" . Chr(0x85), "Token", "k")],
		["a key still encrypted", Map("Provider", "alpha", "Token", Sealed)],
		["no key for a remote provider", Map("Provider", "alpha", "Token", "")],
		["a control character in the key", Map("Provider", "alpha", "Token", "k" . Chr(1))],
		["a decisions provider, which lists no model", Map("Provider", "decide", "Token", "k")]
	]
	for Row in Rows {
		Env.Results := [], Env.Resolved := []
		Owner := LLM_RemoteIsReady_Async(Row[2], Env.OnResult, 0, _LRRP_Port(Env))
		_LRRP_AssertHeard(Env, false, "refused: " . Row[1])
		AssertEqual(0, Env.Resolved.Length, "nothing is asked with " . Row[1])
		AssertTrue(Owner is Map, "the caller still receives the owner: " . Row[1])
		AssertFalse(LLM_AuxIsCurrent(Owner), "which is finished: " . Row[1])
	}
}
Test("readiness probe: an unusable entry is refused without a request", _LRRP_Run.Bind(_LRRP_Refusals))

_LRRP_DirectSend(Env) {
	; [format, listing query, address]
	Rows := [
		["openai", "", "https://x.invalid/v1/models"],
		["openai", "limit=1000", "https://x.invalid/v1/models?limit=1000"],
		["gemini", "", "https://x.invalid/v1/models?key=k"],
		["gemini", "pageSize=1000", "https://x.invalid/v1/models?key=k&pageSize=1000"]
	]
	for Row in Rows {
		Env.Resolved := []
		Owner := _LRRP_Owner()
		if (Row[2] != "")
			Owner["listing_query"] := Row[2]
		Returned := _LLMRemote_ReadySend(Owner, Env.OnResult, "https://x.invalid/v1/", Row[1], "k", _LRRP_Port(Env))
		AssertEqual(ObjPtr(Owner), ObjPtr(Returned))
		AssertEqual(1, Env.Resolved.Length)
		AssertEqual(Row[3], Env.Resolved[1], "the address of a " . Row[1] . " probe with the query '" . Row[2] . "'")
	}
	AssertEqual(0, Env.Results.Length)
}
Test("readiness probe: a listing's page query joins the address", _LRRP_Run.Bind(_LRRP_DirectSend))

_LRRP_ResolverFailures(Env) {
	_Raise(*) {
		throw Error("no resolver")
	}
	for Name, Resolver in Map("refused", (*) => false, "raised", _Raise) {
		Env.Results := []
		Owner := LLM_RemoteIsReady_Async(Map("Provider", "alpha", "Token", "k"), Env.OnResult, 0,
			_LRRP_Port(Env, Map("resolve_proxy", Resolver)))
		_LRRP_AssertHeard(Env, false, "a proxy resolution " . Name)
		AssertFalse(LLM_AuxIsCurrent(Owner), "the owner is finished once the resolution is " . Name)
	}
	AssertEqual(0, Env.Creates, "no request is created without a route")
}
Test("readiness probe: a proxy resolution that fails reads as unreachable", _LRRP_Run.Bind(_LRRP_ResolverFailures))

_LRRP_BudgetExpires(Env) {
	global LLM_REMOTE_READY_PING_DEADLINE_MS, TEST_NATIVE_SETTLE_TIMEOUT_MS
	LLM_REMOTE_READY_PING_DEADLINE_MS := 30
	Owner := LLM_RemoteIsReady_Async(Map("Provider", "alpha", "Token", "k"), Env.OnResult, 0, _LRRP_Port(Env))
	Started := A_TickCount
	while (Env.Results.Length == 0 && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS)
		Sleep(1)
	_LRRP_AssertHeard(Env, false, "a route never resolved")
	AssertFalse(LLM_AuxIsCurrent(Owner))
	AssertEqual(false, Env.Continue.Call(_LRRP_Direct()), "a route resolved too late is refused")
	AssertEqual(0, Env.Creates, "and creates no request")
}
Test("readiness probe: its own budget ends it when nothing answers", _LRRP_Run.Bind(_LRRP_BudgetExpires))

_LRRP_CompleteAndDeadline(Env) {
	Owner := _LRRP_Owner()
	AssertEqual(true, _LLMRemote_CompleteReady(Owner, Env.OnResult, "answer"), "a current owner's answer is delivered")
	_LRRP_AssertHeard(Env, "answer", "a current owner")
	AssertFalse(LLM_AuxIsCurrent(Owner), "and its owner is finished")
	AssertEqual(false, _LLMRemote_CompleteReady(Owner, Env.OnResult, "late"), "a second answer is refused")
	AssertEqual(false, _LLMRemote_ReadyDeadline(Owner, Env.OnResult), "a finished probe's deadline does nothing")
	AssertEqual(false, _LLMRemote_ReadyOwnerIsCurrent(0), "no owner is no current owner")
	AssertEqual(1, Env.Results.Length)

	Env.Results := []
	AssertEqual(true, _LLMRemote_ReadyDeadline(_LRRP_Owner(), Env.OnResult), "a current probe's deadline ends it")
	_LRRP_AssertHeard(Env, false, "a probe at its deadline")

	_Raise(*) {
		throw Error("the caller failed")
	}
	Owner := _LRRP_Owner()
	AssertEqual(true, _LLMRemote_CompleteReady(Owner, _Raise, true))
	AssertFalse(LLM_AuxIsCurrent(Owner), "a caller that raises still frees the owner")
	AssertEqual(1, _LRRP_CountLines(Env, "Callback 'on_result' raised: the caller failed"), "and is logged by its callback")
}
Test("readiness probe: an answer is delivered once, to the current owner", _LRRP_Run.Bind(_LRRP_CompleteAndDeadline))





; ===========================================
; ===========================================
; ======= 3/ Sending on a proxy route =======
; ===========================================
; ===========================================

; Starts a probe of "alpha" and returns its owner; Env.Continue holds the route.
_LRRP_Started(Env, Extra := 0) {
	Env.Results := [], Env.Creates := 0, Env.Http := _LRRP_CurlHttp()
	return LLM_RemoteIsReady_Async(Map("Provider", "alpha", "Token", "k"), Env.OnResult, _LRRP_Owner(), _LRRP_Port(Env, Extra))
}

_LRRP_RouteSends(Env) {
	Polled := []
	Owner := _LRRP_Started(Env, Map("poll_ready", (Args*) => Polled.Push(Args)))
	Route := Map("ok", true, "inherit", false, "proxy", "http://relay.invalid:3128")
	AssertEqual(true, Env.Continue.Call(Route), "a resolved route sends the probe")
	Http := Env.Http
	AssertEqual(1, Env.Creates)
	AssertEqual(1, Http.Sends)
	Open := Http.Named("open")[1]
	AssertEqual("GET", Open[1])
	AssertEqual("https://alpha.invalid/v1/models", Open[2])
	AssertEqual(true, Open[3], "the request never blocks")
	for Value in Http.Named("timeouts")[1]
		AssertEqual(2000, Value, "every phase of a probe is bounded to two seconds")
	AssertEqual(4, Http.Named("timeouts")[1].Length)
	AssertEqual("http://relay.invalid:3128", Http.Named("proxy")[1][1], "the resolved relay is used")
	AssertEqual("Bearer k", Http.Headers["Authorization"])
	Deadline := Http.Named("deadline")[1]
	AssertEqual(Owner["network_start_tick"], Deadline[1], "the request inherits the probe's start")
	AssertEqual(60000, Deadline[2], "and its whole budget")
	AssertEqual(ObjPtr(Route), ObjPtr(Http.Named("admission")[1][1]), "the request keeps the admitted route")
	AssertTrue(HasMethod(Http.Named("admission")[1][2], "Call"), "and the resolver it came from")
	AssertEqual(1, Polled.Length, "the answer is then awaited")
	AssertEqual(ObjPtr(Http), ObjPtr(Polled[1][1]))
	AssertEqual(Owner["network_start_tick"], Polled[1][3])
	AssertEqual(60000, Polled[1][4])
	AssertEqual(ObjPtr(Owner), ObjPtr(Polled[1][5]))
	AssertEqual(false, Env.Continue.Call(Route), "a route resolved twice sends nothing more")
	AssertEqual(1, Env.Creates)
	AssertEqual(0, Env.Results.Length)
	AssertEqual(0, Http.Aborts)
	_LRRP_Supersede()
	AssertEqual(1, Http.Aborts, "a newer probe stops the one in flight")
}
Test("readiness probe: a resolved route sends one bounded request", _LRRP_Run.Bind(_LRRP_RouteSends))

_LRRP_RouteVariants(Env) {
	Owner := _LRRP_Started(Env)
	Env.Http.StatusCode := 204
	AssertEqual(true, Env.Continue.Call(Map("ok", true, "inherit", true, "proxy", "http://unused.invalid:1")))
	AssertEqual(0, Env.Http.Named("proxy").Length, "an inherited route sets no proxy")
	AssertEqual(1, Env.Http.Waits.Length, "the answer is read by the probe's own poll")
	_LRRP_AssertHeard(Env, true, "a 204 answer")

	Owner := _LRRP_Started(Env)
	Env.Continue.Call(Map("ok", true))
	AssertEqual("", Env.Http.Named("proxy")[1][1], "a route naming no proxy goes direct")

	; A transport without a deadline or a proxy admission of its own still sends
	_LRRP_Started(Env)
	Env.Http := _LRRP_Http()
	AssertEqual(true, Env.Continue.Call(_LRRP_Direct()))
	AssertEqual(1, Env.Http.Sends)
	_LRRP_AssertHeard(Env, true, "a plain transport")
}
Test("readiness probe: the route decides the proxy and the transport its extras", _LRRP_Run.Bind(_LRRP_RouteVariants))

_LRRP_RouteRefused(Env) {
	for Name, Route in Map("no receipt", 0, "an empty receipt", Map(), "a refused receipt", Map("ok", false)) {
		_LRRP_Started(Env)
		AssertEqual(true, Env.Continue.Call(Route), "the probe is settled by " . Name)
		_LRRP_AssertHeard(Env, false, Name)
		AssertEqual(0, Env.Creates, "no request is created for " . Name)
	}
	_LRRP_Started(Env)
	Suspend(true)
	try Settled := Env.Continue.Call(_LRRP_Direct())
	finally Suspend(false)
	AssertEqual(true, Settled)
	_LRRP_AssertHeard(Env, false, "a paused driver")
	AssertEqual(0, Env.Creates, "a paused driver creates no request")

	_LRRP_Started(Env)
	_LRRP_Supersede()
	AssertEqual(false, Env.Continue.Call(_LRRP_Direct()), "a superseded probe's route is refused")
	AssertEqual(0, Env.Creates)
	AssertEqual(0, Env.Results.Length, "and its caller hears nothing")
}
Test("readiness probe: a refused route, a pause and a newer probe create no request", _LRRP_Run.Bind(_LRRP_RouteRefused))

_LRRP_RouteAtTheDeadline(Env) {
	for Row in [[1, 1, true], [0, 0, false]] {
		Owner := _LRRP_Started(Env)
		_LRRP_HoldAt(Owner, Row[1])
		AssertEqual(true, Env.Continue.Call(_LRRP_Direct()))
		AssertEqual(Row[2], Env.Creates, "requests created with " . Row[1] . " ms left")
		_LRRP_AssertHeard(Env, Row[3], "a route with " . Row[1] . " ms left")
	}
}
Test("readiness probe: a route resolved in the last millisecond still sends", _LRRP_Run.Bind(_LRRP_RouteAtTheDeadline))

_LRRP_RouteInterrupted(Env) {
	; Superseded while the request object is built
	Started := _LRRP_Started(Env, Map("create_http", () => (_LRRP_Supersede(), Env.Http)))
	AssertEqual(false, Env.Continue.Call(_LRRP_Direct()))
	AssertEqual(0, Env.Http.Calls.Length, "a request without an owner is not even opened")
	AssertEqual(1, Env.Http.Aborts, "and is dropped")
	AssertEqual(0, Env.Results.Length)

	; Superseded while its headers are set
	_LRRP_Started(Env)
	Env.Http.OnHeader := _LRRP_Supersede
	AssertEqual(false, Env.Continue.Call(_LRRP_Direct()))
	AssertEqual(0, Env.Http.Sends, "a request superseded before its send never leaves")
	AssertEqual(0, Env.Results.Length)

	; Paused while its headers are set
	Owner := _LRRP_Started(Env)
	Env.Http.OnHeader := (*) => Suspend(true)
	try Sent := Env.Continue.Call(_LRRP_Direct())
	finally Suspend(false)
	AssertEqual(false, Sent)
	AssertEqual(0, Env.Http.Sends, "a request paused before its send never leaves")
	AssertEqual(1, Env.Http.Aborts, "and is dropped")
	AssertEqual(0, Env.Results.Length)
}
Test("readiness probe: a request interrupted before its send never leaves", _LRRP_Run.Bind(_LRRP_RouteInterrupted))

_LRRP_RouteFaults(Env) {
	_Raise(*) {
		throw Error("no request")
	}
	Owner := _LRRP_Started(Env, Map("create_http", _Raise))
	AssertEqual(false, Env.Continue.Call(_LRRP_Direct()), "a request that cannot be built")
	_LRRP_AssertHeard(Env, false, "a request that cannot be built")

	Owner := _LRRP_Started(Env)
	Env.Http.OnHeader := _Raise
	AssertEqual(false, Env.Continue.Call(_LRRP_Direct()), "a request that cannot be prepared")
	_LRRP_AssertHeard(Env, false, "a request that cannot be prepared")
	AssertEqual(1, Env.Http.Aborts, "is dropped")
	AssertEqual(0, Env.Http.Sends)
	AssertFalse(LLM_AuxIsCurrent(Owner))
}
Test("readiness probe: a request that cannot be built or prepared reads as unreachable", _LRRP_Run.Bind(_LRRP_RouteFaults))





; ===============================================
; ===============================================
; ======= 4/ Sending on the managed route =======
; ===============================================
; ===============================================

_LRRP_ManagedSends(Env) {
	Settings := (*) => Map()
	Env.Http.Ready := false
	Owner := LLM_RemoteIsReady_Async(Map("Provider", "alpha", "Token", "k"), Env.OnResult, _LRRP_Owner(),
		_LRRP_Port(Env, Map("managed_settings", Settings)))
	Http := Env.Http
	AssertEqual(0, Env.Resolved.Length, "the managed worker resolves its own proxy")
	AssertEqual(1, Env.Creates)
	AssertEqual(1, Http.Sends)
	Routing := Http.Named("routing")[1]
	AssertEqual(ObjPtr(Settings), ObjPtr(Routing[1]), "the worker reads the port's settings")
	AssertTrue(Routing[2].Call(), "and asks whether the probe is still wanted")
	Deadline := Http.Named("deadline")[1]
	AssertEqual(Owner["network_start_tick"], Deadline[1])
	AssertEqual(60000, Deadline[2])
	AssertEqual(2000, Http.ConnectTimeoutMs, "the connection alone may take two seconds")
	Open := Http.Named("open")[1]
	AssertEqual("GET", Open[1])
	AssertEqual("https://alpha.invalid/v1/models", Open[2])
	AssertEqual(true, Open[3])
	AssertEqual("Bearer k", Http.Headers["Authorization"])
	AssertEqual(1, Http.Waits.Length, "its answer is awaited at once")
	_LRRP_Supersede()
	AssertEqual(1, Http.Aborts, "a newer probe stops the one in flight")
	AssertFalse(Routing[2].Call(), "and tells its worker so")
	AssertEqual(0, Env.Results.Length)

	Env.Http := _LRRP_CurlHttp()
	Env.Http.Ready := false
	AssertEqual(true, _LLMRemote_DispatchManagedReady(_LRRP_Owner(), Env.OnResult, "https://x.invalid/models", "openai", "k",
		Map("create_http", () => Env.Http)))
	AssertEqual(0, Env.Http.Named("routing")[1][1], "a port without settings leaves the system's")
}
Test("readiness probe: the managed route sends one bounded request", _LRRP_Run.Bind(_LRRP_ManagedSends))

; Sends one managed probe through Create and returns what the dispatch answers.
_LRRP_Managed(Env, Owner, Create := 0) {
	Env.Creates := 0, Env.Results := []
	_Create() {
		Env.Creates += 1
		return Create ? Create.Call() : Env.Http
	}
	return _LLMRemote_DispatchManagedReady(Owner, Env.OnResult, "https://x.invalid/models", "openai", "k",
		Map("create_http", _Create))
}

_LRRP_ManagedInterrupted(Env) {
	Stale := _LRRP_Owner()
	_LRRP_Supersede()
	AssertEqual(false, _LRRP_Managed(Env, Stale), "a superseded probe is refused")
	AssertEqual(0, Env.Creates)

	Owner := _LRRP_Owner()
	Suspend(true)
	try Sent := _LRRP_Managed(Env, Owner)
	finally Suspend(false)
	AssertEqual(false, Sent, "a paused driver probes nothing")
	AssertEqual(0, Env.Creates)

	Env.Http := _LRRP_CurlHttp()
	AssertEqual(false, _LRRP_Managed(Env, _LRRP_Owner(), () => (_LRRP_Supersede(), Env.Http)))
	AssertEqual(0, Env.Http.Calls.Length, "a request without an owner is not configured")
	AssertEqual(1, Env.Http.Aborts, "and is dropped")

	Env.Http := _LRRP_CurlHttp()
	Env.Http.OnHeader := _LRRP_Supersede
	AssertEqual(false, _LRRP_Managed(Env, _LRRP_Owner()))
	AssertEqual(0, Env.Http.Sends, "a request superseded before its send never leaves")

	Env.Http := _LRRP_CurlHttp()
	Env.Http.OnHeader := (*) => Suspend(true)
	try Sent := _LRRP_Managed(Env, _LRRP_Owner())
	finally Suspend(false)
	AssertEqual(false, Sent)
	AssertEqual(0, Env.Http.Sends, "a request paused before its send never leaves")
	AssertEqual(1, Env.Http.Aborts, "and is dropped")
	AssertEqual(0, Env.Results.Length, "no interrupted probe answers its caller")
}
Test("readiness probe: a managed request interrupted before its send never leaves", _LRRP_Run.Bind(_LRRP_ManagedInterrupted))

_LRRP_ManagedRefused(Env) {
	Env.Http.SendResult := false
	Owner := _LRRP_Owner()
	AssertEqual(true, _LRRP_Managed(Env, Owner), "a worker that refuses the request settles the probe")
	_LRRP_AssertHeard(Env, false, "a refused worker")
	AssertEqual(1, Env.Http.Aborts, "and the request is dropped")
	AssertEqual(0, Env.Http.Waits.Length, "with no answer to await")
	AssertFalse(LLM_AuxIsCurrent(Owner))
}
Test("readiness probe: a managed worker that refuses the request reads as unreachable", _LRRP_Run.Bind(_LRRP_ManagedRefused))





; =====================================
; =====================================
; ======= 5/ Reading the answer =======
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
; ======= 6/ A key exchanged for a token =======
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
